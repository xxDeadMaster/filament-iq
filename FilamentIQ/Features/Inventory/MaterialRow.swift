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
    @Environment(\.dynamicTypeSize) private var typeSize
    let material: Material

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.l) {
                SpoolPicture(material)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(material.colorName.isEmpty ? material.displayName : material.colorName)
                        .font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                    Text(material.displayName)
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    // Very large text needs the full width for the name.
                    if typeSize.isAccessibilitySize { amount }
                    if material.shortfallMicros > 0 {
                        StatusBadge(text: "Short for open jobs", tone: .critical)
                    } else if material.isLowOnStock {
                        StatusBadge(text: "Low stock", tone: .warning)
                    }
                }
                Spacer(minLength: Spacing.s)
                if !typeSize.isAccessibilitySize { amount }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, Spacing.s)
            Palette.border.frame(height: 1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var amount: some View {
        Text(DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement))
            .font(.title3.weight(.medium).monospacedDigit())
            .foregroundStyle(material.isLowOnStock ? Palette.warning : Palette.textPrimary)
            .lineLimit(1)
    }
}
