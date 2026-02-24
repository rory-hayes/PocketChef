import Foundation
import SwiftData

struct ShoppingListItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var ingredientKey: String
    var displayName: String
    var category: String
    var missingQtyBaseUnit: Double
    var baseUnit: String
    var displayQty: String
    var checked: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case ingredientKey
        case displayName
        case category
        case missingQtyBaseUnit
        case baseUnit
        case displayQty
        case checked
    }

    init(
        id: UUID = UUID(),
        ingredientKey: String,
        displayName: String,
        category: String = "Other",
        missingQtyBaseUnit: Double,
        baseUnit: String,
        displayQty: String,
        checked: Bool
    ) {
        self.id = id
        self.ingredientKey = ingredientKey
        self.displayName = displayName
        self.category = category
        self.missingQtyBaseUnit = missingQtyBaseUnit
        self.baseUnit = baseUnit
        self.displayQty = displayQty
        self.checked = checked
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        ingredientKey = try container.decode(String.self, forKey: .ingredientKey)
        displayName = try container.decode(String.self, forKey: .displayName)
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "Other"
        missingQtyBaseUnit = try container.decode(Double.self, forKey: .missingQtyBaseUnit)
        baseUnit = try container.decode(String.self, forKey: .baseUnit)
        displayQty = try container.decode(String.self, forKey: .displayQty)
        checked = try container.decodeIfPresent(Bool.self, forKey: .checked) ?? false
    }
}

@Model
final class ShoppingPurchaseEvent {
    @Attribute(.unique) var id: UUID
    var sessionID: String
    var ingredientKey: String
    var qtyBaseUnit: Double
    var baseUnit: String
    var pantryItemID: UUID?
    var pantryQuantityAfterApply: Double?
    var appliedAt: Date

    init(
        id: UUID = UUID(),
        sessionID: String,
        ingredientKey: String,
        qtyBaseUnit: Double,
        baseUnit: String,
        pantryItemID: UUID? = nil,
        pantryQuantityAfterApply: Double? = nil,
        appliedAt: Date = .now
    ) {
        self.id = id
        self.sessionID = sessionID
        self.ingredientKey = ingredientKey
        self.qtyBaseUnit = qtyBaseUnit
        self.baseUnit = baseUnit
        self.pantryItemID = pantryItemID
        self.pantryQuantityAfterApply = pantryQuantityAfterApply
        self.appliedAt = appliedAt
    }
}
