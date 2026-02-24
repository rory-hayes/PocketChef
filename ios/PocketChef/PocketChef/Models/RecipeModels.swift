import Foundation

enum MealSlot: String, Codable, CaseIterable, Identifiable {
    case breakfast
    case lunch
    case dinner
    case snack

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }
}

struct RecipeIngredient: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var canonicalName: String
    var quantityBaseUnit: Double
    var baseUnit: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case canonicalName
        case quantityBaseUnit
        case baseUnit
    }

    init(id: UUID = UUID(), name: String, canonicalName: String, quantityBaseUnit: Double, baseUnit: String) {
        self.id = id
        self.name = name
        self.canonicalName = canonicalName
        self.quantityBaseUnit = quantityBaseUnit
        self.baseUnit = baseUnit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        canonicalName = try container.decode(String.self, forKey: .canonicalName)
        quantityBaseUnit = try container.decode(Double.self, forKey: .quantityBaseUnit)
        baseUnit = try container.decode(String.self, forKey: .baseUnit)
    }
}

struct Recipe: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var mealSlot: MealSlot
    var baseServings: Double
    var ingredients: [RecipeIngredient]
    var macrosPerServing: MacroBreakdown
    var instructions: [String]
    var dietTags: [String]

    func scaledIngredients(multiplier: Double) -> [RecipeIngredient] {
        ingredients.map { ingredient in
            RecipeIngredient(
                name: ingredient.name,
                canonicalName: ingredient.canonicalName,
                quantityBaseUnit: ingredient.quantityBaseUnit * multiplier,
                baseUnit: ingredient.baseUnit
            )
        }
    }

    func macros(for multiplier: Double) -> MacroBreakdown {
        macrosPerServing.scaled(by: multiplier)
    }
}

struct SuggestedRecipeScore: Codable, Hashable {
    var macroFitScore: Double
    var wasteReductionScore: Double
    var pantryCoverageScore: Double
    var varietyScore: Double

    var weightedTotal: Double {
        (macroFitScore * 0.45) + (wasteReductionScore * 0.35) + (pantryCoverageScore * 0.15) + (varietyScore * 0.05)
    }
}
