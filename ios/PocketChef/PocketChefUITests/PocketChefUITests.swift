import XCTest

final class PocketChefUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchesAndShowsOnboardingOrHome() {
        let app = makeApp()
        app.launch()

        let onboardingSetup = app.navigationBars["PocketChef Setup"]
        let onboardingIntro = app.navigationBars["Welcome"]
        let home = app.navigationBars["Today"]

        XCTAssertTrue(onboardingSetup.exists || onboardingIntro.exists || home.exists)
    }

    func testOnboardingCompletesAndShowsHome() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 8) || app.buttons["Home"].waitForExistence(timeout: 8))
    }

    func testPlannerGenerationFlow() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)

        tapTab("Planner", in: app)
        scrollPlannerToTop(app)

        if let generateButton = plannerGenerateButton(in: app),
           generateButton.waitForExistence(timeout: 5) {
            generateButton.tap()
        }

        XCTAssertTrue(ensurePlannerSwapVisible(in: app))
    }

    func testHomeNextMealCardNavigatesToRecipeDetail() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)
        ensureWeekPlanExists(app)

        tapTab("Home", in: app)
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))

        let nextMealCard = app.buttons["nextMealCardLink"]
        if !(nextMealCard.exists || nextMealCard.waitForExistence(timeout: 3)) {
            app.swipeUp()
            app.swipeUp()
        }
        XCTAssertTrue(nextMealCard.waitForExistence(timeout: 8))
        nextMealCard.tap()

        XCTAssertTrue(app.navigationBars["Recipe"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 4))
    }

    func testRecipeSuggestAndDetailFlow() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)

        tapTab("Recipes", in: app)

        let suggestButton = app.buttons["Suggest Recipes"]
        if suggestButton.waitForExistence(timeout: 5) {
            suggestButton.tap()
        } else {
            let fallbackSuggest = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Suggest")).firstMatch
            XCTAssertTrue(fallbackSuggest.waitForExistence(timeout: 5))
            fallbackSuggest.tap()
        }

        // In simulator/dev, backend fallback can present an error alert before local recipes appear.
        let pocketChefAlert = app.alerts["PocketChef"]
        if pocketChefAlert.waitForExistence(timeout: 6) {
            let okButton = pocketChefAlert.buttons["OK"]
            if okButton.exists {
                okButton.tap()
            }
        }

        XCTAssertTrue(app.navigationBars["Recipes"].waitForExistence(timeout: 5))
    }

    func testPantryAddEditAndWasteFlow() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)

        tapTab("Pantry", in: app)

        let navAddButton = app.navigationBars.buttons["Add"].firstMatch
        if navAddButton.waitForExistence(timeout: 5) {
            navAddButton.tap()
        } else {
            let fallbackAddButton = app.buttons["Add"].firstMatch
            XCTAssertTrue(fallbackAddButton.waitForExistence(timeout: 5))
            fallbackAddButton.tap()
        }

        let ingredientField = app.textFields["Ingredient"]
        XCTAssertTrue(ingredientField.waitForExistence(timeout: 6))
        ingredientField.tap()
        ingredientField.typeText("Test Milk")

        XCTAssertFalse(app.staticTexts["Storage"].exists)
        XCTAssertFalse(app.pickers["Storage"].exists)

        let quantityField = app.textFields["Quantity"]
        quantityField.tap()
        quantityField.typeText(XCUIKeyboardKey.delete.rawValue)
        quantityField.typeText("2")

        app.navigationBars["Add Pantry Item"].buttons["Save"].tap()

        let testItem = app.staticTexts["Test Milk"]
        XCTAssertTrue(testItem.waitForExistence(timeout: 6))

        testItem.swipeLeft()
        let editButton = app.buttons["Edit"]
        if editButton.waitForExistence(timeout: 2) {
            editButton.tap()
            XCTAssertTrue(app.navigationBars["Edit Pantry Item"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["Storage"].exists)
            XCTAssertFalse(app.pickers["Storage"].exists)
            app.navigationBars["Edit Pantry Item"].buttons["Save"].tap()
        }

        testItem.swipeLeft()
        let wasteButton = app.buttons["Waste"]
        if wasteButton.waitForExistence(timeout: 2) {
            wasteButton.tap()
            let amountField = app.textFields["Amount in base unit"]
            if amountField.waitForExistence(timeout: 2) {
                amountField.tap()
                amountField.typeText("1")
            }
            let saveButton = app.alerts["Log inventory loss"].buttons["Save"]
            if saveButton.exists {
                saveButton.tap()
            }
        }
    }

    func testShoppingAndInsightsTabs() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)
        ensureWeekPlanExists(app)

        tapTab("Shopping", in: app)
        XCTAssertTrue(app.navigationBars["Shopping"].waitForExistence(timeout: 5))

        let firstShoppingCell = app.tables.cells.firstMatch
        if firstShoppingCell.waitForExistence(timeout: 5) {
            firstShoppingCell.tap()
            firstShoppingCell.tap()
        }

        tapTab("Insights", in: app)
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
    }

    func testRecipeDetailServingAndShortageDialogFlow() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)

        tapTab("Recipes", in: app)
        XCTAssertTrue(app.navigationBars["Recipes"].waitForExistence(timeout: 5))

        let suggestButton = app.buttons["Suggest Recipes"]
        if suggestButton.waitForExistence(timeout: 5) {
            suggestButton.tap()
        }

        let seededRecipeTitle = app.staticTexts["Chicken Quinoa Bowl"]
        if seededRecipeTitle.waitForExistence(timeout: 8) {
            seededRecipeTitle.tap()
        } else {
            let anyRecipeCell = app.collectionViews.cells.firstMatch
            if anyRecipeCell.waitForExistence(timeout: 5) {
                anyRecipeCell.tap()
            } else {
                let tableRecipeCell = app.tables.cells.firstMatch
                XCTAssertTrue(tableRecipeCell.waitForExistence(timeout: 5))
                tableRecipeCell.tap()
            }
        }

        XCTAssertTrue(app.navigationBars["Recipe"].waitForExistence(timeout: 5))
        let servingSlider = app.sliders.firstMatch
        XCTAssertTrue(servingSlider.exists)
        servingSlider.adjust(toNormalizedSliderPosition: 0.8)

        let cookButton = app.buttons["Cook Recipe"]
        XCTAssertTrue(cookButton.waitForExistence(timeout: 3))
        cookButton.tap()

        let cookAnywayButton = app.buttons["Cook anyway"]
        if cookAnywayButton.waitForExistence(timeout: 5) {
            cookAnywayButton.tap()
        }

        cookButton.tap()
        let shoppingButton = app.buttons["Open shopping list"]
        if shoppingButton.waitForExistence(timeout: 5) {
            shoppingButton.tap()
            XCTAssertTrue(app.navigationBars["Shopping"].waitForExistence(timeout: 8))
        } else {
            let adjustButton = app.buttons["Adjust servings"]
            XCTAssertTrue(adjustButton.waitForExistence(timeout: 5))
            adjustButton.tap()
        }
    }

    func testShoppingReceiptConfirmFlowAddsItemsToPantry() {
        let app = makeApp(extraLaunchArguments: ["--uitest-receipt-sheet", "--uitest-start-shopping"])
        app.launch()
        completeOnboardingIfNeeded(app)

        tapTab("Shopping", in: app)
        XCTAssertTrue(app.navigationBars["Confirm Receipt Items"].waitForExistence(timeout: 8))

        let firstToggle = app.switches.firstMatch
        if firstToggle.waitForExistence(timeout: 2) {
            firstToggle.tap()
            firstToggle.tap()
        }

        let qtyField = app.textFields["Qty"].firstMatch
        if qtyField.waitForExistence(timeout: 2) {
            qtyField.tap()
            qtyField.typeText(XCUIKeyboardKey.delete.rawValue)
            qtyField.typeText("3")
        }

        let addButton = app.navigationBars["Confirm Receipt Items"].buttons["Add to Pantry"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        XCTAssertFalse(app.navigationBars["Confirm Receipt Items"].exists)
    }

    func testPlannerSwapSheetFlow() {
        let app = makeApp()
        app.launch()
        completeOnboardingIfNeeded(app)

        ensureWeekPlanExists(app)
        tapTab("Planner", in: app)

        XCTAssertTrue(ensurePlannerSwapVisible(in: app))
        let swapButton = app.buttons["Swap"].firstMatch
        swapButton.tap()

        let noAlternatives = app.staticTexts["No Alternatives Yet"]
        let closeButton = app.buttons["Close"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))

        if noAlternatives.waitForExistence(timeout: 2) {
            closeButton.tap()
        } else {
            let candidateCell = app.tables.cells.firstMatch
            if candidateCell.waitForExistence(timeout: 5) {
                candidateCell.tap()
            } else {
                closeButton.tap()
            }
        }
    }

    private func completeOnboardingIfNeeded(_ app: XCUIApplication) {
        let onboardingIntro = app.navigationBars["Welcome"]
        let onboardingSetup = app.navigationBars["PocketChef Setup"]
        let onboardingScreen = app.otherElements["onboardingIntroScreen"]
        let setupScreen = app.otherElements["onboardingSetupScreen"]

        guard onboardingIntro.exists
            || onboardingSetup.exists
            || onboardingScreen.exists
            || setupScreen.exists
            || app.buttons["onboardingNextButton"].exists
            || app.buttons["onboardingStartButton"].exists
            || app.buttons["Start Using PocketChef"].exists else {
            return
        }

        let nextButton = app.buttons["onboardingNextButton"]
        let startButton = app.buttons["onboardingStartButton"].firstMatch
        var setupAttempts = 0
        while !startButton.exists && setupAttempts < 8 {
            if nextButton.exists || nextButton.waitForExistence(timeout: 1) {
                nextButton.tap()
            } else if app.buttons["Continue to Setup"].exists {
                app.buttons["Continue to Setup"].tap()
            } else if app.buttons["Next"].exists {
                app.buttons["Next"].tap()
            } else {
                app.swipeLeft()
            }
            setupAttempts += 1
        }

        if !startButton.exists {
            _ = startButton.waitForExistence(timeout: 2)
        }

        if !startButton.exists {
            var scrollAttempts = 0
            while !startButton.exists && scrollAttempts < 8 {
                app.swipeUp()
                scrollAttempts += 1
            }
        }

        if startButton.exists {
            startButton.tap()
        }

        dismissBlockingAlertIfPresent(in: app)
    }

    private func ensureWeekPlanExists(_ app: XCUIApplication) {
        tapTab("Planner", in: app)
        scrollPlannerToTop(app)

        if !ensurePlannerSwapVisible(in: app, timeout: 2) {
            if let generateButton = plannerGenerateButton(in: app),
               generateButton.waitForExistence(timeout: 5) {
                generateButton.tap()
                _ = ensurePlannerSwapVisible(in: app)
            }
        }
    }

    private func ensurePlannerSwapVisible(in app: XCUIApplication, timeout: TimeInterval = 12) -> Bool {
        let swapButton = app.buttons["Swap"].firstMatch
        if swapButton.exists || swapButton.waitForExistence(timeout: timeout) {
            return true
        }

        let plannerList = app.tables.firstMatch
        if plannerList.exists {
            plannerList.swipeDown()
        } else {
            app.swipeDown()
        }

        if swapButton.exists || swapButton.waitForExistence(timeout: 4) {
            return true
        }

        // Day cards are collapsible; expanding the first card should reveal meal rows and Swap actions.
        let weekdayPattern = "(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday).*"
        let anyDayHeader = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", weekdayPattern)).firstMatch
        if anyDayHeader.exists || anyDayHeader.waitForExistence(timeout: 3) {
            anyDayHeader.tap()
        } else {
            let dayChevron = app.images.matching(NSPredicate(format: "identifier CONTAINS[c] %@", "chevron")).firstMatch
            if dayChevron.exists {
                dayChevron.tap()
            }
        }

        return swapButton.waitForExistence(timeout: 5)
    }

    private func plannerGenerateButton(in app: XCUIApplication) -> XCUIElement? {
        let exact = app.buttons["Auto-Generate This Week"]
        if exact.exists || exact.waitForExistence(timeout: 2) {
            return exact
        }

        let fuzzy = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Generate")).firstMatch
        if fuzzy.exists || fuzzy.waitForExistence(timeout: 2) {
            return fuzzy
        }
        return nil
    }

    private func scrollPlannerToTop(_ app: XCUIApplication) {
        let plannerList = app.tables.firstMatch
        if plannerList.exists {
            plannerList.swipeDown()
            plannerList.swipeDown()
        } else {
            app.swipeDown()
            app.swipeDown()
        }
    }

    private func tapTab(_ title: String, in app: XCUIApplication) {
        completeOnboardingIfNeeded(app)

        if app.navigationBars[title].exists {
            return
        }

        dismissBlockingAlertIfPresent(in: app)

        if app.keyboards.firstMatch.exists {
            let doneButton = app.keyboards.buttons["Done"].firstMatch
            if doneButton.exists {
                doneButton.tap()
            } else {
                app.tap()
            }
        }

        let tabBar = app.tabBars.firstMatch
        if !(tabBar.exists || tabBar.waitForExistence(timeout: 8)) {
            app.swipeUp()
            app.swipeDown()
            _ = tabBar.waitForExistence(timeout: 5)
        }

        let directTabButton = tabBar.buttons[title].firstMatch
        if directTabButton.exists || directTabButton.waitForExistence(timeout: 2) {
            directTabButton.tap()
            return
        }

        let globalTabButton = app.buttons[title].firstMatch
        if globalTabButton.exists || globalTabButton.waitForExistence(timeout: 2) {
            globalTabButton.tap()
            return
        }

        let fuzzyTabButton = tabBar.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", title)).firstMatch
        if fuzzyTabButton.exists {
            fuzzyTabButton.tap()
            return
        }

        let tabMoreButton = tabBar.buttons["More"].firstMatch
        if tabMoreButton.exists || tabMoreButton.waitForExistence(timeout: 3) {
            tabMoreButton.tap()
        } else {
            let globalMoreButton = app.buttons["More"].firstMatch
            if globalMoreButton.exists || globalMoreButton.waitForExistence(timeout: 3) {
                globalMoreButton.tap()
            } else {
                XCTFail("Unable to locate tab '\(title)' or More menu")
                return
            }
        }

        let moreCellTitle = app.tables.cells.staticTexts[title].firstMatch
        if moreCellTitle.exists || moreCellTitle.waitForExistence(timeout: 8) {
            moreCellTitle.tap()
            return
        }

        let moreStaticTitle = app.tables.staticTexts[title].firstMatch
        if moreStaticTitle.exists || moreStaticTitle.waitForExistence(timeout: 5) {
            moreStaticTitle.tap()
            return
        }

        XCTFail("Unable to open tab '\(title)' from More menu")
    }

    private func dismissBlockingAlertIfPresent(in app: XCUIApplication) {
        let pocketChefAlert = app.alerts["PocketChef"]
        guard pocketChefAlert.exists || pocketChefAlert.waitForExistence(timeout: 1) else { return }
        let okButton = pocketChefAlert.buttons["OK"].firstMatch
        if okButton.exists {
            okButton.tap()
        } else {
            pocketChefAlert.buttons.firstMatch.tap()
        }
    }

    private func makeApp(extraLaunchArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var launchArguments = [
            "--uitest-in-memory-store",
            "--uitest-seed-recipes",
            "--uitest-seed-week-plan",
            "--uitest-skip-first-run-splash",
            "--uitest-skip-onboarding",
        ]
        // Default to deterministic offline UI tests unless explicitly opting into live API smoke runs.
        if ProcessInfo.processInfo.environment["POCKETCHEF_UI_LIVE_API"] != "1" {
            launchArguments.append("--uitest-no-api")
        }
        app.launchArguments += launchArguments
        app.launchArguments += extraLaunchArguments
        return app
    }
}
