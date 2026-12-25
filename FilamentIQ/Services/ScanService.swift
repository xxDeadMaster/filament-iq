import FilamentIQCore
import Foundation
import SwiftData
import UIKit
import Vision

/// The filament list that ships with the app, read once and then kept.
enum CatalogStore {
    enum CatalogError: LocalizedError {
        case missing
        var errorDescription: String? { "The filament list inside the app could not be read. Reinstall the app over this one." }
    }

    private static let loading = Task.detached(priority: .userInitiated) { () throws -> FilamentCatalog in
        guard let url = Bundle.main.url(forResource: "filament-catalog", withExtension: "bin"),
              let packed = try? Data(contentsOf: url),
              let data = try? (packed as NSData).decompressed(using: .zlib) as Data,
              let text = String(data: data, encoding: .utf8) else { throw CatalogError.missing }
        return FilamentCatalog(text: text)
    }

    static func load() async throws -> FilamentCatalog { try await loading.value }
}

/// Everything known about something that was scanned, ready to be added to stock.
struct ScannedProduct: Equatable {
    enum Source: Equatable { case barcode, label, chosen, labelOnly }

    var brand = ""
    var typeName = ""
    var productName = ""
    var colorName = ""
    var colorHex = ""
    var technology = PrintTechnology.fdm
    /// Grams for filament, milliliters for resin.
    var amount: Decimal?
    var emptySpoolGrams: Decimal?
    var diameter: Decimal?
    var density: Decimal?
    var printTemperatures: ClosedRange<Int>?
    var bedTemperatures: ClosedRange<Int>?
    var shopLink: String?
    var barcode: String?
    var source = Source.labelOnly

    /// Enough to be added without opening the form.
    var isComplete: Bool {
        !brand.isEmpty && !typeName.isEmpty && !colorName.isEmpty && amount != nil && density != nil && (technology == .resin || diameter != nil)
    }

    init() {}

    init(_ item: CatalogItem, size: CatalogItem.Size?, source: Source, barcode: String? = nil) {
        brand = item.brand
        typeName = item.typeName
        // "PLA" by "PLA" says nothing more.
        productName = item.product.caseInsensitiveCompare(item.typeName) == .orderedSame ? "" : item.product
        colorName = item.color
        colorHex = item.hex
        amount = size?.grams
        emptySpoolGrams = size?.emptySpoolGrams
        diameter = size?.diameter
        density = item.density
        printTemperatures = item.printTemperatures
        bedTemperatures = item.bedTemperatures
        shopLink = item.shopLink
        self.barcode = barcode ?? size?.barcodes.first
        self.source = source
    }

    /// Only what is printed on the label. Nothing is made up.
    init(_ reading: LabelReading, barcode: String?, typicalDensity: (String) -> Int?) {
        let isResin = reading.isResin?.value ?? (reading.milliliters != nil)
        technology = isResin ? .resin : .fdm
        brand = reading.brand?.value ?? ""
        typeName = reading.materialType?.value ?? ""
        colorName = reading.color?.value ?? ""
        amount = isResin ? reading.milliliters?.value : reading.grams?.value
        diameter = isResin ? nil : reading.diameter?.value
        density = reading.density?.value ?? typicalDensity(typeName).map { Decimal($0) / 1_000_000 }
        self.barcode = barcode
    }

    var notes: String {
        var lines: [String] = []
        if let print = printTemperatures {
            let bed = bedTemperatures.map { ", bed \(Self.degrees($0))" } ?? ""
            lines.append("Print at \(Self.degrees(print))\(bed)")
        }
        if let barcode { lines.append("Barcode \(barcode)") }
        if let shopLink { lines.append("Buy again: \(shopLink)") }
        return lines.joined(separator: "\n")
    }

    static func degrees(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound ? "\(range.lowerBound) °C" : "\(range.lowerBound) to \(range.upperBound) °C"
    }

    func materialDraft(photo: Data?, locale: Locale = .current) -> MaterialDraft {
        var draft = MaterialDraft(locale: locale)
        draft.technology = technology
        draft.typeName = typeName
        draft.isCustomType = typeName.isEmpty || !MaterialProfileService.builtIn.contains { $0.name == typeName }
        draft.brand = brand
        draft.productName = productName
        draft.colorName = colorName
        draft.colorHex = colorHex
        draft.density = density.map { DecimalInput.text(for: $0, locale: locale) } ?? ""
        draft.diameter = diameter.map { DecimalInput.text(for: $0, locale: locale) } ?? ""
        draft.notes = notes
        draft.photo = photo
        return draft
    }

    func stockDraft(count: Int = 1, price: String = "", locale: Locale = .current) -> PurchaseDraft {
        var draft = PurchaseDraft()
        draft.count = String(count)
        draft.price = price
        draft.amount = amount.map { DecimalInput.text(for: $0, locale: locale) } ?? ""
        draft.emptyWeight = emptySpoolGrams.map { DecimalInput.text(for: $0, locale: locale) } ?? ""
        return draft
    }
}

@MainActor
enum ScanService {
    struct Reading {
        var lines: [String] = []
        var barcodes: [String] = []
    }

    enum Outcome {
        /// One of the user's own spool labels.
        case spool(MaterialPurchase)
        case found(ScannedProduct, others: [CatalogItem])
        /// Similar products, none of them certain. The label's own words are kept as well.
        case unsure(ScannedProduct, [CatalogItem])
        case unknownBarcode(String)
        case nothing
    }

