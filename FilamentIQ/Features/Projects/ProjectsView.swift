import SwiftData
import SwiftUI

struct ProjectsView: View {
    private enum Show: String, CaseIterable {
        case active = "Active", completed = "Completed", cancelled = "Cancelled", all = "All"
    }

    @Query private var projects: [Project]
    @State private var show = Show.active
    @State private var search = ""
    @State private var isAdding = false

    var body: some View {
        ScreenBackground {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.m) {
                    if projects.isEmpty {
                        CardView {
                            EmptyStateView(
                                symbol: "square.stack.3d.up", title: "No projects yet",
                                message: "A project holds the parts you are making, the prints you run and what they really cost.",
                                actionTitle: "Add project", action: { isAdding = true }
                            )
                        }
                    } else {
                        Menu {
                            Picker("Show", selection: $show) { ForEach(Show.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        } label: {
                            Label("Show: \(show.rawValue)", systemImage: "line.3.horizontal.decrease")
                        }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        if shown.isEmpty {
                            Text(search.isEmpty ? "Nothing in this list." : "No projects match \u{201C}\(search)\u{201D}.")
                                .foregroundStyle(Palette.textSecondary)
                        }
                    }
                    ForEach(shown) { project in
                        NavigationLink(value: project) { ProjectCard(project: project) }.buttonStyle(PressableStyle())
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Projects")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Project or customer")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add project", systemImage: "plus") { isAdding = true }.accessibilityIdentifier("projects.add")
            }
        }
        .sheet(isPresented: $isAdding) { ProjectEditor(project: nil) }
    }

    /// Soonest due date first, then newest.
    private var shown: [Project] {
        let words = search.lowercased().split(separator: " ")
        return projects.filter { project in
            let matches = switch show {
            case .active: project.isActive
            case .completed: project.status == .completed
            case .cancelled: project.status == .cancelled
            case .all: true
            }
            let text = "\(project.name) \(project.customer?.name ?? "") \(project.customer?.businessName ?? "")".lowercased()
            return matches && words.allSatisfy { text.contains($0) }
        }
        .sorted { ($0.dueDate ?? .distantFuture, $1.createdAt) < ($1.dueDate ?? .distantFuture, $0.createdAt) }
    }
}

struct ProjectCard: View {
    @Environment(\.business) private var business
    let project: Project

