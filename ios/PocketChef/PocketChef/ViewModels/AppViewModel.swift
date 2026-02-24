import Foundation
import SwiftData
import UIKit
import UserNotifications

protocol ReceiptOCRExtracting {
    func extractLines(from image: UIImage) async throws -> [String]
}

extension ReceiptOCRService: ReceiptOCRExtracting {}

struct EditableReceiptCandidate: Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var canonicalName: String
    var quantity: Double
    var unit: String
    var confidence: Double
    var needsReview: Bool
    var selected: Bool = true
}

struct SavedMealIngredientInput: Hashable {
    var name: String
    var quantity: Double
    var unit: String
}

struct SavedMealComputation: Hashable {
    var normalizedIngredients: [RecipeIngredient]
    var macros: MacroBreakdown
}

struct BarcodeIngredientSuggestion: Hashable {
    var name: String
    var quantity: Double
    var unit: String
    var brandName: String?
}

enum SaveRecipeResult: Hashable {
    case saved
    case alreadySaved
    case failed
}

enum PremiumUsageFeature: String {
    case recipeGeneration
    case foodEstimate
    case planGeneration
}

enum PaywallTrigger: String {
    case onboardingCompletion = "onboarding_completion"
    case plannerFirstGenerate = "planner_first_generate"
    case aiCapReached = "ai_cap_reached"
}

struct PaywallContext: Identifiable, Equatable {
    let id = UUID()
    let trigger: PaywallTrigger
    let message: String
    let feature: PremiumUsageFeature?
}

enum AppTab: Hashable {
    case home
    case pantry
    case recipes
    case planner
    case shopping
    case insights
    case settings
    case myMeals
}

@MainActor
final class AppViewModel: ObservableObject {
    @Published var recipesBySlot: [MealSlot: [Recipe]] = [:]
    @Published var weeklyPlan: MealPlanWeek?
    @Published var shoppingList: [ShoppingListItem] = []
    @Published var stagedShoppingSelections: Set<String> = []
    @Published var receiptCandidates: [EditableReceiptCandidate] = []
    @Published var isBusy: Bool = false
    @Published var errorMessage: String?
    @Published var selectedTab: AppTab = .home
    @Published private(set) var isUsingLiveAPI: Bool = false
    @Published var pendingNotificationRoute: NotificationPayload?
    @Published var pendingHomeRecipeNavigation: Recipe?
    @Published var temporaryMacroDeficitFilter: String?
    @Published private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var nextNotificationPreview: String = "No upcoming reminders"
    @Published var paywallContext: PaywallContext?
    @Published private(set) var subscriptionProducts: [SubscriptionProduct] = []
    @Published private(set) var isLoadingPaywallProducts: Bool = false
    @Published private(set) var isPurchasingSubscription: Bool = false
    @Published private(set) var commercialEventHistory: [String] = []

    static let manualShoppingItemsStorageKey = "pocketchef.manualShoppingItems.v1"
    static let minimumGeneratedRecipesPerSlot = 6
    static let minimumSwapAlternatives = 5
    static let freeRecipeGenerationsPerMonth = 20
    static let freeFoodEstimatesPerDay = 4
    static let freePlanGenerationsPerWeek = 2
    static let proRecipeGenerationsPerMonth = 300
    static let proFoodEstimatesPerDay = 60
    static let proPlanGenerationsPerWeek = 50

    let sessionID = UUID().uuidString

    private let apiClient: APIClient?
    private let ocrService: ReceiptOCRExtracting
    private let notificationManager: NotificationManaging
    private let subscriptionManager: SubscriptionManaging
    private var checkedShoppingState: [String: Bool] = [:]
    private var manualShoppingItems: [String: ShoppingListItem] = [:]

    init(
        apiClient: APIClient? = nil,
        ocrService: ReceiptOCRExtracting = ReceiptOCRService(),
        notificationManager: NotificationManaging? = nil,
        subscriptionManager: SubscriptionManaging? = nil,
        useDefaultAPIClient: Bool = true
    ) {
        self.ocrService = ocrService
        self.notificationManager = notificationManager ?? LocalNotificationManager.shared
        self.subscriptionManager = subscriptionManager ?? StoreKitSubscriptionManager()

        if let apiClient {
            self.apiClient = apiClient
            self.isUsingLiveAPI = true
            loadManualShoppingItemsFromStorage()
            applyUITestLaunchOverrides()
            configureNotificationRouteHandler()
            return
        }

        guard useDefaultAPIClient else {
            self.apiClient = nil
            self.isUsingLiveAPI = false
            loadManualShoppingItemsFromStorage()
            applyUITestLaunchOverrides()
            configureNotificationRouteHandler()
            return
        }

        let launchArguments = ProcessInfo.processInfo.arguments
        let shouldDisableAPI = launchArguments.contains("--uitest-no-api")
        let baseURL = Bundle.main.object(forInfoDictionaryKey: "PocketChefAPIBaseURL") as? String
        let resolvedBaseURL = Self.resolvedAPIBaseURL(baseURL)
        #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
        let provider: AppCheckTokenProviding = FirebaseAppCheckTokenProvider()
        #else
        let provider: AppCheckTokenProviding = NoopAppCheckTokenProvider()
        #endif

        if shouldDisableAPI {
            self.apiClient = nil
            self.isUsingLiveAPI = false
        } else if let resolvedBaseURL {
            self.apiClient = try? APIClient(baseURLString: resolvedBaseURL, appCheckTokenProvider: provider)
            self.isUsingLiveAPI = self.apiClient != nil
        } else {
            self.apiClient = nil
            self.isUsingLiveAPI = false
        }

        loadManualShoppingItemsFromStorage()
        applyUITestLaunchOverrides()
        configureNotificationRouteHandler()
    }

    private func configureNotificationRouteHandler() {
        notificationManager.setRouteHandler { [weak self] payload in
            self?.pendingNotificationRoute = payload
        }
    }

