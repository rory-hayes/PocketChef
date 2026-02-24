import Foundation

struct PantryRemixSwap: Hashable {
    var fromDisplayName: String
    var fromCanonicalName: String
    var toDisplayName: String
    var toCanonicalName: String
    var quantityBaseUnit: Double
    var baseUnit: String
}

struct PantryRemixResult {
    var remixedIngredients: [RecipeIngredient]
    var swaps: [PantryRemixSwap]
    var unresolvedShortage: [String: Double]
}

enum PantryMath {
    private static let substitutionGroups: [Set<String>] = [
        ["bell pepper", "red pepper", "green pepper", "yellow pepper", "orange pepper", "capsicum"],
        ["white rice", "brown rice", "jasmine rice", "basmati rice", "rice"],
        ["black beans", "kidney beans", "pinto beans", "cannellini beans", "chickpea", "beans"],
        ["spinach", "kale", "chard", "lettuce", "romaine", "mixed greens", "arugula"],
        ["lemon", "lime"],
        ["olive oil", "avocado oil", "canola oil", "vegetable oil"],
        ["ground turkey", "ground chicken", "ground beef", "lean ground beef"],
        ["greek yogurt", "plain yogurt", "skyr"],
    ]

    static func deduct(pantry: [PantryItem], ingredients: [RecipeIngredient]) -> [UUID: Double] {
        var deltas: [UUID: Double] = [:]
        for ingredient in ingredients {
            var remaining = ingredient.quantityBaseUnit
            for item in pantry where item.canonicalName == ingredient.canonicalName && item.baseUnit == ingredient.baseUnit {
                if remaining <= 0 { break }
                let deduction = min(max(item.quantityBaseUnit, 0), remaining)
                deltas[item.id, default: 0] -= deduction
                remaining -= deduction
            }
        }
        return deltas
    }

    static func shortage(pantry: [PantryItem], ingredients: [RecipeIngredient]) -> [String: Double] {
        var required: [String: (Double, String)] = [:]
        for ingredient in ingredients {
            let key = "\(ingredient.canonicalName)|\(ingredient.baseUnit)"
            required[key, default: (0, ingredient.baseUnit)].0 += ingredient.quantityBaseUnit
        }

        var available: [String: Double] = [:]
        for item in pantry where item.wasteStatusEnum == .active {
            let key = "\(item.canonicalName)|\(item.baseUnit)"
            available[key, default: 0] += item.quantityBaseUnit
        }

        var shortage: [String: Double] = [:]
        for (key, req) in required {
            let missing = max(0, req.0 - (available[key] ?? 0))
            if missing > 0 {
                shortage[key] = missing
            }
        }
        return shortage
    }

    static func remix(ingredients: [RecipeIngredient], pantry: [PantryItem]) -> PantryRemixResult {
        let initialShortage = shortage(pantry: pantry, ingredients: ingredients)
        guard !initialShortage.isEmpty else {
            return PantryRemixResult(remixedIngredients: ingredients, swaps: [], unresolvedShortage: [:])
        }

        let activePantry = pantry.filter { $0.wasteStatusEnum == .active && $0.quantityBaseUnit > 0 }

        var requiredByKey: [String: Double] = [:]
        for ingredient in ingredients {
            let key = "\(ingredient.canonicalName)|\(ingredient.baseUnit)"
            requiredByKey[key, default: 0] += ingredient.quantityBaseUnit
        }

        var availableByKey: [String: Double] = [:]
        for item in activePantry {
            let key = "\(item.canonicalName)|\(item.baseUnit)"
            availableByKey[key, default: 0] += item.quantityBaseUnit
        }

        var spareByKey: [String: Double] = [:]
        for (key, qty) in availableByKey {
            spareByKey[key] = max(0, qty - (requiredByKey[key] ?? 0))
        }

        var remixedIngredients = ingredients
        var swaps: [PantryRemixSwap] = []
        var unresolved: [String: Double] = [:]

        for (shortageKey, shortageQty) in initialShortage.sorted(by: { $0.key < $1.key }) {
            guard let (missingCanonical, baseUnit) = parseIngredientKey(shortageKey) else {
                unresolved[shortageKey] = shortageQty
                continue
            }

            var remainingMissing = shortageQty
            let fromDisplayName = displayName(for: missingCanonical, pantry: activePantry, baseUnit: baseUnit)
            let candidateKeys = spareByKey.keys
                .sorted()
                .filter { candidateKey in
                    guard let (candidateCanonical, candidateUnit) = parseIngredientKey(candidateKey) else {
                        return false
                    }
                    guard candidateUnit == baseUnit, candidateCanonical != missingCanonical else {
                        return false
                    }
                    guard let spareQty = spareByKey[candidateKey], spareQty > 0 else {
                        return false
                    }
                    return isSafeSubstitution(missingCanonicalName: missingCanonical, candidateCanonicalName: candidateCanonical)
                }

            for candidateKey in candidateKeys {
                guard remainingMissing > 0 else { break }
                guard let spareQty = spareByKey[candidateKey], spareQty > 0 else { continue }
                guard let (candidateCanonical, candidateUnit) = parseIngredientKey(candidateKey) else { continue }

                let substitutionQty = min(remainingMissing, spareQty)
                guard substitutionQty > 0 else { continue }

                applySubstitution(
                    ingredients: &remixedIngredients,
                    fromCanonicalName: missingCanonical,
                    baseUnit: baseUnit,
                    toCanonicalName: candidateCanonical,
                    toDisplayName: displayName(for: candidateCanonical, pantry: activePantry, baseUnit: candidateUnit),
                    quantityBaseUnit: substitutionQty
                )

                swaps.append(
                    PantryRemixSwap(
                        fromDisplayName: fromDisplayName,
                        fromCanonicalName: missingCanonical,
                        toDisplayName: displayName(for: candidateCanonical, pantry: activePantry, baseUnit: candidateUnit),
                        toCanonicalName: candidateCanonical,
                        quantityBaseUnit: substitutionQty,
                        baseUnit: baseUnit
                    )
                )

                spareByKey[candidateKey] = spareQty - substitutionQty
                remainingMissing -= substitutionQty
            }

            if remainingMissing > 0 {
                unresolved["\(missingCanonical)|\(baseUnit)"] = remainingMissing
            }
        }

        remixedIngredients.removeAll { $0.quantityBaseUnit <= 0.0001 }
        return PantryRemixResult(
            remixedIngredients: remixedIngredients,
            swaps: swaps,
            unresolvedShortage: unresolved
        )
    }

