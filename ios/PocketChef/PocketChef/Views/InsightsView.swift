import SwiftUI
import SwiftData
import UIKit
import UserNotifications

struct InsightsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [SortDescriptor(\WasteLogEntry.createdAt, order: .reverse)])
    private var wasteLogs: [WasteLogEntry]
    @Query private var settings: [AppSettings]

    let goal: MacroGoal

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Weekly Macro Adherence")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)

                                if let week = viewModel.weeklyPlan {
                                    let adherence = weeklyAdherence(week: week)
                                    Text("\(Int(adherence * 100))% of days within ±\(goal.tolerancePercent)%")
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(PocketChefPalette.primary)
                                } else {
                                    Text("Generate a weekly plan to track adherence.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Estimated Waste Prevented")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)
                                let prevented = estimatedWastePreventedKg
                                Text("\(String(format: "%.2f", prevented)) kg")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(PocketChefPalette.accent)
                                Text("Estimated from pantry items consumed before shelf-life threshold.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        notificationPreferencesCard

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Recent Waste Logs")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)

                                if wasteLogs.isEmpty {
                                    Text("No loss logs yet.")
                                        .foregroundStyle(.secondary)
                                } else {
                                    ForEach(wasteLogs.prefix(20)) { log in
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(log.itemName)
                                                .font(.body.weight(.medium))
                                            Text("\(UnitConverter.format(log.deltaBaseUnit)) \(log.baseUnit) • \(log.reason.capitalized)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(10)
                                        .background(.white.opacity(0.52))
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                    .padding(PocketChefLayout.screenHorizontalPadding)
                }
            }
            .navigationTitle("Insights")
            .task {
                await viewModel.refreshNotificationAuthorizationStatus()
            }
        }
    }

    @ViewBuilder
    private var notificationPreferencesCard: some View {
        PocketChefCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Notification Preferences")
                    .font(.headline.weight(.bold))
                    .fontDesign(.rounded)

                if let settings = settings.first {
                    if shouldShowNotificationNudge(for: settings) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Turn on smart reminders")
                                .font(.subheadline.weight(.semibold))
                            Text("Get meal, pantry, macro, and shopping nudges without spam.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                Button("Enable now") {
                                    Task {
                                        settings.notificationLastPromptedAt = .now
                                        settings.updatedAt = .now
                                        try? modelContext.save()

                                        let granted = await viewModel.requestNotificationAuthorizationIfNeeded()
                                        if granted {
                                            settings.notificationsEnabled = true
                                            settings.updatedAt = .now
                                            try? modelContext.save()
                                        }
                                    }
                                }
                                .buttonStyle(PocketChefPrimaryButtonStyle())

                                Button("Not now") {
                                    settings.notificationLastPromptedAt = .now
                                    settings.updatedAt = .now
                                    try? modelContext.save()
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                            }
                        }
                        .padding(12)
                        .background(PocketChefPalette.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Toggle("Enable reminders", isOn: Binding(
                        get: { settings.notificationsEnabled },
                        set: { newValue in
                            settings.notificationsEnabled = newValue
                            settings.updatedAt = .now
                            try? modelContext.save()
                            if newValue {
                                Task {
                                    settings.notificationLastPromptedAt = .now
                                    settings.updatedAt = .now
                                    try? modelContext.save()
                                    let granted = await viewModel.requestNotificationAuthorizationIfNeeded()
                                    if !granted {
                                        settings.notificationsEnabled = false
                                        settings.updatedAt = .now
                                        try? modelContext.save()
                                    }
                                }
                            }
                        }
                    ))

                    Toggle("Use Soon alerts", isOn: binding(for: settings, keyPath: \.notifyUseSoon))
                        .disabled(!settings.notificationsEnabled)
                    Toggle("Next Meal alerts", isOn: binding(for: settings, keyPath: \.notifyNextMeal))
                        .disabled(!settings.notificationsEnabled)
                    Toggle("Macro Gap alerts", isOn: binding(for: settings, keyPath: \.notifyMacroGap))
                        .disabled(!settings.notificationsEnabled)
                    Toggle("Shopping Finish alerts", isOn: binding(for: settings, keyPath: \.notifyShoppingFinish))
                        .disabled(!settings.notificationsEnabled)

                    Divider()

                    Stepper(
                        "Quiet start: \(hourLabel(settings.notificationQuietHoursStartHour))",
                        value: Binding(
                            get: { settings.notificationQuietHoursStartHour },
                            set: { newValue in
                                settings.notificationQuietHoursStartHour = max(0, min(23, newValue))
                                settings.updatedAt = .now
                                try? modelContext.save()
                            }
                        ),
                        in: 0...23
                    )
                    .disabled(!settings.notificationsEnabled)

                    Stepper(
                        "Quiet end: \(hourLabel(settings.notificationQuietHoursEndHour))",
                        value: Binding(
                            get: { settings.notificationQuietHoursEndHour },
                            set: { newValue in
                                settings.notificationQuietHoursEndHour = max(0, min(23, newValue))
                                settings.updatedAt = .now
                                try? modelContext.save()
                            }
                        ),
                        in: 0...23
                    )
                    .disabled(!settings.notificationsEnabled)

                    Text("Next reminder: \(viewModel.nextNotificationPreview)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if viewModel.notificationAuthorizationStatus == .denied {
                        Button("Open iOS Settings") {
                            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                            UIApplication.shared.open(url)
                        }
                        .buttonStyle(PocketChefSecondaryButtonStyle())
                    }
                } else {
                    Text("Notification settings are unavailable.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func weeklyAdherence(week: MealPlanWeek) -> Double {
        guard !week.days.isEmpty else { return 0 }
        let hits = week.days.reduce(0) { partial, day -> Int in
            let eval = MacroEvaluator.evaluateDaily(total: day.macroTotal, goal: goal)
            return partial + (eval.allMatch ? 1 : 0)
        }
        return Double(hits) / Double(week.days.count)
    }

    private var estimatedWastePreventedKg: Double {
        // A lightweight MVP proxy metric: lower logged waste implies more prevented waste.
        let totalWasteGrams = wasteLogs
            .filter { $0.baseUnit == "g" }
            .map(\.deltaBaseUnit)
            .reduce(0, +)

        let totalWasteMl = wasteLogs
            .filter { $0.baseUnit == "ml" }
            .map(\.deltaBaseUnit)
            .reduce(0, +)

        let normalizedGrams = totalWasteGrams + (totalWasteMl * 1.0)
        let prevented = max(0, 10_000 - normalizedGrams) / 1000
        return prevented
    }

    private func hourLabel(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h a"
        let calendar = Calendar.current
        let date = calendar.date(bySettingHour: max(0, min(23, hour)), minute: 0, second: 0, of: .now) ?? .now
        return formatter.string(from: date)
    }

    private func binding(for settings: AppSettings, keyPath: ReferenceWritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func shouldShowNotificationNudge(for settings: AppSettings) -> Bool {
        settings.hasCompletedOnboarding &&
        !settings.notificationsEnabled &&
        settings.notificationLastPromptedAt == nil
    }
}
