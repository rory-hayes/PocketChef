import Foundation

enum IngredientCategoryMapper {
    private static let categoryByIngredient: [String: String] = [
        "apple": "Produce",
        "banana": "Produce",
        "bell pepper": "Produce",
        "broccoli": "Produce",
        "carrot": "Produce",
        "green onion": "Produce",
        "mixed berries": "Produce",
        "spinach": "Produce",
        "tomato": "Produce",
        "chicken breast": "Protein",
        "egg": "Protein",
        "ground beef": "Protein",
        "protein powder": "Protein",
        "salmon": "Protein",
        "tuna": "Protein",
        "greek yogurt": "Dairy",
        "milk": "Dairy",
        "yogurt": "Dairy",
        "oats": "Grains",
        "pasta": "Grains",
        "quinoa": "Grains",
        "rice": "Grains",
        "chickpea": "Pantry",
        "olive oil": "Pantry",
        "peanut butter": "Pantry"
    ]

    static func category(for canonicalName: String) -> String {
        let key = IngredientCanonicalizer.canonicalize(canonicalName)
        return categoryByIngredient[key] ?? "Other"
    }

    static func inferStorageContext(for canonicalName: String) -> StorageContext {
        let key = IngredientCanonicalizer.canonicalize(canonicalName)
        let tokens = Set(
            key
                .replacingOccurrences(of: "-", with: " ")
                .split(separator: " ")
                .map { String($0) }
        )

        if freezerPhrases.contains(where: { key.contains($0) }) || !freezerTokens.isDisjoint(with: tokens) {
            return .freezer
        }

        if pantryPhrases.contains(where: { key.contains($0) }) || !pantryTokens.isDisjoint(with: tokens) {
            return .pantry
        }

        if fridgePhrases.contains(where: { key.contains($0) }) || !fridgeTokens.isDisjoint(with: tokens) {
            return .fridge
        }

        return .pantry
    }

    private static let freezerPhrases: Set<String> = [
        "frozen berries",
        "frozen fruit",
        "frozen vegetables",
        "frozen veggie",
        "ice cream",
        "ice cube",
    ]

    private static let freezerTokens: Set<String> = [
        "frozen",
        "ice",
    ]

    private static let fridgePhrases: Set<String> = [
        "chicken breast",
        "ground turkey",
        "ground beef",
        "greek yogurt",
        "cottage cheese",
        "leafy greens",
        "fresh herbs",
    ]

    private static let fridgeTokens: Set<String> = [
        "dairy",
        "milk",
        "yogurt",
        "cheese",
        "butter",
        "egg",
        "eggs",
        "chicken",
        "turkey",
        "beef",
        "pork",
        "salmon",
        "tuna",
        "shrimp",
        "spinach",
        "kale",
        "herb",
        "herbs",
        "tofu",
        "tempeh",
    ]

    private static let pantryPhrases: Set<String> = [
        "olive oil",
        "peanut butter",
        "protein powder",
        "canned beans",
        "canned tuna",
        "tomato sauce",
    ]

    private static let pantryTokens: Set<String> = [
        "oats",
        "rice",
        "quinoa",
        "pasta",
        "grain",
        "grains",
        "canned",
        "jar",
        "oil",
        "spice",
        "spices",
        "powder",
        "flour",
        "lentil",
        "lentils",
        "bean",
        "beans",
        "chickpea",
        "chickpeas",
        "seed",
        "seeds",
        "nut",
        "nuts",
    ]
}
