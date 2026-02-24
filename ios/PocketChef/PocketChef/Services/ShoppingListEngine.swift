import Foundation

enum ShoppingListEngine {
    static func compute(for week: MealPlanWeek, pantry: [PantryItem], unitPreference: DisplayUnitPreference) -> [ShoppingListItem] {
        var required: [String: (name: String, qty: Double, unit: String)] = [:]

        for day in week.days {
            for meal in day.meals {
                for ingredient in meal.recipe.scaledIngredients(multiplier: meal.servingMultiplier) {
                    let key = "\(ingredient.canonicalName)|\(ingredient.baseUnit)"
                    let displayName = ingredient.name
                    var bucket = required[key] ?? (displayName, 0, ingredient.baseUnit)
                    bucket.qty += ingredient.quantityBaseUnit
                    required[key] = bucket
                }
            }
        }

        var available: [String: Double] = [:]
        for item in pantry where item.wasteStatusEnum == .active {
            let key = "\(item.canonicalName)|\(item.baseUnit)"
            available[key, default: 0] += item.quantityBaseUnit
        }

        let list = required.compactMap { (key, value) -> ShoppingListItem? in
            let missing = max(0, value.qty - (available[key] ?? 0))
            guard missing > 0 else { return nil }
            return ShoppingListItem(
                ingredientKey: key,
                displayName: value.name,
                category: IngredientCategoryMapper.category(for: key.components(separatedBy: "|").first ?? value.name),
                missingQtyBaseUnit: missing,
                baseUnit: value.unit,
                displayQty: UnitConverter.fromBaseUnit(quantity: missing, baseUnit: value.unit, preference: unitPreference),
                checked: false
            )
        }

        return list.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}
