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
            .cardBackground()
    }
}

extension View {
    func cardBackground() -> some View {
        background(
            LinearGradient(colors: [Palette.surfaceTop, Palette.surface], startPoint: .top, endPoint: .bottom),
            in: .rect(cornerRadius: Radius.card)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.border, lineWidth: 1)
        }
    }
}

/// Two tiles side by side, or one under the other when the text is very large.
struct TileGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: Content

    var body: some View {
        let column = GridItem(.flexible(), spacing: Spacing.l, alignment: .topLeading)
        LazyVGrid(columns: Array(repeating: column, count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: Spacing.l) {
            content
        }
    }
}

/// A small colored square with a symbol, for lists of places to go.
struct IconTile: View {
    let symbol: String
    let color: Color
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: .rect(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

/// Lines in one card, separated by thin rules. Each can lead somewhere.
struct RowLabel<Leading: View>: View {
    let title: String
    var detail: String?
    var value: String?
    var tone: StatusBadge.Tone?
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack(spacing: Spacing.m) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(Palette.textPrimary)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(tone?.color ?? Palette.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Spacing.s)
            if let value {
                Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(Palette.textSecondary)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// A named amount with a bar that shows its share of the largest one.
struct ShareRow: View {
    let title: String
    let value: String
    var detail: String?
    /// From 0 to 1.
    let share: Double
    var color: Color = ChartColor.costs
    var leads = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(title).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.s)
                Text(value).foregroundStyle(Palette.textPrimary).monospacedDigit()
                if leads {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
                }
            }
            .font(.subheadline)
            Capsule().fill(Palette.field).frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { space in
                        Capsule().fill(color).frame(width: max(share > 0 ? 6 : 0, space.size.width * min(max(share, 0), 1)))
                    }
                }
                .accessibilityHidden(true)
            if let detail { Text(detail).font(.footnote.monospacedDigit()).foregroundStyle(Palette.textSecondary) }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// A symbol that is easy to hit: the whole 44 point square reacts, not only the drawing.
struct IconButtonStyle: ButtonStyle {
    @Environment(\.accent) private var accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .foregroundStyle(!isEnabled ? Palette.textSecondary.opacity(0.5) : configuration.role == .destructive ? Palette.critical : accent.foreground)
            .frame(minWidth: 44, minHeight: 44)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
    }
}

/// The visible part of a filter or sorting menu.
struct MenuLabel: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(.rect)
    }
}

/// Shrinks a little under the finger, so a tap is felt before the next screen opens.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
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
                .contentTransition(.numericText())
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
    @Environment(\.dynamicTypeSize) private var typeSize
    let label: String
    let value: String

    var body: some View {
        if !value.isEmpty {
            // Very large text needs the full width for each part.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.m))
            layout {
                Text(label).foregroundStyle(Palette.textSecondary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                Text(value)
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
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
