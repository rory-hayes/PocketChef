import Foundation
import SwiftData

enum DisplayUnitPreference: String, Codable, CaseIterable, Identifiable {
    case us
    case metric

    var id: String { rawValue }
    var label: String {
        switch self {
        case .us: return "US"
        case .metric: return "Metric"
        }
    }
}

enum PantryItemSource: String, Codable, CaseIterable, Identifiable {
    case manual
    case shoppingCheckoff = "shopping_checkoff"
    case receiptOCR = "receipt_ocr"

    var id: String { rawValue }
}

enum PantryWasteStatus: String, Codable, CaseIterable, Identifiable {
    case active
    case consumed
    case wasted

    var id: String { rawValue }
}

enum StorageContext: String, Codable, CaseIterable, Identifiable {
    case pantry
    case fridge
    case freezer

    var id: String { rawValue }
}

@Model
final class PantryItem {
    @Attribute(.unique) var id: UUID
    var name: String
    var canonicalName: String
    var quantityBaseUnit: Double
    var baseUnit: String
    var displayUnitPreference: String
    var addedAt: Date
    var estimatedShelfLifeDays: Int
    var source: String
    var wasteStatus: String
    var storageContext: String
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        canonicalName: String,
        quantityBaseUnit: Double,
        baseUnit: String,
        displayUnitPreference: DisplayUnitPreference,
        addedAt: Date = .now,
        estimatedShelfLifeDays: Int,
        source: PantryItemSource,
        wasteStatus: PantryWasteStatus = .active,
        storageContext: StorageContext = .pantry,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.canonicalName = canonicalName
        self.quantityBaseUnit = quantityBaseUnit
        self.baseUnit = baseUnit
        self.displayUnitPreference = displayUnitPreference.rawValue
        self.addedAt = addedAt
        self.estimatedShelfLifeDays = estimatedShelfLifeDays
        self.source = source.rawValue
        self.wasteStatus = wasteStatus.rawValue
        self.storageContext = storageContext.rawValue
        self.updatedAt = updatedAt
    }

    var sourceEnum: PantryItemSource {
        PantryItemSource(rawValue: source) ?? .manual
    }

    var wasteStatusEnum: PantryWasteStatus {
        PantryWasteStatus(rawValue: wasteStatus) ?? .active
    }

    var displayUnitPreferenceEnum: DisplayUnitPreference {
        DisplayUnitPreference(rawValue: displayUnitPreference) ?? .us
    }

    var storageContextEnum: StorageContext {
        StorageContext(rawValue: storageContext) ?? .pantry
    }

    var daysInKitchen: Int {
        let days = Calendar.current.dateComponents([.day], from: addedAt, to: .now).day ?? 0
        return max(days, 0)
    }

    var urgencyScore: Double {
        WasteScorer.urgencyScore(daysInKitchen: Double(daysInKitchen), estimatedShelfLifeDays: Double(estimatedShelfLifeDays))
    }
}

@Model
final class WasteLogEntry {
    @Attribute(.unique) var id: UUID
    var pantryItemID: UUID
    var itemName: String
    var deltaBaseUnit: Double
    var baseUnit: String
    var reason: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        pantryItemID: UUID,
        itemName: String,
        deltaBaseUnit: Double,
        baseUnit: String,
        reason: String,
        createdAt: Date = .now
    ) {
        self.id = id
        self.pantryItemID = pantryItemID
        self.itemName = itemName
        self.deltaBaseUnit = deltaBaseUnit
        self.baseUnit = baseUnit
        self.reason = reason
        self.createdAt = createdAt
    }
}
