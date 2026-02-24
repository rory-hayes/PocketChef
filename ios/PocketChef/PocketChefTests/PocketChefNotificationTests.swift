import XCTest
@testable import PocketChef

final class PocketChefNotificationTests: XCTestCase {
    func testNotificationPayloadRoundTrip() throws {
        let payload = NotificationPayload(
            route: .plannerMeal,
            mealDateISO: "2026-02-23",
            mealSlot: "breakfast",
            recipeID: "recipe-1",
            deficitType: nil,
            timestamp: Date(timeIntervalSince1970: 1_771_821_200)
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(payload)
        let decoded = try decoder.decode(NotificationPayload.self, from: data)
        XCTAssertEqual(decoded, payload)
    }

    func testRuleEvaluatorCreatesUseSoonCandidateOnlyWhenUrgentItemsExist() {
        let urgentItem = PantryItem(
            name: "Spinach",
            canonicalName: "spinach",
            quantityBaseUnit: 200,
            baseUnit: "g",
            displayUnitPreference: .us,
            addedAt: Calendar.current.date(byAdding: .day, value: -8, to: .now) ?? .now,
            estimatedShelfLifeDays: 10,
            source: .manual
        )

        let goal = MacroGoal()
        let settings = AppSettings(hasCompletedOnboarding: true, notificationsEnabled: true)

        let stateWithUrgency = NotificationEvaluationState(
            now: .now,
            goal: goal,
            settings: settings,
            pantryItems: [urgentItem],
            weeklyPlan: nil,
            todayFoodLogs: [],
            stagedShoppingKeys: [],
            selectedTab: .pantry,
            isForeground: false
        )

        let withUrgency = NotificationRuleEvaluator.evaluate(state: stateWithUrgency, shoppingSessionStartAt: nil)
        XCTAssertTrue(withUrgency.candidates.contains(where: { $0.ruleKey == .useSoonCookNow }))

        urgentItem.addedAt = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now

        let withoutUrgency = NotificationRuleEvaluator.evaluate(state: stateWithUrgency, shoppingSessionStartAt: nil)
        XCTAssertFalse(withoutUrgency.candidates.contains(where: { $0.ruleKey == .useSoonCookNow }))
    }

    func testRuleEvaluatorNextMealCrossesDayBoundary() {
        let now = makeDate(year: 2026, month: 2, day: 22, hour: 20, minute: 30)
        let today = makeDate(year: 2026, month: 2, day: 22, hour: 0, minute: 0)
        let tomorrow = makeDate(year: 2026, month: 2, day: 23, hour: 0, minute: 0)

        let dinnerRecipe = Recipe(
            id: "r-dinner",
            title: "Salmon Plate",
            mealSlot: .dinner,
            baseServings: 1,
            ingredients: [],
            macrosPerServing: .zero,
            instructions: [],
            dietTags: []
        )
        let breakfastRecipe = Recipe(
            id: "r-breakfast",
            title: "Yogurt Bowl",
            mealSlot: .breakfast,
            baseServings: 1,
            ingredients: [],
            macrosPerServing: .zero,
            instructions: [],
            dietTags: []
        )

        let week = MealPlanWeek(
            weekStartDate: today,
            days: [
                MealPlanDay(date: today, meals: [PlannedMeal(slot: .dinner, recipe: dinnerRecipe, servingMultiplier: 1)]),
                MealPlanDay(date: tomorrow, meals: [PlannedMeal(slot: .breakfast, recipe: breakfastRecipe, servingMultiplier: 1)]),
            ]
        )

        let state = NotificationEvaluationState(
            now: now,
            goal: MacroGoal(),
            settings: AppSettings(hasCompletedOnboarding: true, notificationsEnabled: true),
            pantryItems: [],
            weeklyPlan: week,
            todayFoodLogs: [],
            stagedShoppingKeys: [],
            selectedTab: .pantry,
            isForeground: false
        )

        let result = NotificationRuleEvaluator.evaluate(state: state, shoppingSessionStartAt: nil)
        let nextMeal = result.candidates.first(where: { $0.ruleKey == .nextMealReminder })
        XCTAssertEqual(nextMeal?.payload.mealSlot, MealSlot.breakfast.rawValue)
        XCTAssertEqual(nextMeal?.payload.recipeID, "r-breakfast")
        XCTAssertEqual(nextMeal?.payload.mealDateISO, "2026-02-23")
    }

    func testRuleEvaluatorMacroGapCreatesDeficitTypeAndSuppressesWithRecentLog() {
        let now = makeDate(year: 2026, month: 2, day: 22, hour: 16, minute: 0)
        let oldLog = FoodIntakeLog(
            consumedAt: now.addingTimeInterval(-(4 * 60 * 60)),
            entryText: "Small snack",
            estimatedTitle: "Snack",
            macros: MacroBreakdown(proteinG: 20, carbsG: 30, fatG: 10, calories: 250),
            confidence: 1,
            source: "manual"
        )

        let state = NotificationEvaluationState(
            now: now,
            goal: MacroGoal(proteinG: 140, carbsG: 180, fatG: 60, calories: 2100),
            settings: AppSettings(hasCompletedOnboarding: true, notificationsEnabled: true),
            pantryItems: [],
            weeklyPlan: nil,
            todayFoodLogs: [oldLog],
            stagedShoppingKeys: [],
            selectedTab: .home,
            isForeground: false
        )

        let result = NotificationRuleEvaluator.evaluate(state: state, shoppingSessionStartAt: nil)
        let macroCandidate = result.candidates.first(where: { $0.ruleKey == .macroGapEvening })
        XCTAssertEqual(macroCandidate?.payload.deficitType, "both")

        let recentLog = FoodIntakeLog(
            consumedAt: now.addingTimeInterval(-(60 * 60)),
            entryText: "Recent meal",
            estimatedTitle: "Meal",
            macros: MacroBreakdown(proteinG: 10, carbsG: 20, fatG: 5, calories: 180),
            confidence: 1,
            source: "manual"
        )
        let stateWithRecentLog = NotificationEvaluationState(
            now: now,
            goal: state.goal,
            settings: state.settings,
            pantryItems: [],
            weeklyPlan: nil,
            todayFoodLogs: [oldLog, recentLog],
            stagedShoppingKeys: [],
            selectedTab: .home,
            isForeground: false
        )

        let suppressed = NotificationRuleEvaluator.evaluate(state: stateWithRecentLog, shoppingSessionStartAt: nil)
        XCTAssertFalse(suppressed.candidates.contains(where: { $0.ruleKey == .macroGapEvening }))
    }

    func testShoppingFinishPromptArmsAndClearsWithStagedSelections() {
        let now = makeDate(year: 2026, month: 2, day: 22, hour: 12, minute: 0)
        let settings = AppSettings(hasCompletedOnboarding: true, notificationsEnabled: true)
        let baseState = NotificationEvaluationState(
            now: now,
            goal: MacroGoal(),
            settings: settings,
            pantryItems: [],
            weeklyPlan: nil,
            todayFoodLogs: [],
            stagedShoppingKeys: ["rice|g"],
            selectedTab: .home,
            isForeground: false
        )

        let armed = NotificationRuleEvaluator.evaluate(state: baseState, shoppingSessionStartAt: nil)
        XCTAssertNotNil(armed.shoppingSessionStartAt)
        XCTAssertTrue(armed.candidates.contains(where: { $0.ruleKey == .shoppingFinishPrompt }))

        let clearedState = NotificationEvaluationState(
            now: now.addingTimeInterval(10),
            goal: MacroGoal(),
            settings: settings,
            pantryItems: [],
            weeklyPlan: nil,
            todayFoodLogs: [],
            stagedShoppingKeys: [],
            selectedTab: .home,
            isForeground: false
        )
        let cleared = NotificationRuleEvaluator.evaluate(state: clearedState, shoppingSessionStartAt: armed.shoppingSessionStartAt)
        XCTAssertNil(cleared.shoppingSessionStartAt)
        XCTAssertFalse(cleared.candidates.contains(where: { $0.ruleKey == .shoppingFinishPrompt }))
    }

    func testForegroundTargetScreenSuppressesWithForegroundReason() {
        let now = makeDate(year: 2026, month: 2, day: 22, hour: 10, minute: 0)
        let urgentItem = PantryItem(
            name: "Spinach",
            canonicalName: "spinach",
            quantityBaseUnit: 120,
            baseUnit: "g",
            displayUnitPreference: .us,
            addedAt: Calendar.current.date(byAdding: .day, value: -8, to: now) ?? now,
            estimatedShelfLifeDays: 10,
            source: .manual
        )

        let state = NotificationEvaluationState(
            now: now,
            goal: MacroGoal(),
            settings: AppSettings(hasCompletedOnboarding: true, notificationsEnabled: true),
            pantryItems: [urgentItem],
            weeklyPlan: nil,
            todayFoodLogs: [],
            stagedShoppingKeys: [],
            selectedTab: .home,
            isForeground: true
        )

        let result = NotificationRuleEvaluator.evaluate(state: state, shoppingSessionStartAt: nil)
        XCTAssertFalse(result.candidates.contains(where: { $0.ruleKey == .useSoonCookNow }))
        XCTAssertTrue(
            result.suppressions.contains(
                NotificationSuppressionEvent(ruleKey: .useSoonCookNow, reason: .foreground)
            )
        )
    }

    func testShoppingForegroundSuppressionStillKeepsShoppingSessionStart() {
        let now = makeDate(year: 2026, month: 2, day: 22, hour: 15, minute: 0)
        let state = NotificationEvaluationState(
            now: now,
            goal: MacroGoal(),
            settings: AppSettings(hasCompletedOnboarding: true, notificationsEnabled: true),
            pantryItems: [],
            weeklyPlan: nil,
            todayFoodLogs: [],
            stagedShoppingKeys: ["oats|g"],
            selectedTab: .shopping,
            isForeground: true
        )

        let result = NotificationRuleEvaluator.evaluate(state: state, shoppingSessionStartAt: nil)
        XCTAssertFalse(result.candidates.contains(where: { $0.ruleKey == .shoppingFinishPrompt }))
        XCTAssertNotNil(result.shoppingSessionStartAt)
        XCTAssertTrue(
            result.suppressions.contains(
                NotificationSuppressionEvent(ruleKey: .shoppingFinishPrompt, reason: .foreground)
            )
        )
    }

    func testQuietHoursAdjustmentDefersToMorning() {
        let lateNight = makeDate(year: 2026, month: 2, day: 22, hour: 22, minute: 10)
        let adjusted = NotificationRuleEvaluator.adjustForQuietHours(
            lateNight,
            quietStartHour: 21,
            quietEndHour: 8
        )

        let hour = Calendar.current.component(.hour, from: adjusted)
        XCTAssertEqual(hour, 8)
        XCTAssertGreaterThan(adjusted, lateNight)
    }

    func testDailyCapSuppressesExcessCandidatesInWindow() {
        let now = makeDate(year: 2026, month: 2, day: 22, hour: 10, minute: 0)
        let candidates = [
            makeCandidate(rule: .useSoonCookNow, target: "a", fireDate: now.addingTimeInterval(60)),
            makeCandidate(rule: .nextMealReminder, target: "b", fireDate: now.addingTimeInterval(120)),
            makeCandidate(rule: .macroGapEvening, target: "c", fireDate: now.addingTimeInterval(180)),
        ]

        let result = NotificationRuleEvaluator.applyDailyCap(candidates: candidates, cap: 2, now: now)
        XCTAssertEqual(result.allowed.count, 2)
        XCTAssertEqual(result.suppressed.count, 1)
        XCTAssertEqual(result.suppressed.first?.reason, .dailyCap)
    }

    private func makeCandidate(rule: NotificationRuleKey, target: String, fireDate: Date) -> NotificationScheduleCandidate {
        NotificationScheduleCandidate(
            ruleKey: rule,
            targetKey: target,
            fireDate: fireDate,
            payload: NotificationPayload(
                route: .homeUseSoon,
                mealDateISO: nil,
                mealSlot: nil,
                recipeID: nil,
                deficitType: nil,
                timestamp: fireDate
            ),
            title: "Title",
            body: "Body"
        )
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        return components.date ?? .now
    }
}
