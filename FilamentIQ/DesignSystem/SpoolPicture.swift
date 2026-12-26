import SwiftUI

/// A photo-like spool or resin bottle in any color, as full as it really is.
///
/// Two pictures are added on top of each other: the object with black material, which holds all
/// reflections, and the light that white material adds. Only the second one gets the color.
struct SpoolPicture: View {
    let hex: String
    let technology: PrintTechnology
    /// From 0 for empty to 1 for full.
    let level: Double
    var height: CGFloat = 92

    var body: some View {
        let color = Color(hexString: hex) ?? Color(hex: 0xC9C9CE)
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
        self.init(hex: material.colorHex, technology: material.technology, level: material.openPurchases.first?.level ?? 0, height: height)
    }

    init(_ purchase: MaterialPurchase, _ material: Material, height: CGFloat = 92) {
        self.init(hex: material.colorHex, technology: material.technology, level: purchase.level, height: height)
    }
}

extension MaterialPurchase {
    var level: Double { originalMicros > 0 ? min(max(Double(remainingMicros) / Double(originalMicros), 0), 1) : 0 }
}
