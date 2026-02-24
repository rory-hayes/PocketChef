import Foundation

struct UnitConverter {
    static let gramsPerOunce = 28.3495
    static let gramsPerPound = 453.592
    static let millilitersPerCup = 236.588
    static let millilitersPerTablespoon = 14.7868
    static let millilitersPerTeaspoon = 4.92892
    static let millilitersPerFluidOunce = 29.5735

    static func toBaseUnit(quantity: Double, from unit: String) -> (quantity: Double, baseUnit: String) {
        switch unit.lowercased() {
        case "g", "gram", "grams":
            return (quantity, "g")
        case "kg", "kilogram", "kilograms":
            return (quantity * 1000, "g")
        case "oz", "ounce", "ounces":
            return (quantity * gramsPerOunce, "g")
        case "lb", "lbs", "pound", "pounds":
            return (quantity * gramsPerPound, "g")

        case "ml", "milliliter", "milliliters":
            return (quantity, "ml")
        case "l", "liter", "liters":
            return (quantity * 1000, "ml")
        case "cup", "cups":
            return (quantity * millilitersPerCup, "ml")
        case "tbsp", "tablespoon", "tablespoons":
            return (quantity * millilitersPerTablespoon, "ml")
        case "tsp", "teaspoon", "teaspoons":
            return (quantity * millilitersPerTeaspoon, "ml")
        case "fl oz", "floz", "fluid ounce", "fluid ounces":
            return (quantity * millilitersPerFluidOunce, "ml")

        default:
            return (quantity, "count")
        }
    }

    static func fromBaseUnit(quantity: Double, baseUnit: String, preference: DisplayUnitPreference) -> String {
        switch (baseUnit.lowercased(), preference) {
        case ("g", .us):
            if quantity >= gramsPerPound {
                return "\(format(quantity / gramsPerPound)) lb"
            }
            if quantity >= gramsPerOunce {
                return "\(format(quantity / gramsPerOunce)) oz"
            }
            return "\(format(quantity)) g"
        case ("g", .metric):
            if quantity >= 1000 {
                return "\(format(quantity / 1000)) kg"
            }
            return "\(format(quantity)) g"
        case ("ml", .us):
            if quantity >= millilitersPerCup {
                return "\(format(quantity / millilitersPerCup)) cup"
            }
            return "\(format(quantity)) ml"
        case ("ml", .metric):
            if quantity >= 1000 {
                return "\(format(quantity / 1000)) l"
            }
            return "\(format(quantity)) ml"
        case ("count", _):
            return "\(format(quantity)) count"
        default:
            return "\(format(quantity)) \(baseUnit)"
        }
    }

    static func format(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}
