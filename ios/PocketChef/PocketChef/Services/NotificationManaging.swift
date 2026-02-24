import Foundation
import UserNotifications

@MainActor
protocol NotificationManaging: AnyObject {
    func setRouteHandler(_ handler: @escaping @MainActor (NotificationPayload) -> Void)
    func requestAuthorizationIfNeeded() async -> Bool
    func authorizationStatus() async -> UNAuthorizationStatus
    func syncSchedules(state: NotificationEvaluationState) async
    func cancelAllManagedNotifications() async
    func handleResponse(userInfo: [AnyHashable: Any]) async
    func nextScheduledNotificationPreview() async -> String
}

enum NotificationRuleKey: String, CaseIterable {
    case useSoonCookNow = "use_soon_cook_now"
    case nextMealReminder = "next_meal_reminder"
    case macroGapEvening = "macro_gap_evening"
    case shoppingFinishPrompt = "shopping_finish_prompt"
}

enum NotificationSuppressionReason: String {
    case disabled
    case noCondition = "no_condition"
    case quietHours = "quiet_hours"
    case dailyCap = "daily_cap"
    case foreground
}

struct NotificationSuppressionEvent: Equatable {
    var ruleKey: NotificationRuleKey
    var reason: NotificationSuppressionReason
}

struct NotificationScheduleCandidate: Equatable {
    var ruleKey: NotificationRuleKey
    var targetKey: String
    var fireDate: Date
    var payload: NotificationPayload
    var title: String
    var body: String

    var identifier: String {
        "pocketchef.local.\(ruleKey.rawValue).\(targetKey)"
    }
}

struct NotificationEvaluationResult: Equatable {
    var candidates: [NotificationScheduleCandidate]
    var suppressions: [NotificationSuppressionEvent]
    var shoppingSessionStartAt: Date?
}

enum NotificationRuleEvaluator {
    static func evaluate(
        state: NotificationEvaluationState,
        shoppingSessionStartAt: Date?
    ) -> NotificationEvaluationResult {
        var candidates: [NotificationScheduleCandidate] = []
        var suppressions: [NotificationSuppressionEvent] = []

        if state.settings.notifyUseSoon {
            if state.isForeground, state.selectedTab == .home {
                suppressions.append(.init(ruleKey: .useSoonCookNow, reason: .foreground))
            } else if let candidate = useSoonCandidate(state: state) {
                candidates.append(candidate)
            } else {
                suppressions.append(.init(ruleKey: .useSoonCookNow, reason: .noCondition))
            }
        } else {
            suppressions.append(.init(ruleKey: .useSoonCookNow, reason: .disabled))
        }

        if state.settings.notifyNextMeal {
            if state.isForeground, state.selectedTab == .home {
                suppressions.append(.init(ruleKey: .nextMealReminder, reason: .foreground))
            } else if let candidate = nextMealCandidate(state: state) {
                candidates.append(candidate)
            } else {
                suppressions.append(.init(ruleKey: .nextMealReminder, reason: .noCondition))
            }
        } else {
            suppressions.append(.init(ruleKey: .nextMealReminder, reason: .disabled))
        }

        if state.settings.notifyMacroGap {
            if state.isForeground, state.selectedTab == .recipes {
                suppressions.append(.init(ruleKey: .macroGapEvening, reason: .foreground))
            } else if let candidate = macroGapCandidate(state: state) {
                candidates.append(candidate)
            } else {
                suppressions.append(.init(ruleKey: .macroGapEvening, reason: .noCondition))
            }
        } else {
            suppressions.append(.init(ruleKey: .macroGapEvening, reason: .disabled))
        }

        let shoppingResult = shoppingFinishCandidate(state: state, shoppingSessionStartAt: shoppingSessionStartAt)
        if state.settings.notifyShoppingFinish {
            if state.isForeground, state.selectedTab == .shopping {
                suppressions.append(.init(ruleKey: .shoppingFinishPrompt, reason: .foreground))
            } else if let candidate = shoppingResult.candidate {
                candidates.append(candidate)
            } else {
                suppressions.append(.init(ruleKey: .shoppingFinishPrompt, reason: .noCondition))
            }
        } else {
            suppressions.append(.init(ruleKey: .shoppingFinishPrompt, reason: .disabled))
        }

        return NotificationEvaluationResult(
            candidates: candidates,
            suppressions: suppressions,
            shoppingSessionStartAt: shoppingResult.shoppingSessionStartAt
        )
    }

