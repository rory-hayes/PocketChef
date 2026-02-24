import Foundation

struct PlanCandidate {
    var days: [MealPlanDay]
    var score: Double
    var usedRecipeIDs: Set<String>
}

enum PlannerEngine {
    static func makeWeekStart(from date: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return calendar.date(from: components) ?? date
    }

    static func generate(
        startDate: Date,
        mealSlots: [MealSlot],
        recipesBySlot: [MealSlot: [Recipe]],
        pantryItems: [PantryItem],
        goal: MacroGoal,
        beamWidth: Int = 6
    ) -> MealPlanWeek {
        let weekStart = makeWeekStart(from: startDate)
        let calendar = Calendar.current
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }

        var candidates: [PlanCandidate] = [PlanCandidate(days: [], score: 0, usedRecipeIDs: [])]

        for date in dates {
            var dayOptions: [[PlannedMeal]] = [[]]

            for slot in mealSlots {
                let slotRecipes = recipesBySlot[slot] ?? []
                if slotRecipes.isEmpty { continue }

                dayOptions = dayOptions.flatMap { option in
                    slotRecipes.prefix(4).map { recipe in
                        var next = option
                        next.append(PlannedMeal(slot: slot, recipe: recipe, servingMultiplier: 1.0))
                        return next
                    }
                }
            }

            var nextCandidates: [PlanCandidate] = []
            for candidate in candidates {
                var expansions: [PlanCandidate] = []
                var strictExpansions: [PlanCandidate] = []

                for meals in dayOptions {
                    let day = MealPlanDay(date: date, meals: meals)
                    let dailyScore = score(day: day, pantryItems: pantryItems, goal: goal, usedRecipeIDs: candidate.usedRecipeIDs)
                    var newCandidate = candidate
                    newCandidate.days.append(day)
                    newCandidate.score += dailyScore
                    for meal in meals {
                        newCandidate.usedRecipeIDs.insert(meal.recipe.id)
                    }
                    expansions.append(newCandidate)

                    if MacroEvaluator.evaluateDaily(total: day.macroTotal, goal: goal).allMatch {
                        strictExpansions.append(newCandidate)
                    }
                }

                nextCandidates.append(contentsOf: strictExpansions.isEmpty ? expansions : strictExpansions)
            }

            candidates = Array(nextCandidates.sorted { $0.score > $1.score }.prefix(beamWidth))
        }

        let best = candidates.max { $0.score < $1.score } ?? PlanCandidate(days: [], score: 0, usedRecipeIDs: [])
        return MealPlanWeek(weekStartDate: weekStart, days: best.days)
    }

    private static func score(day: MealPlanDay, pantryItems: [PantryItem], goal: MacroGoal, usedRecipeIDs: Set<String>) -> Double {
        let macroScore = MacroEvaluator.macroFitScore(total: day.macroTotal, goal: goal)
        let wasteScore = day.meals.reduce(0.0) { partial, meal in
            partial + WasteScorer.wasteReductionScore(for: meal.recipe, pantryItems: pantryItems)
        } / max(Double(day.meals.count), 1)

        let pantryCoverage = day.meals.flatMap { $0.recipe.ingredients }.reduce(0.0) { partial, ingredient in
            let hasMatch = pantryItems.contains { $0.canonicalName == ingredient.canonicalName && $0.baseUnit == ingredient.baseUnit && $0.quantityBaseUnit > 0 }
            return partial + (hasMatch ? 1.0 : 0.0)
        }
        let ingredientCount = day.meals.flatMap { $0.recipe.ingredients }.count
        let pantryCoverageScore = ingredientCount > 0 ? pantryCoverage / Double(ingredientCount) : 0
        let varietyScore = dayVarietyScore(day: day, usedRecipeIDs: usedRecipeIDs)

        return (macroScore * 0.45) + (wasteScore * 0.35) + (pantryCoverageScore * 0.15) + (varietyScore * 0.05)
    }

    private static func dayVarietyScore(day: MealPlanDay, usedRecipeIDs: Set<String>) -> Double {
        guard !day.meals.isEmpty else { return 1.0 }

        let novelty = day.meals.reduce(0.0) { partial, meal in
            partial + (usedRecipeIDs.contains(meal.recipe.id) ? 0.3 : 1.0)
        }
        return novelty / Double(day.meals.count)
    }
}
