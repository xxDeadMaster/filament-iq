import SwiftData
import SwiftUI

struct CalculatorView: View {
    private enum Sheet: Identifiable {
        case new(PrintTechnology), open(Calculation, CalculatorDraft), quote(Calculation)

        var id: String {
            switch self {
            case .new(let technology): technology.rawValue
            case .open(let calculation, _): calculation.id.uuidString
            case .quote(let calculation): "quote\(calculation.id)"
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.accent) private var accent
    @Query(sort: \Calculation.updatedAt, order: .reverse) private var calculations: [Calculation]
    @State private var sheet: Sheet?
    @State private var search = ""
    @State private var toDelete: Calculation?
    @State private var failure: String?

    var body: some View {
        ScreenBackground {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.m) {
                    startButton("FDM calculator", "Filament prints", "cube", .fdm)
                    startButton("Resin calculator", "SLA, DLP and LCD prints", "drop", .resin)
                    SectionTitle(text: "Saved calculations").padding(.top, Spacing.m)
                    if calculations.isEmpty {
                        Text("Calculations you save appear here, ready to reopen, change or copy.")
                            .foregroundStyle(Palette.textSecondary)
                    } else if shown.isEmpty {
                        Text("No calculations match \u{201C}\(search)\u{201D}.").foregroundStyle(Palette.textSecondary)
                    }
                    ForEach(shown) { row($0) }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Calculator")
        .searchable(text: $search, prompt: "Saved calculations")
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .new(let technology): CalculatorEditor(technology: technology)
            case .open(let calculation, let draft): CalculatorEditor(calculation: calculation, draft: draft)
            case .quote(let calculation): QuoteEditor(quote: nil, startingFrom: calculation)
            }
        }
        .confirmationDialog(
            "Delete \(toDelete?.name ?? "this calculation")?",
            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
            titleVisibility: .visible, presenting: toDelete
        ) { calculation in
            Button("Delete calculation", role: .destructive) {
                attempt { try CalculationStore(context: context).delete(calculation) }
            }
        } message: { _ in
            Text("This cannot be undone.")
        }
        .failureAlert("That did not work", message: $failure)
    }

    private var shown: [Calculation] {
        let words = search.lowercased().split(separator: " ")
        return calculations.filter { item in words.allSatisfy { item.name.lowercased().contains($0) } }
    }

    private func startButton(_ title: String, _ detail: String, _ symbol: String, _ technology: PrintTechnology) -> some View {
        Button { sheet = .new(technology) } label: {
            CardView {
                HStack(spacing: Spacing.m) {
                    Image(systemName: symbol)
                        .font(.title2).foregroundStyle(accent.foreground).frame(width: 40).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(title).font(.headline).foregroundStyle(Palette.textPrimary)
                        Text(detail).font(.subheadline).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "plus").font(.headline).foregroundStyle(accent.foreground).accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("calculator.new.\(technology.rawValue)")
    }

    private func row(_ calculation: Calculation) -> some View {
        CardView {
            HStack(spacing: Spacing.m) {
                Button { open(calculation) } label: {
                    HStack(spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text(calculation.name)
                                .font(.headline).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                            Text("\(calculation.technology.label) · \(calculation.quantity) \(calculation.quantity == 1 ? "piece" : "pieces") · \(DisplayFormat.date(calculation.updatedAt))")
                                .font(.subheadline).foregroundStyle(Palette.textSecondary)
                        }
                        Spacer(minLength: Spacing.s)
                        Text(DisplayFormat.money(minor: calculation.totalPriceMinor, currencyCode: calculation.currencyCode))
                            .font(.headline.monospacedDigit()).foregroundStyle(Palette.textPrimary)
                    }
                    .contentShape(.rect)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("calculator.saved")
                Menu {
                    Button("Create quote", systemImage: "doc.text") { sheet = .quote(calculation) }
                    Button("Duplicate", systemImage: "plus.square.on.square") {
                        attempt { try CalculationStore(context: context).duplicate(calculation) }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { toDelete = calculation }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
                }
                .accessibilityLabel("Actions for \(calculation.name)")
                .accessibilityIdentifier("calculator.actions")
            }
        }
    }

    private func open(_ calculation: Calculation) {
        if let draft = calculation.draft() {
            sheet = .open(calculation, draft)
        } else {
            failure = "This calculation was saved by a newer version of Filament IQ. Update the app to open it."
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}