    static func applyDailyCap(
        candidates: [NotificationScheduleCandidate],
        cap: Int,
        now: Date
    ) -> (allowed: [NotificationScheduleCandidate], suppressed: [NotificationSuppressionEvent]) {
        guard cap > 0 else {
            return ([], candidates.map { .init(ruleKey: $0.ruleKey, reason: .dailyCap) })
        }

        let sorted = candidates.sorted { $0.fireDate < $1.fireDate }
        let horizon = now.addingTimeInterval(24 * 60 * 60)

        var inWindow: [NotificationScheduleCandidate] = []
        var outOfWindow: [NotificationScheduleCandidate] = []

        for candidate in sorted {
            if candidate.fireDate <= horizon {
                inWindow.append(candidate)
            } else {
                outOfWindow.append(candidate)
            }
        }

        let allowedInWindow = Array(inWindow.prefix(cap))
        let suppressed = inWindow.dropFirst(cap).map {
            NotificationSuppressionEvent(ruleKey: $0.ruleKey, reason: .dailyCap)
        }

        return (allowedInWindow + outOfWindow, suppressed)
    }

    static func adjustForQuietHours(
        _ date: Date,
        quietStartHour: Int,
        quietEndHour: Int
    ) -> Date {
        let calendar = Calendar.current
        guard isInQuietHours(date, quietStartHour: quietStartHour, quietEndHour: quietEndHour) else {
            return date
        }

        let hour = calendar.component(.hour, from: date)
        var target = calendar.startOfDay(for: date)
        var offsetHour = quietEndHour

        if quietStartHour < quietEndHour {
            if hour < quietEndHour {
                offsetHour = quietEndHour
            } else {
                target = calendar.date(byAdding: .day, value: 1, to: target) ?? target
                offsetHour = quietEndHour
            }
        } else {
            if hour >= quietStartHour {
                target = calendar.date(byAdding: .day, value: 1, to: target) ?? target
                offsetHour = quietEndHour
            } else {
                offsetHour = quietEndHour
            }
        }

        return calendar.date(byAdding: .hour, value: offsetHour, to: target) ?? date
    }

