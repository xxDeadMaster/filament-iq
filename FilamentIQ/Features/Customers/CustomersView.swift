import SwiftData
import SwiftUI

struct CustomersView: View {
    @Query(sort: \Customer.name) private var customers: [Customer]
    @State private var search = ""
    @State private var showsArchived = false
    @State private var isAdding = false

    var body: some View {
        ScreenBackground {
            ScrollView {
                LazyVStack(spacing: Spacing.m) {
                    if customers.isEmpty {
                        CardView {
                            EmptyStateView(
                                symbol: "person.2", title: "No customers yet",
                                message: "Add customers to put their details on quotes and see everything you have done for them.",
                                actionTitle: "Add customer", action: { isAdding = true }
                            )
                        }
                    } else if shown.isEmpty {
                        Text(search.isEmpty ? "Nothing in this list." : "No customers match \u{201C}\(search)\u{201D}.")
                            .foregroundStyle(Palette.textSecondary).padding(.vertical, Spacing.xxl)
                    }
                    ForEach(shown) { customer in
                        NavigationLink(value: customer) {
                            LinkCard(title: customer.name, detail: customer.businessName)
                        }
                        .buttonStyle(.plain)
                    }
                    if customers.contains(where: \.isArchived) {
                        Button(showsArchived ? "Show active customers" : "Show archived customers") { showsArchived.toggle() }
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Customers")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, business, email or phone")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add customer", systemImage: "plus") { isAdding = true }.accessibilityIdentifier("customers.add")
            }
        }
        .sheet(isPresented: $isAdding) { CustomerEditor(customer: nil) }
    }

    private var shown: [Customer] {
        let words = search.lowercased().split(separator: " ")
        return customers.filter { customer in
            let text = "\(customer.name) \(customer.businessName) \(customer.email) \(customer.phone)".lowercased()
            return customer.isArchived == showsArchived && words.allSatisfy { text.contains($0) }
        }
    }
}

/// A tappable card with a title, a detail line and an optional amount and status.
struct LinkCard: View {
    let title: String
    var detail = ""
    var amount: String?
    var badge: (text: String, tone: StatusBadge.Tone)?

