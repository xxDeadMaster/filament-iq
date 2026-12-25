import Foundation

/// One color of one filament, as the Open Filament Database lists it.
public struct CatalogItem: Equatable, Sendable, Identifiable {
    public struct Size: Equatable, Sendable {
        public let grams: Decimal
        public let diameter: Decimal
        public let emptySpoolGrams: Decimal?
        public let barcodes: [String]
    }

    public let id: Int
    public let brand: String
    /// The plain kind of plastic, such as PLA or PA6.
    public let material: String
    public let product: String
    public let color: String
    public let hex: String
    public let density: Decimal?
    /// Degrees Celsius.
    public let printTemperatures: ClosedRange<Int>?
    public let bedTemperatures: ClosedRange<Int>?
    public let sizes: [Size]
    /// A shop page for exactly this filament.
    public let shopLink: String?

    /// The type as people name it. "PLA+" is worth keeping apart from PLA.
    public var typeName: String {
        let name = FilamentCatalog.key(product)
        if material == "PLA", name.contains(" PLUS ") { return "PLA+" }
        if material.hasPrefix("PA"), material.dropFirst(2).allSatisfy(\.isNumber) { return "Nylon" }
        return material
    }
}

/// The filament list that ships with the app. It answers without an internet connection.
public struct FilamentCatalog: Sendable {
    public struct Match: Equatable, Sendable, Identifiable {
        public let item: CatalogItem
        public let size: CatalogItem.Size?
        /// The barcode, or every word that matters, was found. Otherwise it is only a suggestion.
        public let isCertain: Bool
        public var id: Int { item.id }
    }

    public let items: [CatalogItem]
    private let brands: [(name: String, key: String, items: Range<Int>)]
    private let barcodes: [String: (item: Int, size: Int)]

