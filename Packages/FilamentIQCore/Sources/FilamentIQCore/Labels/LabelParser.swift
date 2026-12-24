import Foundation

/// A value read from a label, with the words it came from.
public struct LabelValue<Value: Equatable & Sendable>: Equatable, Sendable {
    public let value: Value
    public let source: String
    /// True when the label also shows a different value of the same kind.
    public let isUncertain: Bool
}

/// What could be read from a filament or resin label. Anything not printed on it stays nil:
/// this never fills in a specification from general knowledge.
public struct LabelReading: Equatable, Sendable {
    public var brand: LabelValue<String>?
    /// True for resin, false for filament. Nil when the label does not say.
    public var isResin: LabelValue<Bool>?
    public var materialType: LabelValue<String>?
    public var color: LabelValue<String>?
    public var grams: LabelValue<Decimal>?
    public var milliliters: LabelValue<Decimal>?
    public var diameter: LabelValue<Decimal>?
    public var density: LabelValue<Decimal>?

    public init() {}

    public var isEmpty: Bool { self == LabelReading() }
}

public enum LabelParser {
    static let brands = [
        "Bambu Lab", "Prusament", "eSUN", "Polymaker", "Overture", "Hatchbox", "SUNLU", "Creality", "ELEGOO", "Anycubic",
        "Inland", "MatterHackers", "Siraya Tech", "Phrozen", "colorFabb", "Fillamentum", "Protopasta", "JAYO", "Geeetech",
        "Kingroon", "AMOLEN", "ZIRO", "ERYONE", "Duramic", "Formlabs", "3DXTech", "Push Plastic", "Atomic Filament",
        "UltiMaker", "Raise3D", "NinjaTek"
    ]

    /// Longer names first, so "ABS-like resin" is not read as ABS and "PLA+" is not read as PLA.
    private static let types: [(name: String, isResin: Bool, pattern: String)] = [
        ("ABS-like resin", true, #"ABS[\s-]?LIKE"#),
        ("Water-washable resin", true, #"WATER[\s-]?WASHABLE"#),
        ("Tough resin", true, #"TOUGH\s+RESIN"#),
        ("Flexible resin", true, #"FLEXIBLE\s+RESIN"#),
        ("Standard resin", true, #"STANDARD\s+(?:PHOTOPOLYMER\s+)?RESIN"#),
        ("PLA+", false, #"PLA\s?\+|PLA[\s-]?PLUS"#),
        ("PLA", false, #"PLA"#),
        ("PETG", false, #"PET-?G"#),
        ("ABS", false, #"ABS"#),
        ("ASA", false, #"ASA"#),
        ("TPU", false, #"TPU"#),
        ("Nylon", false, #"NYLON|PA6|PA12|PA11"#),
        ("PC", false, #"POLYCARBONATE|PC"#),
        ("PVA", false, #"PVA"#)
    ]

    private static let colors = [
        "Transparent", "Turquoise", "Lavender", "Burgundy", "Magenta", "Natural", "Charcoal", "Orange", "Purple", "Yellow",
        "Silver", "Bronze", "Copper", "Violet", "Maroon", "Indigo", "Black", "White", "Green", "Brown", "Beige", "Ivory",
        "Olive", "Clear", "Cream", "Grey", "Gray", "Blue", "Pink", "Gold", "Teal", "Cyan", "Navy", "Lime", "Red"
    ]

    public static func read(_ lines: [String]) -> LabelReading {
        let lines = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var reading = LabelReading()
        reading.brand = first(lines) { line in
            brands.filter { matches(line, NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: #"\s?"#)) }
        }
        let found = first(lines) { line -> [String] in
            var rest = line
            return types.compactMap { type in
                guard matches(rest, type.pattern) else { return nil }
                // Used words are removed so that a longer name hides the shorter one inside it.
                rest = replacing(rest, type.pattern)
                return type.name
            }
        }
        reading.materialType = found
        if let found, let type = types.first(where: { $0.name == found.value }) {
            reading.isResin = LabelValue(value: type.isResin, source: found.source, isUncertain: found.isUncertain)
        } else if let line = lines.first(where: { matches($0, "RESIN") }) {
            reading.isResin = LabelValue(value: true, source: line, isUncertain: false)
        } else if let line = lines.first(where: { matches($0, "FILAMENT") }) {
            reading.isResin = LabelValue(value: false, source: line, isUncertain: false)
        }
        reading.color = color(lines)

        // "Net weight" is the material itself. Other weights can include the spool or box.
        let net = lines.filter { matches($0, #"NET(?:TO)?"#) }
        let grams: (String) -> [Decimal] = { line in
            numbers(line, #"(\d+(?:[.,]\d+)?)\s?KG"#).map { $0 * 1000 } + numbers(line, #"(\d+(?:[.,]\d+)?)\s?(?:G|GR|GRAMS?)(?!\s?/)"#)
        }
        reading.grams = first(net, grams) ?? first(lines, grams)
        reading.milliliters = first(lines) { line in
            numbers(line, #"(\d+(?:[.,]\d+)?)\s?ML"#)
                + numbers(line, #"(\d+(?:[.,]\d+)?)\s?(?:L|LITERS?|LITRES?)"#).map { $0 * 1000 }
        }
        reading.diameter = first(lines) { numbers($0, #"(1[.,]75|2[.,]85)\s?(?:MM)?"#) }
        reading.density = first(lines) { numbers($0, #"(\d[.,]\d{1,3})\s?G\s?/\s?(?:CM|ML)"#) }
        return reading
    }

    private static func color(_ lines: [String]) -> LabelValue<String>? {
        // A labeled color is taken as printed, such as "Color: Galaxy Black".
        for line in lines {
            if let range = line.range(of: #"^\s*COLOU?R\s*[:：]\s*"#, options: [.regularExpression, .caseInsensitive]) {
                let value = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { return LabelValue(value: value, source: line, isUncertain: false) }
            }
        }
        return first(lines) { line in colors.filter { matches(line, $0.uppercased()) } }
    }

    /// The first value found on any line, marked uncertain when the lines disagree.
    private static func first<Value: Equatable & Sendable>(
        _ lines: [String], _ find: (String) -> [Value]
    ) -> LabelValue<Value>? {
        var result: (value: Value, source: String)?
        var conflicts = false
        for line in lines {
            for value in find(line) {
                if let result { if result.value != value { conflicts = true } } else { result = (value, line) }
            }
        }
        return result.map { LabelValue(value: $0.value, source: $0.source, isUncertain: conflicts) }
    }

    /// Whole words only: "PLA" must not match "DISPLAY".
    private static func expression(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: "(?<![A-Z0-9.,])(?:\(pattern))(?![A-Z0-9])", options: .caseInsensitive)
    }

    private static func matches(_ line: String, _ pattern: String) -> Bool {
        expression(pattern)?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private static func replacing(_ line: String, _ pattern: String) -> String {
        expression(pattern)?.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: " ") ?? line
    }

    private static func numbers(_ line: String, _ pattern: String) -> [Decimal] {
        guard let expression = expression(pattern) else { return [] }
        return expression.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: line) else { return nil }
            let value = Decimal(
                string: line[range].replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")
            )
            return value.flatMap { $0 > 0 ? $0 : nil }
        }
    }
}
