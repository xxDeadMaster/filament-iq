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
        case good, warning, critical, neutral

        var color: Color {
            switch self {
            case .good: Palette.good
            case .warning: Palette.warning
            case .critical: Palette.critical
            case .neutral: Palette.textSecondary
            }
        }

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .critical: "xmark.octagon.fill"
            case .neutral: "circle.dotted"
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
struct InputField: View {
    let label: String
    @Binding var text: String
    var unit: String?
    var error: String?
    var keyboard: UIKeyboardType?
    var capitalization: TextInputAutocapitalization = .sentences
    var isMultiline = false
    let identifier: String

    @Environment(\.accent) private var accent
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
            HStack(alignment: isMultiline ? .top : .center, spacing: Spacing.s) {
                TextField(
                    label, text: $text,
                    prompt: Text(unit == nil ? "" : "0").foregroundStyle(Palette.textSecondary.opacity(0.7)),
                    axis: isMultiline ? .vertical : .horizontal
                )
                .labelsHidden()
                .lineLimit(isMultiline ? 3...8 : 1...1)
                .foregroundStyle(Palette.textPrimary)
                .keyboardType(keyboard ?? (unit == nil ? .default : .decimalPad))
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled(!isMultiline)
                .focused($isFocused)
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
            .padding(.vertical, isMultiline ? Spacing.m : 0)
            .frame(minHeight: 48)
            .background(Palette.field, in: .rect(cornerRadius: Radius.control))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control)
                    .strokeBorder(borderColor, lineWidth: borderColor == Palette.border ? 1 : 1.5)
            }
            .contentShape(.rect)
            .onTapGesture { isFocused = true }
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
        return isFocused ? accent.foreground : Palette.border
    }
}

/// A label on the left with a menu, toggle or value on the right.
struct FormRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: Spacing.m) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
            Spacer(minLength: Spacing.s)
            // The chosen value gets the room first, so short values stay on one line.
            content.layoutPriority(1)
        }
        .frame(minHeight: 44)
    }
}

/// A fact on a detail screen. Empty values are left out.
struct DetailRow: View {
    let label: String
    let value: String

    var body: some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text(label).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: Spacing.s)
                Text(value)
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
    }
}

@MainActor
func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
