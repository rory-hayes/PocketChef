import XCTest
import SwiftData
@testable import PocketChef

@MainActor
final class PocketChefCommerceTests: XCTestCase {
    func testAnnualTrialPurchaseGrantsProAccessImmediately() async throws {
        let context = try makeInMemoryContext()
        let settings = AppSettings(hasCompletedOnboarding: true)
        context.insert(settings)

        let trialEnd = Date().addingTimeInterval(7 * 24 * 60 * 60)
        let expiry = Date().addingTimeInterval(365 * 24 * 60 * 60)
        let mock = MockSubscriptionManager(
            purchaseResults: [
                PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue: .success(
                    SubscriptionEntitlementState(
                        hasProAccess: true,
                        entitlement: PocketChefSubscriptionProduct.entitlement,
                        productID: PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue,
                        expirationDate: expiry,
                        trialEndDate: trialEnd
                    )
                )
            ]
        )
        let viewModel = AppViewModel(
            apiClient: nil,
            subscriptionManager: mock,
            useDefaultAPIClient: false
        )

        await viewModel.purchaseSubscription(
            productID: PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue,
            settings: settings
        )

        XCTAssertTrue(settings.hasActiveProAccess)
        XCTAssertEqual(settings.subscriptionTierEnum, .pro)
        XCTAssertEqual(settings.activeSubscriptionProductID, PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue)
        XCTAssertTrue(settings.activeEntitlements.contains(PocketChefSubscriptionProduct.entitlement))
        XCTAssertNotNil(settings.subscriptionTrialEndsAt)
        XCTAssertTrue(viewModel.commercialEventHistory.contains("purchase"))
        XCTAssertTrue(viewModel.commercialEventHistory.contains("trial_start"))
    }

    func testTrialExpiryDowngradesToFreeWithoutDataLoss() throws {
        let context = try makeInMemoryContext()
        let settings = AppSettings(hasCompletedOnboarding: true)
        let pantryItem = PantryItem(
            name: "Oats",
            canonicalName: "oats",
            quantityBaseUnit: 500,
            baseUnit: "g",
            displayUnitPreference: .us,
            estimatedShelfLifeDays: 180,
            source: .manual
        )
        context.insert(settings)
        context.insert(pantryItem)

        settings.applyEntitlement(
            tier: .pro,
            entitlements: [PocketChefSubscriptionProduct.entitlement],
            productID: PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue,
            expiresAt: Date().addingTimeInterval(-60),
            trialEndsAt: Date().addingTimeInterval(-60)
        )
        settings.downgradeIfExpired()
        try context.save()

        XCTAssertFalse(settings.hasActiveProAccess)
        XCTAssertEqual(settings.subscriptionTierEnum, .free)

        let fetchedPantry = try context.fetch(FetchDescriptor<PantryItem>())
        XCTAssertEqual(fetchedPantry.count, 1)
        XCTAssertEqual(fetchedPantry.first?.name, "Oats")
    }

    func testMonthlyPurchaseAndRestoreGrantProAccess() async throws {
        let context = try makeInMemoryContext()
        let settings = AppSettings(hasCompletedOnboarding: true)
        context.insert(settings)

        let expiry = Date().addingTimeInterval(30 * 24 * 60 * 60)
        let proState = SubscriptionEntitlementState(
            hasProAccess: true,
            entitlement: PocketChefSubscriptionProduct.entitlement,
            productID: PocketChefSubscriptionProduct.proMonthly.rawValue,
            expirationDate: expiry,
            trialEndDate: nil
        )

        let mock = MockSubscriptionManager(
            purchaseResults: [
                PocketChefSubscriptionProduct.proMonthly.rawValue: .success(proState)
            ],
            restoreResult: .success(proState)
        )
        let viewModel = AppViewModel(
            apiClient: nil,
            subscriptionManager: mock,
            useDefaultAPIClient: false
        )

        await viewModel.purchaseSubscription(
            productID: PocketChefSubscriptionProduct.proMonthly.rawValue,
            settings: settings
        )
        XCTAssertTrue(settings.hasActiveProAccess)

        settings.applyEntitlement(tier: .free, entitlements: [], productID: nil, expiresAt: nil, trialEndsAt: nil)
        await viewModel.restoreSubscriptions(settings: settings)

        XCTAssertTrue(settings.hasActiveProAccess)
        XCTAssertEqual(settings.activeSubscriptionProductID, PocketChefSubscriptionProduct.proMonthly.rawValue)
        XCTAssertTrue(viewModel.commercialEventHistory.contains("restore"))
    }

