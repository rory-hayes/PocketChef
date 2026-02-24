import SwiftUI
import SwiftData

struct AppSettingsView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    @Query private var settingsRecords: [AppSettings]
    @Query private var goals: [MacroGoal]

    @State private var proteinTarget = 140
    @State private var carbsTarget = 180
    @State private var fatTarget = 60
    @State private var caloriesTarget = 2100
    @State private var tolerance = 10

    @State private var unitPreference: DisplayUnitPreference = .us
    @State private var includeSnack = false
    @State private var dislikedIngredients = ""
    @State private var likedIngredients = ""
    @State private var collectLikedIngredients = false
    @State private var selectedFilters: Set<String> = []

    @State private var didLoadInitialValues = false
    @State private var confirmationMessage: String?

    private let filterOptions: [SettingsDietFilterOption] = [
        SettingsDietFilterOption(key: "vegetarian", label: "Vegetarian"),
        SettingsDietFilterOption(key: "vegan", label: "Vegan"),
        SettingsDietFilterOption(key: "gluten-free", label: "Gluten-free"),
        SettingsDietFilterOption(key: "celiac", label: "Celiac-friendly"),
        SettingsDietFilterOption(key: "dairy-free", label: "Dairy-free"),
        SettingsDietFilterOption(key: "nut-free", label: "Nut-free"),
        SettingsDietFilterOption(key: "diabetic", label: "Diabetic-friendly")
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                ScrollView {
                    VStack(spacing: 14) {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Settings")
                                    .font(.system(size: 30, weight: .bold, design: .rounded))
                                    .foregroundStyle(PocketChefPalette.primary)
                                Text("Update your macro goals, diet filters, and recipe preferences anytime.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("PocketChef Pro")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)
                                Text(settingsRecords.first?.hasActiveProAccess == true ? "Pro is active." : "You are on Free.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)

                                if settingsRecords.first?.hasActiveProAccess != true {
                                    Button("View Pro Plans") {
                                        viewModel.showUpgradePaywall(settings: settingsRecords.first)
                                    }
                                    .buttonStyle(PocketChefPrimaryButtonStyle())
                                }

                                Button("Restore Purchases") {
                                    Task {
                                        await viewModel.restoreSubscriptions(settings: settingsRecords.first)
                                    }
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                                .disabled(viewModel.isPurchasingSubscription)
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Daily Targets")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)

                                SettingsSliderRow(
                                    title: "Protein",
                                    value: $proteinTarget,
                                    range: 60...280,
                                    step: 5,
                                    color: .blue,
                                    valueLabel: { "\($0) g" }
                                )

                                SettingsSliderRow(
                                    title: "Carbs",
                                    value: $carbsTarget,
                                    range: 60...420,
                                    step: 5,
                                    color: .green,
                                    valueLabel: { "\($0) g" }
                                )

                                SettingsSliderRow(
                                    title: "Fat",
                                    value: $fatTarget,
                                    range: 30...160,
                                    step: 5,
                                    color: .orange,
                                    valueLabel: { "\($0) g" }
                                )

                                SettingsSliderRow(
                                    title: "Calories",
                                    value: $caloriesTarget,
                                    range: 1200...4200,
                                    step: 5,
                                    color: .red,
                                    valueLabel: { "\($0) kcal" }
                                )

                                SettingsSliderRow(
                                    title: "Tolerance",
                                    subtitle: "Planner pass range",
                                    value: $tolerance,
                                    range: 5...20,
                                    step: 5,
                                    color: PocketChefPalette.primary,
                                    valueLabel: { "±\($0)%" }
                                )
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Preferences")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)

                                Picker("Units", selection: $unitPreference) {
                                    ForEach(DisplayUnitPreference.allCases) { preference in
                                        Text(preference.label).tag(preference)
                                    }
                                }
                                .pickerStyle(.segmented)

                                Toggle("Include snack slot", isOn: $includeSnack)

                                TextField("Disliked ingredients (comma-separated)", text: $dislikedIngredients)
                                    .textFieldStyle(.roundedBorder)

                                Toggle("Share liked ingredients for better recipe matching", isOn: $collectLikedIngredients)

                                if collectLikedIngredients {
                                    TextField("Liked ingredients (comma-separated)", text: $likedIngredients)
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Diet filters")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)

                                ForEach(filterOptions) { option in
                                    Toggle(option.label, isOn: Binding(
                                        get: { selectedFilters.contains(option.key) },
                                        set: { newValue in
                                            if newValue {
                                                selectedFilters.insert(option.key)
                                            } else {
                                                selectedFilters.remove(option.key)
                                            }
                                        }
                                    ))
                                }
                            }
                        }

                        Button("Save Changes") {
                            saveChanges()
                        }
                        .buttonStyle(PocketChefPrimaryButtonStyle())

                        if let confirmationMessage {
                            Text(confirmationMessage)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PocketChefPalette.primary)
                        }
                    }
                    .padding(PocketChefLayout.screenHorizontalPadding)
                    .padding(.vertical, 10)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                loadInitialValuesIfNeeded()
                Task {
                    await viewModel.loadPaywallProducts()
                    await viewModel.refreshSubscriptionEntitlement(settings: settingsRecords.first)
                }
            }
            .onDisappear {
                didLoadInitialValues = false
            }
        }
    }

    private func loadInitialValuesIfNeeded() {
        guard !didLoadInitialValues else { return }
        didLoadInitialValues = true

        if let goal = goals.first {
            proteinTarget = goal.proteinG
            carbsTarget = goal.carbsG
            fatTarget = goal.fatG
            caloriesTarget = goal.calories
            tolerance = goal.tolerancePercent
        }

        if let settings = settingsRecords.first {
            unitPreference = settings.unitPreferenceEnum
            includeSnack = settings.includeSnack
            dislikedIngredients = settings.dislikedIngredients.joined(separator: ", ")
            likedIngredients = settings.likedIngredients.joined(separator: ", ")
            collectLikedIngredients = !settings.likedIngredients.isEmpty
            selectedFilters = Set(settings.dietFilters)
        }
    }

    private func saveChanges() {
        let dislikedArray = csvIngredients(from: dislikedIngredients)
        let likedArray = collectLikedIngredients ? csvIngredients(from: likedIngredients) : []

        if let goal = goals.first {
            goal.proteinG = proteinTarget
            goal.carbsG = carbsTarget
            goal.fatG = fatTarget
            goal.calories = caloriesTarget
            goal.tolerancePercent = tolerance
            goal.updatedAt = .now
        } else {
            modelContext.insert(
                MacroGoal(
                    proteinG: proteinTarget,
                    carbsG: carbsTarget,
                    fatG: fatTarget,
                    calories: caloriesTarget,
                    tolerancePercent: tolerance
                )
            )
        }

        if let settings = settingsRecords.first {
            settings.updateUnitPreference(unitPreference)
            settings.includeSnack = includeSnack
            settings.updateDietFilters(Array(selectedFilters).sorted())
            settings.updateDislikedIngredients(dislikedArray)
            settings.updateLikedIngredients(likedArray)
            settings.updatedAt = .now
        } else {
            modelContext.insert(
                AppSettings(
                    hasCompletedOnboarding: true,
                    unitPreference: unitPreference,
                    dietFilters: Array(selectedFilters).sorted(),
                    dislikedIngredients: dislikedArray,
                    likedIngredients: likedArray,
                    includeSnack: includeSnack
                )
            )
        }

        do {
            try modelContext.save()
            confirmationMessage = "Settings saved."
        } catch {
            confirmationMessage = "Unable to save settings right now."
        }
    }

    private func csvIngredients(from rawValue: String) -> [String] {
        rawValue
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }
}

private struct SettingsSliderRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var value: Int
    let range: ClosedRange<Double>
    let step: Double
    let color: Color
    let valueLabel: (Int) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(valueLabel(value))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { newValue in
                        let snapped = (newValue / step).rounded() * step
                        let clamped = Swift.min(range.upperBound, Swift.max(range.lowerBound, snapped))
                        value = Int(clamped.rounded())
                    }
                ),
                in: range,
                step: step
            )
            .tint(color)
        }
    }
}

private struct SettingsDietFilterOption: Identifiable {
    let key: String
    let label: String

    var id: String { key }
}
