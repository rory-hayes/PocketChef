import XCTest
import SwiftData
import UIKit
@testable import PocketChef

final class PocketChefTests: XCTestCase {
    override func tearDown() {
        URLProtocolStub.handler = nil
        super.tearDown()
    }

    func testUnitConversionUSAndMetric() {
        let grams = UnitConverter.toBaseUnit(quantity: 1, from: "lb")
        XCTAssertEqual(grams.baseUnit, "g")
        XCTAssertEqual(round(grams.quantity), 454)

        let usDisplay = UnitConverter.fromBaseUnit(quantity: 500, baseUnit: "g", preference: .us)
        XCTAssertTrue(usDisplay.contains("oz") || usDisplay.contains("lb"))

        let metricDisplay = UnitConverter.fromBaseUnit(quantity: 1500, baseUnit: "g", preference: .metric)
        XCTAssertTrue(metricDisplay.contains("kg"))
    }

    @MainActor
    func testResolvedAPIBaseURLAcceptsValidHTTPS() {
        let value = AppViewModel.resolvedAPIBaseURL("https://us-central1-pocketchef-prod.cloudfunctions.net/api")
        XCTAssertEqual(value, "https://us-central1-pocketchef-prod.cloudfunctions.net/api")
    }

    @MainActor
    func testResolvedAPIBaseURLRejectsPlaceholderAndEmptyValues() {
        XCTAssertNil(AppViewModel.resolvedAPIBaseURL("https://us-central1-your-project-id.cloudfunctions.net/api"))
        XCTAssertNil(AppViewModel.resolvedAPIBaseURL("   "))
        XCTAssertNil(AppViewModel.resolvedAPIBaseURL(nil))
    }

    func testPantryShortageMath() throws {
        let pantry = [
            PantryItem(name: "Rice", canonicalName: "rice", quantityBaseUnit: 200, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 180, source: .manual)
        ]

        let ingredients = [
            RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 300, baseUnit: "g")
        ]

