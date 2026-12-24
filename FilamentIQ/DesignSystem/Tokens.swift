import SwiftUI

/// Text colors reach at least 4.5:1 contrast on both the background and cards.
enum Palette {
    static let background = Color(hex: 0x0B1020)
    static let backgroundTop = Color(hex: 0x121A33)
    static let surface = Color(hex: 0x141B2E)
    static let surfaceTop = Color(hex: 0x1A2340)
    static let field = Color(hex: 0x0E1526)
    static let border = adaptive(0x2A3550, highContrast: 0x7C8AAB)
    static let textPrimary = adaptive(0xF2F5FB, highContrast: 0xFFFFFF)
    static let textSecondary = adaptive(0xA3AEC4, highContrast: 0xD5DCEA)
    static let good = Color(hex: 0x34D399)
    static let warning = Color(hex: 0xFBBF24)
    static let critical = Color(hex: 0xF87171)

    /// Stronger when Increase Contrast is on in the iPhone's Accessibility settings.
    private static func adaptive(_ normal: UInt32, highContrast: UInt32) -> Color {
        Color(uiColor: UIColor { $0.accessibilityContrast == .high ? UIColor(Color(hex: highContrast)) : UIColor(Color(hex: normal)) })
    }
}

/// Chart colors that stay apart for color-blind readers. Each measure always keeps its own.
enum ChartColor {
    static let profit = Color(hex: 0xE0822E)
    static let revenue = Color(hex: 0x0FA5BF)
    static let costs = Color(hex: 0x8B6CF0)
    /// The period before, drawn behind.
    static let before = Color(hex: 0x3D4A6B)
}

struct AccentColors: Equatable {
    /// For text and icons on dark surfaces.
    let foreground: Color
    /// For filled buttons.
    let fill: Color
    /// For words on a filled button.
    let onFill: Color
}

extension AccentChoice {
    var colors: AccentColors {
        switch self {
        case .violet:
            AccentColors(foreground: Color(hex: 0xA78BFA), fill: Color(hex: 0x7C3AED), onFill: .white)
        case .cyan:
            AccentColors(foreground: Color(hex: 0x22D3EE), fill: Color(hex: 0x22D3EE), onFill: Palette.background)
        }
    }
}

extension EnvironmentValues {
    @Entry var accent: AccentColors = AccentChoice.violet.colors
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
    static let card: CGFloat = 16
    static let control: CGFloat = 12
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
