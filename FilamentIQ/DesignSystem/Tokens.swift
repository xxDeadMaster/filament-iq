import SwiftUI

/// Text colors reach at least 4.5:1 contrast on both the background and cards.
enum Palette {
    static let background = Color(hex: 0x0B1020)
    static let backgroundTop = Color(hex: 0x121A33)
    static let surface = Color(hex: 0x141B2E)
    static let field = Color(hex: 0x0E1526)
    static let border = Color(hex: 0x2A3550)
    static let textPrimary = Color(hex: 0xF2F5FB)
    static let textSecondary = Color(hex: 0xA3AEC4)
    static let good = Color(hex: 0x34D399)
    static let warning = Color(hex: 0xFBBF24)
    static let critical = Color(hex: 0xF87171)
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
