import Foundation
import SwiftData

struct PlannedMeal: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var slot: MealSlot
    var recipe: Recipe
    var servingMultiplier: Double
}

struct MealPlanDay: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var meals: [PlannedMeal]

    var macroTotal: MacroBreakdown {
        meals.reduce(.zero) { partial, meal in
            partial + meal.recipe.macros(for: meal.servingMultiplier)
        }
    }
}

struct MealPlanWeek: Codable, Hashable {
    var weekStartDate: Date
    var days: [MealPlanDay]
}

@Model
final class FoodIntakeLog {
    @Attribute(.unique) var id: UUID
    var consumedAt: Date
    var entryText: String
    var estimatedTitle: String
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var calories: Double
    var confidence: Double
    @Attribute(.externalStorage) var photoJPEGData: Data?
    var source: String
    var createdAt: Date
    var updatedAt: Date

    var macros: MacroBreakdown {
        MacroBreakdown(proteinG: proteinG, carbsG: carbsG, fatG: fatG, calories: calories)
    }

    init(
        id: UUID = UUID(),
        consumedAt: Date = .now,
        entryText: String,
        estimatedTitle: String,
        macros: MacroBreakdown,
        confidence: Double,
        photoJPEGData: Data? = nil,
        source: String,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.consumedAt = consumedAt
        self.entryText = entryText
        self.estimatedTitle = estimatedTitle
        self.proteinG = macros.proteinG
        self.carbsG = macros.carbsG
        self.fatG = macros.fatG
        self.calories = macros.calories
        self.confidence = confidence
        self.photoJPEGData = photoJPEGData
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@Model
final class MealPlanWeekRecord {
    @Attribute(.unique) var id: UUID
    var weekStartDate: Date
    var jsonPayload: String
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        weekStartDate: Date,
        jsonPayload: String,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.weekStartDate = weekStartDate
        self.jsonPayload = jsonPayload
        self.updatedAt = updatedAt
    }
}

@Model
final class UserSavedMeal {
    @Attribute(.unique) var id: UUID
    var name: String
    var mealSlot: String
    var ingredientsJSON: String
    var instructionsJSON: String?
    var dietTagsJSON: String?
    var sourceRecipeID: String?
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var calories: Double
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        mealSlot: MealSlot,
        ingredients: [RecipeIngredient],
        macros: MacroBreakdown,
        instructions: [String] = [],
        dietTags: [String] = [],
        sourceRecipeID: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.mealSlot = mealSlot.rawValue
        self.ingredientsJSON = (try? String(data: JSONEncoder().encode(ingredients), encoding: .utf8)) ?? "[]"
        self.instructionsJSON = instructions.isEmpty ? nil : ((try? String(data: JSONEncoder().encode(instructions), encoding: .utf8)) ?? "[]")
        self.dietTagsJSON = dietTags.isEmpty ? nil : ((try? String(data: JSONEncoder().encode(dietTags), encoding: .utf8)) ?? "[]")
        self.sourceRecipeID = sourceRecipeID
        self.proteinG = macros.proteinG
        self.carbsG = macros.carbsG
        self.fatG = macros.fatG
        self.calories = macros.calories
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var mealSlotEnum: MealSlot {
        MealSlot(rawValue: mealSlot) ?? .lunch
    }

    var ingredients: [RecipeIngredient] {
        guard let data = ingredientsJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([RecipeIngredient].self, from: data) else {
            return []
        }
        return decoded
    }

    var savedInstructions: [String] {
        guard let instructionsJSON,
              let data = instructionsJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }

    var savedDietTags: [String] {
        guard let dietTagsJSON,
              let data = dietTagsJSON.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }

    var macros: MacroBreakdown {
        MacroBreakdown(proteinG: proteinG, carbsG: carbsG, fatG: fatG, calories: calories)
    }

    var asRecipe: Recipe {
        Recipe(
            id: "user-\(id.uuidString)",
            title: name,
            mealSlot: mealSlotEnum,
            baseServings: 1,
            ingredients: ingredients,
            macrosPerServing: macros,
            instructions: savedInstructions.isEmpty ? ["Cook using your preferred method and portions."] : savedInstructions,
            dietTags: savedDietTags.isEmpty ? ["user-saved"] : savedDietTags
        )
    }
}
