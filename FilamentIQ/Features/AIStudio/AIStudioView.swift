import SwiftData
import SwiftUI

struct AIStudioView: View {
    @Environment(\.accent) private var accent
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(AIConversation.self) private var conversation
    @State private var question = ""
    @State private var availability = AIService.provider.availability
    @State private var failure: String?

    var body: some View {
        ScreenBackground {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        if conversation.exchanges.isEmpty {
                            introduction
                            suggestions
                        }
                        ForEach(conversation.exchanges) { exchange in
                            ExchangeView(exchange: exchange, isLast: exchange.id == conversation.exchanges.last?.id && !conversation.isAnswering) { ask($0) }
                                .id(exchange.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { questionBar }
                .onChange(of: conversation.exchanges.count) { withAnimation { scroller.scrollTo(conversation.exchanges.last?.id, anchor: .top) } }
            }
        }
        .navigationTitle("AI Studio")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !conversation.exchanges.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("New conversation", systemImage: "square.and.pencil") { conversation.clear() }.accessibilityIdentifier("ai.new")
                }
            }
        }
        // The user may have just turned it on in the Settings app.
        .onChange(of: phase) { availability = AIService.provider.availability }
        .failureAlert("Your records could not be read", message: $failure)
    }

    private var introduction: some View {
        CardView {
            HStack(spacing: Spacing.m) {
                IconTile(symbol: "sparkles", color: accent.foreground)
                VStack(alignment: .leading, spacing: 2) {
                    SectionTitle(text: "Ask about your business")
                    switch availability {
                    case .ready: Text(AIService.provider.name).font(.footnote).foregroundStyle(Palette.textSecondary)
                    case .notReady: Text("Answers from your records").font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }
            }
            switch availability {
            case .ready:
                Text("\(AIService.provider.privacyNote) Each answer shows the records it used, so you can check it.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
            case .notReady(let reason):
                Text("You can still ask. The app looks up the matching records and shows them to you, without AI wording.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                Text(reason).font(.footnote).foregroundStyle(Palette.textSecondary).accessibilityIdentifier("ai.reason")
            }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionTitle(text: "Try asking")
            ForEach(AIService.suggestions, id: \.self) { SuggestionButton(text: $0, action: ask) }
        }
    }

    private var questionBar: some View {
        HStack(alignment: .bottom, spacing: Spacing.s) {
            TextField("Ask about your business", text: $question, axis: .vertical)
                .lineLimit(1...4).foregroundStyle(Palette.textPrimary)
                .padding(Spacing.m).background(Palette.field, in: .rect(cornerRadius: Radius.control))
                .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Palette.border, lineWidth: 1) }
                .accessibilityIdentifier("ai.question")
            if conversation.isAnswering {
                Button("Stop", systemImage: "stop.circle.fill") { conversation.stop() }
                    .labelStyle(.iconOnly).font(.title).frame(width: 44, height: 48)
            } else {
                Button("Ask", systemImage: "arrow.up.circle.fill") { ask(question) }
                    .labelStyle(.iconOnly).font(.title).frame(width: 44, height: 48)
                    .disabled(question.trimmed.isEmpty)
                    .accessibilityIdentifier("ai.ask")
            }
        }
        .padding(Spacing.m).background(Palette.background)
    }

    private func ask(_ text: String) {
        hideKeyboard()
        do {
            conversation.ask(text, records: try ReportRecords(context), business: business)
            question = ""
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct SuggestionButton: View {
    let text: String
    let action: (String) -> Void

    var body: some View {
        Button { action(text) } label: {
            HStack {
                Text(text).multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.s)
                Image(systemName: "arrow.up.right").font(.footnote).accessibilityHidden(true)
            }
            .font(.subheadline).foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, Spacing.m).frame(minHeight: 48)
            .cardBackground().contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
    }
}

private struct ExchangeView: View {
    @Environment(\.accent) private var accent
    let exchange: AIExchange
    let isLast: Bool
    let ask: (String) -> Void
    @State private var showsRecords = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack {
                Spacer(minLength: 48)
                Text(exchange.question)
                    .foregroundStyle(accent.onFill)
                    .padding(.horizontal, Spacing.m).padding(.vertical, 10)
                    .background(accent.fill, in: .rect(cornerRadius: Radius.card))
            }
            CardView {
                answer
                if !exchange.unknownNumbers.isEmpty {
                    Label(
                        "Not in your records: \(exchange.unknownNumbers.prefix(5).joined(separator: ", ")). Check before you rely on \(exchange.unknownNumbers.count == 1 ? "it" : "them").",
                        systemImage: StatusBadge.Tone.warning.symbol
                    )
                    .font(.footnote).foregroundStyle(Palette.warning)
                }
                if exchange.state == .done || exchange.state == .stopped {
                    DisclosureGroup("Records used", isExpanded: $showsRecords) { recordLines.padding(.top, Spacing.s) }
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            if isLast && exchange.state != .working {
                ForEach(exchange.followUps, id: \.self) { SuggestionButton(text: $0, action: ask) }
            }
        }
    }

    @ViewBuilder
    private var answer: some View {
        switch exchange.state {
        case .working where exchange.answer.isEmpty:
            HStack(spacing: Spacing.s) {
                ProgressView()
                Text("Looking at your records").foregroundStyle(Palette.textSecondary)
            }
        case .working, .done:
            formatted.textSelection(.enabled)
        case .stopped:
            if !exchange.answer.isEmpty { formatted.textSelection(.enabled) }
            Text("Stopped").font(.footnote).foregroundStyle(Palette.textSecondary)
        case .failed:
            if let problem = exchange.problem { Text(problem).font(.subheadline).foregroundStyle(Palette.warning) }
            SectionTitle(text: "From your records")
            recordLines
        case .recordsOnly:
            SectionTitle(text: "From your records")
            recordLines
        }
    }

    /// Bold and lists arrive as Markdown.
    private var formatted: some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: exchange.answer, options: options)) ?? AttributedString(exchange.answer))
            .foregroundStyle(Palette.textPrimary)
    }

    private var recordLines: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ForEach(Array(exchange.facts.split(separator: "\n").enumerated()), id: \.offset) { _, line in
                Text(line).font(.footnote).foregroundStyle(Palette.textSecondary)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("ai.records")
    }
}
