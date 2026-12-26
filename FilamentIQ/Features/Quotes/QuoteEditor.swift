import FilamentIQCore
import SwiftData
import SwiftUI

struct QuoteEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    @Query private var settings: [BusinessSettings]
    @Query private var customers: [Customer]
    @Query(sort: \Calculation.updatedAt, order: .reverse) private var calculations: [Calculation]
    let quote: Quote?
    private let firstCalculation: Calculation?
    @State private var draft: QuoteDraft
    @State private var original: QuoteDraft
    @State private var needsDefaults: Bool
    @State private var showsErrors = false
    @State private var failure: String?

    init(quote: Quote?, customerID: UUID? = nil, startingFrom calculation: Calculation? = nil) {
        self.quote = quote
        firstCalculation = calculation
        let start = quote.map { QuoteDraft(quote: $0) } ?? QuoteDraft(settings: nil, customerID: customerID)
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
        _needsDefaults = State(initialValue: quote == nil)
    }

    private var currency: String { quote?.currencyCode ?? business.currencyCode }

    var body: some View {
        let evaluation = draft.evaluate(currencyCode: currency)
        // Empty boxes are not marked as mistakes until the first try to save.
        let errors = showsErrors ? evaluation.errors : [:]
        EditorSheet(
            title: quote.map { "Edit \($0.number)" } ?? "New quote",
            hasChanges: draft != original || (quote == nil && firstCalculation != nil),
            footer: AnyView(totalBar(evaluation)), onSave: save
        ) {
            CardView {
                InputField(label: "Title, such as the project name", text: $draft.title, identifier: "quote.title")
                CustomerPicker(customerID: $draft.customerID)
                DatePicker("Quote date", selection: $draft.issueDate, displayedComponents: .date).coloredControls()
                Toggle("Expires", isOn: $draft.expires.animation()).coloredControls()
                if draft.expires {
                    DatePicker("Valid until", selection: $draft.expirationDate, displayedComponents: .date).coloredControls()
                    if let error = errors[.expiration] { errorText(error) }
                }
            }
            .font(.subheadline).foregroundStyle(Palette.textSecondary)
            ForEach($draft.lines) { $line in lineCard($line, errors) }
            CardView {
                if let error = errors[.lines] { errorText(error) }
                Button("Add item") { draft.lines.append(QuoteDraft.Line()) }
                    .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("quote.addLine")
                if !calculations.isEmpty {
                    Menu {
                        ForEach(calculations.prefix(30)) { calculation in
                            Button("\(calculation.name), \(DisplayFormat.money(minor: calculation.totalPriceMinor, currencyCode: calculation.currencyCode))") { add(calculation) }
                        }
                    } label: {
                        Label("Add from a calculation", systemImage: "function")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("quote.addCalculation")
                }
            }
            CardView {
                SectionTitle(text: "Discount, fees and tax")
                InputField(label: "Discount on the whole quote", text: $draft.discount, unit: currency, error: errors[.discount], identifier: "quote.discount")
                InputField(label: "Additional fees", text: $draft.fees, unit: currency, error: errors[.fees], identifier: "quote.fees")
                InputField(label: "Name for the fees, such as Shipping", text: $draft.feesLabel, identifier: "quote.feesLabel")
                InputField(label: "Tax name", text: $draft.taxName, identifier: "quote.taxName")
                InputField(label: "Tax rate", text: $draft.taxRate, unit: "%", error: errors[.tax], identifier: "quote.taxRate")
                Text("Tax applies to items and fees, after discounts.").font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            CardView {
                SectionTitle(text: "Shown on the quote")
                InputField(label: "Notes", text: $draft.notes, isMultiline: true, identifier: "quote.notes")
                InputField(label: "Terms and conditions", text: $draft.terms, isMultiline: true, identifier: "quote.terms")
            }
        }
        .onAppear(perform: loadDefaults)
        .failureAlert("Not added", message: $failure)
    }

    private func loadDefaults() {
        guard needsDefaults else { return }
        needsDefaults = false
        draft = QuoteDraft(settings: settings.first, customerID: draft.customerID)
        if let firstCalculation { add(firstCalculation) }
        original = draft
    }

    private func add(_ calculation: Calculation) {
        if !draft.add(calculation, currencyCode: currency) {
            failure = "\(calculation.name) was priced in \(calculation.currencyCode), and this quote uses \(currency)."
        }
    }

    private func lineCard(_ line: Binding<QuoteDraft.Line>, _ errors: [QuoteDraft.Field: String]) -> some View {
        let id = line.wrappedValue.id
        let index = draft.lines.firstIndex { $0.id == id } ?? 0
        return CardView {
            HStack {
                SectionTitle(text: "Item \(index + 1)")
                Spacer()
                if draft.lines.count > 1 {
                    Button("Remove", role: .destructive) { draft.lines.removeAll { $0.id == id } }.font(.subheadline)
                }
            }
            InputField(label: "Item", text: line.title, error: errors[.title(id)], identifier: "quote.line\(index).title")
            InputField(label: "Description (optional)", text: line.details, isMultiline: true, identifier: "quote.line\(index).details")
            HStack(alignment: .top, spacing: Spacing.m) {
                InputField(label: "Quantity", text: line.quantity, error: errors[.quantity(id)], keyboard: .numberPad, identifier: "quote.line\(index).quantity")
                InputField(label: "Unit price", text: line.price, unit: currency, error: errors[.price(id)], identifier: "quote.line\(index).price")
            }
            InputField(label: "Discount on this item (optional)", text: line.discount, unit: currency, error: errors[.lineDiscount(id)], identifier: "quote.line\(index).discount")
        }
    }

    private func errorText(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(Palette.critical)
    }

    private func totalBar(_ evaluation: QuoteDraft.Evaluation) -> some View {
        HStack(alignment: .bottom) {
            if let totals = evaluation.values?.totals {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total").font(.caption).foregroundStyle(Palette.textSecondary)
                    Text(DisplayFormat.money(minor: totals.totalMinor, currencyCode: currency))
                        .font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
                        .accessibilityIdentifier("quote.editorTotal")
                }
                Spacer()
                Text("Tax \(DisplayFormat.money(minor: totals.taxMinor, currencyCode: currency))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.textSecondary)
            } else {
                Text("Fill in each item to see the total.").font(.subheadline).foregroundStyle(Palette.textSecondary)
                Spacer()
            }
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        .background(Palette.surface)
        .overlay(alignment: .top) { Palette.border.frame(height: 1) }
    }

    private func save() throws -> Bool {
        guard let values = draft.evaluate(currencyCode: currency).values else {
            showsErrors = true
            return false
        }
        try QuoteService(context: context).save(
            values, customer: customers.first { $0.id == draft.customerID }, to: quote, currencyCode: currency
        )
        return true
    }
}
