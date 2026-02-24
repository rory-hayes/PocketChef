import Foundation

enum WasteScorer {
    static func urgencyScore(daysInKitchen: Double, estimatedShelfLifeDays: Double) -> Double {
        guard estimatedShelfLifeDays > 0 else { return 0 }
        return min(1.0, max(0, daysInKitchen / estimatedShelfLifeDays))
    }

    static func wasteReductionScore(for recipe: Recipe, pantryItems: [PantryItem]) -> Double {
        let pantryByKey = Dictionary(grouping: pantryItems.filter { $0.wasteStatusEnum == .active }) { $0.canonicalName }

        let totalScore = recipe.ingredients.reduce(0.0) { partial, ingredient in
            guard let items = pantryByKey[ingredient.canonicalName], !items.isEmpty else {
                return partial
            }
            let averageUrgency = items.map(\.urgencyScore).reduce(0, +) / Double(items.count)
            return partial + averageUrgency
        }

        guard !recipe.ingredients.isEmpty else { return 0 }
        return min(1.0, totalScore / Double(recipe.ingredients.count))
    }
}
