import Foundation

enum NotificationRoute: String, Codable {
    case homeUseSoon
    case plannerMeal
    case recipesMacroDeficit
    case shoppingStaged
}

struct NotificationPayload: Codable, Equatable {
    var route: NotificationRoute
    var mealDateISO: String?
    var mealSlot: String?
    var recipeID: String?
    var deficitType: String?
    var timestamp: Date

    var routeKey: String {
        switch route {
        case .homeUseSoon:
            return "home-use-soon"
        case .plannerMeal:
            let mealKey = [mealDateISO, mealSlot, recipeID]
                .compactMap { $0 }
                .joined(separator: "-")
            return "planner-meal-\(mealKey)"
        case .recipesMacroDeficit:
            return "recipes-deficit-\(deficitType ?? "none")"
        case .shoppingStaged:
            return "shopping-staged"
        }
    }
}