    func testFreeCapsEnforceAndShowPaywallWhenExceeded() {
        let settings = AppSettings(hasCompletedOnboarding: true)
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        for _ in 0..<AppViewModel.freeFoodEstimatesPerDay {
            XCTAssertTrue(viewModel.consumeUsageAllowance(for: .foodEstimate, settings: settings))
        }

        XCTAssertFalse(viewModel.consumeUsageAllowance(for: .foodEstimate, settings: settings))
        XCTAssertEqual(viewModel.paywallContext?.trigger, .aiCapReached)
        XCTAssertEqual(viewModel.paywallContext?.feature, .foodEstimate)
        XCTAssertTrue(viewModel.commercialEventHistory.contains("paywall_view"))
    }

    func testPlannerFirstGenerateShowsPaywallForFreeUsers() {
        let settings = AppSettings(hasCompletedOnboarding: true)
        let viewModel = AppViewModel(apiClient: nil, useDefaultAPIClient: false)

        viewModel.maybePresentPlannerPaywallIfNeeded(settings: settings)

        XCTAssertTrue(settings.hasSeenPlannerPaywall)
        XCTAssertEqual(viewModel.paywallContext?.trigger, .plannerFirstGenerate)
    }

    func testPurchaseCancelTracksCancelEvent() async {
        let settings = AppSettings(hasCompletedOnboarding: true)
        let mock = MockSubscriptionManager(
            purchaseResults: [
                PocketChefSubscriptionProduct.proMonthly.rawValue: .cancelled()
            ]
        )
        let viewModel = AppViewModel(
            apiClient: nil,
            subscriptionManager: mock,
            useDefaultAPIClient: false
        )

        await viewModel.purchaseSubscription(
            productID: PocketChefSubscriptionProduct.proMonthly.rawValue,
            settings: settings
        )

        XCTAssertTrue(viewModel.commercialEventHistory.contains("cancel"))
        XCTAssertFalse(settings.hasActiveProAccess)
    }

    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema([
            PantryItem.self,
            WasteLogEntry.self,
            MacroGoal.self,
            AppSettings.self,
            MealPlanWeekRecord.self,
            FoodIntakeLog.self,
            ShoppingPurchaseEvent.self,
            UserSavedMeal.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }
}

private final class MockSubscriptionManager: SubscriptionManaging {
    var products: [SubscriptionProduct]
    var entitlementState: SubscriptionEntitlementState
    var purchaseResults: [String: SubscriptionPurchaseResult]
    var restoreResult: SubscriptionPurchaseResult

    init(
        products: [SubscriptionProduct] = [],
        entitlementState: SubscriptionEntitlementState = .free,
        purchaseResults: [String: SubscriptionPurchaseResult] = [:],
        restoreResult: SubscriptionPurchaseResult = .failed("No purchases")
    ) {
        self.products = products
        self.entitlementState = entitlementState
        self.purchaseResults = purchaseResults
        self.restoreResult = restoreResult
    }

    func fetchProducts() async -> [SubscriptionProduct] {
        products
    }

    func refreshEntitlement() async -> SubscriptionEntitlementState {
        entitlementState
    }

    func purchase(productID: String) async -> SubscriptionPurchaseResult {
        purchaseResults[productID] ?? .failed("Product unavailable")
    }

    func restore() async -> SubscriptionPurchaseResult {
        restoreResult
    }
}