    var body: some View {
        CardView {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(title).font(.headline).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.leading)
                    }
                    if let badge { StatusBadge(text: badge.text, tone: badge.tone) }
                }
                Spacer(minLength: Spacing.s)
                if let amount { Text(amount).font(.headline.monospacedDigit()).foregroundStyle(Palette.textPrimary) }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct CustomerDetailView: View {
    private enum Sheet: String, Identifiable {
        case edit, quote, project
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.business) private var business
    let customer: Customer
    @State private var sheet: Sheet?
    @State private var toDelete: Customer?
    @State private var failure: String?

    private var service: CustomerService { CustomerService(context: context) }

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if customer.modelContext != nil && !customer.isDeleted { content }
        }
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert("That did not work", message: $failure)
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                contactCard
                historyCard
                CardView {
                    Button("New quote") { sheet = .quote }.buttonStyle(SecondaryButtonStyle())
                    Button("New project") { sheet = .project }.buttonStyle(SecondaryButtonStyle())
                }
                ForEach(customer.quotes.sorted { $0.issueDate > $1.issueDate }) { quote in
                    NavigationLink(value: quote) { QuoteCard(quote: quote) }.buttonStyle(.plain)
                }
                ForEach(customer.projects.sorted { $0.createdAt > $1.createdAt }) { project in
                    NavigationLink(value: project) { ProjectCard(project: project) }.buttonStyle(.plain)
                }
            }
            .padding(Spacing.l)
        }
        .navigationTitle(customer.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Actions", systemImage: "ellipsis.circle") {
                    Button("Edit customer", systemImage: "pencil") { sheet = .edit }
                    Button(customer.isArchived ? "Restore" : "Archive", systemImage: "archivebox") {
                        attempt { try service.setArchived(!customer.isArchived, customer) }
                    }
                    if customer.canBeDeleted {
                        Button("Delete", systemImage: "trash", role: .destructive) { toDelete = customer }
                    }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: CustomerEditor(customer: customer)
            case .quote: QuoteEditor(quote: nil, customerID: customer.id)
            case .project: ProjectEditor(project: nil, customerID: customer.id)
            }
        }
        .confirmRemoval("Delete \(customer.name)?", of: $toDelete) { customer in
            attempt { try service.delete(customer); dismiss() }
        }
    }

    private var contactCard: some View {
        CardView {
            if customer.isArchived { StatusBadge(text: "Archived", tone: .warning) }
            if [customer.businessName, customer.email, customer.phone, customer.address, customer.notes].allSatisfy(\.isEmpty) {
                Text("No contact details yet.").foregroundStyle(Palette.textSecondary)
            }
            DetailRow(label: "Business", value: customer.businessName)
            contactLink("Email", customer.email, scheme: "mailto")
            contactLink("Phone", customer.phone, scheme: "tel")
            DetailRow(label: "Address", value: customer.address)
            DetailRow(label: "Notes", value: customer.notes)
        }
    }

    @ViewBuilder
    private func contactLink(_ label: String, _ value: String, scheme: String) -> some View {
        let target = scheme == "tel" ? value.filter { $0.isNumber || $0 == "+" } : value
        if !value.isEmpty {
            HStack {
                Text(label).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: Spacing.s)
                if let url = URL(string: "\(scheme):\(target)"), !target.isEmpty {
                    Link(value, destination: url)
                } else {
                    Text(value).foregroundStyle(Palette.textPrimary)
                }
            }
            .font(.subheadline)
            .frame(minHeight: 44)
        }
    }

    private var historyCard: some View {
        let received = customer.revenue.filter { $0.currencyCode == business.currencyCode }
            .reduce(0) { $0 + $1.amountBeforeTaxMinor }
        return CardView {
            SectionTitle(text: "History")
            HStack(alignment: .top, spacing: Spacing.l) {
                MetricTile(label: "Paid, before tax", value: DisplayFormat.money(minor: received, currencyCode: business.currencyCode))
                MetricTile(label: "Projects", value: customer.projects.count.formatted())
                MetricTile(label: "Quotes", value: customer.quotes.count.formatted())
            }
        }
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

struct CustomerEditor: View {
    @Environment(\.modelContext) private var context
    let customer: Customer?
    var onSaved: (Customer) -> Void = { _ in }
    @State private var draft: CustomerDraft
    @State private var original: CustomerDraft
    @State private var errors: [CustomerDraft.Field: String] = [:]

    init(customer: Customer?, onSaved: @escaping (Customer) -> Void = { _ in }) {
        self.customer = customer
        self.onSaved = onSaved
        let start = customer.map { CustomerDraft(customer: $0) } ?? CustomerDraft()
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    var body: some View {
        EditorSheet(title: customer == nil ? "Add customer" : "Edit customer", hasChanges: draft != original, onSave: save) {
            CardView {
                InputField(label: "Name", text: $draft.name, error: errors[.name], capitalization: .words, identifier: "customer.name")
                InputField(label: "Business name (optional)", text: $draft.businessName, capitalization: .words, identifier: "customer.business")
                InputField(label: "Email (optional)", text: $draft.email, error: errors[.email], keyboard: .emailAddress, capitalization: .never, identifier: "customer.email")
                InputField(label: "Phone (optional)", text: $draft.phone, keyboard: .phonePad, identifier: "customer.phone")
                InputField(label: "Address (optional)", text: $draft.address, capitalization: .words, isMultiline: true, identifier: "customer.address")
                InputField(label: "Notes, not shown on quotes", text: $draft.notes, isMultiline: true, identifier: "customer.notes")
            }
        }
    }

    private func save() throws -> Bool {
        switch draft.validated() {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            onSaved(try CustomerService(context: context).save(values, to: customer))
            return true
        }
    }
}

/// Chooses a customer, or adds one without leaving the form.
struct CustomerPicker: View {
    @Query(sort: \Customer.name) private var customers: [Customer]
    @Binding var customerID: UUID?
    @State private var isAdding = false

    var body: some View {
        FormRow(label: "Customer") {
            Menu {
                Picker("Customer", selection: $customerID) {
                    Text("None").tag(UUID?.none)
                    ForEach(customers.filter { !$0.isArchived || $0.id == customerID }) { Text($0.name).tag(Optional($0.id)) }
                }
                Button("New customer", systemImage: "plus") { isAdding = true }
            } label: {
                HStack(spacing: Spacing.xs) {
                    Text(customers.first { $0.id == customerID }?.name ?? "None").lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .frame(minHeight: 44)
            }
            .accessibilityIdentifier("customer.picker")
        }
        .sheet(isPresented: $isAdding) { CustomerEditor(customer: nil) { customerID = $0.id } }
    }
}
