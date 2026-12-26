import SwiftData
import SwiftUI

struct MoneyView: View {
    private enum Sheet: String, Identifiable {
        case payment, expense
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    @Query(sort: \RevenueRecord.receivedAt, order: .reverse) private var payments: [RevenueRecord]
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    @State private var showsExpenses = false
    @State private var sheet: Sheet?
    @State private var paymentToDelete: RevenueRecord?
    @State private var failure: String?

    var body: some View {
        ScreenBackground {
            ScrollView {
                LazyVStack(spacing: Spacing.m) {
                    Picker("Show", selection: $showsExpenses) {
                        Text("Payments").tag(false)
                        Text("Expenses").tag(true)
                    }
                    .pickerStyle(.segmented)
                    monthCard
                    if showsExpenses { expenseList } else { paymentList }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Payments and expenses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(showsExpenses ? "Add expense" : "Record payment", systemImage: "plus") {
                    sheet = showsExpenses ? .expense : .payment
                }
                .accessibilityIdentifier("money.add")
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .payment: PaymentEditor(quote: nil, project: nil)
            case .expense: ExpenseEditor(expense: nil)
            }
        }
        .confirmRemoval(
            "Remove this payment?", of: $paymentToDelete, button: "Remove payment",
            message: "It is taken out of your revenue. This cannot be undone."
        ) { payment in
            do { try MoneyService(context: context).delete(payment) } catch { failure = error.localizedDescription }
        }
        .failureAlert("That did not work", message: $failure)
    }

    @ViewBuilder
    private var monthCard: some View {
        if !(showsExpenses ? expenses.isEmpty : payments.isEmpty) {
            CardView {
                MetricTile(
                    label: showsExpenses ? "Expenses this month" : "Received this month",
                    value: DisplayFormat.money(minor: monthMinor, currencyCode: business.currencyCode),
                    unit: showsExpenses ? "not counting stock and maintenance" : "tax included"
                )
            }
        }
    }

    private var monthMinor: Int {
        func counts(_ date: Date, _ code: String) -> Bool {
            code == business.currencyCode && Calendar.current.isDate(date, equalTo: .now, toGranularity: .month)
        }
        return showsExpenses
            ? expenses.filter { counts($0.date, $0.currencyCode) }.reduce(0) { $0 + $1.amountMinor }
            : payments.filter { counts($0.receivedAt, $0.currencyCode) }.reduce(0) { $0 + $1.amountBeforeTaxMinor + $1.taxMinor }
    }

    @ViewBuilder
    private var paymentList: some View {
        if payments.isEmpty {
            CardView {
                EmptyStateView(
                    symbol: "banknote", title: "No payments yet",
                    message: "Payments are your revenue. Record them on a quote or project, or add other income here."
                )
            }
        }
        ForEach(payments) { payment in
            CardView {
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(payment.quote.map { "Quote \($0.number)" } ?? payment.project?.name ?? "Other income")
                            .font(.headline).foregroundStyle(Palette.textPrimary)
                        Text([
                            DisplayFormat.date(payment.receivedAt), payment.customer?.name ?? "",
                            payment.taxMinor > 0 ? "includes \(DisplayFormat.money(minor: payment.taxMinor, currencyCode: payment.currencyCode)) tax" : "",
                            payment.notes
                        ].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer()
                    Text(DisplayFormat.money(minor: payment.amountBeforeTaxMinor + payment.taxMinor, currencyCode: payment.currencyCode))
                        .font(.headline.monospacedDigit()).foregroundStyle(Palette.textPrimary)
                    Button("Remove payment", systemImage: "trash", role: .destructive) { paymentToDelete = payment }
                        .buttonStyle(IconButtonStyle())
                }
            }
        }
    }

    @ViewBuilder
    private var expenseList: some View {
        if expenses.isEmpty {
            CardView {
                EmptyStateView(
                    symbol: "cart", title: "No expenses yet",
                    message: "Add costs such as shipping, software or a power bill. Material and maintenance you record elsewhere are counted already."
                )
            }
        }
        ForEach(expenses) { expense in
            NavigationLink(value: expense) {
                LinkCard(
                    title: expense.title,
                    detail: [DisplayFormat.date(expense.date), expense.category.label, expense.project?.name ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "),
                    amount: DisplayFormat.money(minor: expense.amountMinor, currencyCode: expense.currencyCode)
                )
            }
            .buttonStyle(PressableStyle())
        }
    }
}

struct ExpenseDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let expense: Expense
    @State private var isEditing = false
    @State private var toDelete: Expense?
    @State private var failure: String?

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if expense.modelContext != nil && !expense.isDeleted {
                ScrollView {
                    CardView {
                        MetricTile(label: "Amount", value: DisplayFormat.money(minor: expense.amountMinor, currencyCode: expense.currencyCode))
                        DetailRow(label: "Category", value: expense.category.label)
                        DetailRow(label: "Date", value: DisplayFormat.date(expense.date))
                        DetailRow(label: "Project", value: expense.project?.name ?? "")
                        DetailRow(label: "Already in job costs", value: expense.isCoveredByJobCosts ? "Yes" : "No")
                        DetailRow(label: "Notes", value: expense.notes)
                        Button("Edit expense") { isEditing = true }.buttonStyle(SecondaryButtonStyle())
                        Button("Delete expense", role: .destructive) { toDelete = expense }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .padding(Spacing.l)
                }
                .navigationTitle(expense.title)
                .sheet(isPresented: $isEditing) { ExpenseEditor(expense: expense) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmRemoval("Delete this expense?", of: $toDelete) { expense in
            do { try MoneyService(context: context).delete(expense); dismiss() } catch { failure = error.localizedDescription }
        }
        .failureAlert("That did not work", message: $failure)
    }
}

struct PaymentEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    let quote: Quote?
    let project: Project?
    @State private var draft: PaymentDraft
    @State private var original: PaymentDraft
    @State private var errors: [PaymentDraft.Field: String] = [:]

    init(quote: Quote?, project: Project?) {
        self.quote = quote
        self.project = project
        let start = PaymentDraft(quote: quote)
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var currency: String { quote?.currencyCode ?? business.currencyCode }

    var body: some View {
        EditorSheet(title: "Record payment", hasChanges: draft != original, onSave: save) {
            CardView {
                if let quote {
                    DetailRow(label: "Quote", value: quote.number)
                    DetailRow(label: "Balance due", value: DisplayFormat.money(minor: quote.balanceMinor, currencyCode: currency))
                } else if let project {
                    DetailRow(label: "Project", value: project.name)
                }
                InputField(label: "Amount received", text: $draft.amount, unit: currency, error: errors[.amount], identifier: "payment.amount")
                InputField(
                    label: "Tax included in it",
                    text: Binding(
                        get: { draft.tax ?? FormText.money(draft.suggestedTax(quote: quote, currencyCode: currency), currencyCode: currency) },
                        set: { draft.tax = $0 }
                    ),
                    unit: currency, error: errors[.tax], identifier: "payment.tax"
                )
                Text("Tax you collect is not counted as revenue.").font(.footnote).foregroundStyle(Palette.textSecondary)
                DatePicker("Received", selection: $draft.date, in: ...Date.now, displayedComponents: .date).coloredControls()
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                InputField(label: "Notes, such as cash or card (optional)", text: $draft.notes, identifier: "payment.notes")
            }
        }
    }

    private func save() throws -> Bool {
        switch draft.validated(quote: quote, currencyCode: currency) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            try MoneyService(context: context).recordPayment(values, quote: quote, project: project, currencyCode: currency)
            return true
        }
    }
}

struct ExpenseEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    @Query(sort: \Project.name) private var projects: [Project]
    let expense: Expense?
    @State private var draft: ExpenseDraft
    @State private var original: ExpenseDraft
    @State private var errors: [ExpenseDraft.Field: String] = [:]

    init(expense: Expense?, projectID: UUID? = nil) {
        self.expense = expense
        let start = expense.map { ExpenseDraft(expense: $0) } ?? ExpenseDraft(projectID: projectID)
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var currency: String { expense?.currencyCode ?? business.currencyCode }

    var body: some View {
        EditorSheet(title: expense == nil ? "Add expense" : "Edit expense", hasChanges: draft != original, onSave: save) {
            CardView {
                InputField(label: "What it was for", text: $draft.title, error: errors[.title], identifier: "expense.title")
                InputField(label: "Amount", text: $draft.amount, unit: currency, error: errors[.amount], identifier: "expense.amount")
                FormRow(label: "Category") {
                    Picker("Category", selection: $draft.category) {
                        ForEach(ExpenseCategory.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                }
                DatePicker("Date", selection: $draft.date, in: ...Date.now, displayedComponents: .date).coloredControls()
                FormRow(label: "Project") {
                    Picker("Project", selection: $draft.projectID) {
                        Text("None").tag(UUID?.none)
                        ForEach(projects) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
                Toggle("My job costs already include this", isOn: $draft.isCoveredByJobCosts).coloredControls()
                Text("Turn this on for costs such as a power bill, or hardware you added to a print. It then counts as money spent, but is not taken from profit twice.")
                    .font(.footnote)
                InputField(label: "Notes (optional)", text: $draft.notes, isMultiline: true, identifier: "expense.notes")
            }
            .font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
    }

    private func save() throws -> Bool {
        switch draft.validated(currencyCode: currency) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            try MoneyService(context: context).save(
                values, project: projects.first { $0.id == draft.projectID }, to: expense, currencyCode: currency
            )
            return true
        }
    }
}

extension ExpenseCategory {
    var label: String { rawValue.capitalized }
}