        let shortage = PantryMath.shortage(pantry: pantry, ingredients: ingredients)
        let riceShortage = try XCTUnwrap(shortage["rice|g"])
        XCTAssertEqual(riceShortage, 100, accuracy: 0.01)
    }

    func testPantryRemixSubstitutesMissingPepperFromPantry() throws {
        let pantry = [
            PantryItem(name: "Red Pepper", canonicalName: "red pepper", quantityBaseUnit: 20, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 10, source: .manual),
            PantryItem(name: "Green Pepper", canonicalName: "green pepper", quantityBaseUnit: 120, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 10, source: .manual)
        ]

        let ingredients = [
            RecipeIngredient(name: "Red Pepper", canonicalName: "red pepper", quantityBaseUnit: 100, baseUnit: "g")
        ]

        let remix = PantryMath.remix(ingredients: ingredients, pantry: pantry)
        XCTAssertTrue(remix.unresolvedShortage.isEmpty)
        XCTAssertEqual(remix.swaps.count, 1)

        let swap = try XCTUnwrap(remix.swaps.first)
        XCTAssertEqual(swap.fromCanonicalName, "red pepper")
        XCTAssertEqual(swap.toCanonicalName, "green pepper")
        XCTAssertEqual(swap.quantityBaseUnit, 80, accuracy: 0.01)
    }

    func testPantryRemixLeavesUnresolvedWhenNoSafeSubstituteExists() throws {
        let pantry = [
            PantryItem(name: "Red Pepper", canonicalName: "red pepper", quantityBaseUnit: 20, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 10, source: .manual),
            PantryItem(name: "Milk", canonicalName: "milk", quantityBaseUnit: 300, baseUnit: "ml", displayUnitPreference: .us, estimatedShelfLifeDays: 5, source: .manual)
        ]

        let ingredients = [
            RecipeIngredient(name: "Red Pepper", canonicalName: "red pepper", quantityBaseUnit: 100, baseUnit: "g")
        ]

        let remix = PantryMath.remix(ingredients: ingredients, pantry: pantry)
        XCTAssertTrue(remix.swaps.isEmpty)
        let unresolved = try XCTUnwrap(remix.unresolvedShortage["red pepper|g"])
        XCTAssertEqual(unresolved, 80, accuracy: 0.01)
    }

    func testMacroEvaluatorTolerance() {
        let goal = MacroGoal(proteinG: 100, carbsG: 200, fatG: 50, calories: 1800, tolerancePercent: 10)
        let total = MacroBreakdown(proteinG: 95, carbsG: 210, fatG: 52, calories: 1750)
        let result = MacroEvaluator.evaluateDaily(total: total, goal: goal)
        XCTAssertTrue(result.allMatch)
    }

    func testMacroRecommendationEngineSuggestsReasonableFatLossTargets() {
        let recommendation = MacroRecommendationEngine.recommend(
            currentWeight: 190,
            goalWeight: 170,
            weightUnit: .lb,
            activityLevel: .moderate,
            diabeticFriendly: false
        )

        XCTAssertEqual(recommendation.directionLabel, "Fat-loss target")
        XCTAssertGreaterThan(recommendation.proteinG, 0)
        XCTAssertGreaterThan(recommendation.carbsG, 0)
        XCTAssertGreaterThan(recommendation.fatG, 0)
        XCTAssertTrue((1200...4200).contains(recommendation.calories))
        XCTAssertEqual(recommendation.proteinG % 5, 0)
        XCTAssertEqual(recommendation.carbsG % 5, 0)
        XCTAssertEqual(recommendation.fatG % 5, 0)
        XCTAssertEqual(recommendation.calories % 5, 0)
    }

    func testMacroRecommendationEngineLowersCarbsForDiabeticMode() {
        let standard = MacroRecommendationEngine.recommend(
            currentWeight: 165,
            goalWeight: 165,
            weightUnit: .lb,
            activityLevel: .active,
            diabeticFriendly: false
        )
        let diabetic = MacroRecommendationEngine.recommend(
            currentWeight: 165,
            goalWeight: 165,
            weightUnit: .lb,
            activityLevel: .active,
            diabeticFriendly: true
        )

        XCTAssertLessThanOrEqual(diabetic.carbsG, standard.carbsG)
    }

    func testMacroRecommendationEngineNormalizesWeightUnits() {
        let pounds = MacroRecommendationEngine.recommend(
            currentWeight: 176,
            goalWeight: 165,
            weightUnit: .lb,
            activityLevel: .light,
            diabeticFriendly: false
        )
        let kilograms = MacroRecommendationEngine.recommend(
            currentWeight: 79.8,
            goalWeight: 74.8,
            weightUnit: .kg,
            activityLevel: .light,
            diabeticFriendly: false
        )

        XCTAssertLessThanOrEqual(abs(pounds.calories - kilograms.calories), 100)
        XCTAssertLessThanOrEqual(abs(pounds.proteinG - kilograms.proteinG), 10)
    }

    func testWasteUrgencyScoreBounds() {
        let score = WasteScorer.urgencyScore(daysInKitchen: 8, estimatedShelfLifeDays: 10)
        XCTAssertEqual(score, 0.8, accuracy: 0.001)

        let capped = WasteScorer.urgencyScore(daysInKitchen: 15, estimatedShelfLifeDays: 10)
        XCTAssertEqual(capped, 1.0, accuracy: 0.001)
    }

    func testServingScaleAdjustsIngredientsAndMacros() {
        let recipe = MockRecipeFactory.fallbackRecipes(for: .lunch)[0]
        let scaledIngredients = recipe.scaledIngredients(multiplier: 2.0)
        XCTAssertEqual(scaledIngredients[0].quantityBaseUnit, recipe.ingredients[0].quantityBaseUnit * 2.0)

        let scaledMacros = recipe.macros(for: 2.0)
        XCTAssertEqual(scaledMacros.proteinG, recipe.macrosPerServing.proteinG * 2.0)
    }

    func testRecipeAndShoppingCodableBehaviors() throws {
        let json = """
        {
          "name": "Rice",
          "canonicalName": "rice",
          "quantityBaseUnit": 100,
          "baseUnit": "g"
        }
        """
        let ingredient = try JSONDecoder().decode(RecipeIngredient.self, from: Data(json.utf8))
        XCTAssertEqual(ingredient.name, "Rice")

        let shoppingJSON = """
        {
          "ingredientKey": "rice|g",
          "displayName": "Rice",
          "missingQtyBaseUnit": 50,
          "baseUnit": "g",
          "displayQty": "50 g"
        }
        """
        let item = try JSONDecoder().decode(ShoppingListItem.self, from: Data(shoppingJSON.utf8))
        XCTAssertEqual(item.category, "Other")
        XCTAssertFalse(item.checked)

        let score = SuggestedRecipeScore(macroFitScore: 1, wasteReductionScore: 0.5, pantryCoverageScore: 0.5, varietyScore: 0)
        XCTAssertEqual(score.weightedTotal, 0.7, accuracy: 0.001)
    }

    func testMacroEvaluatorOffTarget() {
        let goal = MacroGoal(proteinG: 120, carbsG: 150, fatG: 40, calories: 1700, tolerancePercent: 10)
        let total = MacroBreakdown(proteinG: 60, carbsG: 350, fatG: 10, calories: 2800)
        let result = MacroEvaluator.evaluateDaily(total: total, goal: goal)
        XCTAssertFalse(result.allMatch)
        XCTAssertLessThan(MacroEvaluator.macroFitScore(total: total, goal: goal), 0.5)
    }

    func testIngredientCategoryMapping() {
        XCTAssertEqual(IngredientCategoryMapper.category(for: "chicken breast"), "Protein")
        XCTAssertEqual(IngredientCategoryMapper.category(for: "banana"), "Produce")
        XCTAssertEqual(IngredientCategoryMapper.category(for: "unknown thing"), "Other")
    }

    func testIngredientStorageInferenceMapping() {
        XCTAssertEqual(IngredientCategoryMapper.inferStorageContext(for: "milk"), .fridge)
        XCTAssertEqual(IngredientCategoryMapper.inferStorageContext(for: "chicken breast"), .fridge)
        XCTAssertEqual(IngredientCategoryMapper.inferStorageContext(for: "frozen berries"), .freezer)
        XCTAssertEqual(IngredientCategoryMapper.inferStorageContext(for: "oats"), .pantry)
        XCTAssertEqual(IngredientCategoryMapper.inferStorageContext(for: "mystery ingredient"), .pantry)
    }

    @MainActor
    func testAddFlowCanUseInferredStorageContextForShelfLifeAndPersistence() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let canonical = IngredientCanonicalizer.canonicalize("Milk")
        let inferredStorage = IngredientCategoryMapper.inferStorageContext(for: canonical)
        XCTAssertEqual(inferredStorage, .fridge)

        let shelfLife = await viewModel.estimateShelfLifeDays(
            ingredientName: canonical,
            storageContext: inferredStorage
        )
        XCTAssertGreaterThan(shelfLife, 0)

        let created = PantryMath.upsertPantryItem(
            pantry: [],
            canonicalName: canonical,
            displayName: "Milk",
            qtyBaseUnit: 1000,
            baseUnit: "ml",
            source: .manual,
            displayPreference: .us,
            estimatedShelfLifeDays: shelfLife
        )
        created.storageContext = inferredStorage.rawValue
        context.insert(created)
        try context.save()

        let pantry = try context.fetch(FetchDescriptor<PantryItem>())
        let stored = try XCTUnwrap(pantry.first)
        XCTAssertEqual(stored.storageContextEnum, .fridge)
        XCTAssertEqual(stored.estimatedShelfLifeDays, shelfLife)
    }

    @MainActor
    func testEditFlowCanReinferStorageContextFromUpdatedName() throws {
        let context = try makeInMemoryContext()
        let item = PantryItem(
            name: "Oats",
            canonicalName: "oats",
            quantityBaseUnit: 500,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual,
            wasteStatus: .active,
            storageContext: .pantry
        )
        context.insert(item)

        item.name = "Milk"
        item.canonicalName = IngredientCanonicalizer.canonicalize(item.name)
        item.storageContext = IngredientCategoryMapper.inferStorageContext(for: item.canonicalName).rawValue
        try context.save()

        let pantry = try context.fetch(FetchDescriptor<PantryItem>())
        let stored = try XCTUnwrap(pantry.first)
        XCTAssertEqual(stored.storageContextEnum, .fridge)
    }

    func testShoppingListEngineComputesMissingAndCategory() {
        let week = MealPlanWeek(
            weekStartDate: .now,
            days: [
                MealPlanDay(
                    date: .now,
                    meals: [
                        PlannedMeal(
                            slot: .lunch,
                            recipe: Recipe(
                                id: "r1",
                                title: "Chicken Rice",
                                mealSlot: .lunch,
                                baseServings: 1,
                                ingredients: [
                                    RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 200, baseUnit: "g"),
                                    RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 150, baseUnit: "g"),
                                ],
                                macrosPerServing: .zero,
                                instructions: [],
                                dietTags: []
                            ),
                            servingMultiplier: 2
                        )
                    ]
                )
            ]
        )

        let pantry = [
            PantryItem(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 100, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 3, source: .manual),
            PantryItem(name: "Rice", canonicalName: "rice", quantityBaseUnit: 1000, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 180, source: .manual),
        ]

        let list = ShoppingListEngine.compute(for: week, pantry: pantry, unitPreference: .metric)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].ingredientKey, "chicken breast|g")
        XCTAssertEqual(list[0].missingQtyBaseUnit, 300, accuracy: 0.001)
        XCTAssertEqual(list[0].category, "Protein")
    }

    func testPlannerEnginePrefersMacroValidMealsWhenAvailable() {
        let goal = MacroGoal(proteinG: 100, carbsG: 120, fatG: 40, calories: 1200, tolerancePercent: 10)
        let fitRecipe = Recipe(
            id: "fit",
            title: "Fit Meal",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 120, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 100, carbsG: 120, fatG: 40, calories: 1200),
            instructions: ["Cook"],
            dietTags: []
        )
        let offRecipe = Recipe(
            id: "off",
            title: "Off Meal",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 120, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 30, carbsG: 40, fatG: 10, calories: 500),
            instructions: ["Cook"],
            dietTags: []
        )

        let week = PlannerEngine.generate(
            startDate: .now,
            mealSlots: [.lunch],
            recipesBySlot: [.lunch: [offRecipe, fitRecipe]],
            pantryItems: [],
            goal: goal,
            beamWidth: 4
        )

        XCTAssertEqual(week.days.count, 7)
        XCTAssertTrue(week.days.allSatisfy { $0.meals.first?.recipe.id == "fit" })
    }

    @MainActor
    func testAppViewModelAlternatesAndReplaceMeal() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let original = MockRecipeFactory.fallbackRecipes(for: .lunch)[0]
        let replacement = Recipe(
            id: "alt",
            title: "Alt Meal",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: original.ingredients,
            macrosPerServing: original.macrosPerServing,
            instructions: original.instructions,
            dietTags: original.dietTags
        )

        let dayID = UUID()
        let mealID = UUID()
        viewModel.recipesBySlot = [.lunch: [original, replacement]]
        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [MealPlanDay(id: dayID, date: .now, meals: [PlannedMeal(id: mealID, slot: .lunch, recipe: original, servingMultiplier: 1)])]
        )

        let alternates = viewModel.alternateRecipes(for: viewModel.weeklyPlan!.days[0].meals[0])
        XCTAssertEqual(alternates.count, 1)
        XCTAssertEqual(alternates[0].id, "alt")

        viewModel.replaceMeal(
            dayID: dayID,
            mealID: mealID,
            with: replacement,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.recipe.id, "alt")
    }

    @MainActor
    func testParseReceiptFallbackAndConfirmAddsPantry() async throws {
        let context = try makeInMemoryContext()
        let ocr = MockOCRService(lines: ["2 lb chicken breast", "Bananas"])
        let viewModel = AppViewModel(apiClient: nil, ocrService: ocr, useDefaultAPIClient: false)

        await viewModel.parseReceipt(from: makeTestImage())
        XCTAssertEqual(viewModel.receiptCandidates.count, 1)

        viewModel.confirmReceiptItems(pantryItems: [], settings: nil, modelContext: context)
        let pantry = try context.fetch(FetchDescriptor<PantryItem>())
        XCTAssertEqual(pantry.count, 1)
    }

    @MainActor
    func testPantryDeductAcrossMultipleItems() {
        let first = PantryItem(name: "Rice", canonicalName: "rice", quantityBaseUnit: 60, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 180, source: .manual)
        let second = PantryItem(name: "Rice", canonicalName: "rice", quantityBaseUnit: 60, baseUnit: "g", displayUnitPreference: .us, estimatedShelfLifeDays: 180, source: .manual)
        let deltas = PantryMath.deduct(
            pantry: [first, second],
            ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g")]
        )
        XCTAssertEqual(deltas[first.id] ?? 0, -60, accuracy: 0.001)
        XCTAssertEqual(deltas[second.id] ?? 0, -40, accuracy: 0.001)
    }

    func testAPIClientAddsAppCheckHeader() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Firebase-AppCheck"), "token-123")
            let data = try JSONEncoder().encode(ShelfLifeEstimateResponse(estimatedShelfLifeDays: 7, confidence: 0.9))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: config)
        let client = try APIClient(
            baseURLString: "https://example.com",
            session: session,
            appCheckTokenProvider: StubAppCheckTokenProvider(token: "token-123")
        )

        let response = try await client.estimateShelfLife(ShelfLifeEstimateRequest(ingredientName: "milk", storageContext: "fridge"))
        XCTAssertEqual(response.estimatedShelfLifeDays, 7)
    }

    func testAPIClientBarcodeLookup() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertTrue(request.url?.absoluteString.contains("/v1/barcode/lookup") == true)
            XCTAssertEqual(request.httpMethod, "POST")

            let body = try requestBodyData(from: request)
            let decoded = try JSONDecoder().decode(BarcodeLookupRequest.self, from: body)
            XCTAssertEqual(decoded.barcode, "009800800124")

            let response = BarcodeLookupResponse(
                barcode: "009800800124",
                found: true,
                item: BarcodeLookupResponse.BarcodeItem(
                    barcode: "009800800124",
                    name: "Nutella",
                    canonicalName: "nutella",
                    brandName: "Ferrero",
                    quantityBaseUnit: 37,
                    baseUnit: "g",
                    macros: MacroBreakdown(proteinG: 2, carbsG: 22, fatG: 11, calories: 200),
                    servingDescription: "2 tbsp",
                    source: "fatsecret"
                )
            )
            let data = try JSONEncoder().encode(response)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        let client = try APIClient(baseURLString: "https://example.com", session: session)

        let response = try await client.lookupBarcode(BarcodeLookupRequest(barcode: "009800800124"))
        XCTAssertTrue(response.found)
        XCTAssertEqual(response.item?.name, "Nutella")
        XCTAssertEqual(response.item?.baseUnit, "g")
    }

    @MainActor
    func testLookupBarcodeIngredientReturnsSuggestion() async throws {
        URLProtocolStub.handler = { request in
            let data = try JSONEncoder().encode(
                BarcodeLookupResponse(
                    barcode: "009800800124",
                    found: true,
                    item: BarcodeLookupResponse.BarcodeItem(
                        barcode: "009800800124",
                        name: "Nutella",
                        canonicalName: "nutella",
                        brandName: "Ferrero",
                        quantityBaseUnit: 37,
                        baseUnit: "g",
                        macros: MacroBreakdown(proteinG: 2, carbsG: 22, fatG: 11, calories: 200),
                        servingDescription: "2 tbsp",
                        source: "fatsecret"
                    )
                )
            )
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)

        let suggestion = await viewModel.lookupBarcodeIngredient(barcode: "009800800124")
        let unwrapped = try XCTUnwrap(suggestion)
        XCTAssertEqual(unwrapped.name, "Nutella")
        XCTAssertEqual(unwrapped.quantity, 37, accuracy: 0.001)
        XCTAssertEqual(unwrapped.unit, "g")
    }

    func testAPIClientThrowsOnBadResponse() async throws {
        URLProtocolStub.handler = { request in
            let data = Data()
            return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, data)
        }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: config)
        let client = try APIClient(baseURLString: "https://example.com", session: session)

        do {
            _ = try await client.generateRecipes(
                RecipeGenerateRequest(
                    macroGoal: MacroBreakdown(proteinG: 10, carbsG: 10, fatG: 10, calories: 200),
                    dietFilters: [],
                    pantrySnapshot: [],
                    mealSlot: "lunch",
                    excludedIngredients: []
                )
            )
            XCTFail("Expected bad response error")
        } catch APIClientError.badResponse {
            // expected
        }
    }

    @MainActor
    func testShoppingUncheckRequiresUntouchedPantryState() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 100,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )
        context.insert(rice)
        try context.save()

        let shoppingItem = ShoppingListItem(
            ingredientKey: "rice|g",
            displayName: "Rice",
            missingQtyBaseUnit: 50,
            baseUnit: "g",
            displayQty: "50 g",
            checked: false
        )

        viewModel.applyShoppingCheckoff(
            item: shoppingItem,
            checked: true,
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(rice.quantityBaseUnit, 150, accuracy: 0.001)

        rice.quantityBaseUnit -= 10
        rice.updatedAt = .now
        try context.save()

        viewModel.applyShoppingCheckoff(
            item: ShoppingListItem(
                ingredientKey: "rice|g",
                displayName: "Rice",
                missingQtyBaseUnit: 50,
                baseUnit: "g",
                displayQty: "Purchased",
                checked: true
            ),
            checked: false,
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(rice.quantityBaseUnit, 140, accuracy: 0.001)
        XCTAssertEqual(fetchPurchaseEvents(from: context).count, 1)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    @MainActor
    func testCookWithShortageMarksNegativeInventoryAsConsumed() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let meal = PlannedMeal(
            slot: .dinner,
            recipe: Recipe(
                id: "test-r1",
                title: "Test Rice",
                mealSlot: .dinner,
                baseServings: 1,
                ingredients: [
                    RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g"),
                ],
                macrosPerServing: .zero,
                instructions: ["Cook"],
                dietTags: []
            ),
            servingMultiplier: 1
        )

        let shortageResult = viewModel.cook(
            meal: meal,
            pantryItems: [],
            allowNegativeInventory: true,
            settings: nil,
            modelContext: context
        )

        XCTAssertTrue(shortageResult.isEmpty)
        let pantry = try context.fetch(FetchDescriptor<PantryItem>())
        let created = try XCTUnwrap(pantry.first(where: { $0.canonicalName == "rice" }))
        XCTAssertEqual(created.quantityBaseUnit, -100, accuracy: 0.001)
        XCTAssertEqual(created.wasteStatusEnum, .consumed)
    }

    @MainActor
    func testBootstrapSeedsDefaultsWhenMissing() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        viewModel.bootstrap(modelContext: context, pantryItems: [], settings: [])

        let settings = try context.fetch(FetchDescriptor<AppSettings>())
        let goals = try context.fetch(FetchDescriptor<MacroGoal>())
        XCTAssertEqual(settings.count, 1)
        XCTAssertEqual(goals.count, 1)
    }

    @MainActor
    func testBootstrapLoadsPersistedWeekPlanAndShopping() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let appSettings = AppSettings(hasCompletedOnboarding: true, unitPreference: .metric)
        context.insert(appSettings)
        context.insert(MacroGoal())

        let recipe = Recipe(
            id: "persisted-r1",
            title: "Rice Bowl",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 120, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 10, carbsG: 30, fatG: 2, calories: 180),
            instructions: ["Cook rice"],
            dietTags: []
        )
        let week = MealPlanWeek(
            weekStartDate: .now,
            days: [MealPlanDay(date: .now, meals: [PlannedMeal(slot: .lunch, recipe: recipe, servingMultiplier: 1)])]
        )
        let data = try JSONEncoder().encode(week)
        let payload = try XCTUnwrap(String(data: data, encoding: .utf8))
        context.insert(MealPlanWeekRecord(weekStartDate: week.weekStartDate, jsonPayload: payload))
        try context.save()

        viewModel.bootstrap(modelContext: context, pantryItems: [], settings: [appSettings])

        XCTAssertEqual(viewModel.weeklyPlan?.days.count, 1)
        XCTAssertEqual(viewModel.shoppingList.count, 1)
        XCTAssertEqual(viewModel.shoppingList.first?.ingredientKey, "rice|g")
    }

    @MainActor
    func testRefreshShoppingListRetainsPurchasedItemsWhenMissingBecomesZero() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )
        context.insert(rice)

        let week = MealPlanWeek(
            weekStartDate: .now,
            days: [
                MealPlanDay(
                    date: .now,
                    meals: [
                        PlannedMeal(
                            slot: .lunch,
                            recipe: Recipe(
                                id: "rice-meal",
                                title: "Rice Meal",
                                mealSlot: .lunch,
                                baseServings: 1,
                                ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g")],
                                macrosPerServing: .zero,
                                instructions: [],
                                dietTags: []
                            ),
                            servingMultiplier: 1
                        )
                    ]
                )
            ]
        )
        viewModel.weeklyPlan = week
        viewModel.refreshShoppingList(pantryItems: [rice], settings: nil)
        let firstItem = try XCTUnwrap(viewModel.shoppingList.first)

        viewModel.applyShoppingCheckoff(
            item: firstItem,
            checked: true,
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )

        let retained = try XCTUnwrap(viewModel.shoppingList.first(where: { $0.ingredientKey == "rice|g" }))
        XCTAssertTrue(retained.checked)
        XCTAssertEqual(retained.displayQty, "Purchased")
        XCTAssertEqual(retained.missingQtyBaseUnit, 0, accuracy: 0.001)
    }

    @MainActor
    func testFinishShopAddsSelectedItemsToPantryAndClearsListEntries() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )
        context.insert(rice)
        try context.save()

        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [
                MealPlanDay(
                    date: .now,
                    meals: [
                        PlannedMeal(
                            slot: .lunch,
                            recipe: Recipe(
                                id: "finish-shop-r1",
                                title: "Rice Meal",
                                mealSlot: .lunch,
                                baseServings: 1,
                                ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 120, baseUnit: "g")],
                                macrosPerServing: .zero,
                                instructions: [],
                                dietTags: []
                            ),
                            servingMultiplier: 1
                        )
                    ]
                )
            ]
        )

        viewModel.refreshShoppingList(pantryItems: [rice], settings: nil)
        let missingItem = try XCTUnwrap(viewModel.shoppingList.first(where: { $0.ingredientKey == "rice|g" }))
        XCTAssertEqual(missingItem.missingQtyBaseUnit, 120, accuracy: 0.001)

        viewModel.setShoppingItemStaged(missingItem.ingredientKey, staged: true)
        XCTAssertTrue(viewModel.isShoppingItemStaged("rice|g"))

        viewModel.finishShop(
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(rice.quantityBaseUnit, 120, accuracy: 0.001)
        XCTAssertFalse(viewModel.isShoppingItemStaged("rice|g"))
        XCTAssertTrue(viewModel.shoppingList.isEmpty)
        XCTAssertEqual(fetchPurchaseEvents(from: context).count, 1)
    }

    @MainActor
    func testAddDepletedPantryItemToShoppingListCreatesManualEntryWithoutPlan() throws {
        UserDefaults.standard.removeObject(forKey: AppViewModel.manualShoppingItemsStorageKey)
        defer {
            UserDefaults.standard.removeObject(forKey: AppViewModel.manualShoppingItemsStorageKey)
        }

        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let oats = PantryItem(
            name: "Oats",
            canonicalName: "oats",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .shoppingCheckoff,
            wasteStatus: .consumed
        )
        context.insert(oats)
        try context.save()

        viewModel.refreshShoppingList(pantryItems: [oats], settings: nil)
        XCTAssertTrue(viewModel.shoppingList.isEmpty)

        viewModel.addDepletedPantryItemToShoppingList(
            pantryItem: oats,
            pantryItems: [oats],
            settings: nil
        )

        let added = try XCTUnwrap(viewModel.shoppingList.first(where: { $0.ingredientKey == "oats|g" }))
        XCTAssertEqual(added.displayName, "Oats")
        XCTAssertEqual(added.category, "Grains")
        XCTAssertEqual(added.missingQtyBaseUnit, 500, accuracy: 0.001)
    }

    @MainActor
    func testFinishShopClearsManualShoppingEntryAfterPurchase() throws {
        UserDefaults.standard.removeObject(forKey: AppViewModel.manualShoppingItemsStorageKey)
        defer {
            UserDefaults.standard.removeObject(forKey: AppViewModel.manualShoppingItemsStorageKey)
        }

        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let oats = PantryItem(
            name: "Oats",
            canonicalName: "oats",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .shoppingCheckoff,
            wasteStatus: .consumed
        )
        context.insert(oats)
        try context.save()

        viewModel.addDepletedPantryItemToShoppingList(
            pantryItem: oats,
            pantryItems: [oats],
            settings: nil
        )
        let manualItem = try XCTUnwrap(viewModel.shoppingList.first(where: { $0.ingredientKey == "oats|g" }))
        viewModel.setShoppingItemStaged(manualItem.ingredientKey, staged: true)

        viewModel.finishShop(
            pantryItems: [oats],
            settings: nil,
            modelContext: context
        )

        let pantryAfterFinish = try context.fetch(FetchDescriptor<PantryItem>())
        let replenishedOats = try XCTUnwrap(
            pantryAfterFinish.first(where: {
                $0.canonicalName == "oats" &&
                $0.baseUnit == "g" &&
                $0.wasteStatusEnum == .active
            })
        )
        XCTAssertEqual(replenishedOats.quantityBaseUnit, 500, accuracy: 0.001)
        XCTAssertFalse(viewModel.isShoppingItemStaged("oats|g"))
        XCTAssertTrue(viewModel.shoppingList.isEmpty)
        XCTAssertEqual(fetchPurchaseEvents(from: context).count, 1)
    }

    @MainActor
    func testAddAllMissingItemsToShoppingListStagesMissingPlanEntries() {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )

        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [
                MealPlanDay(
                    date: .now,
                    meals: [
                        PlannedMeal(
                            slot: .lunch,
                            recipe: Recipe(
                                id: "stage-all-r1",
                                title: "Rice Bowl",
                                mealSlot: .lunch,
                                baseServings: 1,
                                ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 120, baseUnit: "g")],
                                macrosPerServing: .zero,
                                instructions: [],
                                dietTags: []
                            ),
                            servingMultiplier: 1
                        )
                    ]
                )
            ]
        )

        viewModel.refreshShoppingList(pantryItems: [rice], settings: nil)
        XCTAssertTrue(viewModel.stagedShoppingSelections.isEmpty)

        let stagedCount = viewModel.addAllMissingItemsToShoppingList(pantryItems: [rice], settings: nil)
        XCTAssertEqual(stagedCount, 1)
        XCTAssertTrue(viewModel.isShoppingItemStaged("rice|g"))
    }

    @MainActor
    func testManualShoppingEntryPersistsAcrossViewModelRestart() throws {
        UserDefaults.standard.removeObject(forKey: AppViewModel.manualShoppingItemsStorageKey)
        defer {
            UserDefaults.standard.removeObject(forKey: AppViewModel.manualShoppingItemsStorageKey)
        }

        let context = try makeInMemoryContext()
        let initialViewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let oats = PantryItem(
            name: "Oats",
            canonicalName: "oats",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .shoppingCheckoff,
            wasteStatus: .consumed
        )
        context.insert(oats)
        try context.save()

        initialViewModel.addDepletedPantryItemToShoppingList(
            pantryItem: oats,
            pantryItems: [oats],
            settings: nil
        )
        XCTAssertEqual(initialViewModel.shoppingList.first?.ingredientKey, "oats|g")

        let restartedViewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        restartedViewModel.refreshShoppingList(pantryItems: [oats], settings: nil)

        let persisted = try XCTUnwrap(restartedViewModel.shoppingList.first(where: { $0.ingredientKey == "oats|g" }))
        XCTAssertEqual(persisted.missingQtyBaseUnit, 500, accuracy: 0.001)
        XCTAssertEqual(persisted.displayName, "Oats")
    }

    @MainActor
    func testApplyShoppingUncheckReversesWhenUntouched() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 100,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )
        context.insert(rice)
        try context.save()

        let shoppingItem = ShoppingListItem(
            ingredientKey: "rice|g",
            displayName: "Rice",
            missingQtyBaseUnit: 50,
            baseUnit: "g",
            displayQty: "50 g",
            checked: false
        )

        viewModel.applyShoppingCheckoff(
            item: shoppingItem,
            checked: true,
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )
        XCTAssertEqual(rice.quantityBaseUnit, 150, accuracy: 0.001)

        viewModel.applyShoppingCheckoff(
            item: ShoppingListItem(
                ingredientKey: "rice|g",
                displayName: "Rice",
                missingQtyBaseUnit: 50,
                baseUnit: "g",
                displayQty: "Purchased",
                checked: true
            ),
            checked: false,
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(rice.quantityBaseUnit, 100, accuracy: 0.001)
        XCTAssertEqual(fetchPurchaseEvents(from: context).count, 0)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testCookReturnsShortageWhenNegativeInventoryDisabled() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let pantry = [
            PantryItem(
                name: "Rice",
                canonicalName: "rice",
                quantityBaseUnit: 25,
                baseUnit: "g",
                displayUnitPreference: .us,
                estimatedShelfLifeDays: 180,
                source: .manual
            )
        ]

        let meal = PlannedMeal(
            slot: .lunch,
            recipe: Recipe(
                id: "shortage-r1",
                title: "Needs Rice",
                mealSlot: .lunch,
                baseServings: 1,
                ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g")],
                macrosPerServing: .zero,
                instructions: [],
                dietTags: []
            ),
            servingMultiplier: 1
        )

        let shortage = viewModel.cook(
            meal: meal,
            pantryItems: pantry,
            allowNegativeInventory: false,
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(shortage["rice|g"] ?? 0, 75, accuracy: 0.001)
        XCTAssertEqual(pantry[0].quantityBaseUnit, 25, accuracy: 0.001)
    }

    @MainActor
    func testUpdateServingMultiplierAndSwapMeal() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let first = MockRecipeFactory.fallbackRecipes(for: .lunch)[0]
        let second = Recipe(
            id: "swap-r2",
            title: "Swap Target",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: first.ingredients,
            macrosPerServing: first.macrosPerServing,
            instructions: first.instructions,
            dietTags: first.dietTags
        )

        let dayID = UUID()
        let mealID = UUID()
        viewModel.recipesBySlot = [.lunch: [first, second]]
        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [MealPlanDay(id: dayID, date: .now, meals: [PlannedMeal(id: mealID, slot: .lunch, recipe: first, servingMultiplier: 1)])]
        )

        viewModel.updateServingMultiplier(
            dayID: dayID,
            mealID: mealID,
            multiplier: 2.5,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )
        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.servingMultiplier ?? 0, 2.5, accuracy: 0.001)

        viewModel.swapMeal(
            dayID: dayID,
            slot: .lunch,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )
        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.recipe.id, second.id)
    }

    @MainActor
    func testAutoTuneDayToTargetAdjustsServingsCloserToGoal() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let goal = MacroGoal(proteinG: 100, carbsG: 120, fatG: 40, calories: 1200, tolerancePercent: 10)
        let recipe = Recipe(
            id: "autotune-r1",
            title: "Auto Tune Meal",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 120, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 50, carbsG: 60, fatG: 20, calories: 600),
            instructions: ["Cook"],
            dietTags: []
        )

        let dayID = UUID()
        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [MealPlanDay(id: dayID, date: .now, meals: [PlannedMeal(id: UUID(), slot: .lunch, recipe: recipe, servingMultiplier: 1.0)])]
        )

        viewModel.autoTuneDayToTarget(
            dayID: dayID,
            goal: goal,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )

        let tunedMeal = try XCTUnwrap(viewModel.weeklyPlan?.days.first?.meals.first)
        XCTAssertEqual(tunedMeal.servingMultiplier, 2.0, accuracy: 0.001)
        let eval = MacroEvaluator.evaluateDaily(total: viewModel.weeklyPlan?.days.first?.macroTotal ?? .zero, goal: goal)
        XCTAssertTrue(eval.allMatch)
    }

    @MainActor
    func testAutoTuneDayToTargetShowsMessageWhenNoBetterCombinationExists() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let goal = MacroGoal(proteinG: 120, carbsG: 150, fatG: 40, calories: 1800, tolerancePercent: 10)
        let recipe = Recipe(
            id: "autotune-r2",
            title: "Zero Meal",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [],
            macrosPerServing: .zero,
            instructions: ["Skip"],
            dietTags: []
        )

        let dayID = UUID()
        let mealID = UUID()
        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [MealPlanDay(id: dayID, date: .now, meals: [PlannedMeal(id: mealID, slot: .lunch, recipe: recipe, servingMultiplier: 1.0)])]
        )

        viewModel.autoTuneDayToTarget(
            dayID: dayID,
            goal: goal,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.servingMultiplier ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(viewModel.errorMessage, "No better serving combination found. Try swapping one meal.")
    }

    @MainActor
    func testLogWasteLossMarksItemAsWastedAndPersistsLog() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let milk = PantryItem(
            name: "Milk",
            canonicalName: "milk",
            quantityBaseUnit: 1,
            baseUnit: "count",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 7,
            source: .manual
        )
        context.insert(milk)
        try context.save()

        viewModel.logWasteLoss(pantryItem: milk, amountBaseUnit: 2, reason: "spoiled", modelContext: context)

        XCTAssertEqual(milk.wasteStatusEnum, .wasted)
        let logs = try context.fetch(FetchDescriptor<WasteLogEntry>())
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs.first?.reason, "spoiled")
    }

    @MainActor
    func testLoadRecipesUsesAPIResponse() async throws {
        let apiRecipe = Recipe(
            id: "api-r1",
            title: "API Lunch",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 45, carbsG: 15, fatG: 10, calories: 360),
            instructions: ["Cook"],
            dietTags: ["high-protein"]
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/recipes/generate")
            let data = try JSONEncoder().encode(RecipeGenerateResponse(recipes: [apiRecipe]))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        await viewModel.loadRecipes(for: .lunch, pantryItems: [], goal: MacroGoal(), settings: nil)

        let loaded = viewModel.recipesBySlot[.lunch] ?? []
        XCTAssertTrue(loaded.contains(where: { $0.id == "api-r1" }))
    }

    @MainActor
    func testLoadRecipesSortsByMacroClosenessToTarget() async throws {
        let farRecipe = Recipe(
            id: "api-far",
            title: "Far Match",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 180, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 10, carbsG: 95, fatG: 4, calories: 520),
            instructions: ["Cook"],
            dietTags: ["high-protein"]
        )
        let closeRecipe = Recipe(
            id: "api-close",
            title: "Close Match",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 43, carbsG: 50, fatG: 17, calories: 620),
            instructions: ["Cook"],
            dietTags: ["high-protein"]
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/recipes/generate")
            let data = try JSONEncoder().encode(RecipeGenerateResponse(recipes: [farRecipe, closeRecipe]))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        await viewModel.loadRecipes(for: .lunch, pantryItems: [], goal: MacroGoal(), settings: nil)

        let loaded = try XCTUnwrap(viewModel.recipesBySlot[.lunch])
        XCTAssertEqual(loaded.first?.id, "api-close")
    }

    @MainActor
    func testLoadRecipesUsesLikedIngredientBiasWhenMacroDistanceIsSimilar() async throws {
        let neutralRecipe = Recipe(
            id: "api-neutral",
            title: "Neutral Bowl",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 43, carbsG: 50, fatG: 17, calories: 620),
            instructions: ["Cook"],
            dietTags: ["high-protein"]
        )
        let likedRecipe = Recipe(
            id: "api-liked",
            title: "Liked Bowl",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Salmon", canonicalName: "salmon", quantityBaseUnit: 170, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 43, carbsG: 50, fatG: 17, calories: 620),
            instructions: ["Cook"],
            dietTags: ["high-protein"]
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/recipes/generate")
            let data = try JSONEncoder().encode(RecipeGenerateResponse(recipes: [neutralRecipe, likedRecipe]))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        let settings = AppSettings(
            hasCompletedOnboarding: true,
            likedIngredients: ["salmon"]
        )

        await viewModel.loadRecipes(for: .lunch, pantryItems: [], goal: MacroGoal(), settings: settings)

        let loaded = try XCTUnwrap(viewModel.recipesBySlot[.lunch])
        XCTAssertEqual(loaded.first?.id, "api-liked")
    }

    @MainActor
    func testLoadRecipesTopsUpForSwapAlternativesWhenAPIHasTooFew() async throws {
        let apiRecipe = Recipe(
            id: "api-r1",
            title: "API Lunch",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g")],
            macrosPerServing: MacroBreakdown(proteinG: 45, carbsG: 15, fatG: 10, calories: 360),
            instructions: ["Cook"],
            dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/recipes/generate")
            let data = try JSONEncoder().encode(RecipeGenerateResponse(recipes: [apiRecipe]))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        await viewModel.loadRecipes(for: .lunch, pantryItems: [], goal: MacroGoal(), settings: nil)

        let loaded = viewModel.recipesBySlot[.lunch] ?? []
        XCTAssertGreaterThanOrEqual(loaded.count, AppViewModel.minimumGeneratedRecipesPerSlot)

        let meal = PlannedMeal(slot: .lunch, recipe: loaded[0], servingMultiplier: 1)
        let alternates = viewModel.alternateRecipes(for: meal)
        XCTAssertGreaterThanOrEqual(alternates.count, AppViewModel.minimumSwapAlternatives)
    }

    @MainActor
    func testLoadRecipesFallsBackWhenAPIReturnsEmpty() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/recipes/generate")
            let data = try JSONEncoder().encode(RecipeGenerateResponse(recipes: []))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        await viewModel.loadRecipes(for: .lunch, pantryItems: [], goal: MacroGoal(), settings: nil)

        XCTAssertEqual(viewModel.recipesBySlot[.lunch]?.first?.mealSlot, .lunch)
        XCTAssertFalse(viewModel.recipesBySlot[.lunch]?.isEmpty ?? true)
    }

    @MainActor
    func testGenerateWeekPlanUsesAPIResponseAndPersists() async throws {
        let context = try makeInMemoryContext()
        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        viewModel.recipesBySlot = [.lunch: MockRecipeFactory.fallbackRecipes(for: .lunch)]

        let apiRecipe = MockRecipeFactory.fallbackRecipes(for: .lunch)[0]
        let payload = WeeklyPlanResponse(
            week: WeeklyPlanPayload(
                weekStartDate: "2026-02-16",
                days: [
                    WeeklyPlanDayPayload(
                        id: UUID().uuidString,
                        date: "2026-02-16",
                        meals: [
                            WeeklyPlannedMealPayload(
                                id: UUID().uuidString,
                                slot: "lunch",
                                recipe: apiRecipe,
                                servingMultiplier: 1.5
                            )
                        ]
                    )
                ]
            ),
            shoppingList: []
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/plan/weekly")
            let data = try JSONEncoder().encode(payload)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        await viewModel.generateWeekPlan(
            startDate: .now,
            mealSlots: [.lunch],
            pantryItems: [],
            goal: MacroGoal(),
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(viewModel.weeklyPlan?.days.count, 1)
        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.servingMultiplier ?? 0, 1.5, accuracy: 0.001)
        XCTAssertEqual((try? context.fetch(FetchDescriptor<MealPlanWeekRecord>()).count) ?? 0, 1)
    }

    @MainActor
    func testParseReceiptUsesAPIWhenAvailable() async throws {
        let context = try makeInMemoryContext()
        _ = context
        let ocr = MockOCRService(lines: ["2 lb chicken breast"])
        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, ocrService: ocr, useDefaultAPIClient: false)

        let response = ReceiptNormalizeResponse(
            items: [
                ReceiptNormalizeResponse.ParsedLine(
                    name: "Chicken Breast",
                    canonicalName: "chicken breast",
                    quantity: 2,
                    unit: "lb",
                    confidence: 0.95,
                    needsReview: false
                )
            ]
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/receipt/normalize")
            let data = try JSONEncoder().encode(response)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        await viewModel.parseReceipt(from: makeTestImage())

        XCTAssertEqual(viewModel.receiptCandidates.count, 1)
        XCTAssertEqual(viewModel.receiptCandidates.first?.canonicalName, "chicken breast")
        XCTAssertFalse(viewModel.receiptCandidates.first?.needsReview ?? true)
    }

    @MainActor
    func testParseReceiptFailureSetsErrorMessage() async {
        let viewModel = AppViewModel(
            apiClient: nil,
            ocrService: ThrowingOCRService(error: ReceiptOCRServiceError.noTextFound),
            useDefaultAPIClient: false
        )

        await viewModel.parseReceipt(from: makeTestImage())
        XCTAssertNotNil(viewModel.errorMessage)
    }

    @MainActor
    func testEstimateShelfLifeUsesAPIAndFallback() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/shelf-life/estimate")
            let data = try JSONEncoder().encode(ShelfLifeEstimateResponse(estimatedShelfLifeDays: 11, confidence: 0.8))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let apiViewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        let apiValue = await apiViewModel.estimateShelfLifeDays(ingredientName: "milk", storageContext: .fridge)
        XCTAssertEqual(apiValue, 11)

        let fallbackViewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let fallbackValue = await fallbackViewModel.estimateShelfLifeDays(ingredientName: "unknown ingredient", storageContext: .pantry)
        XCTAssertEqual(fallbackValue, 14)
    }

    @MainActor
    func testEstimateAndLogFoodIntakeUsesFallbackWhenAPIUnavailable() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        await viewModel.estimateAndLogFoodIntake(
            description: "I ate chicken and rice for lunch",
            imageData: nil,
            modelContext: context,
            settings: nil
        )

        let logs = try context.fetch(FetchDescriptor<FoodIntakeLog>())
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs[0].source, "text_only")
        XCTAssertGreaterThan(logs[0].calories, 0)
        XCTAssertGreaterThan(logs[0].confidence, 0)
    }

    @MainActor
    func testEstimateAndLogFoodIntakeFallbackHandlesEggBagelAndTurkeyRashers() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        await viewModel.estimateAndLogFoodIntake(
            description: "scrambled eggs, a bagel and 3 turkey rashers",
            imageData: nil,
            modelContext: context,
            settings: nil
        )

        let logs = try context.fetch(FetchDescriptor<FoodIntakeLog>())
        XCTAssertEqual(logs.count, 1)

        let log = try XCTUnwrap(logs.first)
        XCTAssertGreaterThan(log.proteinG, 25)
        XCTAssertGreaterThan(log.carbsG, 45)
        XCTAssertGreaterThan(log.fatG, 12)
        XCTAssertGreaterThan(log.calories, 430)
    }

    @MainActor
    func testEstimateAndLogFoodIntakeUsesAPIResponse() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/intake/estimate")
            let data = try JSONEncoder().encode(
                IntakeEstimateResponse(
                    title: "Salmon bowl",
                    macros: MacroBreakdown(proteinG: 38, carbsG: 42, fatG: 16, calories: 490),
                    confidence: 0.88,
                    notes: "Estimated from image and text."
                )
            )
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let context = try makeInMemoryContext()
        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        let imageData = Data("fake-image-data".utf8)

        await viewModel.estimateAndLogFoodIntake(
            description: "Salmon bowl",
            imageData: imageData,
            modelContext: context,
            settings: nil
        )

        let logs = try context.fetch(FetchDescriptor<FoodIntakeLog>())
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs[0].estimatedTitle, "Salmon bowl")
        XCTAssertEqual(logs[0].proteinG, 38, accuracy: 0.001)
        XCTAssertEqual(logs[0].source, "text_and_photo")
        XCTAssertNotNil(logs[0].photoJPEGData)
    }

    @MainActor
    func testEstimateAndLogFoodIntakeAPIFailureFallsBackWithoutBlockingError() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/intake/estimate")
            return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }

        let context = try makeInMemoryContext()
        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)

        await viewModel.estimateAndLogFoodIntake(
            description: "chicken and rice bowl",
            imageData: nil,
            modelContext: context,
            settings: nil
        )

        let logs = try context.fetch(FetchDescriptor<FoodIntakeLog>())
        XCTAssertEqual(logs.count, 1)
        XCTAssertGreaterThan(logs[0].calories, 0)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testRecommendMenuMealUsesFallbackWhenAPIUnavailable() async throws {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let goal = MacroGoal(proteinG: 140, carbsG: 180, fatG: 60, calories: 2100)
        let settings = AppSettings(
            hasCompletedOnboarding: true,
            unitPreference: .us,
            dietFilters: ["diabetic"],
            dislikedIngredients: [],
            includeSnack: false
        )

        let recommendation = await viewModel.recommendMenuMeal(
            menuText: "Burger\nGrilled chicken salad\nPasta",
            menuImageData: nil,
            goal: goal,
            consumedToday: MacroBreakdown(proteinG: 100, carbsG: 130, fatG: 44, calories: 1650),
            settings: settings
        )

        let resolved = try XCTUnwrap(recommendation)
        XCTAssertGreaterThan(resolved.fitScore, 0)
        XCTAssertFalse(resolved.recommendedMealName.isEmpty)
        XCTAssertEqual(resolved.remainingTarget.calories, 450, accuracy: 0.001)
        XCTAssertNotEqual(resolved.recommendedMealName.lowercased(), "pasta")
    }

    @MainActor
    func testRecommendMenuMealUsesAPIResponse() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/menu/recommend")
            let data = try JSONEncoder().encode(
                MenuRecommendResponse(
                    recommendedMealName: "Grilled Salmon Salad",
                    estimatedMacros: MacroBreakdown(proteinG: 36, carbsG: 16, fatG: 22, calories: 450),
                    fitScore: 0.86,
                    rationale: "Best fit for remaining macros.",
                    alternatives: ["Chicken Bowl", "Veggie Omelette"],
                    remainingTarget: MacroBreakdown(proteinG: 70, carbsG: 100, fatG: 35, calories: 1000),
                    remainingAfterRecommendation: MacroBreakdown(proteinG: 34, carbsG: 84, fatG: 13, calories: 550),
                    notes: "Used menu image and text context."
                )
            )
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)

        let recommendation = await viewModel.recommendMenuMeal(
            menuText: "Salmon salad",
            menuImageData: Data("fake-image".utf8),
            goal: MacroGoal(),
            consumedToday: .zero,
            settings: nil
        )

        let resolved = try XCTUnwrap(recommendation)
        XCTAssertEqual(resolved.recommendedMealName, "Grilled Salmon Salad")
        XCTAssertEqual(resolved.fitScore, 0.86, accuracy: 0.0001)
        XCTAssertEqual(resolved.alternatives.count, 2)
    }

    @MainActor
    func testUpdateFoodIntakeLogPersistsManualAdjustments() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let log = FoodIntakeLog(
            consumedAt: .now,
            entryText: "scrambled eggs and bagel",
            estimatedTitle: "Estimated meal intake",
            macros: MacroBreakdown(proteinG: 6, carbsG: 0, fatG: 5, calories: 70),
            confidence: 0.52,
            source: "text_only"
        )
        context.insert(log)
        try context.save()

        let updated = viewModel.updateFoodIntakeLog(
            log,
            estimatedTitle: "Breakfast plate",
            entryText: "2 eggs, bagel and turkey rashers",
            macros: MacroBreakdown(proteinG: 30, carbsG: 50, fatG: 17, calories: 515),
            modelContext: context
        )

        XCTAssertTrue(updated)
        XCTAssertEqual(log.estimatedTitle, "Breakfast plate")
        XCTAssertEqual(log.entryText, "2 eggs, bagel and turkey rashers")
        XCTAssertEqual(log.proteinG, 30, accuracy: 0.001)
        XCTAssertEqual(log.carbsG, 50, accuracy: 0.001)
        XCTAssertEqual(log.fatG, 17, accuracy: 0.001)
        XCTAssertEqual(log.calories, 515, accuracy: 0.001)
    }

    @MainActor
    func testCreateSavedMealFallbackPersistsAndCalculatesMacros() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let savedMeal = await viewModel.createSavedMeal(
            name: "My Chicken Bowl",
            slot: .lunch,
            ingredients: [
                SavedMealIngredientInput(name: "Chicken Breast", quantity: 200, unit: "g"),
                SavedMealIngredientInput(name: "Rice", quantity: 150, unit: "g"),
            ],
            modelContext: context
        )

        let persisted = try context.fetch(FetchDescriptor<UserSavedMeal>())
        XCTAssertEqual(persisted.count, 1)
        XCTAssertNotNil(savedMeal)
        XCTAssertGreaterThan(savedMeal?.calories ?? 0, 0)
        XCTAssertEqual(savedMeal?.mealSlotEnum, .lunch)
        XCTAssertEqual(savedMeal?.asRecipe.mealSlot, .lunch)
    }

    @MainActor
    func testEstimateSavedMealComputationUsesNutritionAPI() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/nutrition/lookup")
            let response = NutritionLookupResponse(
                matches: [
                    NutritionLookupResponse.IngredientMatch(
                        inputName: "Rice",
                        canonicalName: "rice",
                        quantityBaseUnit: 100,
                        baseUnit: "g",
                        macros: MacroBreakdown(proteinG: 2.7, carbsG: 28, fatG: 0.3, calories: 130)
                    )
                ]
            )
            let data = try JSONEncoder().encode(response)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)

        let computation = await viewModel.estimateSavedMealComputation(
            ingredients: [SavedMealIngredientInput(name: "Rice", quantity: 100, unit: "g")]
        )

        let unwrapped = try XCTUnwrap(computation)
        XCTAssertEqual(unwrapped.normalizedIngredients.first?.canonicalName, "rice")
        XCTAssertEqual(unwrapped.macros.calories, 130, accuracy: 0.001)
    }

    @MainActor
    func testSaveRecipeToLibraryPersistsGeneratedRecipeDetails() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let recipe = try XCTUnwrap(MockRecipeFactory.fallbackRecipes(for: .lunch).first)

        let result = viewModel.saveRecipeToLibrary(recipe: recipe, modelContext: context)
        XCTAssertEqual(result, .saved)

        let savedMeals = try context.fetch(FetchDescriptor<UserSavedMeal>())
        XCTAssertEqual(savedMeals.count, 1)
        XCTAssertEqual(savedMeals[0].sourceRecipeID, recipe.id)
        XCTAssertEqual(savedMeals[0].savedInstructions, recipe.instructions)
        XCTAssertEqual(savedMeals[0].savedDietTags, recipe.dietTags)
        XCTAssertEqual(savedMeals[0].asRecipe.title, recipe.title)
    }

    @MainActor
    func testSaveRecipeToLibraryRejectsDuplicateRecipeID() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let recipe = try XCTUnwrap(MockRecipeFactory.fallbackRecipes(for: .dinner).first)

        XCTAssertEqual(viewModel.saveRecipeToLibrary(recipe: recipe, modelContext: context), .saved)
        XCTAssertEqual(viewModel.saveRecipeToLibrary(recipe: recipe, modelContext: context), .alreadySaved)

        let savedMeals = try context.fetch(FetchDescriptor<UserSavedMeal>())
        XCTAssertEqual(savedMeals.count, 1)
    }

    @MainActor
    func testUpdateSavedMealRecomputesAndPersistsFields() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let created = await viewModel.createSavedMeal(
            name: "Starter Meal",
            slot: .lunch,
            ingredients: [SavedMealIngredientInput(name: "Rice", quantity: 120, unit: "g")],
            modelContext: context
        )
        let meal = try XCTUnwrap(created)

        let updated = await viewModel.updateSavedMeal(
            meal,
            name: "Updated Meal",
            slot: .dinner,
            ingredients: [SavedMealIngredientInput(name: "Banana", quantity: 1, unit: "count")],
            modelContext: context
        )
        XCTAssertTrue(updated)

        let persisted = try context.fetch(FetchDescriptor<UserSavedMeal>())
        let updatedMeal = try XCTUnwrap(persisted.first)
        XCTAssertEqual(updatedMeal.name, "Updated Meal")
        XCTAssertEqual(updatedMeal.mealSlotEnum, .dinner)
        XCTAssertEqual(updatedMeal.ingredients.count, 1)
        XCTAssertEqual(updatedMeal.ingredients[0].canonicalName, "banana")
        XCTAssertGreaterThan(updatedMeal.calories, 0)
    }

    func testMockRecipeFactoryReturnsRecipeForEachSlot() {
        for slot in MealSlot.allCases {
            let recipes = MockRecipeFactory.fallbackRecipes(for: slot)
            XCTAssertGreaterThanOrEqual(recipes.count, AppViewModel.minimumGeneratedRecipesPerSlot)
            XCTAssertTrue(recipes.allSatisfy { $0.mealSlot == slot })
        }
    }

    func testUnitConverterAdditionalConversions() {
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "kg").baseUnit, "g")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "l").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "tbsp").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "unknown").baseUnit, "count")

        let usMl = UnitConverter.fromBaseUnit(quantity: 500, baseUnit: "ml", preference: .us)
        let metricMl = UnitConverter.fromBaseUnit(quantity: 1500, baseUnit: "ml", preference: .metric)
        XCTAssertTrue(usMl.contains("cup") || usMl.contains("ml"))
        XCTAssertTrue(metricMl.contains("l"))
    }

    func testAppSettingsUpdateHelpers() {
        let settings = AppSettings(
            hasCompletedOnboarding: false,
            unitPreference: .us,
            dietFilters: ["vegan"],
            dislikedIngredients: ["onion"],
            likedIngredients: ["salmon"],
            includeSnack: false
        )

        settings.updateDietFilters(["dairy-free", "gluten-free"])
        settings.updateDislikedIngredients(["peanut", "shellfish"])
        settings.updateLikedIngredients(["avocado", "chicken breast"])
        settings.updateUnitPreference(.metric)

        XCTAssertEqual(settings.dietFilters, ["dairy-free", "gluten-free"])
        XCTAssertEqual(settings.dislikedIngredients, ["peanut", "shellfish"])
        XCTAssertEqual(settings.likedIngredients, ["avocado", "chicken breast"])
        XCTAssertEqual(settings.unitPreferenceEnum, .metric)
    }

    func testPantryItemComputedProperties() {
        let addedAt = Calendar.current.date(byAdding: .day, value: -2, to: .now) ?? .now
        let pantryItem = PantryItem(
            name: "Milk",
            canonicalName: "milk",
            quantityBaseUnit: 1,
            baseUnit: "count",
            displayUnitPreference: .us,
            addedAt: addedAt,
            estimatedShelfLifeDays: 4,
            source: .manual
        )

        XCTAssertGreaterThanOrEqual(pantryItem.daysInKitchen, 1)
        XCTAssertGreaterThan(pantryItem.urgencyScore, 0)
        XCTAssertEqual(pantryItem.storageContextEnum, .pantry)
    }

    func testReceiptOCRServiceThrowsWhenImageHasNoCGImage() async {
        let service = ReceiptOCRService()

        do {
            _ = try await service.extractLines(from: UIImage())
            XCTFail("Expected noTextFound")
        } catch ReceiptOCRServiceError.noTextFound {
            // expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testNoopAppCheckTokenProviderReturnsNil() async {
        let provider = NoopAppCheckTokenProvider()
        let token = await provider.currentToken()
        XCTAssertNil(token)
    }

    #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
    func testFirebaseAppCheckProviderReturnsNilWhenFirebaseNotConfigured() async {
        let provider = FirebaseAppCheckTokenProvider()
        let token = await provider.currentToken()
        XCTAssertNil(token)
    }
    #endif

    func testFirebaseBootstrapNoCrashWhenConfigMissing() {
        FirebaseBootstrap.configureIfAvailable()
    }

    func testReceiptOCRServiceReturnsRecognizedLines() async throws {
        let service = ReceiptOCRService(recognizer: StubReceiptTextRecognizer(result: .success(["Milk 2", "Eggs 12"])))
        let lines = try await service.extractLines(from: makeTestImage())
        XCTAssertEqual(lines, ["Milk 2", "Eggs 12"])
    }

    func testReceiptOCRServiceThrowsWhenRecognizerReturnsNoLines() async {
        let service = ReceiptOCRService(recognizer: StubReceiptTextRecognizer(result: .success([])))

        do {
            _ = try await service.extractLines(from: makeTestImage())
            XCTFail("Expected noTextFound")
        } catch ReceiptOCRServiceError.noTextFound {
            // expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testReceiptOCRServicePropagatesRecognizerError() async {
        let expected = URLError(.cannotDecodeContentData)
        let service = ReceiptOCRService(recognizer: StubReceiptTextRecognizer(result: .failure(expected)))

        do {
            _ = try await service.extractLines(from: makeTestImage())
            XCTFail("Expected recognizer error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, expected.code)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testApplyShoppingCheckoffSkipsInvalidIngredientKey() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let initialEvents = fetchPurchaseEvents(from: context).count

        viewModel.applyShoppingCheckoff(
            item: ShoppingListItem(
                ingredientKey: "invalid-key",
                displayName: "Invalid",
                missingQtyBaseUnit: 1,
                baseUnit: "count",
                displayQty: "1 count",
                checked: false
            ),
            checked: true,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(fetchPurchaseEvents(from: context).count, initialEvents)
    }

    @MainActor
    func testApplyShoppingUncheckWithoutEventShowsError() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        viewModel.applyShoppingCheckoff(
            item: ShoppingListItem(
                ingredientKey: "rice|g",
                displayName: "Rice",
                missingQtyBaseUnit: 100,
                baseUnit: "g",
                displayQty: "Purchased",
                checked: true
            ),
            checked: false,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(viewModel.errorMessage, "Unable to auto-reverse this item because it was modified earlier.")
    }

    @MainActor
    func testParseReceiptFallbackNoMatches() async {
        let viewModel = AppViewModel(
            apiClient: nil,
            ocrService: MockOCRService(lines: ["BANANAS", "RANDOM LINE"]),
            useDefaultAPIClient: false
        )

        await viewModel.parseReceipt(from: makeTestImage())
        XCTAssertTrue(viewModel.receiptCandidates.isEmpty)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testConfirmReceiptItemsSkipsUnselectedCandidates() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        viewModel.receiptCandidates = [
            EditableReceiptCandidate(
                name: "Milk",
                canonicalName: "milk",
                quantity: 1,
                unit: "count",
                confidence: 0.9,
                needsReview: false,
                selected: true
            ),
            EditableReceiptCandidate(
                name: "Banana",
                canonicalName: "banana",
                quantity: 3,
                unit: "count",
                confidence: 0.9,
                needsReview: false,
                selected: false
            ),
        ]

        viewModel.confirmReceiptItems(pantryItems: [], settings: nil, modelContext: context)
        let pantry = try context.fetch(FetchDescriptor<PantryItem>())
        XCTAssertEqual(pantry.count, 1)
        XCTAssertEqual(pantry.first?.canonicalName, "milk")
    }

    @MainActor
    func testCookConsumesPantryItemWhenStockIsSufficient() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 100,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 120,
            source: .manual
        )
        context.insert(rice)
        try context.save()

        let meal = PlannedMeal(
            slot: .lunch,
            recipe: Recipe(
                id: "cook-hit",
                title: "Rice Bowl",
                mealSlot: .lunch,
                baseServings: 1,
                ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g")],
                macrosPerServing: .zero,
                instructions: [],
                dietTags: []
            ),
            servingMultiplier: 1
        )

        let shortage = viewModel.cook(
            meal: meal,
            pantryItems: [rice],
            allowNegativeInventory: false,
            settings: nil,
            modelContext: context
        )

        XCTAssertTrue(shortage.isEmpty)
        XCTAssertEqual(rice.quantityBaseUnit, 0, accuracy: 0.001)
        XCTAssertEqual(rice.wasteStatusEnum, .consumed)
    }

    @MainActor
    func testCookLogsConsumedMealMacros() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 300,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 120,
            source: .manual
        )
        context.insert(rice)
        try context.save()

        let meal = PlannedMeal(
            slot: .lunch,
            recipe: Recipe(
                id: "cook-log",
                title: "Chicken Rice Bowl",
                mealSlot: .lunch,
                baseServings: 1,
                ingredients: [RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g")],
                macrosPerServing: MacroBreakdown(proteinG: 25, carbsG: 45, fatG: 8, calories: 360),
                instructions: [],
                dietTags: []
            ),
            servingMultiplier: 2
        )

        let shortage = viewModel.cook(
            meal: meal,
            pantryItems: [rice],
            allowNegativeInventory: false,
            settings: nil,
            modelContext: context
        )

        XCTAssertTrue(shortage.isEmpty)

        let logs = try context.fetch(FetchDescriptor<FoodIntakeLog>())
        XCTAssertEqual(logs.count, 1)

        let log = try XCTUnwrap(logs.first)
        XCTAssertEqual(log.estimatedTitle, "Chicken Rice Bowl")
        XCTAssertEqual(log.source, "cooked_recipe")
        XCTAssertEqual(log.proteinG, 50, accuracy: 0.001)
        XCTAssertEqual(log.carbsG, 90, accuracy: 0.001)
        XCTAssertEqual(log.fatG, 16, accuracy: 0.001)
        XCTAssertEqual(log.calories, 720, accuracy: 0.001)
    }

    @MainActor
    func testLoadRecipesAPIFailureFallsBackWithoutBlockingError() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/recipes/generate")
            return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        await viewModel.loadRecipes(for: .dinner, pantryItems: [], goal: MacroGoal(), settings: nil)

        XCTAssertFalse(viewModel.recipesBySlot[.dinner]?.isEmpty ?? true)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testLoadRecipesAppliesCeliacAndDiabeticConstraints() async {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let settings = AppSettings(
            hasCompletedOnboarding: true,
            unitPreference: .us,
            dietFilters: ["celiac", "diabetic"],
            dislikedIngredients: [],
            includeSnack: false
        )

        await viewModel.loadRecipes(
            for: .dinner,
            pantryItems: [],
            goal: MacroGoal(),
            settings: settings
        )

        let recipes = viewModel.recipesBySlot[.dinner] ?? []
        XCTAssertFalse(recipes.isEmpty)
        XCTAssertTrue(recipes.allSatisfy { recipe in
            let tags = Set(recipe.dietTags.map { $0.lowercased() })
            let celiacSafe = tags.contains("gluten-free") || tags.contains("celiac-friendly") || tags.contains("celiac")
            let diabeticSafe = tags.contains("diabetic-friendly") || tags.contains("diabetic") || recipe.macrosPerServing.carbsG <= 45
            return celiacSafe && diabeticSafe
        })
    }

    @MainActor
    func testGenerateWeekPlanMapsDateFormatsAndFallbackSlot() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: try makeStubbedClient(), useDefaultAPIClient: false)
        viewModel.recipesBySlot = [.lunch: MockRecipeFactory.fallbackRecipes(for: .lunch)]

        let response = WeeklyPlanResponse(
            week: WeeklyPlanPayload(
                weekStartDate: "2026-02-16T10:10:10.123Z",
                days: [
                    WeeklyPlanDayPayload(
                        id: "not-a-uuid",
                        date: "2026-02-17T12:00:00Z",
                        meals: [
                            WeeklyPlannedMealPayload(
                                id: "also-not-uuid",
                                slot: "mystery-slot",
                                recipe: MockRecipeFactory.fallbackRecipes(for: .lunch)[0],
                                servingMultiplier: 1
                            )
                        ]
                    ),
                    WeeklyPlanDayPayload(
                        id: UUID().uuidString,
                        date: "not-a-date",
                        meals: [
                            WeeklyPlannedMealPayload(
                                id: UUID().uuidString,
                                slot: "lunch",
                                recipe: MockRecipeFactory.fallbackRecipes(for: .lunch)[0],
                                servingMultiplier: 1
                            )
                        ]
                    ),
                ]
            ),
            shoppingList: []
        )

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/plan/weekly")
            let data = try JSONEncoder().encode(response)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        await viewModel.generateWeekPlan(
            startDate: .now,
            mealSlots: [.lunch],
            pantryItems: [],
            goal: MacroGoal(),
            settings: nil,
            modelContext: context
        )

        let generatedWeek = try XCTUnwrap(viewModel.weeklyPlan)
        XCTAssertEqual(generatedWeek.days.count, 2)
        XCTAssertEqual(generatedWeek.days.first?.meals.first?.slot, .lunch)

        let fallbackDate = try XCTUnwrap(generatedWeek.days.last?.date)
        XCTAssertLessThan(abs(fallbackDate.timeIntervalSinceNow), 10)
    }

    @MainActor
    func testEstimateShelfLifeAPIFailureFallsBackWithoutBlockingError() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/shelf-life/estimate")
            return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }

        let client = try makeStubbedClient()
        let viewModel = AppViewModel(apiClient: client, useDefaultAPIClient: false)
        let value = await viewModel.estimateShelfLifeDays(ingredientName: "mystery", storageContext: .pantry)

        XCTAssertEqual(value, 14)
        XCTAssertNil(viewModel.errorMessage)
    }

    #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
    func testFirebaseAppCheckProviderUsesInjectedFactory() async {
        var requestCount = 0
        let provider = FirebaseAppCheckTokenProvider(
            hasConfiguredApp: { true },
            fetchToken: { completion in
                requestCount += 1
                completion("token-abc", nil)
            }
        )

        let token = await provider.currentToken()
        XCTAssertEqual(token, "token-abc")
        XCTAssertEqual(requestCount, 1)
    }

    func testFirebaseAppCheckProviderReturnsNilWhenFactoryErrors() async {
        var requestCount = 0
        let provider = FirebaseAppCheckTokenProvider(
            hasConfiguredApp: { true },
            fetchToken: { completion in
                requestCount += 1
                completion(nil, URLError(.badServerResponse))
            }
        )

        let token = await provider.currentToken()
        XCTAssertNil(token)
        XCTAssertEqual(requestCount, 1)
    }

    func testFirebaseBootstrapInjectionPaths() {
        var configureCount = 0
        var debugFactoryCount = 0

        FirebaseBootstrap.importFirebaseIfConfigured(
            hasGoogleServiceInfo: { true },
            useDebugProvider: { true },
            isFirebaseConfigured: { false },
            setDebugProviderFactory: { debugFactoryCount += 1 },
            configureFirebase: { configureCount += 1 }
        )

        XCTAssertEqual(debugFactoryCount, 1)
        XCTAssertEqual(configureCount, 1)
    }

    func testFirebaseBootstrapSkipsWithoutConfigOrWhenAlreadyConfigured() {
        var configureCount = 0
        var debugFactoryCount = 0

        FirebaseBootstrap.importFirebaseIfConfigured(
            hasGoogleServiceInfo: { false },
            useDebugProvider: { true },
            isFirebaseConfigured: { false },
            setDebugProviderFactory: { debugFactoryCount += 1 },
            configureFirebase: { configureCount += 1 }
        )

        FirebaseBootstrap.importFirebaseIfConfigured(
            hasGoogleServiceInfo: { true },
            useDebugProvider: { false },
            isFirebaseConfigured: { true },
            setDebugProviderFactory: { debugFactoryCount += 1 },
            configureFirebase: { configureCount += 1 }
        )

        XCTAssertEqual(debugFactoryCount, 0)
        XCTAssertEqual(configureCount, 0)
    }
    #endif

    func testUnitConverterBranchCoverage() {
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "g").baseUnit, "g")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "kg").quantity, 1000, accuracy: 0.001)
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "oz").baseUnit, "g")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "lb").baseUnit, "g")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "ml").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "l").quantity, 1000, accuracy: 0.001)
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "cup").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "tbsp").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "tsp").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "fl oz").baseUnit, "ml")
        XCTAssertEqual(UnitConverter.toBaseUnit(quantity: 1, from: "unknown").baseUnit, "count")

        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 20, baseUnit: "g", preference: .us).contains("g"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 100, baseUnit: "g", preference: .us).contains("oz"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 600, baseUnit: "g", preference: .us).contains("lb"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 1100, baseUnit: "g", preference: .metric).contains("kg"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 120, baseUnit: "ml", preference: .us).contains("ml"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 300, baseUnit: "ml", preference: .us).contains("cup"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 1300, baseUnit: "ml", preference: .metric).contains("l"))
        XCTAssertTrue(UnitConverter.fromBaseUnit(quantity: 3, baseUnit: "count", preference: .metric).contains("count"))
        XCTAssertEqual(UnitConverter.fromBaseUnit(quantity: 2.2, baseUnit: "pinch", preference: .us), "2.2 pinch")
        XCTAssertEqual(UnitConverter.format(2.0), "2")
        XCTAssertEqual(UnitConverter.format(2.25), "2.2")
    }

    func testWasteScorerBranchCoverage() {
        XCTAssertEqual(WasteScorer.urgencyScore(daysInKitchen: -2, estimatedShelfLifeDays: 10), 0, accuracy: 0.001)
        XCTAssertEqual(WasteScorer.urgencyScore(daysInKitchen: 5, estimatedShelfLifeDays: 0), 0, accuracy: 0.001)

        let recipe = Recipe(
            id: "waste-r1",
            title: "Rice and Milk",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [
                RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g"),
                RecipeIngredient(name: "Milk", canonicalName: "milk", quantityBaseUnit: 200, baseUnit: "ml"),
            ],
            macrosPerServing: .zero,
            instructions: [],
            dietTags: []
        )

        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 500,
            baseUnit: "g",
            displayUnitPreference: .us,
            addedAt: Calendar.current.date(byAdding: .day, value: -5, to: .now) ?? .now,
            estimatedShelfLifeDays: 10,
            source: .manual
        )
        let inactiveMilk = PantryItem(
            name: "Milk",
            canonicalName: "milk",
            quantityBaseUnit: 500,
            baseUnit: "ml",
            displayUnitPreference: .us,
            addedAt: Calendar.current.date(byAdding: .day, value: -5, to: .now) ?? .now,
            estimatedShelfLifeDays: 5,
            source: .manual,
            wasteStatus: .wasted
        )

        let score = WasteScorer.wasteReductionScore(for: recipe, pantryItems: [rice, inactiveMilk])
        XCTAssertEqual(score, 0.25, accuracy: 0.2)

        let emptyRecipe = Recipe(
            id: "waste-r2",
            title: "Empty",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [],
            macrosPerServing: .zero,
            instructions: [],
            dietTags: []
        )
        XCTAssertEqual(WasteScorer.wasteReductionScore(for: emptyRecipe, pantryItems: [rice]), 0, accuracy: 0.001)
    }

    func testPantryItemFallbackEnumsAndFutureDateClamp() {
        let futureDate = Calendar.current.date(byAdding: .day, value: 2, to: .now) ?? .now
        let item = PantryItem(
            name: "Test",
            canonicalName: "test",
            quantityBaseUnit: 1,
            baseUnit: "count",
            displayUnitPreference: .us,
            addedAt: futureDate,
            estimatedShelfLifeDays: 2,
            source: .manual
        )

        item.source = "unknown-source"
        item.wasteStatus = "unknown-status"
        item.displayUnitPreference = "unknown-pref"
        item.storageContext = "unknown-storage"

        XCTAssertEqual(item.sourceEnum, .manual)
        XCTAssertEqual(item.wasteStatusEnum, .active)
        XCTAssertEqual(item.displayUnitPreferenceEnum, .us)
        XCTAssertEqual(item.storageContextEnum, .pantry)
        XCTAssertEqual(item.daysInKitchen, 0)
    }

    func testAPIClientInvalidBaseURLThrows() {
        XCTAssertThrowsError(try APIClient(baseURLString: "")) { error in
            guard case APIClientError.invalidBaseURL = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    func testAPIClientOmitsAppCheckHeaderWithoutProvider() async throws {
        URLProtocolStub.handler = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "X-Firebase-AppCheck"))
            let data = try JSONEncoder().encode(ShelfLifeEstimateResponse(estimatedShelfLifeDays: 9, confidence: 0.8))
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        let client = try APIClient(baseURLString: "https://example.com", session: session, appCheckTokenProvider: nil)

        let response = try await client.estimateShelfLife(ShelfLifeEstimateRequest(ingredientName: "rice", storageContext: "pantry"))
        XCTAssertEqual(response.estimatedShelfLifeDays, 9)
    }

    @MainActor
    func testRefreshShoppingListWithoutPlanClearsList() {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        viewModel.shoppingList = [
            ShoppingListItem(
                ingredientKey: "rice|g",
                displayName: "Rice",
                missingQtyBaseUnit: 10,
                baseUnit: "g",
                displayQty: "10 g",
                checked: false
            )
        ]

        viewModel.refreshShoppingList(pantryItems: [], settings: nil)
        XCTAssertTrue(viewModel.shoppingList.isEmpty)
    }

    @MainActor
    func testEnsureRecipesOnlyLoadsMissingSlots() async {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let existing = Recipe(
            id: "existing-breakfast",
            title: "Existing Breakfast",
            mealSlot: .breakfast,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Oats", canonicalName: "oats", quantityBaseUnit: 80, baseUnit: "g")],
            macrosPerServing: .zero,
            instructions: [],
            dietTags: []
        )
        viewModel.recipesBySlot = [.breakfast: [existing]]

        await viewModel.ensureRecipes(
            mealSlots: [.breakfast, .dinner],
            pantryItems: [],
            goal: MacroGoal(),
            settings: nil
        )

        XCTAssertEqual(viewModel.recipesBySlot[.breakfast]?.first?.id, "existing-breakfast")
        XCTAssertFalse(viewModel.recipesBySlot[.dinner]?.isEmpty ?? true)
    }

    @MainActor
    func testRecipeForUrgentCookNowPrefersRecipeUsingUrgentItems() async {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        let urgentRecipe = Recipe(
            id: "urgent-chicken-bowl",
            title: "Urgent Chicken Bowl",
            mealSlot: .lunch,
            baseServings: 1,
            ingredients: [
                RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g"),
                RecipeIngredient(name: "Rice", canonicalName: "rice", quantityBaseUnit: 140, baseUnit: "g"),
            ],
            macrosPerServing: MacroBreakdown(proteinG: 45, carbsG: 40, fatG: 8, calories: 430),
            instructions: ["Cook and combine."],
            dietTags: []
        )
        let neutralRecipe = Recipe(
            id: "neutral-oats-bowl",
            title: "Neutral Oats Bowl",
            mealSlot: .breakfast,
            baseServings: 1,
            ingredients: [
                RecipeIngredient(name: "Oats", canonicalName: "oats", quantityBaseUnit: 90, baseUnit: "g"),
            ],
            macrosPerServing: MacroBreakdown(proteinG: 12, carbsG: 58, fatG: 7, calories: 330),
            instructions: ["Mix and serve."],
            dietTags: []
        )

        viewModel.recipesBySlot = [
            .breakfast: [neutralRecipe],
            .lunch: [urgentRecipe],
            .dinner: [neutralRecipe],
        ]

        let urgentPantryItem = PantryItem(
            name: "Chicken Breast",
            canonicalName: "chicken breast",
            quantityBaseUnit: 250,
            baseUnit: "g",
            displayUnitPreference: .us,
            addedAt: Calendar.current.date(byAdding: .day, value: -8, to: .now) ?? .now,
            estimatedShelfLifeDays: 9,
            source: .manual
        )

        let selected = await viewModel.recipeForUrgentCookNow(
            urgentPantryItems: [urgentPantryItem],
            pantryItems: [urgentPantryItem],
            goal: MacroGoal(),
            settings: AppSettings(includeSnack: false)
        )

        XCTAssertEqual(selected?.id, urgentRecipe.id)
    }

    @MainActor
    func testRecipeForUrgentCookNowReturnsNilWithoutActiveUrgentItems() async {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let depleted = PantryItem(
            name: "Chicken Breast",
            canonicalName: "chicken breast",
            quantityBaseUnit: 0,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 3,
            source: .manual
        )

        let selected = await viewModel.recipeForUrgentCookNow(
            urgentPantryItems: [depleted],
            pantryItems: [depleted],
            goal: MacroGoal(),
            settings: AppSettings(includeSnack: false)
        )

        XCTAssertNil(selected)
    }

    @MainActor
    func testGenerateWeekPlanWithoutAPIUsesPlannerAndPersists() async throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        await viewModel.generateWeekPlan(
            startDate: .now,
            mealSlots: [.lunch],
            pantryItems: [],
            goal: MacroGoal(),
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(viewModel.weeklyPlan?.days.count, 7)
        XCTAssertEqual((try? context.fetch(FetchDescriptor<MealPlanWeekRecord>()).count) ?? 0, 1)
    }

    @MainActor
    func testSwapReplaceAndServingGuardsKeepWeekUnchangedForInvalidIDs() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let baseRecipe = MockRecipeFactory.fallbackRecipes(for: .lunch)[0]
        let dayID = UUID()
        let mealID = UUID()

        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: .now,
            days: [MealPlanDay(id: dayID, date: .now, meals: [PlannedMeal(id: mealID, slot: .lunch, recipe: baseRecipe, servingMultiplier: 1)])]
        )

        viewModel.swapMeal(dayID: UUID(), slot: .lunch, pantryItems: [], settings: nil, modelContext: context)
        viewModel.replaceMeal(
            dayID: dayID,
            mealID: UUID(),
            with: baseRecipe,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )
        viewModel.updateServingMultiplier(
            dayID: UUID(),
            mealID: mealID,
            multiplier: 2,
            pantryItems: [],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.recipe.id, baseRecipe.id)
        XCTAssertEqual(viewModel.weeklyPlan?.days.first?.meals.first?.servingMultiplier, 1)
    }

    @MainActor
    func testApplyShoppingUncheckUsesFallbackPantryLookupWhenEventHasNoPantryID() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let rice = PantryItem(
            name: "Rice",
            canonicalName: "rice",
            quantityBaseUnit: 150,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )
        context.insert(rice)
        context.insert(
            ShoppingPurchaseEvent(
                sessionID: viewModel.sessionID,
                ingredientKey: "rice|g",
                qtyBaseUnit: 50,
                baseUnit: "g",
                pantryItemID: nil,
                pantryQuantityAfterApply: 150
            )
        )
        try context.save()

        viewModel.applyShoppingCheckoff(
            item: ShoppingListItem(
                ingredientKey: "rice|g",
                displayName: "Rice",
                missingQtyBaseUnit: 50,
                baseUnit: "g",
                displayQty: "Purchased",
                checked: true
            ),
            checked: false,
            pantryItems: [rice],
            settings: nil,
            modelContext: context
        )

        XCTAssertEqual(rice.quantityBaseUnit, 100, accuracy: 0.001)
        XCTAssertEqual(fetchPurchaseEvents(from: context).count, 0)
    }

    @MainActor
    func testCookAllowNegativeInventorySkipsMalformedIngredientKey() throws {
        let context = try makeInMemoryContext()
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let recipe = Recipe(
            id: "malformed-key",
            title: "Malformed",
            mealSlot: .dinner,
            baseServings: 1,
            ingredients: [RecipeIngredient(name: "Odd", canonicalName: "odd|name", quantityBaseUnit: 10, baseUnit: "g")],
            macrosPerServing: .zero,
            instructions: [],
            dietTags: []
        )

        let result = viewModel.cook(
            meal: PlannedMeal(slot: .dinner, recipe: recipe, servingMultiplier: 1),
            pantryItems: [],
            allowNegativeInventory: true,
            settings: nil,
            modelContext: context
        )

        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual((try? context.fetch(FetchDescriptor<PantryItem>()).count) ?? 0, 0)
    }

    @MainActor
    func testParseReceiptFallbackParsesUnitlessCount() async {
        let viewModel = AppViewModel(
            apiClient: nil,
            ocrService: MockOCRService(lines: ["3 bananas"]),
            useDefaultAPIClient: false
        )

        await viewModel.parseReceipt(from: makeTestImage())

        XCTAssertEqual(viewModel.receiptCandidates.count, 1)
        guard let first = viewModel.receiptCandidates.first else {
            return XCTFail("Expected at least one candidate")
        }
        XCTAssertEqual(first.quantity, 3, accuracy: 0.001)
        XCTAssertEqual(first.unit, "count")
        XCTAssertTrue(first.needsReview)
    }

    @MainActor
    func testEstimateShelfLifeFallbackBuckets() async {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let milk = await viewModel.estimateShelfLifeDays(ingredientName: "Milk", storageContext: .fridge)
        let chicken = await viewModel.estimateShelfLifeDays(ingredientName: "Chicken Breast", storageContext: .fridge)
        let broccoli = await viewModel.estimateShelfLifeDays(ingredientName: "Broccoli", storageContext: .fridge)
        let pasta = await viewModel.estimateShelfLifeDays(ingredientName: "Pasta", storageContext: .pantry)
        let mystery = await viewModel.estimateShelfLifeDays(ingredientName: "Mystery", storageContext: .pantry)

        XCTAssertEqual(milk, 7)
        XCTAssertEqual(chicken, 3)
        XCTAssertEqual(broccoli, 6)
        XCTAssertEqual(pasta, 180)
        XCTAssertEqual(mystery, 14)
    }

    @MainActor
    func testClearErrorResetsMessage() {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        viewModel.errorMessage = "Failure"
        viewModel.clearError()
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testApplyNotificationRouteUpdatesTabSelectionAndDeficitFilter() {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        viewModel.selectedTab = .home

        viewModel.applyNotificationRoute(
            NotificationPayload(
                route: .shoppingStaged,
                mealDateISO: nil,
                mealSlot: nil,
                recipeID: nil,
                deficitType: nil,
                timestamp: .now
            )
        )
        XCTAssertEqual(viewModel.selectedTab, .shopping)

        viewModel.applyNotificationRoute(
            NotificationPayload(
                route: .recipesMacroDeficit,
                mealDateISO: nil,
                mealSlot: nil,
                recipeID: nil,
                deficitType: "protein",
                timestamp: .now
            )
        )
        XCTAssertEqual(viewModel.selectedTab, .recipes)
        XCTAssertEqual(viewModel.temporaryMacroDeficitFilter, "protein")
    }

    @MainActor
    func testPlannerMealNotificationRouteResolvesRecipeFromWeeklyPlan() {
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)
        let dayDate = Date(timeIntervalSince1970: 1_771_897_600) // 2026-02-23 00:00:00 UTC
        let recipe = Recipe(
            id: "planner-recipe-1",
            title: "Planned Breakfast",
            mealSlot: .breakfast,
            baseServings: 1,
            ingredients: [],
            macrosPerServing: .zero,
            instructions: ["Step 1"],
            dietTags: []
        )

        viewModel.weeklyPlan = MealPlanWeek(
            weekStartDate: dayDate,
            days: [
                MealPlanDay(
                    date: dayDate,
                    meals: [
                        PlannedMeal(slot: .breakfast, recipe: recipe, servingMultiplier: 1)
                    ]
                )
            ]
        )

        viewModel.applyNotificationRoute(
            NotificationPayload(
                route: .plannerMeal,
                mealDateISO: nil,
                mealSlot: nil,
                recipeID: recipe.id,
                deficitType: nil,
                timestamp: .now
            )
        )

        XCTAssertEqual(viewModel.selectedTab, .home)
        XCTAssertEqual(viewModel.consumePendingHomeRecipeNavigation()?.id, recipe.id)
    }

    #if canImport(Vision)
    func testVisionReceiptTextRecognizerRunsOnBlankImage() async throws {
        let recognizer = VisionReceiptTextRecognizer()
        let cgImage = try XCTUnwrap(makeTestImage().cgImage)
        let lines = try await recognizer.recognizeLines(from: cgImage)
        XCTAssertNotNil(lines)
    }
    #endif

    #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
    func testFirebaseAppCheckProviderSkipsFetchWhenAppIsNotConfigured() async {
        var fetchCalls = 0
        let provider = FirebaseAppCheckTokenProvider(
            hasConfiguredApp: { false },
            fetchToken: { completion in
                fetchCalls += 1
                completion("unused", nil)
            }
        )

        let token = await provider.currentToken()
        XCTAssertNil(token)
        XCTAssertEqual(fetchCalls, 0)
    }

    func testFirebaseAppCheckProviderReturnsNilWhenTokenMissingWithoutError() async {
        var fetchCalls = 0
        let provider = FirebaseAppCheckTokenProvider(
            hasConfiguredApp: { true },
            fetchToken: { completion in
                fetchCalls += 1
                completion(nil, nil)
            }
        )

        let token = await provider.currentToken()
        XCTAssertNil(token)
        XCTAssertEqual(fetchCalls, 1)
    }

    func testFirebaseBootstrapDefaultImportPathCallable() {
        FirebaseBootstrap.importFirebaseIfConfigured()
    }
    #endif

    private func makeStubbedClient(appCheckTokenProvider: AppCheckTokenProviding? = nil) throws -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)
        return try APIClient(
            baseURLString: "https://example.com",
            session: session,
            appCheckTokenProvider: appCheckTokenProvider
        )
    }

    @MainActor
    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema([
            PantryItem.self,
            WasteLogEntry.self,
            MacroGoal.self,
            AppSettings.self,
            MealPlanWeekRecord.self,
            FoodIntakeLog.self,
            ShoppingPurchaseEvent.self,
            UserSavedMeal.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @MainActor
    private func fetchPurchaseEvents(from context: ModelContext) -> [ShoppingPurchaseEvent] {
        (try? context.fetch(FetchDescriptor<ShoppingPurchaseEvent>())) ?? []
    }

    private func makeTestImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
    }
}

