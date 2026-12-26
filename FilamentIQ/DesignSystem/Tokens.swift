import SwiftUI

/// Text colors reach at least 4.5:1 contrast on both the background and cards.
enum Palette {
    static let background = Color.black
    static let surface = Color(hex: 0x101012)
    static let field = Color(hex: 0x1C1C1F)
    static let border = adaptive(0x2A2A2E, highContrast: 0x8A8A92)
    static let textPrimary = Color.white
    static let textSecondary = adaptive(0xA9A9B0, highContrast: 0xDADAE0)
    /// The only color of the app itself. All others belong to the user's materials or carry a meaning.
    static let highlight = Color(hex: 0xE0823E)
    static let good = Color(hex: 0x63D297)
    static let warning = Color(hex: 0xF2B84B)
    static let critical = Color(hex: 0xFF8A70)

    /// Stronger when Increase Contrast is on in the iPhone's Accessibility settings.
    private static func adaptive(_ normal: UInt32, highContrast: UInt32) -> Color {
        Color(uiColor: UIColor { $0.accessibilityContrast == .high ? UIColor(Color(hex: highContrast)) : UIColor(Color(hex: normal)) })
    }
}

/// Chart colors that differ in lightness, so they stay apart for everyone. Each measure always keeps its own.
enum ChartColor {
    static let profit = Palette.highlight
    static let revenue = Color(hex: 0xE4E4E8)
    static let costs = Color(hex: 0x8A8A93)
    /// The period before, drawn behind.
    static let before = Color(hex: 0x38383E)
}

struct AccentColors: Equatable {
    /// For text and icons on dark surfaces.
    let foreground: Color
    /// For filled buttons.
    let fill: Color
    /// For words on a filled button.
    let onFill: Color
}

extension EnvironmentValues {
    @Entry var accent: AccentColors = AccentColors(foreground: .white, fill: .white, onFill: .black)
}

enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

enum Radius {
    static let card: CGFloat = 22
    static let control: CGFloat = 14
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    init?(hexString: String) {
        guard hexString.count == 6, let value = UInt32(hexString, radix: 16) else { return nil }
        self.init(hex: value)
    }

    var hexString: String {
        let color = resolve(in: EnvironmentValues())
        func byte(_ part: Float) -> Int { Int((min(max(part, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(color.red), byte(color.green), byte(color.blue))
    }
}