    /// Works out what was scanned, from the most to the least certain clue.
    static func identify(_ reading: Reading, catalog: FilamentCatalog, context: ModelContext) throws -> Outcome {
        for code in reading.barcodes {
            if let id = SpoolLink.id(in: code) {
                guard let spool = try spool(id, context) else { continue }
                return .spool(spool)
            }
        }
        let codes = reading.barcodes.map(FilamentCatalog.barcodeKey).filter { (8...14).contains($0.count) }
        for code in codes {
            if let match = catalog.match(barcode: code) { return .found(ScannedProduct(match.item, size: match.size, source: .barcode, barcode: code), others: []) }
        }
        // A barcode that the list does not know, but that was added by hand before.
        for code in codes {
            if let known = try context.fetch(FetchDescriptor<Material>()).first(where: { $0.notes.contains("Barcode \(code)") }) {
                return .found(ScannedProduct(known, barcode: code), others: [])
            }
        }
        guard !reading.lines.isEmpty else { return codes.first.map(Outcome.unknownBarcode) ?? .nothing }

        let profiles = try context.fetch(FetchDescriptor<MaterialProfile>())
        let label = ScannedProduct(LabelParser.read(reading.lines), barcode: codes.first) { name in
            profiles.first { $0.name == name }?.densityMicros
        }
        let matches = catalog.matches(label: reading.lines)
        if let best = matches.first, best.isCertain {
            return .found(ScannedProduct(best.item, size: best.size, source: .label, barcode: codes.first), others: matches.dropFirst().map(\.item))
        }
        if !matches.isEmpty { return .unsure(label, matches.map(\.item)) }
        return label.brand.isEmpty && label.typeName.isEmpty ? .nothing : .unsure(label, [])
    }

    static func spool(_ id: UUID, _ context: ModelContext) throws -> MaterialPurchase? {
        var request = FetchDescriptor<MaterialPurchase>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    /// The same product in stock already, so that a new spool joins it.
    static func existing(_ product: ScannedProduct, _ context: ModelContext) throws -> Material? {
        func same(_ left: String, _ right: String) -> Bool { left.trimmed.caseInsensitiveCompare(right.trimmed) == .orderedSame }
        return try context.fetch(FetchDescriptor<Material>()).first {
            !$0.isArchived && $0.technology == product.technology && same($0.brand, product.brand) && same($0.typeName, product.typeName)
                && same($0.colorName, product.colorName) && same($0.productName, product.productName)
        }
    }

    enum AddError: LocalizedError {
        case incomplete(String)
        var errorDescription: String? { if case .incomplete(let text) = self { text } else { nil } }
    }

    /// Adds the product with everything that is known, and returns the new spools.
    static func add(
        _ product: ScannedProduct, count: Int, price: String, photo: Data?, currencyCode: String, context: ModelContext, locale: Locale = .current
    ) throws -> [MaterialPurchase] {
        let service = InventoryService(context: context)
        let stock: PurchaseDraft.Values
        switch product.stockDraft(count: count, price: price, locale: locale).validated(currencyCode: currencyCode, locale: locale) {
        case .success(let values): stock = values
        case .failure(let errors): throw AddError.incomplete(errors.messages.values.first ?? "Check the amounts.")
        }
        let material: Material
        let before: Set<UUID>
        if let known = try existing(product, context) {
            before = Set(known.purchases.map(\.id))
            try service.addStock(stock, to: known, currencyCode: currencyCode)
            material = known
        } else {
            before = []
            switch product.materialDraft(photo: photo, locale: locale).validated(locale: locale) {
            case .success(let values): material = try service.save(values, to: nil, firstStock: stock, currencyCode: currencyCode)
            case .failure(let errors): throw AddError.incomplete(errors.messages.values.first ?? "Check the details.")
            }
        }
        return material.purchases.filter { !before.contains($0.id) }
    }
}

extension ScannedProduct {
    init(_ material: Material, barcode: String) {
        self.init()
        brand = material.brand
        typeName = material.typeName
        productName = material.productName
        colorName = material.colorName
        colorHex = material.colorHex
        technology = material.technology
        let last = material.purchases.max { $0.purchaseDate < $1.purchaseDate }
        amount = last.map { Decimal($0.originalMicros) / 1_000_000 }
        emptySpoolGrams = last.flatMap { $0.emptyContainerMicros > 0 ? Decimal($0.emptyContainerMicros) / 1_000_000 : nil }
        diameter = material.diameterMicros > 0 ? Decimal(material.diameterMicros) / 1_000_000 : nil
        density = Decimal(material.densityMicros) / 1_000_000
        self.barcode = barcode
        source = .barcode
    }
}

/// The address inside the QR code on a printed spool label.
enum SpoolLink {
    static func url(for purchase: MaterialPurchase) -> String { "filamentiq://spool/\(purchase.id.uuidString)" }

    static func id(in text: String) -> UUID? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "filamentiq", url.host() == "spool" else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}

extension Material {
    /// The saved shop page, or a web search for exactly this product.
    var buyAgainLink: URL? {
        let saved = notes.split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("https://") }
        if let saved, let url = URL(string: String(saved)) { return url }
        var search = URLComponents(string: "https://www.google.com/search")
        let words = [brand, productName, typeName, colorName, technology == .fdm ? "filament" : ""].filter { !$0.isEmpty }.joined(separator: " ")
        search?.queryItems = [URLQueryItem(name: "q", value: words)]
        return search?.url
    }

    var hasSavedShop: Bool { notes.contains("https://") }

    /// The line about temperatures, for a printed label.
    var printHint: String? { notes.split(separator: "\n").first { $0.hasPrefix("Print at") }.map(String.init) }
}
