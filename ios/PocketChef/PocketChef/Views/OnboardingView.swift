import SwiftUI
import SwiftData

struct OnboardingView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    @Query private var settings: [AppSettings]
    @Query private var goals: [MacroGoal]

    @State private var proteinTarget = 140
    @State private var carbsTarget = 180
    @State private var fatTarget = 60
    @State private var caloriesTarget = 2100
    @State private var tolerance = 10

    @State private var weightUnit: BodyWeightUnit = .lb
    @State private var currentWeight = 170
    @State private var goalWeight = 160
    @State private var activityLevel: ActivityLevel = .moderate

    @State private var unitPreference: DisplayUnitPreference = .us
    @State private var includeSnack = false
    @State private var dislikedIngredients = ""
    @State private var likedIngredients = ""
    @State private var collectLikedIngredients = false

    @State private var selectedFilters: Set<String> = []
    @State private var introPage = 0
    @State private var showSetupForm = false
    @State private var notificationsEnabled = false
    @State private var notificationPromptMessage: String?
    @State private var isRequestingNotificationPermission = false

    private let filterOptions: [DietFilterOption] = [
        DietFilterOption(key: "vegetarian", label: "Vegetarian"),
        DietFilterOption(key: "vegan", label: "Vegan"),
        DietFilterOption(key: "gluten-free", label: "Gluten-free"),
        DietFilterOption(key: "celiac", label: "Celiac-friendly"),
        DietFilterOption(key: "dairy-free", label: "Dairy-free"),
        DietFilterOption(key: "nut-free", label: "Nut-free"),
        DietFilterOption(key: "diabetic", label: "Diabetic-friendly"),
    ]

    private let introSlides: [OnboardingIntroSlide] = [
        OnboardingIntroSlide(
            imageName: "OnboardingPantry",
            title: "Track Your Virtual Kitchen",
            subtitle: "Add pantry items, keep quantities fresh, and reduce waste with age-aware ingredient priority.",
            highlights: [
                "Add food manually, from shopping, or receipt scan",
                "See urgency and use older items first",
                "Auto-deduct ingredients when you cook"
            ]
        ),
        OnboardingIntroSlide(
            imageName: "OnboardingMacros",
            title: "Hit Your Daily Macros",
            subtitle: "Set your goals once and PocketChef builds meal suggestions around protein, carbs, fat, and calories.",
            highlights: [
                "Planner targets your daily tolerance window",
                "Serving slider scales ingredients and macros",
                "Log meals to keep progress accurate"
            ]
        ),
        OnboardingIntroSlide(
            imageName: "OnboardingShopping",
            title: "Shop Exactly What You Need",
            subtitle: "Weekly plans generate missing-item checklists and instantly refill pantry stock when purchased.",
            highlights: [
                "Create one shopping list from your week plan",
                "Check off purchases to update pantry",
                "Use quick checkoff and receipt workflows for speed"
            ]
        ),
        OnboardingIntroSlide(
            imageName: "OnboardingCook",
            title: "Cook Smarter Every Day",
            subtitle: "Follow clear recipe steps, adjust servings, and cook with confidence based on what you already have.",
            highlights: [
                "Tap Cook to log meal intake in real time",
                "Get shortage details before starting",
                "Open shopping quickly when ingredients are missing"
            ]
        )
    ]

    private var recommendation: MacroRecommendation {
        MacroRecommendationEngine.recommend(
            currentWeight: Double(currentWeight),
            goalWeight: Double(goalWeight),
            weightUnit: weightUnit,
            activityLevel: activityLevel,
            diabeticFriendly: selectedFilters.contains("diabetic")
        )
    }

    private var weightRange: ClosedRange<Double> {
        switch weightUnit {
        case .lb:
            return 90...420
        case .kg:
            return 40...190
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                if showSetupForm {
                    setupContent
                } else {
                    introContent
                }
            }
            .navigationTitle(showSetupForm ? "PocketChef Setup" : "Welcome")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if shouldShowTopBackButton {
                        Button(action: handleTopBackTapped) {
                            Image(systemName: "chevron.left")
                                .font(.headline.weight(.semibold))
                        }
                        .accessibilityIdentifier("onboardingTopBackButton")
                    }
                }
            }
            .accessibilityIdentifier(showSetupForm ? "onboardingSetupScreen" : "onboardingIntroScreen")
            .onAppear {
                loadCurrentValues()
                applyRecommendation()
            }
            .onChange(of: weightUnit) { oldValue, newValue in
                convertWeights(from: oldValue, to: newValue)
            }
        }
    }

    private var introContent: some View {
        VStack(spacing: 14) {
            TabView(selection: $introPage) {
                ForEach(Array(introSlides.enumerated()), id: \.offset) { index, slide in
                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Image(slide.imageName)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .accessibilityIdentifier("onboardingIntroImage_\(index)")

                            Text(slide.title)
                                .font(.title3.weight(.bold))
                                .fontDesign(.rounded)

                            Text(slide.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(slide.highlights, id: \.self) { line in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(PocketChefPalette.primary)
                                        Text(line)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .padding(PocketChefLayout.screenHorizontalPadding)
                    .accessibilityIdentifier("onboardingIntroSlide_\(index)")
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: 620)

            HStack(spacing: 8) {
                ForEach(0..<introSlides.count, id: \.self) { index in
                    Capsule(style: .continuous)
                        .fill(index == introPage ? PocketChefPalette.primary : PocketChefPalette.primary.opacity(0.2))
                        .frame(width: index == introPage ? 22 : 8, height: 8)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: introPage)

            HStack(spacing: 10) {
                Button(introPage == introSlides.count - 1 ? "Continue to Setup" : "Next") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if introPage < introSlides.count - 1 {
                            introPage += 1
                        } else {
                            showSetupForm = true
                        }
                    }
                }
                .buttonStyle(PocketChefPrimaryButtonStyle())
                .accessibilityIdentifier("onboardingNextButton")
            }
            .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)
            .padding(.bottom, 8)
        }
    }

    private var setupContent: some View {
        ScrollView {
            VStack(spacing: 14) {
                PocketChefCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "leaf.circle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(PocketChefPalette.primary)
                            Text("PocketChef Setup")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(PocketChefPalette.primary)
                                .accessibilityIdentifier("onboardingSetupTitle")
                        }
                        Text("Welcome to your first setup.")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketChefPalette.accent)
                        Text("Answer a few quick questions and PocketChef will suggest your macro targets.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("You can still fine-tune any target with sliders before finishing.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                PocketChefCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Macro Coach")
                            .font(.headline.weight(.bold))
                            .fontDesign(.rounded)

                        Text("Tell us your current stats and activity. We'll generate a daily macro target.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Picker("Weight unit", selection: $weightUnit) {
                            ForEach(BodyWeightUnit.allCases) { unit in
                                Text(unit.label.uppercased()).tag(unit)
                            }
                        }
                        .pickerStyle(.segmented)

                        GoalSliderRow(
                            title: "Current weight",
                            subtitle: "Where you are now",
                            value: $currentWeight,
                            range: weightRange,
                            step: 1,
                            color: PocketChefPalette.secondary,
                            valueLabel: { "\($0) \(weightUnit.label)" }
                        )

                        GoalSliderRow(
                            title: "Goal weight",
                            subtitle: "Where you want to be",
                            value: $goalWeight,
                            range: weightRange,
                            step: 1,
                            color: PocketChefPalette.accent,
                            valueLabel: { "\($0) \(weightUnit.label)" }
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Exercise level")
                                Spacer()
                                Text(activityLevel.label)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(PocketChefPalette.primary)
                            }

                            Picker("Exercise level", selection: $activityLevel) {
                                ForEach(ActivityLevel.allCases) { level in
                                    Text(level.shortLabel).tag(level)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recommended daily targets")
                                .font(.subheadline.weight(.semibold))
                            Text(recommendation.directionLabel)
                                .font(.caption)
                                .foregroundStyle(PocketChefPalette.primary)
                            Text("P \(recommendation.proteinG)g • C \(recommendation.carbsG)g • F \(recommendation.fatG)g • \(recommendation.calories) kcal")
                                .font(.subheadline.weight(.semibold))
                        }

                        Button("Apply Recommendation") {
                            applyRecommendation()
                        }
                        .buttonStyle(PocketChefSecondaryButtonStyle())
                    }
                }

                PocketChefCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Daily Targets")
                            .font(.headline.weight(.bold))
                            .fontDesign(.rounded)

                        Text("Adjust in 5-point steps. These targets drive your planner and recipe suggestions.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        GoalSliderRow(
                            title: "Protein",
                            value: $proteinTarget,
                            range: 60...280,
                            step: 5,
                            color: .blue,
                            valueLabel: { "\($0) g" }
                        )

                        GoalSliderRow(
                            title: "Carbs",
                            value: $carbsTarget,
                            range: 60...420,
                            step: 5,
                            color: .green,
                            valueLabel: { "\($0) g" }
                        )

                        GoalSliderRow(
                            title: "Fat",
                            value: $fatTarget,
                            range: 30...160,
                            step: 5,
                            color: .orange,
                            valueLabel: { "\($0) g" }
                        )

                        GoalSliderRow(
                            title: "Calories",
                            value: $caloriesTarget,
                            range: 1200...4200,
                            step: 5,
                            color: .red,
                            valueLabel: { "\($0) kcal" }
                        )

                        GoalSliderRow(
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
                                .accessibilityIdentifier("onboardingLikedIngredientsField")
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

                PocketChefCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Stay on track with reminders")
                            .font(.headline.weight(.bold))
                            .fontDesign(.rounded)

                        Text("PocketChef can send helpful reminders for:")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        VStack(alignment: .leading, spacing: 6) {
                            reminderLine("Use-soon pantry ingredients")
                            reminderLine("Upcoming planned meals")
                            reminderLine("Evening macro gap nudges")
                            reminderLine("Finish shop checkoffs")
                        }

                        HStack(spacing: 10) {
                            Button {
                                notificationPromptMessage = nil
                                notificationsEnabled = false
                            } label: {
                                Text("Maybe Later")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PocketChefSecondaryButtonStyle())

                            Button {
                                Task {
                                    await requestNotificationPermission()
                                }
                            } label: {
                                if isRequestingNotificationPermission {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                            .tint(.white)
                                        Text("Enabling...")
                                    }
                                    .frame(maxWidth: .infinity)
                                } else {
                                    Text("Enable Notifications")
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(PocketChefPrimaryButtonStyle())
                            .disabled(isRequestingNotificationPermission)
                        }

                        if let notificationPromptMessage {
                            Text(notificationPromptMessage)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else if notificationsEnabled {
                            Text("Notifications enabled.")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PocketChefPalette.primary)
                        }
                    }
                }

                Button("Start Using PocketChef") {
                    completeOnboarding()
                }
                .buttonStyle(PocketChefPrimaryButtonStyle())
                .accessibilityIdentifier("onboardingStartButton")
            }
            .padding(PocketChefLayout.screenHorizontalPadding)
        }
        .accessibilityIdentifier("onboardingSetupScroll")
    }

    private func loadCurrentValues() {
        if let goal = goals.first {
            proteinTarget = goal.proteinG
            carbsTarget = goal.carbsG
            fatTarget = goal.fatG
            caloriesTarget = goal.calories
            tolerance = goal.tolerancePercent
        }

        if let settings = settings.first {
            unitPreference = settings.unitPreferenceEnum
            includeSnack = settings.includeSnack
            dislikedIngredients = settings.dislikedIngredients.joined(separator: ", ")
            likedIngredients = settings.likedIngredients.joined(separator: ", ")
            collectLikedIngredients = !settings.likedIngredients.isEmpty
            selectedFilters = Set(settings.dietFilters)
            notificationsEnabled = settings.notificationsEnabled
        }
    }

    private func applyRecommendation() {
        let recommended = recommendation
        proteinTarget = recommended.proteinG
        carbsTarget = recommended.carbsG
        fatTarget = recommended.fatG
        caloriesTarget = recommended.calories
    }

    private func convertWeights(from oldValue: BodyWeightUnit, to newValue: BodyWeightUnit) {
        guard oldValue != newValue else { return }

        let convertedCurrent = newValue.fromKilograms(oldValue.toKilograms(Double(currentWeight)))
        let convertedGoal = newValue.fromKilograms(oldValue.toKilograms(Double(goalWeight)))

        currentWeight = clamp(Int(convertedCurrent.rounded()), to: weightRange)
        goalWeight = clamp(Int(convertedGoal.rounded()), to: weightRange)
    }

    private func clamp(_ value: Int, to range: ClosedRange<Double>) -> Int {
        Swift.min(Int(range.upperBound), Swift.max(Int(range.lowerBound), value))
    }

    private var shouldShowTopBackButton: Bool {
        showSetupForm || introPage > 0
    }

    private func handleTopBackTapped() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if showSetupForm {
                showSetupForm = false
            } else if introPage > 0 {
                introPage -= 1
            }
        }
    }

    private func completeOnboarding() {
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

        let dislikedArray = dislikedIngredients
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let likedArray = collectLikedIngredients
            ? likedIngredients
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            : []

        let resolvedSettings: AppSettings
        if let settings = settings.first {
            settings.hasCompletedOnboarding = true
            settings.updateUnitPreference(unitPreference)
            settings.includeSnack = includeSnack
            settings.updateDietFilters(Array(selectedFilters).sorted())
            settings.updateDislikedIngredients(dislikedArray)
            settings.updateLikedIngredients(likedArray)
            settings.notificationsEnabled = notificationsEnabled
            settings.updatedAt = .now
            resolvedSettings = settings
        } else {
            let created = AppSettings(
                hasCompletedOnboarding: true,
                unitPreference: unitPreference,
                dietFilters: Array(selectedFilters).sorted(),
                dislikedIngredients: dislikedArray,
                likedIngredients: likedArray,
                includeSnack: includeSnack,
                notificationsEnabled: notificationsEnabled
            )
            modelContext.insert(created)
            resolvedSettings = created
        }

        try? modelContext.save()
        viewModel.maybePresentOnboardingPaywallIfNeeded(settings: resolvedSettings)
    }

    private func requestNotificationPermission() async {
        isRequestingNotificationPermission = true
        defer { isRequestingNotificationPermission = false }

        let granted = await viewModel.requestNotificationAuthorizationIfNeeded()
        if granted {
            notificationsEnabled = true
            notificationPromptMessage = nil
            settings.first?.notificationLastPromptedAt = .now
        } else {
            notificationsEnabled = false
            notificationPromptMessage = "Notifications are currently disabled. You can enable them later in iOS Settings."
            settings.first?.notificationLastPromptedAt = .now
        }
        try? modelContext.save()
    }

    @ViewBuilder
    private func reminderLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "bell.badge.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(PocketChefPalette.primary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct GoalSliderRow: View {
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
                        let snapped = Int((newValue / step).rounded()) * Int(step)
                        value = Swift.min(Int(range.upperBound), Swift.max(Int(range.lowerBound), snapped))
                    }
                ),
                in: range,
                step: step
            )
            .tint(color)
        }
    }
}

private struct DietFilterOption: Identifiable {
    let key: String
    let label: String

    var id: String { key }
}

private struct OnboardingIntroSlide {
    let imageName: String
    let title: String
    let subtitle: String
    let highlights: [String]
}