    static func upsertPantryItem(
        pantry: [PantryItem],
        canonicalName: String,
        displayName: String,
        qtyBaseUnit: Double,
        baseUnit: String,
        source: PantryItemSource,
        displayPreference: DisplayUnitPreference,
        estimatedShelfLifeDays: Int
    ) -> PantryItem {
        if let existing = pantry.first(where: { $0.canonicalName == canonicalName && $0.baseUnit == baseUnit && $0.wasteStatusEnum == .active }) {
            existing.quantityBaseUnit += qtyBaseUnit
            existing.updatedAt = .now
            return existing
        }

        return PantryItem(
            name: displayName,
            canonicalName: canonicalName,
            quantityBaseUnit: qtyBaseUnit,
            baseUnit: baseUnit,
            displayUnitPreference: displayPreference,
            estimatedShelfLifeDays: estimatedShelfLifeDays,
            source: source,
            wasteStatus: .active
        )
    }

    private static func parseIngredientKey(_ key: String) -> (String, String)? {
        let parts = key.split(separator: "|").map(String.init)
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    private static func isSafeSubstitution(missingCanonicalName: String, candidateCanonicalName: String) -> Bool {
        let missing = IngredientCanonicalizer.canonicalize(missingCanonicalName)
        let candidate = IngredientCanonicalizer.canonicalize(candidateCanonicalName)

        if missing == candidate {
            return false
        }

        for group in substitutionGroups where group.contains(missing) && group.contains(candidate) {
            return true
        }

        if missing.contains("pepper") && candidate.contains("pepper") {
            return true
        }
        if missing.contains("rice") && candidate.contains("rice") {
            return true
        }
        if missing.contains("onion") && candidate.contains("onion") {
            return true
        }

        return false
    }

    private static func applySubstitution(
        ingredients: inout [RecipeIngredient],
        fromCanonicalName: String,
        baseUnit: String,
        toCanonicalName: String,
        toDisplayName: String,
        quantityBaseUnit: Double
    ) {
        var remainingToShift = quantityBaseUnit
        for index in ingredients.indices where ingredients[index].canonicalName == fromCanonicalName && ingredients[index].baseUnit == baseUnit {
            guard remainingToShift > 0 else { break }
            let shiftQty = min(ingredients[index].quantityBaseUnit, remainingToShift)
            ingredients[index].quantityBaseUnit -= shiftQty
            remainingToShift -= shiftQty
        }

        let shiftedQty = quantityBaseUnit - remainingToShift
        guard shiftedQty > 0 else { return }

        if let existingIndex = ingredients.firstIndex(where: { $0.canonicalName == toCanonicalName && $0.baseUnit == baseUnit }) {
            ingredients[existingIndex].quantityBaseUnit += shiftedQty
        } else {
            ingredients.append(
                RecipeIngredient(
                    name: toDisplayName,
                    canonicalName: toCanonicalName,
                    quantityBaseUnit: shiftedQty,
                    baseUnit: baseUnit
                )
            )
        }
    }

    private static func displayName(for canonicalName: String, pantry: [PantryItem], baseUnit: String) -> String {
        if let pantryItem = pantry.first(where: { $0.canonicalName == canonicalName && $0.baseUnit == baseUnit }) {
            return pantryItem.name
        }

        return canonicalName
            .split(separator: " ")
            .map { $0.capitalized }
            .joined(separator: " ")
    }
}
