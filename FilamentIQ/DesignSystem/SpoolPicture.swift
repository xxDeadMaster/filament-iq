import SwiftUI

/// A photo-like spool or resin bottle in any color, as full as it really is.
///
/// Two pictures are added on top of each other: the object with black material, which holds all
/// reflections, and the light that white material adds. Only the second one gets the color.
struct SpoolPicture: View {
    let hex: String
    /// Used when no color was picked, because most names say it: "Matte Black".
    var name = ""
    let technology: PrintTechnology
    /// From 0 for empty to 1 for full.
    let level: Double
    var height: CGFloat = 92

    var body: some View {
        let color = Color(hexString: hex) ?? ColorWords.color(in: name) ?? Color(hex: 0xC9C9CE)
        ZStack {
            picture("base").resizable()
            picture("light").resizable().colorMultiply(color).blendMode(.plusLighter)
        }
        .compositingGroup()
        .aspectRatio(Self.shape, contentMode: .fit)
        .frame(height: height)
        // Black adds nothing, so the picture has no visible edge on a dark card.
        .blendMode(.plusLighter)
        .accessibilityHidden(true)
    }

    static let shape = 0.694

    private func picture(_ part: String) -> Image {
        Image(uiImage: UIImage(named: Self.fileName(technology, level: level, part: part, isLarge: height > 120)) ?? UIImage())
    }

    static func fileName(_ technology: PrintTechnology, level: Double, part: String, isLarge: Bool) -> String {
        // Something that is almost empty must not look empty.
        let step = level <= 0 ? 0 : min(max(Int((level * 10).rounded()), 1), 10)
        return "\(technology == .fdm ? "spool" : "bottle")-\(part)-\(step)\(isLarge ? "" : "-small").jpg"
    }
}

extension SpoolPicture {
    /// The one that is in use: opened first, or an empty one when nothing is left.
    init(_ material: Material, height: CGFloat = 92) {
        self.init(hex: material.colorHex, name: material.colorName, technology: material.technology, level: material.openPurchases.first?.level ?? 0, height: height)
    }

    init(_ purchase: MaterialPurchase, _ material: Material, height: CGFloat = 92) {
        self.init(hex: material.colorHex, name: material.colorName, technology: material.technology, level: purchase.level, height: height)
    }
}

extension MaterialPurchase {
    var level: Double { originalMicros > 0 ? min(max(Double(remainingMicros) / Double(originalMicros), 0), 1) : 0 }
}

/// Finds a usual color in a name. The last one counts, because "Orange Red" is a red.
enum ColorWords {
    private static let known: [String: UInt32] = [
        "black": 0x141416, "white": 0xF2F2EE, "grey": 0x8C8F96, "gray": 0x8C8F96, "silver": 0xB9BCC2, "red": 0xC8202B, "orange": 0xF07A1E,
        "yellow": 0xF7C81E, "gold": 0xC99A3A, "green": 0x1E9A56, "mint": 0x7FD8B2, "teal": 0x128C8C, "cyan": 0x1FB5D6, "blue": 0x1B62D1,
        "navy": 0x1B2A5C, "purple": 0x7238C9, "violet": 0x7238C9, "pink": 0xF07FAF, "magenta": 0xD0278C, "brown": 0x6B4226, "copper": 0xB8622F,
        "bronze": 0x8C6239, "beige": 0xDCC9A3, "ivory": 0xF1EAD6, "wood": 0xB98B5B
    ]

    static func hex(in name: String) -> UInt32? {
        name.lowercased().split { !$0.isLetter }.compactMap { known[String($0)] }.last
    }

    static func color(in name: String) -> Color? { hex(in: name).map { Color(hex: $0) } }
}