    /// Reads the text written by Tools/make-catalog.py. Lines it does not understand are skipped.
    public init(text: String) {
        var items: [CatalogItem] = []
        var brands: [(name: String, key: String, items: Range<Int>)] = []
        var barcodes: [String: (item: Int, size: Int)] = [:]
        var brand = "", start = 0
        var product: [Substring] = []
        func decimal(_ text: Substring) -> Decimal? { Decimal(string: String(text), locale: Locale(identifier: "en_US_POSIX")) }
        func range(_ low: Substring, _ high: Substring) -> ClosedRange<Int>? {
            guard let low = Int(low), let high = Int(high), low <= high else { return nil }
            return low...high
        }
        func closeBrand() {
            if items.count > start { brands.append((brand, Self.brandKey(brand), start..<items.count)) }
            start = items.count
        }
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            switch parts[0] {
            case "B" where parts.count == 2:
                closeBrand()
                brand = String(parts[1])
                product = []
            case "F" where parts.count == 8:
                product = parts
            case "V" where parts.count == 5 && !product.isEmpty:
                let sizes = parts[3].split(separator: ";").compactMap { text -> CatalogItem.Size? in
                    let size = text.split(separator: "|", omittingEmptySubsequences: false)
                    guard size.count == 4, let grams = decimal(size[0]), let diameter = decimal(size[1]) else { return nil }
                    return CatalogItem.Size(
                        grams: grams, diameter: diameter, emptySpoolGrams: decimal(size[2]), barcodes: size[3].split(separator: ",").map(String.init)
                    )
                }
                for (index, size) in sizes.enumerated() {
                    for code in size.barcodes where barcodes[code] == nil { barcodes[code] = (items.count, index) }
                }
                items.append(CatalogItem(
                    id: items.count, brand: brand, material: String(product[1]), product: String(product[2]), color: String(parts[1]),
                    hex: String(parts[2]), density: decimal(product[3]), printTemperatures: range(product[4], product[5]),
                    bedTemperatures: range(product[6], product[7]), sizes: sizes, shopLink: parts[4].isEmpty ? nil : String(parts[4])
                ))
            default: break
            }
        }
        closeBrand()
        self.items = items
        self.brands = brands
        self.barcodes = barcodes
    }

    // MARK: - Looking things up

    /// Leading zeros differ between the ways the same barcode is written.
    public static func barcodeKey(_ code: String) -> String {
        String(code.filter(\.isNumber).drop { $0 == "0" })
    }

    public func match(barcode: String) -> Match? {
        guard let found = barcodes[Self.barcodeKey(barcode)] else { return nil }
        return Match(item: items[found.item], size: items[found.item].sizes[found.size], isCertain: true)
    }

    /// Finds the filament that a label describes, best first. Without a known brand there is no match,
    /// because a color and a plastic alone fit hundreds of products.
    public func matches(label lines: [String], limit: Int = 6) -> [Match] {
        let text = Self.key(lines.joined(separator: " "))
        let joined = text.replacingOccurrences(of: " ", with: "")
        let brand = brands.filter { brand in
            text.contains(brand.key)
                || (brand.key.count >= 8 && joined.contains(brand.key.replacingOccurrences(of: " ", with: "")))
        }.max { $0.key.count < $1.key.count }
        guard let brand else { return [] }
        // The brand's own words must not count as a product or a color, as in "Voxel PLA".
        let rest = text.replacingOccurrences(of: brand.key, with: " ")
        let reading = LabelParser.read(lines)
        let scored = items[brand.items].compactMap { item -> (score: Double, match: Match)? in
            let hasMaterial = rest.contains(Self.key(item.material)) || reading.materialType.map { $0.value == item.typeName } ?? false
            guard hasMaterial else { return nil }
            let color = Self.share(of: item.color, in: rest)
            let product = Self.share(of: item.product, in: rest)
            guard color.found > 0 else { return nil }
            let size = Self.size(of: item, for: reading)
            var score = 40 * color.share + 25 * product.share + 2 * Double(color.found) + Double(product.found)
            if let read = reading.materialType, read.value == item.typeName { score += 8 }
            if size != nil { score += 1 }
            return (score, Match(item: item, size: size ?? item.sizes.first, isCertain: color.share == 1 && product.share == 1))
        }
        .sorted { $0.score == $1.score ? $0.match.item.id < $1.match.item.id : $0.score > $1.score }
        // Two equally good answers mean that the label does not say enough to be sure.
        let isTied = scored.count > 1 && scored[0].score == scored[1].score
        return scored.prefix(limit).map { isTied ? Match(item: $0.match.item, size: $0.match.size, isCertain: false) : $0.match }
    }

    /// Finds items by typed words, all of which must appear.
    public func search(_ words: String, limit: Int = 30) -> [CatalogItem] {
        let wanted = Self.key(words).split(separator: " ").map(String.init)
        guard !wanted.isEmpty else { return [] }
        var found: [CatalogItem] = []
        for brand in brands {
            // Most brands can be skipped at once when the first word names another one.
            for item in items[brand.items] {
                let text = Self.key("\(item.brand) \(item.material) \(item.product) \(item.color)")
                if wanted.allSatisfy({ text.contains(" " + $0) }) {
                    found.append(item)
                    if found.count == limit { return found }
                }
            }
        }
        return found
    }

    public func hasBrand(_ name: String) -> Bool {
        let key = Self.brandKey(name)
        return brands.contains { $0.key == key }
    }

    // MARK: - Comparing words

    /// Capital letters and single spaces, with a space at both ends so that only whole words match.
    static func key(_ text: String) -> String {
        var result = " "
        for scalar in text.replacingOccurrences(of: "+", with: " PLUS ").uppercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else if !result.hasSuffix(" ") {
                result += " "
            }
        }
        return result.hasSuffix(" ") ? result : result + " "
    }

    /// Labels often leave out a trailing "3D" or "Filament".
    private static func brandKey(_ name: String) -> String {
        var words = key(name).split(separator: " ")
        while words.count > 1, let last = words.last, ["3D", "FILAMENT", "FILAMENTS", "INC"].contains(last) { words.removeLast() }
        return " " + words.joined(separator: " ") + " "
    }

    private static func share(of name: String, in text: String) -> (share: Double, found: Int) {
        let words = key(name).split(separator: " ")
        guard !words.isEmpty else { return (1, 0) }
        let spellings = ["GREY": "GRAY", "GRAY": "GREY"]
        let found = words.filter { word in
            text.contains(" \(word) ") || spellings[String(word)].map { text.contains(" \($0) ") } ?? false
        }.count
        return (Double(found) / Double(words.count), found)
    }

    private static func size(of item: CatalogItem, for reading: LabelReading) -> CatalogItem.Size? {
        guard let grams = reading.grams?.value else { return nil }
        let sameWeight = item.sizes.filter { $0.grams == grams }
        return sameWeight.first { $0.diameter == reading.diameter?.value ?? 1.75 } ?? sameWeight.first
    }
}
