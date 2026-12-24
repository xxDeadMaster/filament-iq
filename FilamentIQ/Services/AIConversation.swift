import Foundation
import SwiftData

/// One conversation with the assistant. It lasts until the app is closed.
@MainActor
@Observable
final class AIConversation {
    private(set) var exchanges: [AIExchange] = []
    private var task: Task<Void, Never>?
    var isAnswering: Bool { task != nil }

    @ObservationIgnored private let provider: any AIProvider

    init(provider: any AIProvider = AIService.provider) { self.provider = provider }

    /// Looks up the records for a question, then lets the assistant explain them.
    /// Without an assistant, the records themselves are the answer.
    func ask(_ text: String, records: ReportRecords, business: BusinessContext) {
        let question = String(text.trimmed.prefix(500))
        guard !question.isEmpty, !isAnswering else { return }
        let earlier = exchanges.filter { $0.state == .done }
        let lookup = RecordLookup(question, earlier: exchanges.last?.question, records: records, business: business)
        var exchange = AIExchange(question: question, facts: lookup.facts, followUps: lookup.followUps)
        guard provider.availability == .ready else {
            exchange.state = .recordsOnly
            exchanges.append(exchange)
            return
        }
        exchanges.append(exchange)
        let index = exchanges.count - 1
        let id = exchange.id
        task = Task {
            // The list can be cleared while an answer is still being written.
            func change(_ edit: (inout AIExchange) -> Void) {
                guard exchanges.indices.contains(index), exchanges[index].id == id else { return }
                edit(&exchanges[index])
            }
            do {
                let answer = try await provider.answer(question, facts: lookup.facts, earlier: earlier) { part in
                    if !Task.isCancelled { change { $0.answer = part } }
                }
                let given = ([lookup.facts, question] + earlier.suffix(2).map(\.answer)).joined(separator: "\n")
                change {
                    $0.answer = answer
                    $0.unknownNumbers = AIService.unknownNumbers(in: answer, given: given)
                    $0.state = .done
                }
            } catch is CancellationError {
                change { $0.state = .stopped }
            } catch {
                change {
                    $0.problem = error.localizedDescription
                    $0.state = .failed
                }
            }
            if !Task.isCancelled { task = nil }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if let last = exchanges.indices.last, exchanges[last].state == .working { exchanges[last].state = .stopped }
    }

    func clear() {
        stop()
        exchanges = []
    }
}

extension ReportRecords {
    init(_ context: ModelContext) throws {
        materials = try context.fetch(FetchDescriptor())
        printers = try context.fetch(FetchDescriptor())
        projects = try context.fetch(FetchDescriptor())
        quotes = try context.fetch(FetchDescriptor())
        runs = try context.fetch(FetchDescriptor())
        revenue = try context.fetch(FetchDescriptor())
        expenses = try context.fetch(FetchDescriptor())
    }
}
