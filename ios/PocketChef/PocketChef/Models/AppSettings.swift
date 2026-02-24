import Foundation
import SwiftData

@Model
final class AppSettings {
    @Attribute(.unique) var id: UUID
    var hasCompletedOnboarding: Bool
    var unitPreference: String
    var dietFiltersCSV: String
    var dislikedIngredientsCSV: String
    var likedIngredientsCSV: String = ""
    var includeSnack: Bool
    var notificationsEnabled: Bool = false
    var notifyUseSoon: Bool = true
    var notifyNextMeal: Bool = true
    var notifyMacroGap: Bool = true
    var notifyShoppingFinish: Bool = true
    var notificationQuietHoursStartHour: Int = 21
    var notificationQuietHoursEndHour: Int = 8
    var notificationDailyCap: Int = 2
    var notificationNextMealLeadMinutes: Int = 45
    var notificationLastPromptedAt: Date?
    var subscriptionTier: String = SubscriptionTier.free.rawValue
    var activeEntitlementsCSV: String = ""
    var activeSubscriptionProductID: String?
    var subscriptionExpiresAt: Date?
    var subscriptionTrialEndsAt: Date?
    var hasSeenOnboardingPaywall: Bool = false
    var hasSeenPlannerPaywall: Bool = false
    var freeRecipeGenerationUsageMonthKey: String = ""
    var freeRecipeGenerationUsageMonthCount: Int = 0
    var freeFoodEstimateUsageDayKey: String = ""
    var freeFoodEstimateUsageDayCount: Int = 0
    var freePlanGenerationUsageWeekKey: String = ""
    var freePlanGenerationUsageWeekCount: Int = 0
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        hasCompletedOnboarding: Bool = false,
        unitPreference: DisplayUnitPreference = .us,
        dietFilters: [String] = [],
        dislikedIngredients: [String] = [],
        likedIngredients: [String] = [],
        includeSnack: Bool = false,
        notificationsEnabled: Bool = false,
        notifyUseSoon: Bool = true,
        notifyNextMeal: Bool = true,
        notifyMacroGap: Bool = true,
        notifyShoppingFinish: Bool = true,
        notificationQuietHoursStartHour: Int = 21,
        notificationQuietHoursEndHour: Int = 8,
        notificationDailyCap: Int = 2,
        notificationNextMealLeadMinutes: Int = 45,
        notificationLastPromptedAt: Date? = nil,
        subscriptionTier: SubscriptionTier = .free,
        activeEntitlements: [String] = [],
        activeSubscriptionProductID: String? = nil,
        subscriptionExpiresAt: Date? = nil,
        subscriptionTrialEndsAt: Date? = nil,
        hasSeenOnboardingPaywall: Bool = false,
        hasSeenPlannerPaywall: Bool = false,
        freeRecipeGenerationUsageMonthKey: String = "",
        freeRecipeGenerationUsageMonthCount: Int = 0,
        freeFoodEstimateUsageDayKey: String = "",
        freeFoodEstimateUsageDayCount: Int = 0,
        freePlanGenerationUsageWeekKey: String = "",
        freePlanGenerationUsageWeekCount: Int = 0,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.unitPreference = unitPreference.rawValue
        self.dietFiltersCSV = dietFilters.joined(separator: ",")
        self.dislikedIngredientsCSV = dislikedIngredients.joined(separator: ",")
        self.likedIngredientsCSV = likedIngredients.joined(separator: ",")
        self.includeSnack = includeSnack
        self.notificationsEnabled = notificationsEnabled
        self.notifyUseSoon = notifyUseSoon
        self.notifyNextMeal = notifyNextMeal
        self.notifyMacroGap = notifyMacroGap
        self.notifyShoppingFinish = notifyShoppingFinish
        self.notificationQuietHoursStartHour = notificationQuietHoursStartHour
        self.notificationQuietHoursEndHour = notificationQuietHoursEndHour
        self.notificationDailyCap = notificationDailyCap
        self.notificationNextMealLeadMinutes = notificationNextMealLeadMinutes
        self.notificationLastPromptedAt = notificationLastPromptedAt
        self.subscriptionTier = subscriptionTier.rawValue
        self.activeEntitlementsCSV = activeEntitlements.joined(separator: ",")
        self.activeSubscriptionProductID = activeSubscriptionProductID
        self.subscriptionExpiresAt = subscriptionExpiresAt
        self.subscriptionTrialEndsAt = subscriptionTrialEndsAt
        self.hasSeenOnboardingPaywall = hasSeenOnboardingPaywall
        self.hasSeenPlannerPaywall = hasSeenPlannerPaywall
        self.freeRecipeGenerationUsageMonthKey = freeRecipeGenerationUsageMonthKey
        self.freeRecipeGenerationUsageMonthCount = freeRecipeGenerationUsageMonthCount
        self.freeFoodEstimateUsageDayKey = freeFoodEstimateUsageDayKey
        self.freeFoodEstimateUsageDayCount = freeFoodEstimateUsageDayCount
        self.freePlanGenerationUsageWeekKey = freePlanGenerationUsageWeekKey
        self.freePlanGenerationUsageWeekCount = freePlanGenerationUsageWeekCount
        self.updatedAt = updatedAt
    }

    var unitPreferenceEnum: DisplayUnitPreference {
        DisplayUnitPreference(rawValue: unitPreference) ?? .us
    }

    var dietFilters: [String] {
        dietFiltersCSV
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var dislikedIngredients: [String] {
        dislikedIngredientsCSV
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var likedIngredients: [String] {
        likedIngredientsCSV
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var activeEntitlements: [String] {
        activeEntitlementsCSV
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var subscriptionTierEnum: SubscriptionTier {
        SubscriptionTier(rawValue: subscriptionTier) ?? .free
    }

    var hasActiveProAccess: Bool {
        let now = Date()
        guard subscriptionTierEnum == .pro else { return false }
        guard activeEntitlements.contains(PocketChefSubscriptionProduct.entitlement) else { return false }
        if let expiry = subscriptionExpiresAt, expiry <= now {
            return false
        }
        return true
    }

    func updateDietFilters(_ filters: [String]) {
        dietFiltersCSV = filters.joined(separator: ",")
        updatedAt = .now
    }

    func updateDislikedIngredients(_ ingredients: [String]) {
        dislikedIngredientsCSV = ingredients.joined(separator: ",")
        updatedAt = .now
    }

    func updateLikedIngredients(_ ingredients: [String]) {
        likedIngredientsCSV = ingredients.joined(separator: ",")
        updatedAt = .now
    }

    func updateUnitPreference(_ preference: DisplayUnitPreference) {
        unitPreference = preference.rawValue
        updatedAt = .now
    }

    func applyEntitlement(
        tier: SubscriptionTier,
        entitlements: [String],
        productID: String?,
        expiresAt: Date?,
        trialEndsAt: Date?
    ) {
        subscriptionTier = tier.rawValue
        activeEntitlementsCSV = entitlements.joined(separator: ",")
        activeSubscriptionProductID = productID
        subscriptionExpiresAt = expiresAt
        subscriptionTrialEndsAt = trialEndsAt
        updatedAt = .now
    }

    func downgradeIfExpired(now: Date = .now) {
        guard subscriptionTierEnum == .pro else { return }
        if let expiry = subscriptionExpiresAt, expiry <= now {
            applyEntitlement(
                tier: .free,
                entitlements: [],
                productID: nil,
                expiresAt: nil,
                trialEndsAt: nil
            )
        }
    }
}

enum SubscriptionTier: String, CaseIterable, Identifiable {
    case free
    case pro

    var id: String { rawValue }
}
