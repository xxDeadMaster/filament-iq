import SwiftData
import SwiftUI

struct AIStudioView: View {
    @Environment(\.business) private var business
    @Environment(\.scenePhase) private var phase
    @Query private var materials: [Material]
    @Query private var printers: [Printer]
    @Query private var projects: [Project]
    @Query private var quotes: [Quote]
    @Query private var runs: [PrintRun]
    @Query private var revenue: [RevenueRecord]
    @Query private var expenses: [Expense]
    @State private var question = ""
    @State private var exchanges: [AIExchange] = []
    @State private var isAnswering = false
    @State private var availability = AIService.provider.availability

    private var facts: String {
        AIService.facts(
            ReportRecords(materials: materials, printers: printers, projects: projects, quotes: quotes, runs: runs, revenue: revenue, expenses: expenses),
            business: business
        )
    }

    var body: some View {
        ScreenBackground {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        statusCard
                        if availability == .ready && exchanges.isEmpty { suggestionsCard }
                        ForEach(exchanges) { exchangeCard($0).id($0.id) }
                        factsCard
                    }
                    .padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { if availability == .ready { questionBar(scroller) } }
            }
        }
        .navigationTitle("AI Studio")
        .navigationBarTitleDisplayMode(.inline)
        // The user may have just turned it on in the Settings app.
        .onChange(of: phase) { availability = AIService.provider.availability }
    }

    private var statusCard: some View {
        CardView {
            HStack {
                SectionTitle(text: AIService.provider.name)
                Spacer()
                StatusBadge(text: availability == .ready ? "Ready" : "Not available", tone: availability == .ready ? .good : .neutral)
            }
            switch availability {
            case .ready:
                Text(AIService.provider.privacyNote).foregroundStyle(Palette.textSecondary)
                Text("Answers can be wrong. Check important numbers in Analytics.").foregroundStyle(Palette.textSecondary)
            case .notReady(let reason):
                Text(reason).foregroundStyle(Palette.textPrimary).accessibilityIdentifier("ai.reason")
                Text("Everything else in Filament IQ works without it.").foregroundStyle(Palette.textSecondary)
            }
        }
        .font(.subheadline)
    }

    private var suggestionsCard: some View {
        CardView {
            SectionTitle(text: "Try asking")
            ForEach(AIService.suggestions, id: \.self) { suggestion in
                Button(suggestion) { ask(suggestion) }
                    .font(.subheadline).multilineTextAlignment(.leading).frame(minHeight: 44)
            }
        }
    }

    private func exchangeCard(_ exchange: AIExchange) -> some View {
        CardView {
            Text(exchange.question).font(.headline).foregroundStyle(Palette.textPrimary)
            if let answer = exchange.answer {
                Text(answer).foregroundStyle(exchange.failed ? Palette.critical : Palette.textPrimary).textSelection(.enabled)
            } else {
                HStack { ProgressView(); Text("Thinking").foregroundStyle(Palette.textSecondary) }
            }
        }
    }

    /// Shows exactly what a question would share, so nothing about it is hidden.
    private var factsCard: some View {
        CardView {
            DisclosureGroup("What the assistant can see") {
                Text(facts).font(.footnote).foregroundStyle(Palette.textSecondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline)
        }
    }

    private func questionBar(_ scroller: ScrollViewProxy) -> some View {
        HStack(spacing: Spacing.s) {
            TextField("Ask about your business", text: $question, axis: .vertical)
                .lineLimit(1...4).foregroundStyle(Palette.textPrimary)
                .padding(Spacing.m).background(Palette.field, in: .rect(cornerRadius: Radius.control))
            Button("Ask", systemImage: "arrow.up.circle.fill") { ask(question) }
                .labelStyle(.iconOnly).font(.title).frame(width: 44, height: 44)
                .disabled(question.trimmed.isEmpty || isAnswering)
        }
        .padding(Spacing.m).background(Palette.surface)
        .onChange(of: exchanges.count) { withAnimation { scroller.scrollTo(exchanges.last?.id, anchor: .top) } }
    }

    private func ask(_ text: String) {
        let text = String(text.trimmed.prefix(500))
        guard !text.isEmpty, !isAnswering else { return }
        hideKeyboard()
        question = ""
        let earlier = exchanges.filter { !$0.failed }
        exchanges.append(AIExchange(question: text))
        let index = exchanges.count - 1
        let shared = facts
        isAnswering = true
        Task {
            do {
                exchanges[index].answer = try await AIService.provider.answer(text, facts: shared, earlier: earlier)
            } catch {
                exchanges[index].answer = "No answer: \(error.localizedDescription)"
                exchanges[index].failed = true
            }
            isAnswering = false
        }
    }
}
