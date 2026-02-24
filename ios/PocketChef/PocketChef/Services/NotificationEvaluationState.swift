import Foundation

struct NotificationEvaluationState {
    var now: Date
    var goal: MacroGoal
    var settings: AppSettings
    var pantryItems: [PantryItem]
    var weeklyPlan: MealPlanWeek?
    var todayFoodLogs: [FoodIntakeLog]
    var stagedShoppingKeys: Set<String>
    var selectedTab: AppTab
    var isForeground: Bool

    init(
        now: Date,
        goal: MacroGoal,
        settings: AppSettings,
        pantryItems: [PantryItem],
        weeklyPlan: MealPlanWeek?,
        todayFoodLogs: [FoodIntakeLog],
        stagedShoppingKeys: Set<String>,
        selectedTab: AppTab,
        isForeground: Bool = true
    ) {
        self.now = now
        self.goal = goal
        self.settings = settings
        self.pantryItems = pantryItems
        self.weeklyPlan = weeklyPlan
        self.todayFoodLogs = todayFoodLogs
        self.stagedShoppingKeys = stagedShoppingKeys
        self.selectedTab = selectedTab
        self.isForeground = isForeground
    }

    var consumedTodayMacros: MacroBreakdown {
        todayFoodLogs.reduce(.zero) { partial, log in
            partial + log.macros
        }
    }
}
