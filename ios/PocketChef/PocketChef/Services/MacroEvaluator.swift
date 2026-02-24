import Foundation

struct MacroEvaluationResult {
    let proteinMatch: Bool
    let carbsMatch: Bool
    let fatMatch: Bool
    let caloriesMatch: Bool

    var allMatch: Bool {
        proteinMatch && carbsMatch && fatMatch && caloriesMatch
    }
}

enum MacroEvaluator {
    static func withinTolerance(value: Double, target: Double, tolerancePercent: Double) -> Bool {
        guard target > 0 else { return value == 0 }
        let tolerance = target * (tolerancePercent / 100.0)
        return (target - tolerance)...(target + tolerance) ~= value
    }

    static func evaluateDaily(total: MacroBreakdown, goal: MacroGoal) -> MacroEvaluationResult {
        let tolerance = Double(goal.tolerancePercent)
        return MacroEvaluationResult(
            proteinMatch: withinTolerance(value: total.proteinG, target: Double(goal.proteinG), tolerancePercent: tolerance),
            carbsMatch: withinTolerance(value: total.carbsG, target: Double(goal.carbsG), tolerancePercent: tolerance),
            fatMatch: withinTolerance(value: total.fatG, target: Double(goal.fatG), tolerancePercent: tolerance),
            caloriesMatch: withinTolerance(value: total.calories, target: Double(goal.calories), tolerancePercent: tolerance)
        )
    }

    static func macroFitScore(total: MacroBreakdown, goal: MacroGoal) -> Double {
        let scoreProtein = scoreComponent(total.proteinG, target: Double(goal.proteinG), tolerancePercent: Double(goal.tolerancePercent))
        let scoreCarbs = scoreComponent(total.carbsG, target: Double(goal.carbsG), tolerancePercent: Double(goal.tolerancePercent))
        let scoreFat = scoreComponent(total.fatG, target: Double(goal.fatG), tolerancePercent: Double(goal.tolerancePercent))
        let scoreCalories = scoreComponent(total.calories, target: Double(goal.calories), tolerancePercent: Double(goal.tolerancePercent))
        return (scoreProtein + scoreCarbs + scoreFat + scoreCalories) / 4.0
    }

    private static func scoreComponent(_ value: Double, target: Double, tolerancePercent: Double) -> Double {
        guard target > 0 else { return 1.0 }
        let diffRatio = abs(value - target) / target
        let toleranceRatio = tolerancePercent / 100.0

        if diffRatio <= toleranceRatio {
            return 1.0
        }

        let over = diffRatio - toleranceRatio
        return max(0, 1.0 - over * 2)
    }
}

enum BodyWeightUnit: String, CaseIterable, Identifiable {
    case lb
    case kg

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lb: return "lb"
        case .kg: return "kg"
        }
    }

    func toKilograms(_ value: Double) -> Double {
        switch self {
        case .lb:
            return value / 2.20462
        case .kg:
            return value
        }
    }

    func fromKilograms(_ value: Double) -> Double {
        switch self {
        case .lb:
            return value * 2.20462
        case .kg:
            return value
        }
    }
}

enum ActivityLevel: String, CaseIterable, Identifiable {
    case sedentary
    case light
    case moderate
    case active

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sedentary: return "Sedentary"
        case .light: return "Light"
        case .moderate: return "Moderate"
        case .active: return "Active"
        }
    }

    var shortLabel: String {
        switch self {
        case .sedentary: return "Low"
        case .light: return "Light"
        case .moderate: return "Moderate"
        case .active: return "High"
        }
    }

    var calorieFactor: Double {
        switch self {
        case .sedentary: return 28
        case .light: return 31
        case .moderate: return 34
        case .active: return 37
        }
    }
}

struct MacroRecommendation: Equatable {
    var proteinG: Int
    var carbsG: Int
    var fatG: Int
    var calories: Int
    var directionLabel: String
}

enum MacroRecommendationEngine {
    static func recommend(
        currentWeight: Double,
        goalWeight: Double,
        weightUnit: BodyWeightUnit,
        activityLevel: ActivityLevel,
        diabeticFriendly: Bool
    ) -> MacroRecommendation {
        let currentKg = clamp(weightUnit.toKilograms(currentWeight), min: 35, max: 250)
        let goalKg = clamp(weightUnit.toKilograms(goalWeight), min: 35, max: 250)
        let deltaKg = goalKg - currentKg

        let maintenanceCalories = currentKg * activityLevel.calorieFactor

        let targetCalories: Double
        let direction: String
        if deltaKg < -0.5 {
            direction = "Fat-loss target"
            targetCalories = maintenanceCalories - min(500, max(220, abs(deltaKg) * 18))
        } else if deltaKg > 0.5 {
            direction = "Muscle-gain target"
            targetCalories = maintenanceCalories + min(400, max(180, abs(deltaKg) * 12))
        } else {
            direction = "Maintenance target"
            targetCalories = maintenanceCalories
        }

        let calories = roundToFive(clamp(targetCalories, min: 1200, max: 4200))

        let proteinPerKg: Double
        if deltaKg < -0.5 {
            proteinPerKg = 2.0
        } else if deltaKg > 0.5 {
            proteinPerKg = 1.8
        } else {
            proteinPerKg = 1.7
        }

        let protein = roundToFive(max(90, proteinPerKg * currentKg))
        var fat = roundToFive(clamp(0.8 * goalKg, min: 45, max: 120))

        let proteinCalories = Double(protein) * 4
        var remainingCalories = Double(calories) - proteinCalories - Double(fat) * 9

        if remainingCalories < 320 {
            let missingCalories = 320 - remainingCalories
            let maxFatReduction = Double(max(fat - 40, 0)) * 9
            let fatReductionCalories = min(missingCalories, maxFatReduction)
            fat = roundToFive(Double(fat) - (fatReductionCalories / 9))
            remainingCalories = Double(calories) - proteinCalories - Double(fat) * 9
        }

        var carbs = roundToFive(max(80, remainingCalories / 4))

        if diabeticFriendly {
            let carbCap = max(80, (Double(calories) * 0.38) / 4)
            if Double(carbs) > carbCap {
                carbs = roundToFive(carbCap)
                let adjustedFatCalories = Double(calories) - proteinCalories - Double(carbs) * 4
                fat = roundToFive(clamp(adjustedFatCalories / 9, min: 40, max: 130))
            }
        }

        return MacroRecommendation(
            proteinG: protein,
            carbsG: carbs,
            fatG: fat,
            calories: calories,
            directionLabel: direction
        )
    }

    private static func clamp(_ value: Double, min minValue: Double, max maxValue: Double) -> Double {
        Swift.min(maxValue, Swift.max(minValue, value))
    }

    private static func roundToFive(_ value: Double) -> Int {
        Int((value / 5).rounded()) * 5
    }
}
