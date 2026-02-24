import Foundation
import SwiftData

@Model
final class MacroGoal {
    @Attribute(.unique) var id: UUID
    var proteinG: Int
    var carbsG: Int
    var fatG: Int
    var calories: Int
    var tolerancePercent: Int
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        proteinG: Int = 140,
        carbsG: Int = 180,
        fatG: Int = 60,
        calories: Int = 2100,
        tolerancePercent: Int = 10,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.calories = calories
        self.tolerancePercent = tolerancePercent
        self.updatedAt = updatedAt
    }
}

struct MacroBreakdown: Codable, Hashable {
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var calories: Double

    static let zero = MacroBreakdown(proteinG: 0, carbsG: 0, fatG: 0, calories: 0)

    static func + (lhs: MacroBreakdown, rhs: MacroBreakdown) -> MacroBreakdown {
        MacroBreakdown(
            proteinG: lhs.proteinG + rhs.proteinG,
            carbsG: lhs.carbsG + rhs.carbsG,
            fatG: lhs.fatG + rhs.fatG,
            calories: lhs.calories + rhs.calories
        )
    }

    func scaled(by factor: Double) -> MacroBreakdown {
        MacroBreakdown(
            proteinG: proteinG * factor,
            carbsG: carbsG * factor,
            fatG: fatG * factor,
            calories: calories * factor
        )
    }
}
