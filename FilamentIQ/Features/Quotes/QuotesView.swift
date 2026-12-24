import FilamentIQCore
import PDFKit
import SwiftData
import SwiftUI

struct QuotesView: View {
    @Query(sort: \Quote.createdAt, order: .reverse) private var quotes: [Quote]
    @State private var search = ""
    @State private var status: QuoteDisplayStatus?
    @State private var isAdding = false

    var body: some View {
        ScreenBackground {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.m) {
                    if quotes.isEmpty {
                        CardView {
                            EmptyStateView(
                                symbol: "doc.text", title: "No quotes yet",
                                message: "Build a quote from saved calculations or your own items, then share it as a PDF.",
                                actionTitle: "New quote", action: { isAdding = true }
                            )
                        }
                    } else {
                        Menu {
                            Picker("Show", selection: $status) {
                                Text("All").tag(QuoteDisplayStatus?.none)
                                ForEach(QuoteDisplayStatus.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                            }
                        } label: {
                            Label("Show: \(status?.rawValue ?? "All")", systemImage: "line.3.horizontal.decrease")
                        }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        if shown.isEmpty { Text("Nothing in this list.").foregroundStyle(Palette.textSecondary) }
                    }
                    ForEach(shown) { quote in
                        NavigationLink(value: quote) { QuoteCard(quote: quote) }.buttonStyle(PressableStyle())
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Quotes and invoices")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Number, title or customer")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New quote", systemImage: "plus") { isAdding = true }.accessibilityIdentifier("quotes.add")
            }
        }
        .sheet(isPresented: $isAdding) { QuoteEditor(quote: nil) }
    }

    private var shown: [Quote] {
        let words = search.lowercased().split(separator: " ")
        return quotes.filter { quote in
            let text = "\(quote.number) \(quote.title) \(quote.customer?.name ?? "") \(quote.customer?.businessName ?? "")".lowercased()
            return (status == nil || quote.displayStatus() == status) && words.allSatisfy { text.contains($0) }
        }
    }
}

struct QuoteCard: View {
    let quote: Quote

    var body: some View {
        LinkCard(
            title: quote.title.isEmpty ? quote.number : quote.title,
            detail: [quote.title.isEmpty ? "" : quote.number, quote.customer?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
            amount: DisplayFormat.money(minor: quote.totals.totalMinor, currencyCode: quote.currencyCode),
            badge: (quote.displayStatus().rawValue, quote.displayStatus().tone)
        )
    }
}

extension QuoteDisplayStatus {
    var tone: StatusBadge.Tone {
        switch self {
        case .draft, .sent: .neutral
        case .accepted: .good
        case .rejected: .critical
        case .expired: .warning
        }
    }
}

struct QuoteDetailView: View {
    private enum Sheet: Identifiable {
        case edit, payment, preview, invoice, open(Quote)

        var id: String {
            switch self {
            case .edit: "edit"
            case .payment: "payment"
            case .preview: "preview"
            case .invoice: "invoice"
            case .open(let quote): quote.id.uuidString
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    let quote: Quote
    @State private var sheet: Sheet?
    @State private var toDelete: Quote?
    @State private var paymentToDelete: RevenueRecord?
    @State private var failure: String?

    private var service: QuoteService { QuoteService(context: context) }

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if quote.modelContext != nil && !quote.isDeleted { content }
        }
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert("That did not work", message: $failure)
    }

    private var content: some View {
        let totals = quote.totals
        return ScrollView {
            VStack(spacing: Spacing.l) {
                statusCard(totals)
                nextStepCard
                itemsCard(totals)
                if quote.status == .accepted || !quote.revenue.isEmpty { paymentsCard(totals) }
                if !quote.notes.isEmpty || !quote.terms.isEmpty {
                    CardView {
                        SectionTitle(text: "Notes and terms")
                        ForEach([quote.notes, quote.terms].filter { !$0.isEmpty }, id: \.self) {
                            Text($0).font(.subheadline).foregroundStyle(Palette.textSecondary)
                        }
                    }
                }
            }
            .padding(Spacing.l)
        }
        .navigationTitle(quote.number)
        .toolbar { ToolbarItem(placement: .primaryAction) { actionsMenu } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: QuoteEditor(quote: quote)
            case .payment: PaymentEditor(quote: quote, project: quote.project)
            case .preview: QuotePreview(quote: quote, kind: .quote)
            case .invoice: QuotePreview(quote: quote, kind: .invoice)
            case .open(let copy): QuoteEditor(quote: copy)
            }
        }
        .confirmRemoval("Delete quote \(quote.number)?", of: $toDelete) { quote in
            attempt { try service.delete(quote); dismiss() }
        }
        .confirmRemoval(
            "Remove this payment?", of: $paymentToDelete, button: "Remove payment",
            message: "It is taken out of your revenue. This cannot be undone."
        ) { payment in attempt { try MoneyService(context: context).delete(payment) } }
    }

    private var actionsMenu: some View {
        Menu("Actions", systemImage: "ellipsis.circle") {
            if quote.status != .accepted { Button("Edit quote", systemImage: "pencil") { sheet = .edit } }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                attempt { sheet = .open(try service.duplicate(quote)) }
            }
            Menu("Change status", systemImage: "arrow.triangle.2.circlepath") {
                ForEach(QuoteStatus.allCases.filter { $0 != quote.status }, id: \.self) { status in
                    Button(status.label) { attempt { try service.setStatus(status, quote) } }
                }
            }
            if quote.revenue.isEmpty {
                Button("Delete", systemImage: "trash", role: .destructive) { toDelete = quote }
            }
        }
        .accessibilityIdentifier("quote.actions")
    }