    private func applyUITestLaunchOverrides() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--uitest-start-shopping") {
            selectedTab = .shopping
        } else if args.contains("--uitest-start-recipes") {
            selectedTab = .recipes
        } else if args.contains("--uitest-start-planner") {
            selectedTab = .planner
        }
    }

    func bootstrap(modelContext: ModelContext, pantryItems: [PantryItem], settings: [AppSettings]) {
        do {
            let launchArguments = ProcessInfo.processInfo.arguments
            let shouldSkipOnboardingForUITests = launchArguments.contains("--uitest-skip-onboarding")
            let shouldSeedWeekPlanForUITests = launchArguments.contains("--uitest-seed-week-plan")

            let settingsDescriptor = FetchDescriptor<AppSettings>()
            var currentSettings = try modelContext.fetch(settingsDescriptor)
            if currentSettings.isEmpty {
                let seededSettings = AppSettings(hasCompletedOnboarding: shouldSkipOnboardingForUITests)
                modelContext.insert(seededSettings)
                currentSettings = [seededSettings]
            } else if shouldSkipOnboardingForUITests, let firstSetting = currentSettings.first, !firstSetting.hasCompletedOnboarding {
                firstSetting.hasCompletedOnboarding = true
                firstSetting.updatedAt = .now
            }

            currentSettings.first?.downgradeIfExpired()

            let goalDescriptor = FetchDescriptor<MacroGoal>()
            var goals = try modelContext.fetch(goalDescriptor)
            if goals.isEmpty {
                let defaultGoal = MacroGoal()
                modelContext.insert(defaultGoal)
                goals = [defaultGoal]
            }

            let weekRecordDescriptor = FetchDescriptor<MealPlanWeekRecord>(
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
            if let record = try modelContext.fetch(weekRecordDescriptor).first,
               let data = record.jsonPayload.data(using: .utf8),
               let week = try? JSONDecoder().decode(MealPlanWeek.self, from: data) {
                weeklyPlan = week

                let preference = settings.first?.unitPreferenceEnum ?? .us
                shoppingList = ShoppingListEngine.compute(for: week, pantry: pantryItems, unitPreference: preference)
            }

            if shouldSeedWeekPlanForUITests, weeklyPlan == nil, let goal = goals.first {
                let mealSlots = MealSlot.allCases.filter { currentSettings.first?.includeSnack == true || $0 != .snack }
                var seededRecipesBySlot: [MealSlot: [Recipe]] = [:]

                for slot in mealSlots {
                    let seeded = MockRecipeFactory.fallbackRecipes(for: slot)
                    if seeded.isEmpty { continue }
                    seededRecipesBySlot[slot] = seeded
                    recipesBySlot[slot] = seeded
                }

                if !seededRecipesBySlot.isEmpty {
                    let seededWeek = PlannerEngine.generate(
                        startDate: .now,
                        mealSlots: mealSlots,
                        recipesBySlot: seededRecipesBySlot,
                        pantryItems: pantryItems,
                        goal: goal
                    )
                    weeklyPlan = seededWeek
                    persistWeekPlan(seededWeek, modelContext: modelContext)

                    let preference = currentSettings.first?.unitPreferenceEnum ?? .us
                    shoppingList = ShoppingListEngine.compute(for: seededWeek, pantry: pantryItems, unitPreference: preference)
                }
            }

            try modelContext.save()
        } catch {
            errorMessage = "Failed to bootstrap local data: \(error.localizedDescription)"
        }
    }

    func refreshShoppingList(pantryItems: [PantryItem], settings: AppSettings?) {
        let preference = settings?.unitPreferenceEnum ?? .us
        var keyed: [String: ShoppingListItem] = [:]

        if let weeklyPlan {
            let computed = ShoppingListEngine.compute(for: weeklyPlan, pantry: pantryItems, unitPreference: preference)
            for item in computed {
                keyed[item.ingredientKey] = item
            }
        }

        for (key, storedItem) in manualShoppingItems {
            var manualItem = storedItem
            manualItem.displayQty = UnitConverter.fromBaseUnit(
                quantity: manualItem.missingQtyBaseUnit,
                baseUnit: manualItem.baseUnit,
                preference: preference
            )

            if var computedItem = keyed[key] {
                computedItem.missingQtyBaseUnit = max(computedItem.missingQtyBaseUnit, manualItem.missingQtyBaseUnit)
                computedItem.displayQty = UnitConverter.fromBaseUnit(
                    quantity: computedItem.missingQtyBaseUnit,
                    baseUnit: computedItem.baseUnit,
                    preference: preference
                )
                keyed[key] = computedItem
            } else {
                keyed[key] = manualItem
            }
        }

        for (key, checked) in checkedShoppingState where checked {
            guard keyed[key] == nil, let previous = shoppingList.first(where: { $0.ingredientKey == key }) else { continue }
            var retained = previous
            retained.checked = true
            retained.displayQty = "Purchased"
            retained.missingQtyBaseUnit = 0
            keyed[key] = retained
        }

        for key in Array(keyed.keys) {
            guard var item = keyed[key] else { continue }
            item.checked = checkedShoppingState[key] ?? false
            keyed[key] = item
        }

        shoppingList = keyed.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        let validKeys = Set(shoppingList.map(\.ingredientKey))
        stagedShoppingSelections = stagedShoppingSelections.intersection(validKeys)
    }

    func addDepletedPantryItemToShoppingList(
        pantryItem: PantryItem,
        pantryItems: [PantryItem],
        settings: AppSettings?
    ) {
        guard pantryItem.quantityBaseUnit <= 0 else { return }

        let canonical = IngredientCanonicalizer.canonicalize(
            pantryItem.canonicalName.isEmpty ? pantryItem.name : pantryItem.canonicalName
        )
        guard !canonical.isEmpty else { return }

        let baseUnit = pantryItem.baseUnit
        let ingredientKey = "\(canonical)|\(baseUnit)"
        let suggestedQty = suggestedRestockQuantity(for: pantryItem)
        let existingQty = manualShoppingItems[ingredientKey]?.missingQtyBaseUnit ?? 0
        let missingQty = max(existingQty, suggestedQty)

        manualShoppingItems[ingredientKey] = ShoppingListItem(
            ingredientKey: ingredientKey,
            displayName: pantryItem.name,
            category: IngredientCategoryMapper.category(for: canonical),
            missingQtyBaseUnit: missingQty,
            baseUnit: baseUnit,
            displayQty: UnitConverter.fromBaseUnit(quantity: missingQty, baseUnit: baseUnit, preference: settings?.unitPreferenceEnum ?? .us),
            checked: false
        )

        persistManualShoppingItemsToStorage()
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
    }

    func isShoppingItemStaged(_ ingredientKey: String) -> Bool {
        stagedShoppingSelections.contains(ingredientKey)
    }

    func setShoppingItemStaged(_ ingredientKey: String, staged: Bool) {
        if staged {
            stagedShoppingSelections.insert(ingredientKey)
        } else {
            stagedShoppingSelections.remove(ingredientKey)
        }
    }

    @discardableResult
    func addAllMissingItemsToShoppingList(
        pantryItems: [PantryItem],
        settings: AppSettings?
    ) -> Int {
        refreshShoppingList(pantryItems: pantryItems, settings: settings)

        let missingKeys = shoppingList
            .filter { $0.missingQtyBaseUnit > 0 }
            .map(\.ingredientKey)
        stagedShoppingSelections.formUnion(missingKeys)
        return missingKeys.count
    }

    func ensureRecipes(
        mealSlots: [MealSlot],
        pantryItems: [PantryItem],
        goal: MacroGoal,
        settings: AppSettings?,
        enforceUsageCap: Bool = true
    ) async {
        for slot in mealSlots where (recipesBySlot[slot] ?? []).isEmpty {
            await loadRecipes(
                for: slot,
                pantryItems: pantryItems,
                goal: goal,
                settings: settings,
                enforceUsageCap: enforceUsageCap
            )
        }
    }

    func recipeForUrgentCookNow(
        urgentPantryItems: [PantryItem],
        pantryItems: [PantryItem],
        goal: MacroGoal,
        settings: AppSettings?
    ) async -> Recipe? {
        let activeUrgentItems = urgentPantryItems
            .filter { $0.wasteStatusEnum == .active && $0.quantityBaseUnit > 0 }
            .sorted { $0.urgencyScore > $1.urgencyScore }
        guard !activeUrgentItems.isEmpty else { return nil }

        let mealSlots = MealSlot.allCases.filter { settings?.includeSnack ?? false || $0 != .snack }
        await ensureRecipes(mealSlots: mealSlots, pantryItems: pantryItems, goal: goal, settings: settings)

        let availableRecipes = mealSlots.flatMap { recipesBySlot[$0] ?? [] }
        guard !availableRecipes.isEmpty else { return nil }

        let urgencyByCanonical = activeUrgentItems.reduce(into: [String: Double]()) { partial, item in
            let canonical = IngredientCanonicalizer.canonicalize(item.canonicalName)
            partial[canonical] = max(partial[canonical] ?? 0, item.urgencyScore)
        }

        let pantryStockKeys = Set(
            pantryItems
                .filter { $0.wasteStatusEnum == .active && $0.quantityBaseUnit > 0 }
                .map { "\(IngredientCanonicalizer.canonicalize($0.canonicalName))|\($0.baseUnit.lowercased())" }
        )

        var bestRecipe: Recipe?
        var bestScore = -Double.infinity

        for recipe in availableRecipes {
            let canonicalIngredients = recipe.ingredients.map { ingredient in
                IngredientCanonicalizer.canonicalize(ingredient.canonicalName)
            }
            let uniqueCanonicals = Set(canonicalIngredients)

            let urgentScore = uniqueCanonicals.reduce(0.0) { partial, canonical in
                partial + (urgencyByCanonical[canonical] ?? 0)
            }

            let urgentMatches = uniqueCanonicals.filter { urgencyByCanonical[$0] != nil }.count
            let pantryCoverageCount = recipe.ingredients.filter { ingredient in
                pantryStockKeys.contains("\(IngredientCanonicalizer.canonicalize(ingredient.canonicalName))|\(ingredient.baseUnit.lowercased())")
            }.count
            let pantryCoverage = recipe.ingredients.isEmpty ? 0.0 : Double(pantryCoverageCount) / Double(recipe.ingredients.count)

            let score = (urgentScore * 100) + (Double(urgentMatches) * 10) + pantryCoverage
            if score > bestScore {
                bestScore = score
                bestRecipe = recipe
            }
        }

        return bestRecipe
    }

    func loadRecipes(
        for slot: MealSlot,
        pantryItems: [PantryItem],
        goal: MacroGoal,
        settings: AppSettings?,
        enforceUsageCap: Bool = true
    ) async {
        if enforceUsageCap && !consumeUsageAllowance(for: .recipeGeneration, settings: settings) {
            return
        }

        isBusy = true
        defer { isBusy = false }

        if let apiClient {
            let pantrySnapshot = pantryItems.map {
                RecipeGenerateRequest.PantrySnapshotItem(
                    canonicalName: $0.canonicalName,
                    quantityBaseUnit: $0.quantityBaseUnit,
                    baseUnit: $0.baseUnit,
                    daysInKitchen: $0.daysInKitchen,
                    estimatedShelfLifeDays: $0.estimatedShelfLifeDays
                )
            }

            let request = RecipeGenerateRequest(
                macroGoal: MacroBreakdown(
                    proteinG: Double(goal.proteinG),
                    carbsG: Double(goal.carbsG),
                    fatG: Double(goal.fatG),
                    calories: Double(goal.calories)
                ),
                dietFilters: settings?.dietFilters ?? [],
                pantrySnapshot: pantrySnapshot,
                mealSlot: slot.rawValue,
                excludedIngredients: settings?.dislikedIngredients ?? [],
                preferredIngredients: settings?.likedIngredients ?? []
            )

            do {
                let response = try await apiClient.generateRecipes(request)
                let constrained = recipesMeetingMinimumCount(from: response.recipes, slot: slot, settings: settings)
                if !constrained.isEmpty {
                    recipesBySlot[slot] = sortedRecipesByMacroTarget(constrained, goal: goal, slot: slot, settings: settings)
                    return
                }
            } catch {
                logNonBlockingFallback("Recipe API unavailable. Falling back to local recipes.", error: error)
            }
        }

        let fallback = recipesMeetingMinimumCount(from: [], slot: slot, settings: settings)
        recipesBySlot[slot] = sortedRecipesByMacroTarget(fallback, goal: goal, slot: slot, settings: settings)
        if fallback.isEmpty {
            errorMessage = "No recipes match your selected conditions. Try relaxing one filter."
        }
    }

    func generateWeekPlan(
        startDate: Date,
        mealSlots: [MealSlot],
        pantryItems: [PantryItem],
        goal: MacroGoal,
        settings: AppSettings?,
        modelContext: ModelContext
    ) async {
        maybePresentPlannerPaywallIfNeeded(settings: settings)
        guard consumeUsageAllowance(for: .planGeneration, settings: settings) else {
            return
        }

        isBusy = true
        defer { isBusy = false }

        await ensureRecipes(
            mealSlots: mealSlots,
            pantryItems: pantryItems,
            goal: goal,
            settings: settings,
            enforceUsageCap: false
        )

        if let apiClient {
            let pantrySnapshot = pantryItems.map {
                RecipeGenerateRequest.PantrySnapshotItem(
                    canonicalName: $0.canonicalName,
                    quantityBaseUnit: $0.quantityBaseUnit,
                    baseUnit: $0.baseUnit,
                    daysInKitchen: $0.daysInKitchen,
                    estimatedShelfLifeDays: $0.estimatedShelfLifeDays
                )
            }

            let request = WeeklyPlanRequest(
                weekStartDateISO: Self.iso8601Formatter.string(from: PlannerEngine.makeWeekStart(from: startDate)),
                mealSlots: mealSlots.map(\.rawValue),
                pantrySnapshot: pantrySnapshot,
                macroGoals: MacroBreakdown(
                    proteinG: Double(goal.proteinG),
                    carbsG: Double(goal.carbsG),
                    fatG: Double(goal.fatG),
                    calories: Double(goal.calories)
                ),
                preferences: WeeklyPlanRequest.Preferences(
                    dietFilters: settings?.dietFilters ?? [],
                    dislikedIngredients: settings?.dislikedIngredients ?? [],
                    preferredIngredients: settings?.likedIngredients ?? [],
                    tolerancePercent: goal.tolerancePercent
                )
            )

            do {
                let backendResponse = try await apiClient.generateWeeklyPlan(request)
                let mappedWeek = try mapBackendWeek(backendResponse.week)
                weeklyPlan = mappedWeek
                refreshShoppingList(pantryItems: pantryItems, settings: settings)
                persistWeekPlan(mappedWeek, modelContext: modelContext)
                return
            } catch {
                logNonBlockingFallback("Weekly plan API unavailable. Falling back to on-device planner.", error: error)
            }
        }

        let plan = PlannerEngine.generate(
            startDate: startDate,
            mealSlots: mealSlots,
            recipesBySlot: recipesBySlot,
            pantryItems: pantryItems,
            goal: goal
        )

        weeklyPlan = plan
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
        persistWeekPlan(plan, modelContext: modelContext)
    }

    func swapMeal(
        dayID: UUID,
        slot: MealSlot,
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        guard var week = weeklyPlan,
              let dayIndex = week.days.firstIndex(where: { $0.id == dayID }),
              let mealIndex = week.days[dayIndex].meals.firstIndex(where: { $0.slot == slot }) else {
            return
        }

        let candidates = recipesBySlot[slot] ?? []
        guard !candidates.isEmpty else { return }

        let currentRecipeID = week.days[dayIndex].meals[mealIndex].recipe.id
        let replacement = candidates.first(where: { $0.id != currentRecipeID }) ?? candidates[0]
        week.days[dayIndex].meals[mealIndex].recipe = replacement
        weeklyPlan = week

        refreshShoppingList(pantryItems: pantryItems, settings: settings)
        persistWeekPlan(week, modelContext: modelContext)
    }

    func alternateRecipes(for meal: PlannedMeal) -> [Recipe] {
        let candidates = recipesBySlot[meal.slot] ?? []
        return candidates.filter { $0.id != meal.recipe.id }
    }

    func replaceMeal(
        dayID: UUID,
        mealID: UUID,
        with replacement: Recipe,
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        guard var week = weeklyPlan,
              let dayIndex = week.days.firstIndex(where: { $0.id == dayID }),
              let mealIndex = week.days[dayIndex].meals.firstIndex(where: { $0.id == mealID }) else {
            return
        }

        week.days[dayIndex].meals[mealIndex].recipe = replacement
        weeklyPlan = week
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
        persistWeekPlan(week, modelContext: modelContext)
    }

    func updateServingMultiplier(
        dayID: UUID,
        mealID: UUID,
        multiplier: Double,
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        guard var week = weeklyPlan,
              let dayIndex = week.days.firstIndex(where: { $0.id == dayID }),
              let mealIndex = week.days[dayIndex].meals.firstIndex(where: { $0.id == mealID }) else {
            return
        }

        week.days[dayIndex].meals[mealIndex].servingMultiplier = multiplier
        weeklyPlan = week
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
        persistWeekPlan(week, modelContext: modelContext)
    }

    func autoTuneDayToTarget(
        dayID: UUID,
        goal: MacroGoal,
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        guard var week = weeklyPlan,
              let dayIndex = week.days.firstIndex(where: { $0.id == dayID }) else {
            return
        }

        let day = week.days[dayIndex]
        guard !day.meals.isEmpty else { return }

        let currentMultipliers = day.meals.map(\.servingMultiplier)
        let currentScore = MacroEvaluator.macroFitScore(total: day.macroTotal, goal: goal)
        let optimization = optimizedServingMultipliers(for: day.meals, goal: goal, baseline: currentMultipliers)

        guard optimization.score > currentScore + 0.0001 else {
            errorMessage = "No better serving combination found. Try swapping one meal."
            return
        }

        for (mealIndex, multiplier) in optimization.multipliers.enumerated() {
            week.days[dayIndex].meals[mealIndex].servingMultiplier = multiplier
        }

        weeklyPlan = week
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
        persistWeekPlan(week, modelContext: modelContext)
    }

    func cook(
        meal: PlannedMeal,
        pantryItems: [PantryItem],
        allowNegativeInventory: Bool,
        settings: AppSettings?,
        modelContext: ModelContext,
        overrideIngredients: [RecipeIngredient]? = nil
    ) -> [String: Double] {
        let scaledIngredients = overrideIngredients ?? meal.recipe.scaledIngredients(multiplier: meal.servingMultiplier)
        let shortages = PantryMath.shortage(pantry: pantryItems, ingredients: scaledIngredients)

        if !allowNegativeInventory && !shortages.isEmpty {
            return shortages
        }

        let deltas = PantryMath.deduct(pantry: pantryItems, ingredients: scaledIngredients)
        for (id, delta) in deltas {
            guard let item = pantryItems.first(where: { $0.id == id }) else { continue }
            item.quantityBaseUnit += delta
            item.updatedAt = .now
            if item.quantityBaseUnit <= 0 {
                item.wasteStatus = PantryWasteStatus.consumed.rawValue
            }
        }

        if allowNegativeInventory {
            for (key, missingQty) in shortages {
                let components = key.split(separator: "|").map(String.init)
                guard components.count == 2 else { continue }
                let canonical = components[0]
                let unit = components[1]
                let displayName = canonical.capitalized
                let item = PantryMath.upsertPantryItem(
                    pantry: pantryItems,
                    canonicalName: canonical,
                    displayName: displayName,
                    qtyBaseUnit: -missingQty,
                    baseUnit: unit,
                    source: .manual,
                    displayPreference: settings?.unitPreferenceEnum ?? .us,
                    estimatedShelfLifeDays: fallbackShelfLifeDays(for: canonical)
                )

                if item.modelContext == nil {
                    modelContext.insert(item)
                }
                if item.quantityBaseUnit <= 0 {
                    item.wasteStatus = PantryWasteStatus.consumed.rawValue
                }
            }
        }

        let cookedMacros = meal.recipe.macros(for: meal.servingMultiplier)
        modelContext.insert(
            FoodIntakeLog(
                consumedAt: .now,
                entryText: "Cooked \(meal.recipe.title) (\(UnitConverter.format(meal.servingMultiplier))x)",
                estimatedTitle: meal.recipe.title,
                macros: cookedMacros,
                confidence: 1.0,
                source: "cooked_recipe"
            )
        )

        try? modelContext.save()
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
        return [:]
    }

    func applyShoppingCheckoff(
        item: ShoppingListItem,
        checked: Bool,
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        let components = item.ingredientKey.split(separator: "|").map(String.init)
        guard components.count == 2 else { return }

        let canonical = components[0]
        let baseUnit = components[1]
        let preference = settings?.unitPreferenceEnum ?? .us

        if checked {
            let pantryItem = PantryMath.upsertPantryItem(
                pantry: pantryItems,
                canonicalName: canonical,
                displayName: item.displayName,
                qtyBaseUnit: item.missingQtyBaseUnit,
                baseUnit: baseUnit,
                source: .shoppingCheckoff,
                displayPreference: preference,
                estimatedShelfLifeDays: fallbackShelfLifeDays(for: canonical)
            )

            if pantryItem.modelContext == nil {
                modelContext.insert(pantryItem)
            }

            modelContext.insert(
                ShoppingPurchaseEvent(
                    sessionID: sessionID,
                    ingredientKey: item.ingredientKey,
                    qtyBaseUnit: item.missingQtyBaseUnit,
                    baseUnit: baseUnit,
                    pantryItemID: pantryItem.id,
                    pantryQuantityAfterApply: pantryItem.quantityBaseUnit
                )
            )
            checkedShoppingState[item.ingredientKey] = true
        } else {
            let currentSessionID = sessionID
            let currentIngredientKey = item.ingredientKey
            let descriptor = FetchDescriptor<ShoppingPurchaseEvent>(
                predicate: #Predicate<ShoppingPurchaseEvent> {
                    $0.sessionID == currentSessionID && $0.ingredientKey == currentIngredientKey
                },
                sortBy: [SortDescriptor(\.appliedAt, order: .reverse)]
            )

            if let event = try? modelContext.fetch(descriptor).first {
                let matchingPantryItem: PantryItem?
                if let pantryItemID = event.pantryItemID {
                    matchingPantryItem = pantryItems.first(where: { $0.id == pantryItemID })
                } else {
                    matchingPantryItem = pantryItems.first(where: {
                        $0.canonicalName == canonical && $0.baseUnit == baseUnit && $0.wasteStatusEnum == .active
                    })
                }

                guard let pantryItem = matchingPantryItem,
                      let quantityAfterApply = event.pantryQuantityAfterApply,
                      abs(pantryItem.quantityBaseUnit - quantityAfterApply) < 0.0001 else {
                    errorMessage = "Unable to auto-reverse because pantry quantity changed after purchase. Adjust inventory manually."
                    try? modelContext.save()
                    refreshShoppingList(pantryItems: pantryItems, settings: settings)
                    return
                }

                pantryItem.quantityBaseUnit -= event.qtyBaseUnit
                pantryItem.updatedAt = .now
                if pantryItem.quantityBaseUnit <= 0 {
                    pantryItem.wasteStatus = PantryWasteStatus.consumed.rawValue
                }

                modelContext.delete(event)
                checkedShoppingState[item.ingredientKey] = nil
            } else {
                errorMessage = "Unable to auto-reverse this item because it was modified earlier."
            }
        }

        try? modelContext.save()
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
    }

    func finishShop(
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        guard !stagedShoppingSelections.isEmpty else { return }
        let preference = settings?.unitPreferenceEnum ?? .us
        let selectedItems = shoppingList.filter { stagedShoppingSelections.contains($0.ingredientKey) }

        for item in selectedItems {
            let components = item.ingredientKey.split(separator: "|").map(String.init)
            guard components.count == 2 else { continue }

            let canonical = components[0]
            let baseUnit = components[1]

            let pantryItem = PantryMath.upsertPantryItem(
                pantry: pantryItems,
                canonicalName: canonical,
                displayName: item.displayName,
                qtyBaseUnit: item.missingQtyBaseUnit,
                baseUnit: baseUnit,
                source: .shoppingCheckoff,
                displayPreference: preference,
                estimatedShelfLifeDays: fallbackShelfLifeDays(for: canonical)
            )

            if pantryItem.modelContext == nil {
                modelContext.insert(pantryItem)
            }

            modelContext.insert(
                ShoppingPurchaseEvent(
                    sessionID: sessionID,
                    ingredientKey: item.ingredientKey,
                    qtyBaseUnit: item.missingQtyBaseUnit,
                    baseUnit: baseUnit,
                    pantryItemID: pantryItem.id,
                    pantryQuantityAfterApply: pantryItem.quantityBaseUnit
                )
            )

            manualShoppingItems[item.ingredientKey] = nil
            checkedShoppingState[item.ingredientKey] = nil
        }

        persistManualShoppingItemsToStorage()
        stagedShoppingSelections.removeAll()
        try? modelContext.save()
        refreshShoppingList(pantryItems: pantryItems, settings: settings)
    }

    func logWasteLoss(
        pantryItem: PantryItem,
        amountBaseUnit: Double,
        reason: String,
        modelContext: ModelContext
    ) {
        pantryItem.quantityBaseUnit -= amountBaseUnit
        pantryItem.updatedAt = .now

        if pantryItem.quantityBaseUnit <= 0 {
            pantryItem.wasteStatus = PantryWasteStatus.wasted.rawValue
        }

        modelContext.insert(
            WasteLogEntry(
                pantryItemID: pantryItem.id,
                itemName: pantryItem.name,
                deltaBaseUnit: amountBaseUnit,
                baseUnit: pantryItem.baseUnit,
                reason: reason
            )
        )

        try? modelContext.save()
    }

    func parseReceipt(from image: UIImage) async {
        isBusy = true
        defer { isBusy = false }

        do {
            let lines = try await ocrService.extractLines(from: image)
            if let apiClient {
                let response = try await apiClient.normalizeReceipt(ReceiptNormalizeRequest(lines: lines))
                receiptCandidates = response.items.map {
                    EditableReceiptCandidate(
                        name: $0.name,
                        canonicalName: $0.canonicalName,
                        quantity: $0.quantity,
                        unit: $0.unit,
                        confidence: $0.confidence,
                        needsReview: $0.needsReview,
                        selected: true
                    )
                }
                return
            }

            receiptCandidates = fallbackReceiptParse(lines: lines)
        } catch {
            errorMessage = "Receipt parsing failed: \(error.localizedDescription)"
        }
    }

    func confirmReceiptItems(
        pantryItems: [PantryItem],
        settings: AppSettings?,
        modelContext: ModelContext
    ) {
        let preference = settings?.unitPreferenceEnum ?? .us

        for candidate in receiptCandidates where candidate.selected {
            let conversion = UnitConverter.toBaseUnit(quantity: candidate.quantity, from: candidate.unit)
            let pantryItem = PantryMath.upsertPantryItem(
                pantry: pantryItems,
                canonicalName: candidate.canonicalName,
                displayName: candidate.name,
                qtyBaseUnit: conversion.quantity,
                baseUnit: conversion.baseUnit,
                source: .receiptOCR,
                displayPreference: preference,
                estimatedShelfLifeDays: fallbackShelfLifeDays(for: candidate.canonicalName)
            )

            if pantryItem.modelContext == nil {
                modelContext.insert(pantryItem)
            }
        }

        receiptCandidates = []
        try? modelContext.save()
    }

    func estimateAndLogFoodIntake(
        description: String,
        imageData: Data?,
        modelContext: ModelContext,
        settings: AppSettings?
    ) async {
        guard consumeUsageAllowance(for: .foodEstimate, settings: settings) else {
            return
        }

        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasImage = imageData != nil

        guard !trimmedDescription.isEmpty || hasImage else {
            errorMessage = "Add a meal description or photo to estimate macros."
            return
        }
        let effectiveDescription = trimmedDescription.isEmpty ? "Meal photo (no text description provided)." : trimmedDescription

        isBusy = true
        defer { isBusy = false }

        let estimate: IntakeEstimateResponse
        if let apiClient {
            do {
                estimate = try await apiClient.estimateIntake(
                    IntakeEstimateRequest(
                        description: effectiveDescription,
                        imageBase64: prepareImageBase64(from: imageData)
                    )
                )
            } catch {
                let fallbackMessage = hasImage
                    ? "Food intake AI estimate unavailable. Using fallback estimate from available meal info."
                    : "Food intake AI estimate unavailable. Using fallback estimate."
                logNonBlockingFallback(fallbackMessage, error: error)
                estimate = fallbackFoodIntakeEstimate(description: effectiveDescription, imageData: imageData)
            }
        } else {
            estimate = fallbackFoodIntakeEstimate(description: effectiveDescription, imageData: imageData)
        }

        let source: String
        if hasImage && trimmedDescription.isEmpty {
            source = "photo_only"
        } else if hasImage {
            source = "text_and_photo"
        } else {
            source = "text_only"
        }

        modelContext.insert(
            FoodIntakeLog(
                consumedAt: .now,
                entryText: effectiveDescription,
                estimatedTitle: estimate.title,
                macros: estimate.macros,
                confidence: estimate.confidence,
                photoJPEGData: compressedJPEGForStorage(from: imageData),
                source: source
            )
        )

        try? modelContext.save()
    }

    func recommendMenuMeal(
        menuText: String,
        menuImageData: Data?,
        goal: MacroGoal,
        consumedToday: MacroBreakdown,
        settings: AppSettings?
    ) async -> MenuRecommendResponse? {
        guard consumeUsageAllowance(for: .foodEstimate, settings: settings) else {
            return nil
        }

        let trimmedText = menuText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasImage = menuImageData != nil

        guard !trimmedText.isEmpty || hasImage else {
            errorMessage = "Add menu text or a menu photo to get a recommendation."
            return nil
        }

        isBusy = true
        defer { isBusy = false }

        let remainingTarget = remainingTarget(goal: goal, consumed: consumedToday)
        if let apiClient {
            do {
                return try await apiClient.recommendMenuMeal(
                    MenuRecommendRequest(
                        menuText: trimmedText.isEmpty ? nil : trimmedText,
                        menuImageBase64: prepareImageBase64(from: menuImageData),
                        macroGoal: MacroBreakdown(
                            proteinG: Double(goal.proteinG),
                            carbsG: Double(goal.carbsG),
                            fatG: Double(goal.fatG),
                            calories: Double(goal.calories)
                        ),
                        consumedToday: consumedToday,
                        dietFilters: settings?.dietFilters ?? [],
                        excludedIngredients: settings?.dislikedIngredients ?? []
                    )
                )
            } catch {
                let fallbackMessage = hasImage
                    ? "Menu AI unavailable. Using fallback recommendation from available menu context."
                    : "Menu AI unavailable. Using fallback recommendation."
                logNonBlockingFallback(fallbackMessage, error: error)
            }
        }

        return fallbackMenuRecommendation(
            menuText: trimmedText,
            hasImage: hasImage,
            remainingTarget: remainingTarget,
            settings: settings
        )
    }

    @discardableResult
    func updateFoodIntakeLog(
        _ log: FoodIntakeLog,
        estimatedTitle: String,
        entryText: String,
        macros: MacroBreakdown,
        modelContext: ModelContext
    ) -> Bool {
        let trimmedTitle = estimatedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEntry = entryText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedTitle.isEmpty else {
            errorMessage = "Enter a meal title."
            return false
        }

        let protein = max(0, macros.proteinG)
        let carbs = max(0, macros.carbsG)
        let fat = max(0, macros.fatG)
        let calories = max(0, macros.calories) > 0
            ? max(0, macros.calories)
            : max(0, (protein * 4) + (carbs * 4) + (fat * 9))

        log.estimatedTitle = trimmedTitle
        log.entryText = trimmedEntry
        log.proteinG = round(protein * 10) / 10
        log.carbsG = round(carbs * 10) / 10
        log.fatG = round(fat * 10) / 10
        log.calories = round(calories * 10) / 10
        log.updatedAt = .now

        do {
            try modelContext.save()
            return true
        } catch {
            errorMessage = "Failed to update meal log."
            return false
        }
    }

    func estimateSavedMealComputation(ingredients: [SavedMealIngredientInput]) async -> SavedMealComputation? {
        let cleanedIngredients = ingredients.compactMap { input -> SavedMealIngredientInput? in
            let trimmedName = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, input.quantity > 0 else { return nil }
            return SavedMealIngredientInput(
                name: trimmedName,
                quantity: input.quantity,
                unit: input.unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
        }

        guard !cleanedIngredients.isEmpty else {
            errorMessage = "Add at least one ingredient with a valid quantity."
            return nil
        }

        isBusy = true
        defer { isBusy = false }

        if let apiClient {
            do {
                let response = try await apiClient.lookupNutrition(
                    NutritionLookupRequest(
                        ingredients: cleanedIngredients.map {
                            NutritionLookupRequest.IngredientInput(
                                name: $0.name,
                                quantity: $0.quantity,
                                unit: $0.unit
                            )
                        }
                    )
                )

                let computation = mergeNutritionResponse(response.matches, originalInputs: cleanedIngredients)
                if !computation.normalizedIngredients.isEmpty {
                    return computation
                }
            } catch {
                logNonBlockingFallback("Nutrition lookup unavailable. Using fallback macros for saved meal.", error: error)
            }
        }

        return fallbackSavedMealComputation(from: cleanedIngredients)
    }

    func lookupBarcodeIngredient(barcode: String) async -> BarcodeIngredientSuggestion? {
        let sanitized = barcode.filter(\.isNumber)
        guard sanitized.count >= 8 else {
            errorMessage = "Scan a valid barcode."
            return nil
        }

        guard let apiClient else {
            errorMessage = "Barcode lookup needs a network connection."
            return nil
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let response = try await apiClient.lookupBarcode(
                BarcodeLookupRequest(barcode: sanitized)
            )

            guard response.found, let item = response.item else {
                errorMessage = "No product found for barcode \(sanitized)."
                return nil
            }

            let normalizedUnit = item.baseUnit.lowercased().isEmpty ? "count" : item.baseUnit.lowercased()
            let normalizedQuantity = max(0.1, item.quantityBaseUnit)

            return BarcodeIngredientSuggestion(
                name: item.name,
                quantity: normalizedQuantity,
                unit: normalizedUnit,
                brandName: item.brandName
            )
        } catch {
            logNonBlockingFallback("Barcode lookup unavailable.", error: error)
            errorMessage = "Barcode lookup unavailable right now."
            return nil
        }
    }

    func createSavedMeal(
        name: String,
        slot: MealSlot,
        ingredients: [SavedMealIngredientInput],
        modelContext: ModelContext
    ) async -> UserSavedMeal? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Enter a meal name."
            return nil
        }

        guard let computation = await estimateSavedMealComputation(ingredients: ingredients) else {
            return nil
        }

        let meal = UserSavedMeal(
            name: trimmedName,
            mealSlot: slot,
            ingredients: computation.normalizedIngredients,
            macros: computation.macros
        )

        modelContext.insert(meal)
        do {
            try modelContext.save()
            return meal
        } catch {
            errorMessage = "Failed to save meal."
            return nil
        }
    }

    func saveRecipeToLibrary(recipe: Recipe, modelContext: ModelContext) -> SaveRecipeResult {
        let normalizedTitle = recipe.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let existingMeals = (try? modelContext.fetch(FetchDescriptor<UserSavedMeal>())) ?? []

        let alreadySaved = existingMeals.contains { savedMeal in
            if let sourceRecipeID = savedMeal.sourceRecipeID, sourceRecipeID == recipe.id {
                return true
            }
            return savedMeal.mealSlotEnum == recipe.mealSlot &&
                savedMeal.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedTitle
        }

        if alreadySaved {
            return .alreadySaved
        }

        let savedMeal = UserSavedMeal(
            name: recipe.title,
            mealSlot: recipe.mealSlot,
            ingredients: recipe.ingredients,
            macros: recipe.macrosPerServing,
            instructions: recipe.instructions,
            dietTags: recipe.dietTags,
            sourceRecipeID: recipe.id
        )
        modelContext.insert(savedMeal)

        do {
            try modelContext.save()
            return .saved
        } catch {
            errorMessage = "Failed to save recipe."
            return .failed
        }
    }

    func updateSavedMeal(
        _ meal: UserSavedMeal,
        name: String,
        slot: MealSlot,
        ingredients: [SavedMealIngredientInput],
        modelContext: ModelContext
    ) async -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Enter a meal name."
            return false
        }

        guard let computation = await estimateSavedMealComputation(ingredients: ingredients) else {
            return false
        }

        meal.name = trimmedName
        meal.mealSlot = slot.rawValue
        meal.ingredientsJSON = (try? String(data: JSONEncoder().encode(computation.normalizedIngredients), encoding: .utf8)) ?? "[]"
        meal.proteinG = computation.macros.proteinG
        meal.carbsG = computation.macros.carbsG
        meal.fatG = computation.macros.fatG
        meal.calories = computation.macros.calories
        meal.updatedAt = .now

        do {
            try modelContext.save()
            return true
        } catch {
            errorMessage = "Failed to save meal changes."
            return false
        }
    }

    func maybePresentOnboardingPaywallIfNeeded(settings: AppSettings?) {
        guard let settings else { return }
        settings.downgradeIfExpired()
        guard !settings.hasActiveProAccess else { return }
        guard !settings.hasSeenOnboardingPaywall else { return }
        settings.hasSeenOnboardingPaywall = true
        persistSettingsChanges(settings)
        presentPaywall(
            trigger: .onboardingCompletion,
            message: "Unlock Pro to auto-generate weekly plans and unlimited AI coaching.",
            feature: nil
        )
    }

    func maybePresentPlannerPaywallIfNeeded(settings: AppSettings?) {
        guard let settings else { return }
        settings.downgradeIfExpired()
        guard !settings.hasActiveProAccess else { return }
        guard !settings.hasSeenPlannerPaywall else { return }
        settings.hasSeenPlannerPaywall = true
        persistSettingsChanges(settings)
        presentPaywall(
            trigger: .plannerFirstGenerate,
            message: "PocketChef Pro unlocks smarter weekly planning with higher generation limits.",
            feature: .planGeneration
        )
    }

    func showUpgradePaywall(settings: AppSettings?) {
        guard let settings else { return }
        settings.downgradeIfExpired()
        guard !settings.hasActiveProAccess else { return }
        presentPaywall(
            trigger: .onboardingCompletion,
            message: "Upgrade to PocketChef Pro for planner automation and larger AI limits.",
            feature: nil
        )
    }

    @discardableResult
    func consumeUsageAllowance(for feature: PremiumUsageFeature, settings: AppSettings?) -> Bool {
        guard let settings else { return true }

        settings.downgradeIfExpired()

        let now = Date()
        let periodKey = usagePeriodKey(for: feature, date: now)
        let existingCount = usageCount(for: feature, settings: settings, periodKey: periodKey)
        let limit = usageLimit(for: feature, settings: settings)

        guard existingCount < limit else {
            let reachedMessage = usageCapMessage(for: feature, settings: settings)
            if settings.hasActiveProAccess {
                errorMessage = reachedMessage
            } else {
                errorMessage = reachedMessage
                presentPaywall(
                    trigger: .aiCapReached,
                    message: reachedMessage,
                    feature: feature
                )
            }
            return false
        }

        setUsageCount(existingCount + 1, for: feature, settings: settings, periodKey: periodKey)
        persistSettingsChanges(settings)
        return true
    }

    func dismissPaywall() {
        paywallContext = nil
    }

    func loadPaywallProducts() async {
        guard !isLoadingPaywallProducts else { return }
        isLoadingPaywallProducts = true
        defer { isLoadingPaywallProducts = false }

        let products = await subscriptionManager.fetchProducts()
        if products.isEmpty {
            subscriptionProducts = [
                SubscriptionProduct(
                    id: PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue,
                    displayName: "Pro Annual",
                    displayPrice: "$39.99/year",
                    hasIntroTrial: true
                ),
                SubscriptionProduct(
                    id: PocketChefSubscriptionProduct.proMonthly.rawValue,
                    displayName: "Pro Monthly",
                    displayPrice: "$5.99/month",
                    hasIntroTrial: false
                )
            ]
        } else {
            subscriptionProducts = products
        }
    }

    func refreshSubscriptionEntitlement(settings: AppSettings?) async {
        guard let settings else { return }
        let state = await subscriptionManager.refreshEntitlement()
        applySubscriptionState(state, settings: settings)
    }

    func purchaseSubscription(productID: String, settings: AppSettings?) async {
        guard let settings else { return }
        guard !isPurchasingSubscription else { return }

        isPurchasingSubscription = true
        defer { isPurchasingSubscription = false }

        let result = await subscriptionManager.purchase(productID: productID)
        handlePurchaseResult(result, settings: settings)
    }

    func restoreSubscriptions(settings: AppSettings?) async {
        guard let settings else { return }
        guard !isPurchasingSubscription else { return }

        isPurchasingSubscription = true
        defer { isPurchasingSubscription = false }

        let result = await subscriptionManager.restore()
        handlePurchaseResult(result, settings: settings, isRestore: true)
    }

    func clearError() {
        errorMessage = nil
    }

    func requestNotificationAuthorizationIfNeeded() async -> Bool {
        trackNotificationEvent("notif_permission_prompt_shown", metadata: [:])
        let granted = await notificationManager.requestAuthorizationIfNeeded()
        notificationAuthorizationStatus = await notificationManager.authorizationStatus()
        trackNotificationEvent(
            "notif_permission_result",
            metadata: ["status": notificationAuthorizationStatus.analyticsValue, "granted": granted ? "true" : "false"]
        )
        return granted
    }

    func refreshNotificationAuthorizationStatus() async {
        notificationAuthorizationStatus = await notificationManager.authorizationStatus()
    }

    func syncNotificationSchedules(state: NotificationEvaluationState) async {
        await notificationManager.syncSchedules(state: state)
        nextNotificationPreview = await notificationManager.nextScheduledNotificationPreview()
    }

    func cancelManagedNotifications() async {
        await notificationManager.cancelAllManagedNotifications()
        nextNotificationPreview = await notificationManager.nextScheduledNotificationPreview()
    }

    func consumeNotificationRoute() -> NotificationPayload? {
        defer { pendingNotificationRoute = nil }
        return pendingNotificationRoute
    }

    func applyNotificationRoute(_ payload: NotificationPayload) {
        switch payload.route {
        case .homeUseSoon:
            selectedTab = .home
        case .shoppingStaged:
            selectedTab = .shopping
        case .recipesMacroDeficit:
            selectedTab = .recipes
            temporaryMacroDeficitFilter = payload.deficitType
        case .plannerMeal:
            selectedTab = .home
            if let recipe = recipeForNotificationPayload(payload) {
                pendingHomeRecipeNavigation = recipe
            }
        }
    }

    func consumePendingHomeRecipeNavigation() -> Recipe? {
        defer { pendingHomeRecipeNavigation = nil }
        return pendingHomeRecipeNavigation
    }

    func clearMacroDeficitFilter() {
        temporaryMacroDeficitFilter = nil
    }

    private func recipeForNotificationPayload(_ payload: NotificationPayload) -> Recipe? {
        if let recipeID = payload.recipeID {
            if let plannedRecipe = weeklyPlan?.days
                .flatMap(\.meals)
                .first(where: { $0.recipe.id == recipeID })?.recipe {
                return plannedRecipe
            }

            for recipes in recipesBySlot.values {
                if let found = recipes.first(where: { $0.id == recipeID }) {
                    return found
                }
            }
        }

        guard let mealDateISO = payload.mealDateISO,
              let slotRaw = payload.mealSlot,
              let slot = MealSlot(rawValue: slotRaw),
              let weeklyPlan else {
            return nil
        }

        for day in weeklyPlan.days where Self.dayFormatter.string(from: day.date) == mealDateISO {
            if let recipe = day.meals.first(where: { $0.slot == slot })?.recipe {
                return recipe
            }
        }
        return nil
    }

    func estimateShelfLifeDays(ingredientName: String, storageContext: StorageContext) async -> Int {
        let canonical = IngredientCanonicalizer.canonicalize(ingredientName)

        if let apiClient {
            do {
                let response = try await apiClient.estimateShelfLife(
                    ShelfLifeEstimateRequest(
                        ingredientName: canonical,
                        storageContext: storageContext.rawValue
                    )
                )
                return response.estimatedShelfLifeDays
            } catch {
                logNonBlockingFallback("Shelf-life API unavailable. Falling back to estimated shelf life.", error: error)
            }
        }

        return fallbackShelfLifeDays(for: canonical)
    }

    private func applyLocalRecipeConstraints(_ recipes: [Recipe], settings: AppSettings?) -> [Recipe] {
        guard let settings else { return recipes }
        let filters = Set(settings.dietFilters.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let disliked = Set(settings.dislikedIngredients.map(IngredientCanonicalizer.canonicalize))
        guard !filters.isEmpty || !disliked.isEmpty else { return recipes }

        return recipes.filter { recipe in
            recipeMatchesDislikedIngredients(recipe, disliked: disliked)
                && recipeMatchesDietFilters(recipe, filters: filters)
        }
    }

    private func recipesMeetingMinimumCount(
        from primary: [Recipe],
        slot: MealSlot,
        settings: AppSettings?
    ) -> [Recipe] {
        let constrainedPrimary = deduplicatedRecipes(applyLocalRecipeConstraints(primary, settings: settings))
        if constrainedPrimary.count >= Self.minimumGeneratedRecipesPerSlot {
            return constrainedPrimary
        }

        let fallback = deduplicatedRecipes(
            applyLocalRecipeConstraints(MockRecipeFactory.fallbackRecipes(for: slot), settings: settings)
        )
        guard !fallback.isEmpty else { return constrainedPrimary }

        var merged = constrainedPrimary
        var seenIDs = Set(merged.map { $0.id.lowercased() })
        for recipe in fallback {
            guard seenIDs.insert(recipe.id.lowercased()).inserted else { continue }
            merged.append(recipe)
        }
        return merged
    }

    private func deduplicatedRecipes(_ recipes: [Recipe]) -> [Recipe] {
        var deduped: [Recipe] = []
        var seenIDs = Set<String>()
        for recipe in recipes {
            let id = recipe.id.lowercased()
            guard seenIDs.insert(id).inserted else { continue }
            deduped.append(recipe)
        }
        return deduped
    }

    private func sortedRecipesByMacroTarget(
        _ recipes: [Recipe],
        goal: MacroGoal,
        slot: MealSlot,
        settings: AppSettings?
    ) -> [Recipe] {
        guard !recipes.isEmpty else { return recipes }
        let target = slotMacroTarget(for: goal, slot: slot)
        let likedSet = Set((settings?.likedIngredients ?? []).map(IngredientCanonicalizer.canonicalize))

        return recipes.sorted { left, right in
            let leftScore = recipeMacroDistance(left, target: target) - (likedIngredientCoverage(left, likedSet: likedSet) * 0.12)
            let rightScore = recipeMacroDistance(right, target: target) - (likedIngredientCoverage(right, likedSet: likedSet) * 0.12)
            let delta = leftScore - rightScore
            if abs(delta) > 0.0001 {
                return delta < 0
            }
            return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
        }
    }

    private func slotMacroTarget(for goal: MacroGoal, slot: MealSlot) -> MacroBreakdown {
        let split: Double
        switch slot {
        case .breakfast:
            split = 0.25
        case .lunch:
            split = 0.3
        case .dinner:
            split = 0.35
        case .snack:
            split = 0.1
        }

        return MacroBreakdown(
            proteinG: Double(goal.proteinG) * split,
            carbsG: Double(goal.carbsG) * split,
            fatG: Double(goal.fatG) * split,
            calories: Double(goal.calories) * split
        )
    }

    private func recipeMacroDistance(_ recipe: Recipe, target: MacroBreakdown) -> Double {
        normalizedMacroDistance(actual: recipe.macrosPerServing.proteinG, target: target.proteinG) * 0.3
            + normalizedMacroDistance(actual: recipe.macrosPerServing.carbsG, target: target.carbsG) * 0.25
            + normalizedMacroDistance(actual: recipe.macrosPerServing.fatG, target: target.fatG) * 0.2
            + normalizedMacroDistance(actual: recipe.macrosPerServing.calories, target: target.calories) * 0.25
    }

    private func normalizedMacroDistance(actual: Double, target: Double) -> Double {
        let safeTarget = max(1, target)
        return abs(actual - target) / safeTarget
    }

    private func likedIngredientCoverage(_ recipe: Recipe, likedSet: Set<String>) -> Double {
        guard !likedSet.isEmpty else { return 0 }
        let ingredients = recipe.ingredients.map { IngredientCanonicalizer.canonicalize($0.canonicalName) }
        guard !ingredients.isEmpty else { return 0 }
        let likedMatches = ingredients.filter { likedSet.contains($0) }.count
        return Double(likedMatches) / Double(ingredients.count)
    }

    private func recipeMatchesDislikedIngredients(_ recipe: Recipe, disliked: Set<String>) -> Bool {
        if disliked.isEmpty { return true }
        return !recipe.ingredients.contains { ingredient in
            let canonicalName = IngredientCanonicalizer.canonicalize(ingredient.canonicalName)
            let displayName = IngredientCanonicalizer.canonicalize(ingredient.name)
            return disliked.contains(canonicalName) || disliked.contains(displayName)
        }
    }

    private func recipeMatchesDietFilters(_ recipe: Recipe, filters: Set<String>) -> Bool {
        if filters.isEmpty { return true }
        let tags = Set(recipe.dietTags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })

        for filter in filters {
            switch filter {
            case "celiac":
                if !recipeIsGlutenSafe(recipe, tags: tags) {
                    return false
                }
            case "gluten-free":
                if !recipeIsGlutenSafe(recipe, tags: tags) {
                    return false
                }
            case "diabetic":
                if !recipeIsDiabeticFriendly(recipe, tags: tags) {
                    return false
                }
            case "nut-free":
                if !recipeIsNutSafe(recipe, tags: tags) {
                    return false
                }
            default:
                if !tags.contains(filter) {
                    return false
                }
            }
        }

        return true
    }

    private func recipeIsGlutenSafe(_ recipe: Recipe, tags: Set<String>) -> Bool {
        let glutenSafeTags = ["gluten-free", "celiac", "celiac-friendly"]
        let hasGlutenSafeTag = tags.contains(where: { glutenSafeTags.contains($0) })
        let glutenIngredients = ["wheat", "barley", "rye", "pasta", "bread", "flour", "soy sauce"]
        let hasGlutenIngredient = recipe.ingredients.contains {
            let canonical = IngredientCanonicalizer.canonicalize($0.canonicalName)
            return glutenIngredients.contains(where: { canonical.contains($0) })
        }
        return hasGlutenSafeTag && !hasGlutenIngredient
    }

    private func recipeIsDiabeticFriendly(_ recipe: Recipe, tags: Set<String>) -> Bool {
        let diabeticTags = ["diabetic", "diabetic-friendly", "low-glycemic"]
        if tags.contains(where: { diabeticTags.contains($0) }) {
            return true
        }
        return recipe.macrosPerServing.carbsG <= 45 && recipe.macrosPerServing.calories <= 650
    }

    private func recipeIsNutSafe(_ recipe: Recipe, tags: Set<String>) -> Bool {
        if tags.contains("nut-free") {
            return true
        }
        let nutTerms = ["almond", "walnut", "cashew", "pecan", "hazelnut", "pistachio", "peanut"]
        let hasNut = recipe.ingredients.contains {
            let canonical = IngredientCanonicalizer.canonicalize($0.canonicalName)
            return nutTerms.contains(where: { canonical.contains($0) })
        }
        return !hasNut
    }

    private func persistWeekPlan(_ week: MealPlanWeek, modelContext: ModelContext) {
        guard let data = try? JSONEncoder().encode(week), let json = String(data: data, encoding: .utf8) else {
            return
        }

        do {
            let descriptor = FetchDescriptor<MealPlanWeekRecord>()
            let records = try modelContext.fetch(descriptor)
            if let first = records.first {
                first.weekStartDate = week.weekStartDate
                first.jsonPayload = json
                first.updatedAt = .now
            } else {
                modelContext.insert(MealPlanWeekRecord(weekStartDate: week.weekStartDate, jsonPayload: json))
            }
            try modelContext.save()
        } catch {
            errorMessage = "Failed to persist weekly plan"
        }
    }

    private func logNonBlockingFallback(_ message: String, error: Error) {
        #if DEBUG
        print("[PocketChef] \(message): \(error.localizedDescription)")
        #endif
    }

    private func trackNotificationEvent(_ event: String, metadata: [String: String]) {
        #if DEBUG
        let rendered = metadata
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")
        if rendered.isEmpty {
            print("[PocketChef][analytics] \(event)")
        } else {
            print("[PocketChef][analytics] \(event) \(rendered)")
        }
        #endif
    }

    private func trackCommercialEvent(_ event: String, metadata: [String: String]) {
        commercialEventHistory.append(event)
        #if DEBUG
        let rendered = metadata
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")
        if rendered.isEmpty {
            print("[PocketChef][commerce] \(event)")
        } else {
            print("[PocketChef][commerce] \(event) \(rendered)")
        }
        #endif
    }

    private func persistSettingsChanges(_ settings: AppSettings) {
        settings.updatedAt = .now
        try? settings.modelContext?.save()
    }

    private func presentPaywall(trigger: PaywallTrigger, message: String, feature: PremiumUsageFeature?) {
        paywallContext = PaywallContext(
            trigger: trigger,
            message: message,
            feature: feature
        )
        trackCommercialEvent(
            "paywall_view",
            metadata: [
                "trigger": trigger.rawValue,
                "feature": feature?.rawValue ?? "none"
            ]
        )
        Task {
            await loadPaywallProducts()
        }
    }

    private func usageLimit(for feature: PremiumUsageFeature, settings: AppSettings) -> Int {
        let isPro = settings.hasActiveProAccess
        switch feature {
        case .recipeGeneration:
            return isPro ? Self.proRecipeGenerationsPerMonth : Self.freeRecipeGenerationsPerMonth
        case .foodEstimate:
            return isPro ? Self.proFoodEstimatesPerDay : Self.freeFoodEstimatesPerDay
        case .planGeneration:
            return isPro ? Self.proPlanGenerationsPerWeek : Self.freePlanGenerationsPerWeek
        }
    }

    private func usagePeriodKey(for feature: PremiumUsageFeature, date: Date) -> String {
        switch feature {
        case .recipeGeneration:
            return Self.monthPeriodFormatter.string(from: date)
        case .foodEstimate:
            return Self.dayPeriodFormatter.string(from: date)
        case .planGeneration:
            let components = Self.isoCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
            let year = components.yearForWeekOfYear ?? 0
            let week = components.weekOfYear ?? 0
            return "\(year)-W\(String(format: "%02d", week))"
        }
    }

    private func usageCount(for feature: PremiumUsageFeature, settings: AppSettings, periodKey: String) -> Int {
        switch feature {
        case .recipeGeneration:
            return settings.freeRecipeGenerationUsageMonthKey == periodKey ? settings.freeRecipeGenerationUsageMonthCount : 0
        case .foodEstimate:
            return settings.freeFoodEstimateUsageDayKey == periodKey ? settings.freeFoodEstimateUsageDayCount : 0
        case .planGeneration:
            return settings.freePlanGenerationUsageWeekKey == periodKey ? settings.freePlanGenerationUsageWeekCount : 0
        }
    }

    private func setUsageCount(_ count: Int, for feature: PremiumUsageFeature, settings: AppSettings, periodKey: String) {
        switch feature {
        case .recipeGeneration:
            settings.freeRecipeGenerationUsageMonthKey = periodKey
            settings.freeRecipeGenerationUsageMonthCount = count
        case .foodEstimate:
            settings.freeFoodEstimateUsageDayKey = periodKey
            settings.freeFoodEstimateUsageDayCount = count
        case .planGeneration:
            settings.freePlanGenerationUsageWeekKey = periodKey
            settings.freePlanGenerationUsageWeekCount = count
        }
    }

    private func usageCapMessage(for feature: PremiumUsageFeature, settings: AppSettings) -> String {
        if settings.hasActiveProAccess {
            switch feature {
            case .recipeGeneration:
                return "Recipe generation fair-use limit reached for this month. Please try again next month."
            case .foodEstimate:
                return "Food estimate fair-use limit reached for today. Please try again tomorrow."
            case .planGeneration:
                return "Weekly planner fair-use limit reached for this week. Please try again next week."
            }
        }

        switch feature {
        case .recipeGeneration:
            return "You reached the free recipe generation cap for this month. Upgrade to PocketChef Pro for more."
        case .foodEstimate:
            return "You reached the free AI food logging cap for today. Upgrade to PocketChef Pro for more."
        case .planGeneration:
            return "You reached the free weekly planner regeneration cap for this week. Upgrade to PocketChef Pro for more."
        }
    }

    private func applySubscriptionState(_ state: SubscriptionEntitlementState, settings: AppSettings) {
        if state.hasProAccess {
            settings.applyEntitlement(
                tier: .pro,
                entitlements: [PocketChefSubscriptionProduct.entitlement],
                productID: state.productID,
                expiresAt: state.expirationDate,
                trialEndsAt: state.trialEndDate
            )
        } else {
            settings.applyEntitlement(
                tier: .free,
                entitlements: [],
                productID: nil,
                expiresAt: nil,
                trialEndsAt: nil
            )
        }
        persistSettingsChanges(settings)
    }

    private func handlePurchaseResult(_ result: SubscriptionPurchaseResult, settings: AppSettings, isRestore: Bool = false) {
        switch result.status {
        case .success:
            applySubscriptionState(result.entitlementState, settings: settings)
            paywallContext = nil
            if isRestore {
                trackCommercialEvent("restore", metadata: ["status": "success"])
            } else {
                let purchasedProduct = result.entitlementState.productID ?? "unknown"
                trackCommercialEvent("purchase", metadata: ["status": "success", "product_id": purchasedProduct])
                if purchasedProduct == PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue,
                   result.entitlementState.trialEndDate != nil {
                    trackCommercialEvent("trial_start", metadata: ["product_id": purchasedProduct])
                }
            }
        case .pending:
            errorMessage = result.message ?? "Purchase pending approval."
            if isRestore {
                trackCommercialEvent("restore", metadata: ["status": "pending"])
            }
        case .cancelled:
            trackCommercialEvent("cancel", metadata: ["source": isRestore ? "restore" : "purchase"])
        case .failed:
            errorMessage = result.message ?? (isRestore ? "Restore failed." : "Purchase failed.")
            if isRestore {
                trackCommercialEvent("restore", metadata: ["status": "failed"])
            } else {
                trackCommercialEvent("purchase", metadata: ["status": "failed"])
            }
        }
    }

    private func mapBackendWeek(_ payload: WeeklyPlanPayload) throws -> MealPlanWeek {
        let weekStart = parseDate(payload.weekStartDate)
        let days = payload.days.map { dayPayload in
            MealPlanDay(
                id: UUID(uuidString: dayPayload.id) ?? UUID(),
                date: parseDate(dayPayload.date),
                meals: dayPayload.meals.map { mealPayload in
                    PlannedMeal(
                        id: UUID(uuidString: mealPayload.id) ?? UUID(),
                        slot: MealSlot(rawValue: mealPayload.slot) ?? .lunch,
                        recipe: mealPayload.recipe,
                        servingMultiplier: mealPayload.servingMultiplier
                    )
                }
            )
        }

        return MealPlanWeek(weekStartDate: weekStart, days: days)
    }

    private func optimizedServingMultipliers(
        for meals: [PlannedMeal],
        goal: MacroGoal,
        baseline: [Double]
    ) -> (multipliers: [Double], score: Double) {
        let options = stride(from: 0.5, through: 4.0, by: 0.5).map { $0 }
        var working = baseline
        var bestMultipliers = baseline

        let baselineDistance = baseline.enumerated().reduce(0.0) { partial, pair in
            let (index, value) = pair
            return partial + abs(value - baseline[index])
        }
        var bestDistance = baselineDistance
        var bestScore = MacroEvaluator.macroFitScore(total: macroTotal(for: meals, multipliers: baseline), goal: goal)

        func search(_ index: Int) {
            if index == meals.count {
                let total = macroTotal(for: meals, multipliers: working)
                let score = MacroEvaluator.macroFitScore(total: total, goal: goal)
                let distance = zip(working, baseline).reduce(0.0) { partial, pair in
                    partial + abs(pair.0 - pair.1)
                }
                if score > bestScore + 0.0001 || (abs(score - bestScore) <= 0.0001 && distance < bestDistance - 0.0001) {
                    bestScore = score
                    bestMultipliers = working
                    bestDistance = distance
                }
                return
            }

            for option in options {
                working[index] = option
                search(index + 1)
            }
        }

        search(0)
        return (bestMultipliers, bestScore)
    }

    private func macroTotal(for meals: [PlannedMeal], multipliers: [Double]) -> MacroBreakdown {
        zip(meals, multipliers).reduce(.zero) { partial, pair in
            partial + pair.0.recipe.macros(for: pair.1)
        }
    }

    private func parseDate(_ value: String) -> Date {
        if let iso = Self.iso8601Formatter.date(from: value) {
            return iso
        }
        if let isoNoFractional = Self.iso8601NoFractionFormatter.date(from: value) {
            return isoNoFractional
        }
        if let dayOnly = Self.dayFormatter.date(from: value) {
            return dayOnly
        }
        return .now
    }

    private func fallbackShelfLifeDays(for canonicalName: String) -> Int {
        let key = IngredientCanonicalizer.canonicalize(canonicalName)
        switch key {
        case "milk", "yogurt", "greek yogurt":
            return 7
        case "chicken breast", "salmon", "ground beef":
            return 3
        case "broccoli", "bell pepper", "spinach":
            return 6
        case "rice", "oats", "quinoa", "pasta":
            return 180
        default:
            return 14
        }
    }

    private func suggestedRestockQuantity(for pantryItem: PantryItem) -> Double {
        let deficit = max(0, -pantryItem.quantityBaseUnit)
        let fallback: Double
        switch pantryItem.baseUnit.lowercased() {
        case "g":
            fallback = 500
        case "ml":
            fallback = 1000
        case "count":
            fallback = 1
        default:
            fallback = 1
        }
        return max(deficit, fallback)
    }

    private func loadManualShoppingItemsFromStorage() {
        guard let data = UserDefaults.standard.data(forKey: Self.manualShoppingItemsStorageKey),
              let decoded = try? JSONDecoder().decode([String: ShoppingListItem].self, from: data) else {
            manualShoppingItems = [:]
            return
        }
        manualShoppingItems = decoded
    }

    private func persistManualShoppingItemsToStorage() {
        if manualShoppingItems.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.manualShoppingItemsStorageKey)
            return
        }

        guard let data = try? JSONEncoder().encode(manualShoppingItems) else { return }
        UserDefaults.standard.set(data, forKey: Self.manualShoppingItemsStorageKey)
    }

    private func fallbackReceiptParse(lines: [String]) -> [EditableReceiptCandidate] {
        let regex = try? NSRegularExpression(pattern: #"([0-9]+(?:\.[0-9]+)?)\s*(kg|g|lb|oz|l|ml|cup|count)?\s+([A-Za-z ]+)"#, options: .caseInsensitive)
        var candidates: [EditableReceiptCandidate] = []

        for line in lines {
            let nsLine = line as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = regex?.firstMatch(in: line, options: [], range: range), match.numberOfRanges >= 4 else { continue }

            let qtyString = nsLine.substring(with: match.range(at: 1))
            let unitString = match.range(at: 2).location != NSNotFound ? nsLine.substring(with: match.range(at: 2)) : "count"
            let name = nsLine.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
            let qty = Double(qtyString) ?? 1
            let canonical = IngredientCanonicalizer.canonicalize(name)

            candidates.append(
                EditableReceiptCandidate(
                    name: name.capitalized,
                    canonicalName: canonical,
                    quantity: qty,
                    unit: unitString.lowercased(),
                    confidence: 0.6,
                    needsReview: true,
                    selected: true
                )
            )
        }

        return candidates
    }

    private struct MenuFallbackCandidate {
        let name: String
        let macros: MacroBreakdown
        let penalty: Double
        let distance: Double
    }

    private func remainingTarget(goal: MacroGoal, consumed: MacroBreakdown) -> MacroBreakdown {
        MacroBreakdown(
            proteinG: max(0, Double(goal.proteinG) - consumed.proteinG),
            carbsG: max(0, Double(goal.carbsG) - consumed.carbsG),
            fatG: max(0, Double(goal.fatG) - consumed.fatG),
            calories: max(0, Double(goal.calories) - consumed.calories)
        )
    }

    private func remainingAfterMeal(remaining: MacroBreakdown, meal: MacroBreakdown) -> MacroBreakdown {
        MacroBreakdown(
            proteinG: max(0, remaining.proteinG - meal.proteinG),
            carbsG: max(0, remaining.carbsG - meal.carbsG),
            fatG: max(0, remaining.fatG - meal.fatG),
            calories: max(0, remaining.calories - meal.calories)
        )
    }

    private func menuMacroDistance(candidate: MacroBreakdown, target: MacroBreakdown) -> Double {
        normalizedMacroDistance(actual: candidate.proteinG, target: target.proteinG) * 0.35
            + normalizedMacroDistance(actual: candidate.carbsG, target: target.carbsG) * 0.25
            + normalizedMacroDistance(actual: candidate.fatG, target: target.fatG) * 0.15
            + normalizedMacroDistance(actual: candidate.calories, target: target.calories) * 0.25
    }

    private func menuFitScore(distance: Double) -> Double {
        let normalized = min(2, max(0, distance))
        return max(0, min(1, 1 - (normalized / 2)))
    }

    private func fallbackMenuRecommendation(
        menuText: String,
        hasImage: Bool,
        remainingTarget: MacroBreakdown,
        settings: AppSettings?
    ) -> MenuRecommendResponse {
        let filters = Set((settings?.dietFilters ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let excluded = Set((settings?.dislikedIngredients ?? []).map(IngredientCanonicalizer.canonicalize))

        let parsedMenuLines = menuText
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .map { line in
                line
                    .replacingOccurrences(of: #"[$£€]\s*\d+(?:[.,]\d{1,2})?"#, with: " ", options: .regularExpression)
                    .replacingOccurrences(of: #"\b\d+(?:[.,]\d{1,2})?\b"#, with: " ", options: .regularExpression)
                    .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { $0.count >= 4 && $0.count <= 100 }

        let fallbackLines = ["Grilled chicken salad", "Salmon rice bowl", "Veggie omelette", "Turkey wrap", "Steak and vegetables"]
        var seenLines = Set<String>()
        let dedupedLines = parsedMenuLines.filter { seenLines.insert($0.lowercased()).inserted }
        let candidateLines = Array(dedupedLines.prefix(14))
        let names = candidateLines.isEmpty ? fallbackLines : candidateLines

        let candidates: [MenuFallbackCandidate] = names.map { name in
            let macros = fallbackMenuMacros(for: name)
            let penalty = menuCandidatePenalty(
                name: name,
                macros: macros,
                filters: filters,
                excludedIngredients: excluded
            )
            let distance = menuMacroDistance(candidate: macros, target: remainingTarget) + penalty
            return MenuFallbackCandidate(name: name, macros: macros, penalty: penalty, distance: distance)
        }
            .sorted { $0.distance < $1.distance }

        let best = candidates.first ?? MenuFallbackCandidate(
            name: "Grilled chicken salad",
            macros: MacroBreakdown(proteinG: 38, carbsG: 20, fatG: 14, calories: 390),
            penalty: 0,
            distance: menuMacroDistance(
                candidate: MacroBreakdown(proteinG: 38, carbsG: 20, fatG: 14, calories: 390),
                target: remainingTarget
            )
        )
        let alternatives = candidates
            .dropFirst()
            .prefix(3)
            .map(\.name)

        let estimated = MacroBreakdown(
            proteinG: round(best.macros.proteinG * 10) / 10,
            carbsG: round(best.macros.carbsG * 10) / 10,
            fatG: round(best.macros.fatG * 10) / 10,
            calories: round(best.macros.calories * 10) / 10
        )

        let fitScore = menuFitScore(distance: best.distance)
        let rationale = "Best fit for your remaining target today (P \(Int(remainingTarget.proteinG))g • C \(Int(remainingTarget.carbsG))g • F \(Int(remainingTarget.fatG))g • \(Int(remainingTarget.calories)) kcal)."

        return MenuRecommendResponse(
            recommendedMealName: best.name,
            estimatedMacros: estimated,
            fitScore: fitScore,
            rationale: rationale,
            alternatives: alternatives,
            remainingTarget: remainingTarget,
            remainingAfterRecommendation: remainingAfterMeal(remaining: remainingTarget, meal: estimated),
            notes: hasImage ? "Fallback estimate used from menu photo/text context." : "Fallback estimate used from menu text context."
        )
    }

    private func fallbackMenuMacros(for line: String) -> MacroBreakdown {
        let value = line.lowercased()
        let profiles: [([String], MacroBreakdown)] = [
            (["grilled chicken salad", "chicken salad"], MacroBreakdown(proteinG: 42, carbsG: 18, fatG: 14, calories: 410)),
            (["salmon salad", "grilled salmon"], MacroBreakdown(proteinG: 36, carbsG: 16, fatG: 22, calories: 450)),
            (["steak bowl", "steak plate"], MacroBreakdown(proteinG: 38, carbsG: 28, fatG: 24, calories: 530)),
            (["turkey sandwich", "turkey wrap"], MacroBreakdown(proteinG: 30, carbsG: 42, fatG: 14, calories: 430)),
            (["sushi"], MacroBreakdown(proteinG: 26, carbsG: 55, fatG: 8, calories: 410)),
            (["omelette", "omelet"], MacroBreakdown(proteinG: 24, carbsG: 8, fatG: 20, calories: 320)),
            (["caesar salad"], MacroBreakdown(proteinG: 20, carbsG: 18, fatG: 24, calories: 380)),
            (["burger"], MacroBreakdown(proteinG: 30, carbsG: 45, fatG: 28, calories: 620)),
            (["pasta"], MacroBreakdown(proteinG: 18, carbsG: 75, fatG: 16, calories: 560)),
            (["pizza"], MacroBreakdown(proteinG: 24, carbsG: 70, fatG: 20, calories: 680)),
            (["fries"], MacroBreakdown(proteinG: 5, carbsG: 50, fatG: 17, calories: 380)),
            (["fried chicken"], MacroBreakdown(proteinG: 32, carbsG: 28, fatG: 30, calories: 610)),
        ]

        for profile in profiles {
            if profile.0.contains(where: { value.contains($0) }) {
                return profile.1
            }
        }

        return MacroBreakdown(proteinG: 26, carbsG: 34, fatG: 15, calories: 430)
    }

    private func menuCandidatePenalty(
        name: String,
        macros: MacroBreakdown,
        filters: Set<String>,
        excludedIngredients: Set<String>
    ) -> Double {
        let canonical = IngredientCanonicalizer.canonicalize(name)
        var penalty = 0.0

        for excluded in excludedIngredients where excluded.count > 2 {
            if canonical.contains(excluded) {
                penalty += 1.2
            }
        }

        let glutenRiskTerms = ["pasta", "pizza", "burger", "bread", "bun", "wrap", "naan"]
        if (filters.contains("celiac") || filters.contains("gluten-free"))
            && glutenRiskTerms.contains(where: { canonical.contains($0) })
            && !canonical.contains("gluten free") {
            penalty += 0.6
        }

        if filters.contains("diabetic") && macros.carbsG > 45 {
            penalty += 0.35
        }

        return penalty
    }

    private struct IntakeFallbackProfile {
        let aliases: [String]
        let macrosPerServing: MacroBreakdown
        let defaultServings: Double
    }

    private func fallbackFoodIntakeEstimate(description: String, imageData: Data?) -> IntakeEstimateResponse {
        let text = description.lowercased()
        let hasImage = imageData != nil

        let profiles: [IntakeFallbackProfile] = [
            IntakeFallbackProfile(
                aliases: ["scrambled eggs", "scrambled egg", "eggs", "egg"],
                macrosPerServing: MacroBreakdown(proteinG: 6, carbsG: 0.5, fatG: 5, calories: 70),
                defaultServings: 2
            ),
            IntakeFallbackProfile(
                aliases: ["egg whites", "egg white"],
                macrosPerServing: MacroBreakdown(proteinG: 3.6, carbsG: 0.2, fatG: 0.05, calories: 17),
                defaultServings: 3
            ),
            IntakeFallbackProfile(
                aliases: ["bagels", "bagel"],
                macrosPerServing: MacroBreakdown(proteinG: 10, carbsG: 53, fatG: 1.5, calories: 277),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["turkey rashers", "turkey rasher", "turker rashers", "turker rasher", "turkey bacon rashers", "turkey bacon rasher", "turkey bacon", "rashers", "rasher"],
                macrosPerServing: MacroBreakdown(proteinG: 3, carbsG: 0.3, fatG: 2, calories: 35),
                defaultServings: 2
            ),
            IntakeFallbackProfile(
                aliases: ["bacon rashers", "bacon rasher", "bacon"],
                macrosPerServing: MacroBreakdown(proteinG: 3, carbsG: 0.2, fatG: 3.2, calories: 45),
                defaultServings: 2
            ),
            IntakeFallbackProfile(
                aliases: ["toast slices", "toast slice", "toast"],
                macrosPerServing: MacroBreakdown(proteinG: 3, carbsG: 13, fatG: 1, calories: 75),
                defaultServings: 2
            ),
            IntakeFallbackProfile(
                aliases: ["chicken breast", "chicken"],
                macrosPerServing: MacroBreakdown(proteinG: 46, carbsG: 0, fatG: 6, calories: 248),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["rice bowl", "rice"],
                macrosPerServing: MacroBreakdown(proteinG: 4, carbsG: 45, fatG: 0.4, calories: 205),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["salmon"],
                macrosPerServing: MacroBreakdown(proteinG: 34, carbsG: 0, fatG: 20, calories: 330),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["oatmeal", "oats"],
                macrosPerServing: MacroBreakdown(proteinG: 6, carbsG: 28, fatG: 3, calories: 170),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["greek yogurt", "yogurt"],
                macrosPerServing: MacroBreakdown(proteinG: 17, carbsG: 8, fatG: 0.5, calories: 100),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["protein smoothie", "protein shake", "shake"],
                macrosPerServing: MacroBreakdown(proteinG: 25, carbsG: 10, fatG: 4, calories: 190),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["pasta"],
                macrosPerServing: MacroBreakdown(proteinG: 8, carbsG: 42, fatG: 1.3, calories: 221),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["burger"],
                macrosPerServing: MacroBreakdown(proteinG: 25, carbsG: 30, fatG: 20, calories: 420),
                defaultServings: 1
            ),
            IntakeFallbackProfile(
                aliases: ["pizza slice", "pizza slices", "pizza"],
                macrosPerServing: MacroBreakdown(proteinG: 12, carbsG: 35, fatG: 12, calories: 300),
                defaultServings: 2
            ),
        ]

        var combined = MacroBreakdown.zero
        var hitCount = 0
        var explicitQuantityCount = 0

        for profile in profiles {
            let match = matchedServings(for: profile, in: text)
            guard match.servings > 0 else { continue }
            combined = combined + profile.macrosPerServing.scaled(by: match.servings)
            hitCount += 1
            explicitQuantityCount += match.explicitQuantityHits
        }

        if combined.calories <= 0 {
            combined = MacroBreakdown(proteinG: 20, carbsG: 30, fatG: 12, calories: 300)
        }

        let confidenceBase: Double
        if hitCount >= 3 {
            confidenceBase = 0.82
        } else if hitCount == 2 {
            confidenceBase = 0.74
        } else if hitCount == 1 {
            confidenceBase = 0.62
        } else {
            confidenceBase = 0.45
        }

        let quantityBoost = min(0.06, Double(explicitQuantityCount) * 0.02)
        let confidence = min(0.96, confidenceBase + quantityBoost + (hasImage ? 0.08 : 0))

        return IntakeEstimateResponse(
            title: "Estimated meal intake",
            macros: MacroBreakdown(
                proteinG: round(combined.proteinG * 10) / 10,
                carbsG: round(combined.carbsG * 10) / 10,
                fatG: round(combined.fatG * 10) / 10,
                calories: round(combined.calories * 10) / 10
            ),
            confidence: confidence,
            notes: hasImage ? "Estimated from text and photo context." : "Estimated from text description."
        )
    }

    private func matchedServings(for profile: IntakeFallbackProfile, in text: String) -> (servings: Double, explicitQuantityHits: Int) {
        let alternatives = profile.aliases
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
            .map { alias -> String in
                let escaped = NSRegularExpression.escapedPattern(for: alias)
                return escaped.replacingOccurrences(of: "\\ ", with: "\\\\s+")
            }

        guard !alternatives.isEmpty else { return (0, 0) }

        let pattern = "\\b(?:\(alternatives.joined(separator: "|")))\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return (0, 0)
        }

        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, options: [], range: range)
        guard !matches.isEmpty else { return (0, 0) }

        var servings = 0.0
        var explicitHits = 0
        for match in matches {
            if let explicit = quantityNearAlias(in: text, aliasRange: match.range), explicit > 0 {
                servings += explicit
                explicitHits += 1
            } else {
                servings += profile.defaultServings
            }
        }

        return (servings, explicitHits)
    }

    private func quantityNearAlias(in text: String, aliasRange: NSRange) -> Double? {
        let nsText = text as NSString
        let contextStart = max(0, aliasRange.location - 28)
        let contextLength = aliasRange.location - contextStart
        guard contextLength > 0 else { return nil }

        let context = nsText
            .substring(with: NSRange(location: contextStart, length: contextLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !context.isEmpty else { return nil }

        let tokenPattern = "(\\d+(?:\\.\\d+)?(?:\\/\\d+(?:\\.\\d+)?)?|one|two|three|four|five|six|seven|eight|nine|ten|a|an|half|quarter)\\s*(?:x|servings?|pieces?|piece|slices?|slice|rashers?|eggs?|egg|bagels?|cups?)?\\s*$"
        guard let regex = try? NSRegularExpression(pattern: tokenPattern, options: [.caseInsensitive]) else {
            return nil
        }

        let range = NSRange(context.startIndex..., in: context)
        guard let match = regex.firstMatch(in: context, options: [], range: range),
              match.numberOfRanges > 1,
              let tokenRange = Range(match.range(at: 1), in: context) else {
            return nil
        }

        return parseQuantityToken(String(context[tokenRange]))
    }

    private func parseQuantityToken(_ token: String) -> Double? {
        let cleaned = token
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if cleaned.contains("/") {
            let parts = cleaned.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2, let numerator = Double(parts[0]), let denominator = Double(parts[1]), denominator != 0 {
                return numerator / denominator
            }
        }

        if let value = Double(cleaned) {
            return value
        }

        let wordMap: [String: Double] = [
            "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
            "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
            "half": 0.5, "quarter": 0.25
        ]
        return wordMap[cleaned]
    }

    private func mergeNutritionResponse(
        _ matches: [NutritionLookupResponse.IngredientMatch],
        originalInputs: [SavedMealIngredientInput]
    ) -> SavedMealComputation {
        var normalizedIngredients: [RecipeIngredient] = []
        var totalMacros = MacroBreakdown.zero

        for input in originalInputs {
            let fallbackConversion = UnitConverter.toBaseUnit(quantity: input.quantity, from: input.unit)
            let fallbackCanonical = IngredientCanonicalizer.canonicalize(input.name)
            let responseMatch = matches.first {
                IngredientCanonicalizer.canonicalize($0.inputName) == fallbackCanonical
            }

            if let responseMatch {
                let canonicalName = IngredientCanonicalizer.canonicalize(responseMatch.canonicalName)
                let quantityBaseUnit = responseMatch.quantityBaseUnit ?? fallbackConversion.quantity
                let baseUnit = responseMatch.baseUnit ?? fallbackConversion.baseUnit

                normalizedIngredients.append(
                    RecipeIngredient(
                        name: input.name.capitalized,
                        canonicalName: canonicalName,
                        quantityBaseUnit: quantityBaseUnit,
                        baseUnit: baseUnit
                    )
                )
                totalMacros = totalMacros + responseMatch.macros
            } else {
                normalizedIngredients.append(
                    RecipeIngredient(
                        name: input.name.capitalized,
                        canonicalName: fallbackCanonical,
                        quantityBaseUnit: fallbackConversion.quantity,
                        baseUnit: fallbackConversion.baseUnit
                    )
                )
                totalMacros = totalMacros + fallbackIngredientMacros(
                    canonicalName: fallbackCanonical,
                    quantityBaseUnit: fallbackConversion.quantity,
                    baseUnit: fallbackConversion.baseUnit
                )
            }
        }

        return SavedMealComputation(
            normalizedIngredients: normalizedIngredients,
            macros: roundedMacros(totalMacros)
        )
    }

    private func fallbackSavedMealComputation(from ingredients: [SavedMealIngredientInput]) -> SavedMealComputation {
        var normalizedIngredients: [RecipeIngredient] = []
        var totalMacros = MacroBreakdown.zero

        for ingredient in ingredients {
            let conversion = UnitConverter.toBaseUnit(quantity: ingredient.quantity, from: ingredient.unit)
            let canonicalName = IngredientCanonicalizer.canonicalize(ingredient.name)

            normalizedIngredients.append(
                RecipeIngredient(
                    name: ingredient.name.capitalized,
                    canonicalName: canonicalName,
                    quantityBaseUnit: conversion.quantity,
                    baseUnit: conversion.baseUnit
                )
            )

            totalMacros = totalMacros + fallbackIngredientMacros(
                canonicalName: canonicalName,
                quantityBaseUnit: conversion.quantity,
                baseUnit: conversion.baseUnit
            )
        }

        return SavedMealComputation(
            normalizedIngredients: normalizedIngredients,
            macros: roundedMacros(totalMacros)
        )
    }

    private func fallbackIngredientMacros(canonicalName: String, quantityBaseUnit: Double, baseUnit: String) -> MacroBreakdown {
        let canonical = IngredientCanonicalizer.canonicalize(canonicalName)

        let per100Map: [String: MacroBreakdown] = [
            "chicken breast": MacroBreakdown(proteinG: 31, carbsG: 0, fatG: 4, calories: 165),
            "rice": MacroBreakdown(proteinG: 2.7, carbsG: 28, fatG: 0.3, calories: 130),
            "salmon": MacroBreakdown(proteinG: 22, carbsG: 0, fatG: 12, calories: 250),
            "oats": MacroBreakdown(proteinG: 13, carbsG: 68, fatG: 7, calories: 389),
            "quinoa": MacroBreakdown(proteinG: 4.4, carbsG: 21, fatG: 1.9, calories: 120),
            "avocado": MacroBreakdown(proteinG: 2, carbsG: 9, fatG: 15, calories: 160),
            "banana": MacroBreakdown(proteinG: 1.1, carbsG: 23, fatG: 0.3, calories: 96),
            "greek yogurt": MacroBreakdown(proteinG: 10, carbsG: 4, fatG: 0.4, calories: 59),
            "milk": MacroBreakdown(proteinG: 3.4, carbsG: 5, fatG: 1, calories: 42),
            "egg white": MacroBreakdown(proteinG: 11, carbsG: 0.7, fatG: 0.2, calories: 52),
            "bell pepper": MacroBreakdown(proteinG: 1, carbsG: 6, fatG: 0.3, calories: 31),
        ]

        let perCountMap: [String: MacroBreakdown] = [
            "egg": MacroBreakdown(proteinG: 6, carbsG: 0.5, fatG: 5, calories: 70),
            "eggs": MacroBreakdown(proteinG: 6, carbsG: 0.5, fatG: 5, calories: 70),
            "banana": MacroBreakdown(proteinG: 1.3, carbsG: 27, fatG: 0.4, calories: 105),
            "apple": MacroBreakdown(proteinG: 0.5, carbsG: 25, fatG: 0.3, calories: 95),
            "avocado": MacroBreakdown(proteinG: 3, carbsG: 13, fatG: 21, calories: 240),
        ]

        if baseUnit == "count" {
            let perCount = perCountMap[canonical] ?? MacroBreakdown(proteinG: 2, carbsG: 12, fatG: 1, calories: 65)
            return perCount.scaled(by: max(quantityBaseUnit, 0))
        }

        let per100 = per100Map[canonical] ?? MacroBreakdown(proteinG: 2, carbsG: 12, fatG: 1, calories: 65)
        return per100.scaled(by: max(quantityBaseUnit, 0) / 100)
    }

    private func roundedMacros(_ macros: MacroBreakdown) -> MacroBreakdown {
        let protein = round(macros.proteinG * 10) / 10
        let carbs = round(macros.carbsG * 10) / 10
        let fat = round(macros.fatG * 10) / 10
        let calories = macros.calories > 0 ? round(macros.calories * 10) / 10 : round((protein * 4 + carbs * 4 + fat * 9) * 10) / 10
        return MacroBreakdown(proteinG: protein, carbsG: carbs, fatG: fat, calories: calories)
    }

    private func prepareImageBase64(from imageData: Data?) -> String? {
        guard let imageData else { return nil }
        if let jpeg = compressedJPEGForStorage(from: imageData) {
            return jpeg.base64EncodedString()
        }
        return Data(imageData.prefix(420_000)).base64EncodedString()
    }

    private func compressedJPEGForStorage(from imageData: Data?) -> Data? {
        guard let imageData, let image = UIImage(data: imageData) else {
            return imageData
        }
        if let compressed = image.jpegData(compressionQuality: 0.55) {
            return compressed
        }
        return imageData
    }

    private static let iso8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso8601NoFractionFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let monthPeriodFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()

    private static let dayPeriodFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let isoCalendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone.current
        return calendar
    }()

    static func resolvedAPIBaseURL(_ rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard !isPlaceholderAPIBaseURL(trimmed) else { return nil }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return nil
        }
        return trimmed
    }

    static func isPlaceholderAPIBaseURL(_ value: String) -> Bool {
        let lowered = value.lowercased()
        return lowered.contains("your-project-id")
    }
}

private extension UNAuthorizationStatus {
    var analyticsValue: String {
        switch self {
        case .notDetermined:
            return "not_determined"
        case .denied:
            return "denied"
        case .authorized:
            return "authorized"
        case .provisional:
            return "provisional"
        case .ephemeral:
            return "ephemeral"
        @unknown default:
            return "unknown"
        }
    }
}
