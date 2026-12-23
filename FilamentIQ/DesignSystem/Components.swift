import SwiftUI

struct ScreenBackground<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Palette.backgroundTop, Palette.background],
                startPoint: .top, endPoint: .center
            )
            .ignoresSafeArea()
            content
        }
    }
}

struct CardView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
            .background(Palette.surface, in: .rect(cornerRadius: Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.border, lineWidth: 1)
            }
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(Palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct MetricTile: View {
    let label: String
    let value: String
    var unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(Palette.textPrimary)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if let unit {
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Status always pairs a color with an icon and a word.
struct StatusBadge: View {
    enum Tone {
        case good, warning, critical

        var color: Color {
            switch self {
            case .good: Palette.good
            case .warning: Palette.warning
            case .critical: Palette.critical
            }
        }

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .critical: "xmark.octagon.fill"
            }
        }
    }

    let text: String
    let tone: Tone

    var body: some View {
        Label(text, systemImage: tone.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tone.color)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .background(tone.color.opacity(0.14), in: .capsule)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    @Environment(\.accent) private var accent

    var body: some View {
        VStack(spacing: Spacing.l) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(accent.foreground)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.s) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.textPrimary)
                Text(message)
                    .font(.body)
                    .foregroundStyle(Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("emptyState.action")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xl)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.accent) private var accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? accent.onFill : Palette.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Spacing.l)
            .background(isEnabled ? accent.fill : Palette.border, in: .rect(cornerRadius: Radius.control))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.rect)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.accent) private var accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(accent.foreground)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Spacing.l)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Palette.border, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect)
    }
}

/// A labeled text box with an optional unit and an error line under it.
struct InputField<Field: Hashable>: View {
    let label: String
    @Binding var text: String
    var unit: String?
    var placeholder = ""
    var error: String?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    let field: Field
    var focus: FocusState<Field?>.Binding
    let identifier: String

    @Environment(\.accent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
            HStack(spacing: Spacing.s) {
                TextField(
                    label, text: $text,
                    prompt: Text(placeholder).foregroundStyle(Palette.textSecondary.opacity(0.7))
                )
                .labelsHidden()
                .foregroundStyle(Palette.textPrimary)
                .keyboardType(keyboard)
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled()
                .focused(focus, equals: field)
                .accessibilityLabel(unit.map { "\(label), \($0)" } ?? label)
                .accessibilityIdentifier(identifier)
                if let unit {
                    Text(unit)
                        .font(.subheadline)
                        .foregroundStyle(Palette.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Spacing.m)
            .frame(minHeight: 48)
            .background(Palette.field, in: .rect(cornerRadius: Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control)
                    .strokeBorder(borderColor, lineWidth: borderColor == Palette.border ? 1 : 1.5)
            }
            .contentShape(.rect)
            .onTapGesture { focus.wrappedValue = field }
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.critical)
                    .accessibilityIdentifier("\(identifier).error")
            }
        }
    }

    private var borderColor: Color {
        if error != nil { return Palette.critical }
        return focus.wrappedValue == field ? accent.foreground : Palette.border
    }
}