private final class MockOCRService: ReceiptOCRExtracting {
    let lines: [String]

    init(lines: [String]) {
        self.lines = lines
    }

    func extractLines(from image: UIImage) async throws -> [String] {
        _ = image
        return lines
    }
}

private final class ThrowingOCRService: ReceiptOCRExtracting {
    let error: Error

    init(error: Error) {
        self.error = error
    }

    func extractLines(from image: UIImage) async throws -> [String] {
        _ = image
        throw error
    }
}

private final class StubReceiptTextRecognizer: ReceiptTextRecognizing {
    let result: Result<[String], Error>

    init(result: Result<[String], Error>) {
        self.result = result
    }

    func recognizeLines(from cgImage: CGImage) async throws -> [String] {
        _ = cgImage
        return try result.get()
    }
}

private struct StubAppCheckTokenProvider: AppCheckTokenProviding {
    let token: String?
    func currentToken() async -> String? { token }
}

private final class URLProtocolStub: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        _ = request
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = URLProtocolStub.handler else {
            fatalError("Handler not set")
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func requestBodyData(from request: URLRequest) throws -> Data {
    if let body = request.httpBody {
        return body
    }

    guard let stream = request.httpBodyStream else {
        throw NSError(domain: "PocketChefTests", code: 1001, userInfo: [
            NSLocalizedDescriptionKey: "Request body is empty."
        ])
    }

    stream.open()
    defer { stream.close() }

    let bufferSize = 1024
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: bufferSize)

    while stream.hasBytesAvailable {
        let read = stream.read(&buffer, maxLength: bufferSize)
        if read < 0 {
            throw stream.streamError ?? NSError(
                domain: "PocketChefTests",
                code: 1002,
                userInfo: [NSLocalizedDescriptionKey: "Failed reading request body stream."]
            )
        }
        if read == 0 {
            break
        }
        data.append(buffer, count: read)
    }

    if data.isEmpty {
        throw NSError(domain: "PocketChefTests", code: 1003, userInfo: [
            NSLocalizedDescriptionKey: "Request body stream produced no data."
        ])
    }
    return data
}
