import Foundation

enum IngredientCanonicalizer {
    private static let aliases: [String: String] = [
        "capsicum": "bell pepper",
        "bell peppers": "bell pepper",
        "chickpeas": "chickpea",
        "garbanzo beans": "chickpea",
        "scallions": "green onion",
        "spring onion": "green onion"
    ]

    static func canonicalize(_ raw: String) -> String {
        let cleaned = raw
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return aliases[cleaned] ?? cleaned
    }
}