    static func isInQuietHours(
        _ date: Date,
        quietStartHour: Int,
        quietEndHour: Int
    ) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        if quietStartHour == quietEndHour {
            return false
        }
        if quietStartHour < quietEndHour {
            return hour >= quietStartHour && hour < quietEndHour
        }
        return hour >= quietStartHour || hour < quietEndHour
    }

    private static func useSoonCandidate(state: NotificationEvaluationState) -> NotificationScheduleCandidate? {
        let urgentItems = state.pantryItems
            .filter { $0.wasteStatusEnum == .active && $0.quantityBaseUnit > 0 && $0.urgencyScore >= 0.75 }
            .sorted { $0.urgencyScore > $1.urgencyScore }

        guard !urgentItems.isEmpty else { return nil }

        let fireDate = nextOccurrence(hour: 9, minute: 0, from: state.now)
        let count = urgentItems.count
        let topNames = urgentItems.prefix(3).map { $0.name }.joined(separator: ", ")
        let body: String
        if topNames.isEmpty {
            body = "\(count) pantry items are close to expiry. Tap to cook now."
        } else {
            body = "\(count) pantry items are close to expiry (\(topNames)). Tap to cook now."
        }

        let targetDayKey = dayKey(for: fireDate)
        return NotificationScheduleCandidate(
            ruleKey: .useSoonCookNow,
            targetKey: targetDayKey,
            fireDate: fireDate,
            payload: NotificationPayload(
                route: .homeUseSoon,
                mealDateISO: nil,
                mealSlot: nil,
                recipeID: nil,
                deficitType: nil,
                timestamp: state.now
            ),
            title: "Use these ingredients soon",
            body: body
        )
    }

    private static func nextMealCandidate(state: NotificationEvaluationState) -> NotificationScheduleCandidate? {
        guard let nextMeal = nextPlannedMeal(from: state.weeklyPlan, now: state.now) else {
            return nil
        }

        let leadMinutes = max(5, state.settings.notificationNextMealLeadMinutes)
        var fireDate = nextMeal.mealDate.addingTimeInterval(-Double(leadMinutes * 60))
        if fireDate <= state.now {
            fireDate = state.now.addingTimeInterval(5 * 60)
        }

        let dayISO = dayKey(for: nextMeal.dayDate)
        return NotificationScheduleCandidate(
            ruleKey: .nextMealReminder,
            targetKey: "\(dayISO)-\(nextMeal.meal.slot.rawValue)-\(nextMeal.meal.recipe.id)",
            fireDate: fireDate,
            payload: NotificationPayload(
                route: .plannerMeal,
                mealDateISO: dayISO,
                mealSlot: nextMeal.meal.slot.rawValue,
                recipeID: nextMeal.meal.recipe.id,
                deficitType: nil,
                timestamp: state.now
            ),
            title: "Next meal in \(leadMinutes) min",
            body: "\(nextMeal.meal.recipe.title) is up next. Start prep now."
        )
    }

    private static func macroGapCandidate(state: NotificationEvaluationState) -> NotificationScheduleCandidate? {
        let consumed = state.consumedTodayMacros
        let proteinThreshold = Double(state.goal.proteinG) * 0.8
        let caloriesThreshold = Double(state.goal.calories) * 0.8

        let proteinBelow = consumed.proteinG < proteinThreshold
        let caloriesBelow = consumed.calories < caloriesThreshold

        guard proteinBelow || caloriesBelow else {
            return nil
        }

        let hasRecentLog = state.todayFoodLogs.contains {
            abs($0.consumedAt.timeIntervalSince(state.now)) <= (3 * 60 * 60)
        }
        guard !hasRecentLog else {
            return nil
        }

        let deficitType: String
        let deficitLabel: String
        switch (proteinBelow, caloriesBelow) {
        case (true, true):
            deficitType = "both"
            deficitLabel = "protein and calories"
        case (true, false):
            deficitType = "protein"
            deficitLabel = "protein"
        case (false, true):
            deficitType = "calories"
            deficitLabel = "calories"
        default:
            return nil
        }

        let fireDate = nextOccurrence(hour: 19, minute: 0, from: state.now)
        return NotificationScheduleCandidate(
            ruleKey: .macroGapEvening,
            targetKey: "\(dayKey(for: fireDate))-\(deficitType)",
            fireDate: fireDate,
            payload: NotificationPayload(
                route: .recipesMacroDeficit,
                mealDateISO: nil,
                mealSlot: nil,
                recipeID: nil,
                deficitType: deficitType,
                timestamp: state.now
            ),
            title: "You’re off target today",
            body: "You’re short on \(deficitLabel). Add a quick meal to catch up."
        )
    }

    private static func shoppingFinishCandidate(
        state: NotificationEvaluationState,
        shoppingSessionStartAt: Date?
    ) -> (candidate: NotificationScheduleCandidate?, shoppingSessionStartAt: Date?) {
        guard !state.stagedShoppingKeys.isEmpty else {
            return (nil, nil)
        }

        var sessionStart = shoppingSessionStartAt ?? state.now
        var fireDate = sessionStart.addingTimeInterval(2 * 60 * 60)

        if fireDate <= state.now {
            sessionStart = state.now
            fireDate = sessionStart.addingTimeInterval(2 * 60 * 60)
        }

        let stagedCount = state.stagedShoppingKeys.count
        let targetKey = Self.dayTimeKey(for: sessionStart)
        return (
            NotificationScheduleCandidate(
                ruleKey: .shoppingFinishPrompt,
                targetKey: targetKey,
                fireDate: fireDate,
                payload: NotificationPayload(
                    route: .shoppingStaged,
                    mealDateISO: nil,
                    mealSlot: nil,
                    recipeID: nil,
                    deficitType: nil,
                    timestamp: state.now
                ),
                title: "Finish your shop",
                body: "You have \(stagedCount) checked items ready to add to pantry."
            ),
            sessionStart
        )
    }

    private static func nextPlannedMeal(from weeklyPlan: MealPlanWeek?, now: Date) -> (dayDate: Date, meal: PlannedMeal, mealDate: Date)? {
        guard let weeklyPlan else { return nil }

        let sortedDays = weeklyPlan.days.sorted { $0.date < $1.date }
        let calendar = Calendar.current

        for day in sortedDays {
            let meals = day.meals.sorted { slotHour($0.slot) < slotHour($1.slot) }
            for meal in meals {
                let dayStart = calendar.startOfDay(for: day.date)
                let mealDate = calendar.date(byAdding: .hour, value: slotHour(meal.slot), to: dayStart) ?? dayStart
                if mealDate > now {
                    return (day.date, meal, mealDate)
                }
            }
        }

        return nil
    }

    private static func slotHour(_ slot: MealSlot) -> Int {
        switch slot {
        case .breakfast:
            return 8
        case .lunch:
            return 13
        case .dinner:
            return 19
        case .snack:
            return 16
        }
    }

    private static func nextOccurrence(hour: Int, minute: Int, from date: Date) -> Date {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = hour
        components.minute = minute
        components.second = 0

        let today = calendar.date(from: components) ?? date
        if today > date {
            return today
        }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? date
    }

    private static func dayKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func dayTimeKey(for date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

@MainActor
final class LocalNotificationManager: NSObject, NotificationManaging {
    static let shared = LocalNotificationManager()

    private enum Keys {
        static let payload = "pc_payload"
        static let rule = "pc_rule"
        static let shoppingSessionStart = "pocketchef.notifications.shoppingSessionStart"
        static let identifierPrefix = "pocketchef.local."
    }

    private let center: UNUserNotificationCenter
    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var routeHandler: (@MainActor (NotificationPayload) -> Void)?

    init(center: UNUserNotificationCenter = .current(), defaults: UserDefaults = .standard) {
        self.center = center
        self.defaults = defaults
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder.dateDecodingStrategy = .iso8601
        super.init()
    }

    func setRouteHandler(_ handler: @escaping @MainActor (NotificationPayload) -> Void) {
        routeHandler = handler
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        let currentStatus = await authorizationStatus()
        switch currentStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
            return granted
        @unknown default:
            return false
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    func cancelAllManagedNotifications() async {
        let pending = await pendingManagedRequests()
        let identifiers = pending.map(\.identifier)
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func syncSchedules(state: NotificationEvaluationState) async {
        guard state.settings.notificationsEnabled else {
            await cancelAllManagedNotifications()
            analytics("notif_suppressed", ["reason": NotificationSuppressionReason.disabled.rawValue])
            clearShoppingSessionStartDate()
            return
        }

        let status = await authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            await cancelAllManagedNotifications()
            analytics("notif_suppressed", ["reason": NotificationSuppressionReason.disabled.rawValue])
            return
        }

        var result = NotificationRuleEvaluator.evaluate(
            state: state,
            shoppingSessionStartAt: shoppingSessionStartDate()
        )

        let adjustedCandidates = result.candidates.map { candidate -> NotificationScheduleCandidate in
            var copy = candidate
            let adjustedFireDate = NotificationRuleEvaluator.adjustForQuietHours(
                candidate.fireDate,
                quietStartHour: state.settings.notificationQuietHoursStartHour,
                quietEndHour: state.settings.notificationQuietHoursEndHour
            )
            if adjustedFireDate != candidate.fireDate {
                result.suppressions.append(
                    .init(ruleKey: candidate.ruleKey, reason: .quietHours)
                )
            }
            copy.fireDate = adjustedFireDate
            return copy
        }

        let capResult = NotificationRuleEvaluator.applyDailyCap(
            candidates: adjustedCandidates,
            cap: max(0, state.settings.notificationDailyCap),
            now: state.now
        )
        result.suppressions.append(contentsOf: capResult.suppressed)

        if let sessionStart = result.shoppingSessionStartAt {
            setShoppingSessionStartDate(sessionStart)
        } else {
            clearShoppingSessionStartDate()
        }

        let requests = capResult.allowed.compactMap { candidate in
            request(for: candidate, now: state.now)
        }

        await reconcilePendingRequests(with: requests)

        for event in result.suppressions {
            analytics("notif_suppressed", ["rule_key": event.ruleKey.rawValue, "reason": event.reason.rawValue])
        }
        for candidate in capResult.allowed {
            analytics("notif_scheduled", ["rule_key": candidate.ruleKey.rawValue])
        }
    }

    func handleResponse(userInfo: [AnyHashable: Any]) async {
        let ruleKey = (userInfo[Keys.rule] as? String) ?? "unknown"
        if let payload = decodePayload(from: userInfo) {
            analytics("notif_tapped", ["rule_key": ruleKey, "route": payload.route.rawValue])
            routeHandler?(payload)
            return
        }

        if let fallback = fallbackPayload(from: userInfo) {
            analytics("notif_tapped", ["rule_key": ruleKey, "route": fallback.route.rawValue, "source": "fallback"])
            routeHandler?(fallback)
        } else {
            analytics("notif_suppressed", ["reason": "invalid_payload"])
        }
    }

    func nextScheduledNotificationPreview() async -> String {
        let pending = await pendingManagedRequests()
        let next = pending
            .compactMap { request -> (UNNotificationRequest, Date)? in
                guard let fireDate = fireDate(for: request) else { return nil }
                return (request, fireDate)
            }
            .sorted { $0.1 < $1.1 }
            .first

        guard let next else {
            return "No upcoming reminders"
        }

        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .short
        return "\(next.0.content.title) • \(formatter.string(from: next.1))"
    }

    func recordDelivery(userInfo: [AnyHashable: Any]) {
        if let rule = userInfo[Keys.rule] as? String {
            analytics("notif_delivered", ["rule_key": rule])
        } else {
            analytics("notif_delivered", [:])
        }
    }

    private func request(for candidate: NotificationScheduleCandidate, now: Date) -> UNNotificationRequest? {
        let interval = max(5, candidate.fireDate.timeIntervalSince(now))
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let content = UNMutableNotificationContent()
        content.title = candidate.title
        content.body = candidate.body
        content.sound = .default

        guard let encodedPayload = try? encoder.encode(candidate.payload),
              let payloadString = String(data: encodedPayload, encoding: .utf8) else {
            return nil
        }

        content.userInfo = [
            Keys.payload: payloadString,
            Keys.rule: candidate.ruleKey.rawValue
        ]

        return UNNotificationRequest(identifier: candidate.identifier, content: content, trigger: trigger)
    }

    private func reconcilePendingRequests(with desired: [UNNotificationRequest]) async {
        let pending = await pendingManagedRequests()
        let pendingIdentifiers = Set(pending.map(\.identifier))
        let desiredIdentifiers = Set(desired.map(\.identifier))

        let toRemove = pendingIdentifiers.subtracting(desiredIdentifiers)
        if !toRemove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(toRemove))
        }

        for request in desired {
            if pendingIdentifiers.contains(request.identifier) {
                center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
            }

            await withCheckedContinuation { continuation in
                center.add(request) { _ in
                    continuation.resume()
                }
            }
        }
    }

    private func pendingManagedRequests() async -> [UNNotificationRequest] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { requests in
                continuation.resume(returning: requests.filter { $0.identifier.hasPrefix(Keys.identifierPrefix) })
            }
        }
    }

    private func decodePayload(from userInfo: [AnyHashable: Any]) -> NotificationPayload? {
        guard let payloadString = userInfo[Keys.payload] as? String,
              let data = payloadString.data(using: .utf8),
              let payload = try? decoder.decode(NotificationPayload.self, from: data) else {
            return nil
        }
        return payload
    }

    private func fireDate(for request: UNNotificationRequest) -> Date? {
        if let trigger = request.trigger as? UNCalendarNotificationTrigger {
            return trigger.nextTriggerDate()
        }
        if let trigger = request.trigger as? UNTimeIntervalNotificationTrigger {
            return Date().addingTimeInterval(trigger.timeInterval)
        }
        return nil
    }

    private func fallbackPayload(from userInfo: [AnyHashable: Any]) -> NotificationPayload? {
        guard let ruleValue = userInfo[Keys.rule] as? String else { return nil }
        let rule = NotificationRuleKey(rawValue: ruleValue)

        let route: NotificationRoute?
        switch rule {
        case .useSoonCookNow:
            route = .homeUseSoon
        case .nextMealReminder:
            route = .plannerMeal
        case .macroGapEvening:
            route = .recipesMacroDeficit
        case .shoppingFinishPrompt:
            route = .shoppingStaged
        case .none:
            route = nil
        }

        guard let route else { return nil }
        return NotificationPayload(
            route: route,
            mealDateISO: nil,
            mealSlot: nil,
            recipeID: nil,
            deficitType: nil,
            timestamp: .now
        )
    }

    private func shoppingSessionStartDate() -> Date? {
        defaults.object(forKey: Keys.shoppingSessionStart) as? Date
    }

    private func setShoppingSessionStartDate(_ date: Date) {
        defaults.set(date, forKey: Keys.shoppingSessionStart)
    }

    private func clearShoppingSessionStartDate() {
        defaults.removeObject(forKey: Keys.shoppingSessionStart)
    }

    private func analytics(_ event: String, _ metadata: [String: String]) {
        #if DEBUG
        let payload = metadata
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")
        if payload.isEmpty {
            print("[PocketChef][analytics] \(event)")
        } else {
            print("[PocketChef][analytics] \(event) \(payload)")
        }
        #endif
    }
}