    var body: some View {
        let summary = ProjectSummary(project, currencyCode: business.currencyCode)
        CardView {
            HStack(alignment: .firstTextBaseline) {
                Text(project.name).font(.headline).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.s)
                Text(project.status.label).font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            if let customer = project.customer {
                Text(customer.name).font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            ProgressLine(summary: summary)
            if project.isOverdue(), let due = project.dueDate {
                StatusBadge(text: "Was due \(DisplayFormat.date(due))", tone: .critical)
            } else if project.isActive, let due = project.dueDate {
                Text("Due \(DisplayFormat.date(due))").font(.footnote).foregroundStyle(Palette.textSecondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct ProgressLine: View {
    let summary: ProjectSummary

    var body: some View {
        if summary.piecesNeeded > 0 {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ProgressView(value: summary.progress).accessibilityHidden(true)
                Text("\(summary.piecesDone) of \(summary.piecesNeeded) pieces printed")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Palette.textSecondary)
            }
        }
    }
}

struct ProjectDetailView: View {
    private enum Sheet: Identifiable {
        case edit, addPart, payment, expense
        case editPart(ProjectPart), addJob(ProjectPart)

        var id: String {
            switch self {
            case .edit: "edit"
            case .addPart: "part"
            case .payment: "payment"
            case .expense: "expense"
            case .editPart(let part): "edit\(part.id)"
            case .addJob(let part): "job\(part.id)"
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.business) private var business
    let project: Project
    @State private var sheet: Sheet?
    @State private var toDelete: Project?
    @State private var partToDelete: ProjectPart?
    @State private var failure: String?

    private var service: ProductionService { ProductionService(context: context) }

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if project.modelContext != nil && !project.isDeleted { content }
        }
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert("That did not work", message: $failure)
    }

    private var content: some View {
        let summary = ProjectSummary(project, currencyCode: business.currencyCode)
        return ScrollView {
            VStack(spacing: Spacing.l) {
                overviewCard(summary)
                ForEach(project.sortedParts) { partCard($0) }
                Button("Add part") { sheet = .addPart }
                    .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("project.addPart")
                moneyCard(summary)
                if let quote = project.acceptedQuote {
                    NavigationLink(value: quote) { QuoteCard(quote: quote) }.buttonStyle(PressableStyle())
                }
                if !project.details.isEmpty || !project.notes.isEmpty {
                    CardView {
                        SectionTitle(text: "Details")
                        DetailRow(label: "Description", value: project.details)
                        DetailRow(label: "Notes", value: project.notes)
                    }
                }
            }
            .padding(Spacing.l)
        }
        .navigationTitle(project.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Actions", systemImage: "ellipsis.circle") {
                    Button("Edit project", systemImage: "pencil") { sheet = .edit }
                    Button("Record payment", systemImage: "banknote") { sheet = .payment }
                    Button("Add expense", systemImage: "cart") { sheet = .expense }
                    if project.runs.isEmpty {
                        Button("Delete", systemImage: "trash", role: .destructive) { toDelete = project }
                    }
                }
                .accessibilityIdentifier("project.actions")
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: ProjectEditor(project: project)
            case .addPart: PartEditor(project: project, part: nil)
            case .editPart(let part): PartEditor(project: project, part: part)
            case .addJob(let part): JobEditor(part: part, job: nil)
            case .payment: PaymentEditor(quote: payableQuote, project: project)
            case .expense: ExpenseEditor(expense: nil, projectID: project.id)
            }
        }
        .confirmRemoval(
            "Delete \(project.name)?", of: $toDelete,
            message: "Its parts and print jobs are deleted. Payments and expenses are kept. This cannot be undone."
        ) { project in attempt { try service.delete(project); dismiss() } }
        .confirmRemoval("Delete this part and its print jobs?", of: $partToDelete) { part in
            attempt { try service.delete(part) }
        }
    }

    /// Payments go against the accepted quote until it is fully paid.
    private var payableQuote: Quote? {
        project.acceptedQuote.flatMap { $0.balanceMinor > 0 ? $0 : nil }
    }

    private func overviewCard(_ summary: ProjectSummary) -> some View {
        CardView {
            FormRow(label: "Status") {
                Picker("Status", selection: Binding(
                    get: { project.status }, set: { new in attempt { try service.setStatus(new, project) } }
                )) {
                    ForEach(ProjectStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .accessibilityIdentifier("project.status")
            }
            if let customer = project.customer {
                NavigationLink(value: customer) {
                    HStack {
                        Text("Customer").foregroundStyle(Palette.textSecondary)
                        Spacer()
                        Text(customer.name)
                    }
                    .font(.subheadline).frame(minHeight: 44)
                }
            }
            if let due = project.dueDate {
                DetailRow(label: "Due", value: DisplayFormat.date(due))
                if project.isOverdue() { StatusBadge(text: "Overdue", tone: .critical) }
            }
            ProgressLine(summary: summary)
        }
    }

    private func partCard(_ part: ProjectPart) -> some View {
        let jobs = part.jobs.sorted { $0.sortOrder < $1.sortOrder }
        let done = min(part.quantity, jobs.reduce(0) { $0 + $1.goodPieces })
        return CardView {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    SectionTitle(text: part.name)
                    Text("\(done) of \(part.quantity) printed").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.textSecondary)
                    if !part.notes.isEmpty { Text(part.notes).font(.footnote).foregroundStyle(Palette.textSecondary) }
                }
                Spacer()
                Menu {
                    Button("Edit part", systemImage: "pencil") { sheet = .editPart(part) }
                    if jobs.allSatisfy({ $0.runs.isEmpty }) {
                        Button("Delete part", systemImage: "trash", role: .destructive) { partToDelete = part }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(.rect)
                }
                .accessibilityLabel("Actions for \(part.name)")
            }
            ForEach(jobs) { job in
                Divider().overlay(Palette.border)
                NavigationLink(value: job) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(job.name).foregroundStyle(Palette.textPrimary)
                            Text([job.status.label, job.printer?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        Spacer()
                        Text("\(job.goodPieces)/\(job.plannedQuantity)").monospacedDigit().foregroundStyle(Palette.textPrimary)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                    }
                    .font(.subheadline).frame(minHeight: 44).contentShape(.rect)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("project.job")
            }
            Button("Add print job") { sheet = .addJob(part) }
                .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("part.addJob")
        }
    }

    private func moneyCard(_ summary: ProjectSummary) -> some View {
        CardView {
            SectionTitle(text: "Cost and profit")
            ComparisonHeader()
            ComparisonRow(label: "Production cost", planned: money(summary.estimatedCostMinor), actual: money(summary.actualCostMinor))
            if summary.failedCostMinor > 0 { DetailRow(label: "Of which failed prints", value: money(summary.failedCostMinor)) }
            if summary.otherExpensesMinor > 0 { DetailRow(label: "Other expenses", value: money(summary.otherExpensesMinor)) }
            if let quoted = summary.quotedMinor { DetailRow(label: "Quoted, before tax", value: money(quoted)) }
            if let expected = summary.expectedProfitMinor { DetailRow(label: "Expected profit (projected)", value: money(expected)) }
            DetailRow(label: "Received, before tax", value: money(summary.receivedMinor))
            Divider().overlay(Palette.border)
            HStack {
                Text("Profit so far")
                Spacer()
                Text(money(summary.profitSoFarMinor)).monospacedDigit()
                    .foregroundStyle(summary.profitSoFarMinor < 0 ? Palette.critical : Palette.good)
            }
            .font(.headline).foregroundStyle(Palette.textPrimary)
            .accessibilityElement(children: .combine)
            Text("Money received, minus what the work has cost so far.").font(.footnote).foregroundStyle(Palette.textSecondary)
            if summary.leavesOutOtherCurrencies {
                Text("Records in currencies other than \(business.currencyCode) are not included.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            ForEach(project.expenses.sorted { $0.date > $1.date }) { expense in
                NavigationLink(value: expense) {
                    DetailRow(label: expense.title, value: DisplayFormat.money(minor: expense.amountMinor, currencyCode: expense.currencyCode))
                        .frame(minHeight: 44)
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

struct ComparisonHeader: View {
    var body: some View {
        HStack {
            Spacer()
            Text("Estimated").frame(width: 92, alignment: .trailing)
            Text("Actual").frame(width: 92, alignment: .trailing)
        }
        .font(.caption).foregroundStyle(Palette.textSecondary)
        .accessibilityHidden(true)
    }
}

struct ComparisonRow: View {
    let label: String
    let planned: String
    let actual: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Palette.textSecondary)
            Spacer(minLength: Spacing.s)
            Text(planned).frame(width: 92, alignment: .trailing).foregroundStyle(Palette.textSecondary)
            Text(actual).frame(width: 92, alignment: .trailing).foregroundStyle(Palette.textPrimary)
        }
        .font(.subheadline.monospacedDigit())
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): estimated \(planned), actual \(actual)")
    }
}

struct ProjectEditor: View {
    @Environment(\.modelContext) private var context
    @Query private var customers: [Customer]
    let project: Project?
    @State private var draft: ProjectDraft
    @State private var original: ProjectDraft
    @State private var errors: [ProjectDraft.Field: String] = [:]

    init(project: Project?, customerID: UUID? = nil) {
        self.project = project
        let start = project.map { ProjectDraft(project: $0) } ?? ProjectDraft(customerID: customerID)
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    var body: some View {
        EditorSheet(title: project == nil ? "Add project" : "Edit project", hasChanges: draft != original, onSave: save) {
            CardView {
                InputField(label: "Project name", text: $draft.name, error: errors[.name], identifier: "project.name")
                CustomerPicker(customerID: $draft.customerID)
                Toggle("Due date", isOn: $draft.hasDueDate.animation())
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                if draft.hasDueDate {
                    DatePicker("Due", selection: $draft.dueDate, displayedComponents: .date)
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
                InputField(label: "Description (optional)", text: $draft.details, isMultiline: true, identifier: "project.details")
                InputField(label: "Notes (optional)", text: $draft.notes, isMultiline: true, identifier: "project.notes")
            }
        }
    }

    private func save() throws -> Bool {
        switch draft.validated() {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            let customer = customers.first { $0.id == draft.customerID }
            try ProductionService(context: context).save(values, customer: customer, to: project)
            return true
        }
    }
}

struct PartEditor: View {
    @Environment(\.modelContext) private var context
    let project: Project
    let part: ProjectPart?
    @State private var draft: PartDraft
    @State private var original: PartDraft
    @State private var errors: [PartDraft.Field: String] = [:]

    init(project: Project, part: ProjectPart?) {
        self.project = project
        self.part = part
        let start = part.map { PartDraft(part: $0) } ?? PartDraft()
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    var body: some View {
        EditorSheet(title: part == nil ? "Add part" : "Edit part", hasChanges: draft != original, onSave: save) {
            CardView {
                InputField(label: "Part name", text: $draft.name, error: errors[.name], identifier: "part.name")
                InputField(label: "Pieces needed", text: $draft.quantity, unit: "pieces", error: errors[.quantity], keyboard: .numberPad, identifier: "part.quantity")
                InputField(label: "Notes (optional)", text: $draft.notes, isMultiline: true, identifier: "part.notes")
            }
        }
    }

    private func save() throws -> Bool {
        switch draft.validated() {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            try ProductionService(context: context).save(values, to: part, in: project)
            return true
        }
    }
}
