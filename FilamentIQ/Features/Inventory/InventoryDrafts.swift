import FilamentIQCore
import Foundation

struct MaterialDraft: Equatable {
    enum Field: Hashable { case typeName, brand, colorName, density, diameter, lowStock }

    struct Values {
        var technology: PrintTechnology
        var typeName, brand, productName, colorName, colorHex, notes: String
        var densityMicros, diameterMicros, lowStockMicros: Int
        var photo: Data?
    }

    var technology = PrintTechnology.fdm
    var typeName = "PLA"
    var isCustomType = false
    var brand = ""
    var productName = ""
    var colorName = ""
    var colorHex = ""
    var density = ""
    var diameter = ""
    var lowStock = ""
    var notes = ""
    var photo: Data?

    init(locale: Locale = .current) {
        density = FormText.micros(1_240_000, locale: locale)
        diameter = FormText.micros(1_750_000, locale: locale)
    }

    init(material: Material, locale: Locale = .current) {
        technology = material.technology
        typeName = material.typeName
        brand = material.brand
        productName = material.productName
        colorName = material.colorName
        colorHex = material.colorHex
        density = FormText.micros(material.densityMicros, locale: locale)
        diameter = FormText.micros(material.diameterMicros, locale: locale)
        lowStock = FormText.micros(material.lowStockThresholdMicros, locale: locale)
        notes = material.notes
        photo = material.photo
    }

    func validated(locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        let values = Values(
            technology: technology,
            typeName: check.required(typeName, .typeName, "Enter the material type."),
            brand: check.required(brand, .brand, "Enter the brand."),
            productName: productName.trimmed,
            colorName: check.required(colorName, .colorName, "Enter the color."),
            colorHex: colorHex,
            notes: notes.trimmed,
            densityMicros: check.micros(density, .density, maximum: 25, mustBePositive: true),
            diameterMicros: technology == .fdm
                ? check.micros(diameter, .diameter, maximum: 10, mustBePositive: true) : 0,
            lowStockMicros: check.micros(lowStock, .lowStock, maximum: 1_000_000),
            photo: photo
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

/// One or more identical spools or bottles.
struct PurchaseDraft: Equatable {
    enum Field: Hashable { case count, price, amount, emptyWeight }

    struct Values {
        var count, priceMinor, amountMicros, emptyMicros: Int
        var supplier, location, notes: String
        var date: Date
    }

    var count = "1"
    var price = ""
    var amount = "1000"
    var emptyWeight = ""
    var supplier = ""
    var location = ""
    var date = Calendar.current.startOfDay(for: .now)
    var notes = ""

    init() {}

    init(purchase: MaterialPurchase, locale: Locale = .current) {
        price = FormText.money(purchase.priceMinor, currencyCode: purchase.currencyCode, locale: locale)
        amount = FormText.micros(purchase.originalMicros, locale: locale)
        emptyWeight = FormText.micros(purchase.emptyContainerMicros, locale: locale)
        supplier = purchase.supplier
        location = purchase.storageLocation
        date = purchase.purchaseDate
        notes = purchase.notes
    }

    func validated(currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        let values = Values(
            count: check.wholeNumber(count, .count, range: 1...100),
            priceMinor: check.money(price, .price, currencyCode: currencyCode),
            amountMicros: check.micros(amount, .amount, maximum: 1_000_000, mustBePositive: true),
            emptyMicros: check.micros(emptyWeight, .emptyWeight, maximum: 100_000),
            supplier: supplier.trimmed, location: location.trimmed, notes: notes.trimmed, date: date
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

/// Search, filters and sorting for the inventory list.
struct MaterialFilter: Equatable {
    enum Show: String, CaseIterable { case all = "All", filament = "Filament", resin = "Resin", low = "Low", archived = "Archived" }
    enum Sort: String, CaseIterable { case type = "Material", brand = "Brand", color = "Color", remaining = "Least remaining" }

    var search = ""
    var show = Show.all
    var sort = Sort.type

    @MainActor
    func apply(to materials: [Material]) -> [Material] {
        let words = search.lowercased().split(separator: " ")
        return materials.filter { material in
            let matchesShow = switch show {
            case .all: !material.isArchived
            case .filament: !material.isArchived && material.technology == .fdm
            case .resin: !material.isArchived && material.technology == .resin
            case .low: !material.isArchived && material.isLowOnStock
            case .archived: material.isArchived
            }
            guard matchesShow else { return false }
            let locations = material.purchases.map(\.storageLocation)
            let text = ([material.brand, material.productName, material.typeName, material.colorName] + locations)
                .joined(separator: " ").lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        .sorted { left, right in
            if sort == .remaining && left.remainingMicros != right.remainingMicros {
                return left.remainingMicros < right.remainingMicros
            }
            return key(left) < key(right)
        }
    }

    private func key(_ material: Material) -> String {
        let parts = switch sort {
        case .type, .remaining: [material.typeName, material.brand, material.colorName]
        case .brand: [material.brand, material.typeName, material.colorName]
        case .color: [material.colorName, material.typeName, material.brand]
        }
        return parts.joined(separator: "\u{1}").lowercased()
    }
}
