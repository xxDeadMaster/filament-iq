import SwiftUI

struct ColorSwatch: View {
    let hex: String
    var size: CGFloat = 36

    var body: some View {
        Circle()
            .fill(Color(hexString: hex) ?? Palette.field)
            .overlay {
                Circle().strokeBorder(Palette.textSecondary.opacity(0.5), lineWidth: 1)
                if hex.isEmpty {
                    Image(systemName: "drop").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct MaterialRow: View {
    @Environment(\.business) private var business
    let material: Material

    var body: some View {
        CardView {
            HStack(spacing: Spacing.m) {
                ColorSwatch(hex: material.colorHex)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(material.displayName).font(.headline).foregroundStyle(Palette.textPrimary)
                    Text("\(material.typeName) · \(material.colorName)")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    if material.shortfallMicros > 0 {
                        StatusBadge(text: "Short for open jobs", tone: .critical)
                    } else if material.isLowOnStock {
                        StatusBadge(text: "Low stock", tone: .warning)
                    }
                }
                Spacer(minLength: Spacing.s)
                Text(DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Palette.textPrimary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
