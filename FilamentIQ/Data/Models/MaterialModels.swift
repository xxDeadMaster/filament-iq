import Foundation
import SwiftData

// Storage rules used by every model:
// - "Minor" is money in the currency's smallest unit (cents for USD).
// - "Micros" is a rate, percentage or quantity in whole millionths.
// - Quantities are grams for filament and milliliters for resin.
// - Every property has a default so later schema versions can migrate easily.

/// Default properties for a material type such as PLA, PETG or a custom type.
@Model
final class MaterialProfile {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var technologyRaw: String = PrintTechnology.fdm.rawValue
    var densityMicros: Int = 0
    var isCustom: Bool = false
    var createdAt: Date = Date.now

    @Relationship(deleteRule: .nullify, inverse: \Material.profile)
    var materials: [Material] = []

    init(name: String, technology: PrintTechnology, densityMicros: Int, isCustom: Bool = false) {
        self.name = name
        self.technologyRaw = technology.rawValue
        self.densityMicros = densityMicros
        self.isCustom = isCustom
    }

    var technology: PrintTechnology {
        get { PrintTechnology(rawValue: technologyRaw) ?? .fdm }
        set { technologyRaw = newValue.rawValue }
    }
}

/// A product the business stocks: one brand, type and color.
@Model
final class Material {
    @Attribute(.unique) var id: UUID = UUID()
    var brand: String = ""
    var productName: String = ""
    var technologyRaw: String = PrintTechnology.fdm.rawValue
    var typeName: String = ""
    var colorName: String = ""
    var colorHex: String = ""
    var densityMicros: Int = 0
    var diameterMicros: Int = 0
    var lowStockThresholdMicros: Int = 0
    var notes: String = ""
    @Attribute(.externalStorage) var photo: Data?
    var isArchived: Bool = false
    var isDemo: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var profile: MaterialProfile?

    @Relationship(deleteRule: .cascade, inverse: \MaterialPurchase.material)
    var purchases: [MaterialPurchase] = []

    @Relationship(deleteRule: .nullify, inverse: \JobMaterial.material)
    var plannedUses: [JobMaterial] = []

    init(brand: String, typeName: String, colorName: String, technology: PrintTechnology) {
        self.brand = brand
        self.typeName = typeName
        self.colorName = colorName
        self.technologyRaw = technology.rawValue
    }

    var technology: PrintTechnology {
        get { PrintTechnology(rawValue: technologyRaw) ?? .fdm }
        set { technologyRaw = newValue.rawValue }
    }
}

/// One physical spool or bottle, with its own price and remaining amount.
@Model
final class MaterialPurchase {
    @Attribute(.unique) var id: UUID = UUID()
    var purchaseDate: Date = Date.now
    var supplier: String = ""
    var storageLocation: String = ""
    var priceMinor: Int = 0
    var currencyCode: String = "USD"
    var originalMicros: Int = 0
    /// Kept for speed. Only InventoryService may change it.
    var remainingMicros: Int = 0
    var emptyContainerMicros: Int = 0
    var notes: String = ""
    var createdAt: Date = Date.now

    var material: Material?

    @Relationship(deleteRule: .nullify, inverse: \MaterialUsage.purchase)
    var usages: [MaterialUsage] = []

    init(priceMinor: Int, currencyCode: String, originalMicros: Int, purchaseDate: Date = .now) {
        self.priceMinor = priceMinor
        self.currencyCode = currencyCode
        self.originalMicros = originalMicros
        self.remainingMicros = originalMicros
        self.purchaseDate = purchaseDate
    }
}

/// One change to a spool or bottle. Together these are the usage history.
@Model
final class MaterialUsage {
    @Attribute(.unique) var id: UUID = UUID()
    var date: Date = Date.now
    /// Positive when material is used, negative when a correction adds it back.
    var amountMicros: Int = 0
    var costMinor: Int = 0
    var currencyCode: String = "USD"
    var reasonRaw: String = UsageReason.print.rawValue
    var notes: String = ""

    var purchase: MaterialPurchase?
    var run: PrintRun?

    init(amountMicros: Int, costMinor: Int, currencyCode: String, reason: UsageReason, date: Date = .now) {
        self.amountMicros = amountMicros
        self.costMinor = costMinor
        self.currencyCode = currencyCode
        self.reasonRaw = reason.rawValue
        self.date = date
    }

    var reason: UsageReason {
        get { UsageReason(rawValue: reasonRaw) ?? .manual }
        set { reasonRaw = newValue.rawValue }
    }
}
