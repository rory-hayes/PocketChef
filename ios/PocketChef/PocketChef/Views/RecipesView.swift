import SwiftUI
import SwiftData

struct RecipesView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    let goal: MacroGoal
    let settings: AppSettings
    let pantryItems: [PantryItem]

    @State private var selectedSlot: MealSlot = .lunch
    @State private var showAllGeneratedRecipes = false

    private let defaultVisibleGeneratedRecipeCount = 5

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                VStack(spacing: 12) {
                    PocketChefCard {
                        VStack(spacing: 12) {
                            Picker("Meal slot", selection: $selectedSlot) {
                                ForEach(MealSlot.allCases.filter { settings.includeSnack || $0 != .snack }) { slot in
                                    Text(slot.title).tag(slot)
                                }
                            }
                            .pickerStyle(.segmented)

                            HStack(spacing: 10) {
                                Button("Suggest Recipes") {
                                    showAllGeneratedRecipes = false
                                    Task {
                                        await viewModel.loadRecipes(
                                            for: selectedSlot,
                                            pantryItems: pantryItems,
                                            goal: goal,
                                            settings: settings
                                        )
                                    }
                                }
                                .buttonStyle(PocketChefPrimaryButtonStyle())

                                if viewModel.isBusy {
                                    ProgressView()
                                        .frame(width: 24, height: 24)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)

                    if let deficitType = viewModel.temporaryMacroDeficitFilter {
                        PocketChefCard {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Macro Deficit Focus")
                                        .font(.headline.weight(.bold))
                                        .fontDesign(.rounded)
                                    Text(deficitDescription(for: deficitType))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Button("Clear") {
                                    viewModel.clearMacroDeficitFilter()
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                            }
                        }
                        .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)
                    }

                    let generatedRecipes = deficitFilteredRecipes(for: selectedSlot)
                    let visibleRecipes = showAllGeneratedRecipes ? generatedRecipes : Array(generatedRecipes.prefix(defaultVisibleGeneratedRecipeCount))

                    List {
                        ForEach(visibleRecipes) { recipe in
                            NavigationLink {
                                RecipeDetailView(
                                    recipe: recipe,
                                    goal: goal,
                                    settings: settings,
                                    pantryItems: pantryItems
                                )
                            } label: {
                                PocketChefCard {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(recipe.title)
                                            .font(.headline.weight(.semibold))
                                            .fontDesign(.rounded)

                                        if !recipe.dietTags.isEmpty {
                                            Text(recipe.dietTags.joined(separator: " • "))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                        Text("P \(Int(recipe.macrosPerServing.proteinG))g • C \(Int(recipe.macrosPerServing.carbsG))g • F \(Int(recipe.macrosPerServing.fatG))g")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(PocketChefPalette.primary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .listRowInsets(EdgeInsets(top: 8, leading: PocketChefLayout.screenHorizontalPadding, bottom: 8, trailing: PocketChefLayout.screenHorizontalPadding))
                            .listRowBackground(Color.clear)
                        }

                        if generatedRecipes.count > defaultVisibleGeneratedRecipeCount {
                            Button(showAllGeneratedRecipes ? "Show Fewer Recipes" : "Show All \(generatedRecipes.count) Recipes") {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showAllGeneratedRecipes.toggle()
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PocketChefPalette.primary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: PocketChefLayout.screenHorizontalPadding, bottom: 8, trailing: PocketChefLayout.screenHorizontalPadding))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if generatedRecipes.isEmpty {
                            ContentUnavailableView("No Suggestions", systemImage: "fork.knife.circle", description: Text("Tap Suggest Recipes to generate macro-aware options."))
                        }
                    }
                }
            }
            .navigationTitle("Recipes")
        }
        .onAppear {
            seedRecipesForUITestsIfNeeded(for: selectedSlot)
            loadRecipesForDeficitIfNeeded()
        }
        .onChange(of: selectedSlot) { _, newSlot in
            showAllGeneratedRecipes = false
            seedRecipesForUITestsIfNeeded(for: newSlot)
            loadRecipesForDeficitIfNeeded()
        }
        .onChange(of: viewModel.temporaryMacroDeficitFilter) { _, _ in
            loadRecipesForDeficitIfNeeded()
        }
    }

    private var shouldSeedRecipesForUITests: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-seed-recipes")
    }

    private func seedRecipesForUITestsIfNeeded(for slot: MealSlot) {
        guard shouldSeedRecipesForUITests else { return }
        if (viewModel.recipesBySlot[slot] ?? []).isEmpty {
            viewModel.recipesBySlot[slot] = MockRecipeFactory.fallbackRecipes(for: slot)
        }
    }

    private func loadRecipesForDeficitIfNeeded() {
        guard viewModel.temporaryMacroDeficitFilter != nil else { return }
        guard (viewModel.recipesBySlot[selectedSlot] ?? []).isEmpty else { return }

        Task {
            await viewModel.loadRecipes(
                for: selectedSlot,
                pantryItems: pantryItems,
                goal: goal,
                settings: settings
            )
        }
    }

    private func deficitDescription(for deficitType: String) -> String {
        switch deficitType {
        case "protein":
            return "Showing protein-forward choices first."
        case "calories":
            return "Showing higher-calorie options first."
        case "both":
            return "Showing recipes that best increase protein and calories."
        default:
            return "Showing macro-targeted suggestions first."
        }
    }

    private func deficitFilteredRecipes(for slot: MealSlot) -> [Recipe] {
        let recipes = viewModel.recipesBySlot[slot] ?? []
        guard let deficitType = viewModel.temporaryMacroDeficitFilter else {
            return recipes
        }

        return recipes.sorted { lhs, rhs in
            deficitScore(for: lhs, deficitType: deficitType) > deficitScore(for: rhs, deficitType: deficitType)
        }
    }

    private func deficitScore(for recipe: Recipe, deficitType: String) -> Double {
        switch deficitType {
        case "protein":
            return recipe.macrosPerServing.proteinG
        case "calories":
            return recipe.macrosPerServing.calories
        case "both":
            return recipe.macrosPerServing.proteinG + (recipe.macrosPerServing.calories / 10.0)
        default:
            return 0
        }
    }
}

struct RecipeDetailView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\UserSavedMeal.updatedAt, order: .reverse)])
    private var savedMeals: [UserSavedMeal]

    let recipe: Recipe
    let goal: MacroGoal
    let settings: AppSettings
    let pantryItems: [PantryItem]

    @State private var multiplier: Double
    @State private var shortages: [String: Double] = [:]
    @State private var showShortageDialog = false
    @State private var saveRecipeMessage: String?
    @State private var cookedToast: CookToast?
    @State private var cookedToastTask: Task<Void, Never>?

    init(
        recipe: Recipe,
        goal: MacroGoal,
        settings: AppSettings,
        pantryItems: [PantryItem],
        initialMultiplier: Double = 1.0
    ) {
        self.recipe = recipe
        self.goal = goal
        self.settings = settings
        self.pantryItems = pantryItems

        let snappedMultiplier = (initialMultiplier * 2).rounded() / 2
        let clampedMultiplier = min(max(snappedMultiplier, 0.5), 4.0)
        _multiplier = State(initialValue: clampedMultiplier)
    }

    var body: some View {
        ZStack {
            PocketChefBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(recipe.title)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                            if !recipe.dietTags.isEmpty {
                                Text(recipe.dietTags.joined(separator: " • "))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            Button {
                                let result = viewModel.saveRecipeToLibrary(recipe: recipe, modelContext: modelContext)
                                switch result {
                                case .saved:
                                    saveRecipeMessage = "Saved to your recipes."
                                case .alreadySaved:
                                    saveRecipeMessage = "Already in your recipes."
                                case .failed:
                                    saveRecipeMessage = nil
                                }
                            } label: {
                                Label(isRecipeSaved ? "Saved to Recipes" : "Save Recipe", systemImage: isRecipeSaved ? "bookmark.fill" : "bookmark")
                            }
                            .buttonStyle(PocketChefSecondaryButtonStyle())
                            .disabled(isRecipeSaved)

                            if let saveRecipeMessage {
                                Text(saveRecipeMessage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PocketChefPalette.primary)
                            }
                        }
                    }

                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Servings")
                                .font(.headline.weight(.bold))
                                .fontDesign(.rounded)
                            Slider(value: $multiplier, in: 0.5...4.0, step: 0.5)
                                .tint(PocketChefPalette.primary)
                            Text("\(UnitConverter.format(multiplier))x")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PocketChefPalette.primary)
                        }
                    }

                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Macros")
                                .font(.headline.weight(.bold))
                                .fontDesign(.rounded)
                            let macros = recipe.macros(for: multiplier)
                            Text("Protein: \(Int(macros.proteinG))g")
                            Text("Carbs: \(Int(macros.carbsG))g")
                            Text("Fat: \(Int(macros.fatG))g")
                            Text("Calories: \(Int(macros.calories))")
                        }
                    }

                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Ingredients")
                                .font(.headline.weight(.bold))
                                .fontDesign(.rounded)
                            ForEach(recipe.scaledIngredients(multiplier: multiplier)) { ingredient in
                                Text("• \(ingredient.name): \(UnitConverter.fromBaseUnit(quantity: ingredient.quantityBaseUnit, baseUnit: ingredient.baseUnit, preference: settings.unitPreferenceEnum))")
                            }
                        }
                    }

                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Instructions")
                                .font(.headline.weight(.bold))
                                .fontDesign(.rounded)
                            ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, step in
                                Text("\(index + 1). \(step)")
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(PocketChefPalette.primary.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }

                    Button("Cook Recipe") {
                        let meal = PlannedMeal(slot: recipe.mealSlot, recipe: recipe, servingMultiplier: multiplier)
                        let result = viewModel.cook(
                            meal: meal,
                            pantryItems: pantryItems,
                            allowNegativeInventory: false,
                            settings: settings,
                            modelContext: modelContext
                        )

                        if result.isEmpty {
                            shortages = [:]
                            showShortageDialog = false
                            presentCookedToast(detail: nil)
                        } else {
                            shortages = result
                            showShortageDialog = true
                        }
                    }
                    .buttonStyle(PocketChefPrimaryButtonStyle())
                    .popover(
                        isPresented: $showShortageDialog,
                        attachmentAnchor: .rect(.bounds),
                        arrowEdge: .bottom
                    ) {
                        shortagePopover
                            .presentationCompactAdaptation(.popover)
                    }
                }
                .padding(PocketChefLayout.screenHorizontalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let cookedToast {
                VStack(spacing: 10) {
                    Image(systemName: "fork.knife.circle.fill")
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(PocketChefPalette.primary)
                    Text(cookedToast.title)
                        .font(.headline.weight(.bold))
                        .fontDesign(.rounded)
                    if let detail = cookedToast.detail {
                        Text(detail)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: Color.black.opacity(0.12), radius: 14, y: 8)
                .frame(maxWidth: 280)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
                .zIndex(2)
                .allowsHitTesting(false)
            }
        }
        .navigationTitle("Recipe")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            cookedToastTask?.cancel()
        }
    }

    private var shortageDetails: [ShortageDetail] {
        shortages.compactMap { key, missingQty in
            guard let (canonicalName, baseUnit) = parseShortageKey(key) else {
                return nil
            }
            return ShortageDetail(
                id: key,
                canonicalName: canonicalName,
                displayName: displayName(for: canonicalName, baseUnit: baseUnit),
                baseUnit: baseUnit,
                quantityBaseUnit: missingQty
            )
        }
        .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    private var shortagePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Missing items")
                .font(.headline.weight(.bold))
                .fontDesign(.rounded)

            if shortageDetails.isEmpty {
                Text("Missing ingredient quantities are unavailable.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(shortageDetails) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Text(item.displayName)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 10)
                            Text(
                                UnitConverter.fromBaseUnit(
                                    quantity: item.quantityBaseUnit,
                                    baseUnit: item.baseUnit,
                                    preference: settings.unitPreferenceEnum
                                )
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Divider()

            Button("Cook anyway") {
                let meal = PlannedMeal(slot: recipe.mealSlot, recipe: recipe, servingMultiplier: multiplier)
                _ = viewModel.cook(
                    meal: meal,
                    pantryItems: pantryItems,
                    allowNegativeInventory: true,
                    settings: settings,
                    modelContext: modelContext
                )
                shortages = [:]
                showShortageDialog = false
                presentCookedToast(detail: "Cooked with missing-item override")
            }

            Button("Open shopping list") {
                showShortageDialog = false
                viewModel.selectedTab = .shopping
            }

            Button("Adjust servings", role: .cancel) {
                showShortageDialog = false
            }
        }
        .frame(minWidth: 260, maxWidth: 320, alignment: .leading)
        .padding(14)
    }

    private func presentCookedToast(detail: String?) {
        cookedToastTask?.cancel()
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            cookedToast = CookToast(title: "Cooked", detail: detail)
        }

        cookedToastTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.22)) {
                    cookedToast = nil
                }
            }
        }
    }

    private func parseShortageKey(_ key: String) -> (String, String)? {
        let components = key.split(separator: "|").map(String.init)
        guard components.count == 2 else { return nil }
        return (components[0], components[1])
    }

    private func displayName(for canonicalName: String, baseUnit: String) -> String {
        if let pantryName = pantryItems.first(where: { $0.canonicalName == canonicalName && $0.baseUnit == baseUnit })?.name {
            return pantryName
        }

        return canonicalName
            .split(separator: " ")
            .map { $0.capitalized }
            .joined(separator: " ")
    }

    private struct ShortageDetail: Identifiable {
        var id: String
        var canonicalName: String
        var displayName: String
        var baseUnit: String
        var quantityBaseUnit: Double
    }

    private struct CookToast {
        var title: String
        var detail: String?
    }

    private var isRecipeSaved: Bool {
        savedMeals.contains { savedMeal in
            if let sourceRecipeID = savedMeal.sourceRecipeID, sourceRecipeID == recipe.id {
                return true
            }
            return savedMeal.mealSlotEnum == recipe.mealSlot &&
                savedMeal.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == recipe.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }
}