    private func statusCard(_ totals: QuoteTotals) -> some View {
        CardView {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    if !quote.title.isEmpty { Text(quote.title).font(.headline).foregroundStyle(Palette.textPrimary) }
                    Text(money(totals.totalMinor))
                        .font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
                        .accessibilityIdentifier("quote.total")
                }
                Spacer()
                StatusBadge(text: quote.displayStatus().rawValue, tone: quote.displayStatus().tone)
            }
            if let customer = quote.customer {
                NavigationLink(value: customer) {
                    HStack {
                        Text("Customer").foregroundStyle(Palette.textSecondary)
                        Spacer()
                        Text(customer.name)
                    }
                    .font(.subheadline).frame(minHeight: 44)
                }
            }
            DetailRow(label: "Date", value: DisplayFormat.date(quote.issueDate))
            DetailRow(label: "Valid until", value: quote.expirationDate.map(DisplayFormat.date) ?? "No end date")
            Button("View and share quote") { sheet = .preview }
                .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("quote.pdf")
        }
    }

    /// The one thing most likely to come next for this quote.
    @ViewBuilder
    private var nextStepCard: some View {
        switch quote.status {
        case .draft:
            Button("Mark as sent") { attempt { try service.setStatus(.sent, quote) } }
                .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("quote.markSent")
        case .sent:
            Button("Accepted: start project") { startProject() }
                .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("quote.accept")
        case .accepted:
            if let project = quote.project {
                NavigationLink(value: project) { ProjectCard(project: project) }.buttonStyle(PressableStyle())
            } else {
                Button("Start project") { startProject() }
                    .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("quote.accept")
            }
        case .rejected:
            EmptyView()
        }
    }

    private func startProject() {
        attempt { router.open(try service.startProject(from: quote)) }
    }

    private func itemsCard(_ totals: QuoteTotals) -> some View {
        CardView {
            SectionTitle(text: "Items")
            ForEach(Array(zip(quote.sortedLines, totals.lineTotalsMinor)), id: \.0.id) { line, total in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.title).foregroundStyle(Palette.textPrimary)
                        Text("\(line.quantity.formatted()) × \(money(line.unitPriceMinor))" + (line.discountMinor > 0 ? ", less \(money(line.discountMinor))" : ""))
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer()
                    Text(money(total)).foregroundStyle(Palette.textPrimary)
                }
                .font(.subheadline.monospacedDigit())
                .accessibilityElement(children: .combine)
            }
            Divider().overlay(Palette.border)
            DetailRow(label: "Subtotal", value: money(totals.subtotalMinor))
            if totals.discountMinor > 0 { DetailRow(label: "Discount", value: "−" + money(totals.discountMinor)) }
            if totals.feesMinor > 0 { DetailRow(label: quote.feesLabel.isEmpty ? "Additional fees" : quote.feesLabel, value: money(totals.feesMinor)) }
            if totals.taxMinor > 0 { DetailRow(label: quote.taxName.isEmpty ? "Tax" : quote.taxName, value: money(totals.taxMinor)) }
            HStack {
                Text("Total")
                Spacer()
                Text(money(totals.totalMinor)).monospacedDigit()
            }
            .font(.headline).foregroundStyle(Palette.textPrimary)
        }
    }

    private func paymentsCard(_ totals: QuoteTotals) -> some View {
        CardView {
            SectionTitle(text: "Invoice and payments")
            ForEach(quote.revenue.sorted { $0.receivedAt > $1.receivedAt }) { payment in
                HStack {
                    Text([DisplayFormat.date(payment.receivedAt), payment.notes].filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Text(money(payment.amountBeforeTaxMinor + payment.taxMinor)).foregroundStyle(Palette.textPrimary)
                    Button("Remove payment", systemImage: "trash", role: .destructive) { paymentToDelete = payment }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                .font(.subheadline.monospacedDigit())
            }
            Button("View and share invoice") { sheet = .invoice }
                .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("quote.invoice")
            DetailRow(label: "Balance due", value: money(quote.balanceMinor)).accessibilityIdentifier("quote.balance")
            if quote.balanceMinor > 0 {
                Button("Record payment") { sheet = .payment }
                    .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("quote.addPayment")
            } else if totals.totalMinor > 0 {
                StatusBadge(text: "Paid in full", tone: .good)
            }
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: quote.currencyCode) }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

private struct QuotePreview: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Query private var settings: [BusinessSettings]
    let quote: Quote
    let kind: QuoteDocument.Kind
    @State private var file: URL?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Group {
                if let file {
                    PDFPreview(url: file).accessibilityIdentifier("quote.preview")
                } else if let failure {
                    ScreenBackground { Text(failure).foregroundStyle(Palette.textPrimary).padding(Spacing.l) }
                } else {
                    ScreenBackground { ProgressView() }
                }
            }
            .navigationTitle("\(kind.rawValue) \(kind == .invoice ? quote.invoiceNumber : quote.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if let file { ShareLink(item: file).accessibilityIdentifier("quote.share") }
                }
            }
        }
        .tint(accent.foreground)
        .task {
            do {
                file = try PDFService.file(for: QuoteDocument(quote: quote, settings: settings.first, kind: kind))
            } catch {
                failure = "The PDF could not be made: \(error.localizedDescription)"
            }
        }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = UIColor(Palette.background)
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url { view.document = PDFDocument(url: url) }
    }
}
