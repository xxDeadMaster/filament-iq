import Foundation

/// The print time and material that a slicer wrote into its file.
public struct SlicedFile: Equatable, Sendable {
    public struct Filament: Equatable, Sendable {
        public var grams: Decimal
        /// Such as PLA, when the file says so.
        public var type: String?

        public init(grams: Decimal, type: String? = nil) {
            self.grams = grams
            self.type = type
        }
    }

    public var seconds: Int?
    public var filaments: [Filament] = []
    /// Cura gives only a length. The weight then depends on the material's density.
    public var meters: Decimal?

    public init() {}

    public var isEmpty: Bool { seconds == nil && filaments.isEmpty && meters == nil }
    public var totalGrams: Decimal { filaments.reduce(0) { $0 + $1.grams } }

    // MARK: G-code

    /// The facts are in comments near the start or the end, so both parts are enough.
    public static func gcode(_ text: String) -> SlicedFile {
        var file = SlicedFile()
        var grams: [Decimal] = [], total: Decimal?, types: [String] = []
        for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix(";") {
            let comment = line.drop { $0 == ";" || $0 == " " }
            guard let mark = comment.firstIndex(where: { $0 == "=" || $0 == ":" }) else { continue }
            let key = comment[..<mark].trimmingCharacters(in: .whitespaces).lowercased()
            let value = comment[comment.index(after: mark)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "filament used [g]": grams = decimals(value)
            case "total filament used [g]", "total filament weight [g]":
                let parts = decimals(value)
                if key.contains("weight"), parts.count > 1 { grams = parts }
                total = parts.reduce(0, +)
            case "filament_type": types = value.split(whereSeparator: { ";,".contains($0) }).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) }
            case "estimated printing time (normal mode)", "total estimated time": file.seconds = duration(value) ?? file.seconds
            // Bambu Studio puts both times on one line: "model printing time: 1h; total estimated time: 1h 5m".
            case "model printing time":
                let last = value.components(separatedBy: "total estimated time:").last ?? value
                file.seconds = duration(last) ?? file.seconds
            case "time" where comment.hasPrefix("TIME"): file.seconds = Int(value) ?? file.seconds
            case "filament used": file.meters = decimals(value.replacingOccurrences(of: "m", with: "")).reduce(0, +)
            default: break
            }
        }
        if grams.reduce(0, +) == 0, let total { grams = [total] }
        file.filaments = grams.enumerated().compactMap { index, amount in
            amount > 0 ? Filament(grams: amount, type: types.indices.contains(index) ? types[index] : types.first) : nil
        }
        if file.meters == 0 { file.meters = nil }
        return file
    }

    /// Reads "1d 2h 3m 4s" and "02:03:04".
    static func duration(_ text: String) -> Int? {
        let clock = text.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if clock.count == 3 { return clock[0] * 3600 + clock[1] * 60 + clock[2] }
        var seconds = 0, digits = "", found = false
        for character in text.lowercased() {
            if character.isNumber {
                digits.append(character)
            } else if let unit = ["d": 86_400, "h": 3600, "m": 60, "s": 1][character], let value = Int(digits) {
                seconds += value * unit
                digits = ""
                found = true
            } else if !character.isWhitespace {
                break
            }
        }
        return found ? seconds : nil
    }

    private static func decimals(_ text: String) -> [Decimal] {
        text.split(whereSeparator: { ",;".contains($0) }).compactMap {
            Decimal(string: $0.trimmingCharacters(in: .whitespaces), locale: Locale(identifier: "en_US_POSIX"))
        }
    }

    // MARK: Sliced 3MF

    /// Bambu Studio and OrcaSlicer list every plate in Metadata/slice_info.config.
    public static func sliceInfo(_ xml: String) -> [SlicedFile] {
        xml.components(separatedBy: "<plate>").dropFirst().map { plate in
            var file = SlicedFile()
            for tag in plate.components(separatedBy: "<").dropFirst() {
                if tag.hasPrefix("metadata"), attribute("key", tag) == "prediction" {
                    file.seconds = attribute("value", tag).flatMap(Int.init)
                } else if tag.hasPrefix("filament "), let grams = attribute("used_g", tag).map(decimals)?.first, grams > 0 {
                    file.filaments.append(Filament(grams: grams, type: attribute("type", tag)))
                }
            }
            return file
        }.filter { !$0.isEmpty }
    }

    private static func attribute(_ name: String, _ tag: String) -> String? {
        guard let start = tag.range(of: " \(name)=\""), let end = tag[start.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(tag[start.upperBound..<end])
    }

    /// Adds up the plates of one file.
    public static func sum(_ plates: [SlicedFile]) -> SlicedFile {
        var result = SlicedFile()
        for plate in plates {
            if let seconds = plate.seconds { result.seconds = (result.seconds ?? 0) + seconds }
            for filament in plate.filaments {
                if let index = result.filaments.firstIndex(where: { $0.type == filament.type }) {
                    result.filaments[index].grams += filament.grams
                } else {
                    result.filaments.append(filament)
                }
            }
        }
        return result
    }
}

/// Finds files inside a ZIP archive, which is what a 3MF file is.
public struct ZipArchive {
    public struct Entry: Equatable, Sendable {
        public let name: String
        public let isCompressed: Bool
        public let size: Int
        let packedSize: Int
        let headerOffset: Int
    }

    public let entries: [Entry]
    private let data: Data

    public init?(_ data: Data) {
        let bytes = data.startIndex == 0 ? data : Data(data)
        self.data = bytes
        // The list of files is at the end, before a comment of at most 65,535 bytes.
        let first = max(0, bytes.count - 65_557)
        guard bytes.count >= 22, let end = stride(from: bytes.count - 22, through: first, by: -1).first(where: {
            Self.number(bytes, $0, 4) == 0x0605_4B50
        }) else { return nil }
        var offset = Self.number(bytes, end + 16, 4)
        var entries: [Entry] = []
        for _ in 0..<Self.number(bytes, end + 10, 2) {
            guard offset + 46 <= bytes.count, Self.number(bytes, offset, 4) == 0x0201_4B50 else { return nil }
            let nameLength = Self.number(bytes, offset + 28, 2)
            guard offset + 46 + nameLength <= bytes.count else { return nil }
            let method = Self.number(bytes, offset + 10, 2)
            if method == 0 || method == 8 {
                entries.append(Entry(
                    name: String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self), isCompressed: method == 8,
                    size: Self.number(bytes, offset + 24, 4), packedSize: Self.number(bytes, offset + 20, 4), headerOffset: Self.number(bytes, offset + 42, 4)
                ))
            }
            offset += 46 + nameLength + Self.number(bytes, offset + 30, 2) + Self.number(bytes, offset + 32, 2)
        }
        self.entries = entries
    }

    /// The bytes as they are stored. A compressed entry still has to be unpacked.
    public func contents(of entry: Entry) -> Data? {
        let header = entry.headerOffset
        guard header + 30 <= data.count, Self.number(data, header, 4) == 0x0403_4B50 else { return nil }
        let start = header + 30 + Self.number(data, header + 26, 2) + Self.number(data, header + 28, 2)
        guard start + entry.packedSize <= data.count else { return nil }
        return data[start..<(start + entry.packedSize)]
    }

    private static func number(_ data: Data, _ offset: Int, _ length: Int) -> Int {
        guard offset >= 0, offset + length <= data.count else { return 0 }
        return (0..<length).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) }
    }
}
