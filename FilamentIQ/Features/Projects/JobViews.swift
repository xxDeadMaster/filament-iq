import FilamentIQCore
import SwiftData
import SwiftUI

struct JobDetailView: View {
    private enum Sheet: String, Identifiable {
        case edit, record
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.business) private var business
    let job: PrintJob
    @State private var sheet: Sheet?
    @State private var toDelete: PrintJob?
    @State private var runToUndo: PrintRun?
    @State private var failure: String?

    private var service: ProductionService { ProductionService(context: context) }

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if job.modelContext != nil && !job.isDeleted { content }
        }
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert("That did not work", message: $failure)
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                CardView {
                    TileGrid {
                        MetricTile(label: "Printed", value: "\(job.goodPieces) of \(job.plannedQuantity)")
                            .accessibilityIdentifier("job.progress")
                        MetricTile(label: "Status", value: job.status.label)
                    }
                    DetailRow(label: "Printer", value: job.printer?.name ?? "Not chosen")
                    DetailRow(label: "Notes", value: job.notes)
                    Button("Record a print") { sheet = .record }
                        .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("job.record")
                }
                comparisonCard
                runsCard
            }
            .padding(Spacing.l)
        }
        .navigationTitle(job.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Actions", systemImage: "ellipsis.circle") {
                    Button("Edit print job", systemImage: "pencil") { sheet = .edit }
                    Button(job.status == .cancelled ? "Restore" : "Cancel job", systemImage: job.status == .cancelled ? "arrow.uturn.backward" : "xmark.circle") {
                        attempt { try service.setCancelled(job.status != .cancelled, job) }
                    }
                    if job.runs.isEmpty {
                        Button("Delete", systemImage: "trash", role: .destructive) { toDelete = job }
                    }
                }
                .accessibilityIdentifier("job.actions")
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: if let part = job.part { JobEditor(part: part, job: job) }
            case .record: RunEditor(job: job)
            }
        }
        .confirmRemoval("Delete \(job.name)?", of: $toDelete) { job in attempt { try service.delete(job); dismiss() } }
        .confirmRemoval(
            "Remove this print?", of: $runToUndo, button: "Remove and restore stock",
            message: "Its cost and hours are removed and its material goes back into stock."
        ) { run in attempt { try service.undo(run) } }
    }

    private var comparisonCard: some View {
        let actual = job.runs.filter { $0.currencyCode == job.currencyCode }.reduce(0) { $0 + $1.actualCostMinor }
        return CardView {
            SectionTitle(text: "Plan and reality")
            ComparisonHeader()
            ComparisonRow(label: "Cost", planned: money(job.estimatedCostMinor), actual: money(actual))
            ComparisonRow(
                label: "Print time", planned: DisplayFormat.hours(micros: job.estimatedHoursMicros),
                actual: DisplayFormat.hours(micros: job.actualHoursMicros)
            )
            ForEach(job.materialComparison, id: \.material.id) { row in
                ComparisonRow(
                    label: "\(row.material.displayName), \(row.material.colorName)",
                    planned: DisplayFormat.quantity(micros: row.plannedMicros, row.material.technology, business.measurement),
                    actual: DisplayFormat.quantity(micros: row.actualMicros, row.material.technology, business.measurement)
                )
            }
        }
    }

    @ViewBuilder
    private var runsCard: some View {
        if !job.runs.isEmpty {
            CardView {
                SectionTitle(text: "Recorded prints")
                ForEach(job.runs.sorted { $0.finishedAt > $1.finishedAt }) { run in
                    HStack(alignment: .top, spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            StatusBadge(
                                text: (run.isReprint ? "Reprint, " : "") + (run.outcome == .succeeded ? "\(run.goodPieces) good" : run.outcome.label.lowercased()),
                                tone: run.outcome == .succeeded ? .good : .critical
                            )
                            Text([
                                DisplayFormat.date(run.finishedAt), DisplayFormat.hours(micros: run.actualHoursMicros),
                                run.printer?.name ?? "", run.notes
                            ].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        Spacer(minLength: Spacing.s)
                        Text(DisplayFormat.money(minor: run.actualCostMinor, currencyCode: run.currencyCode))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.textPrimary)
                        Button("Remove this print", systemImage: "arrow.uturn.backward") { runToUndo = run }
                            .buttonStyle(IconButtonStyle())
                    }
                    Divider().overlay(Palette.border)
                }
            }
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: job.currencyCode) }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}

/// Rows of material and amount, shared by plans and recorded prints.
private struct MaterialAmountFields: View {
    @Environment(\.business) private var business
    @Query private var materials: [Material]
    @Binding var rows: [MaterialAmountRow]
    let choosesSpool: Bool
    let materialError: (UUID) -> String?
    let amountError: (UUID) -> String?
    let identifier: String

    var body: some View {
        ForEach($rows) { $row in
            let index = rows.firstIndex { $0.id == row.id } ?? 0
            let material = materials.first { $0.id == row.materialID }
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack {
                    Picker("Material", selection: $row.materialID) {
                        Text("Choose material").tag(UUID?.none)
                        ForEach(choices(for: row)) { Text("\($0.displayName), \($0.colorName)").tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("\(identifier).material\(index)")
                    Spacer()
                    Button("Remove material", systemImage: "minus.circle", role: .destructive) { rows.removeAll { $0.id == row.id } }
                        .buttonStyle(IconButtonStyle())
                }
                if let error = materialError(row.id) {
                    Label(error, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(Palette.critical)
                }
                if choosesSpool, let material, material.openPurchases.count > 1 {
                    Picker("Take from", selection: $row.purchaseID) {
                        Text("Oldest first").tag(UUID?.none)
                        ForEach(material.openPurchases) { purchase in
                            Text([
                                "\(DisplayFormat.quantity(micros: purchase.remainingMicros, material.technology, business.measurement)) left",
                                DisplayFormat.date(purchase.purchaseDate), purchase.storageLocation
                            ].filter { !$0.isEmpty }.joined(separator: ", ")).tag(Optional(purchase.id))
                        }
                    }
                }
                InputField(
                    label: "Amount", text: $row.amount, unit: material?.technology == .resin ? "ml" : "g",
                    error: amountError(row.id), identifier: "\(identifier).amount\(index)"
                )
                if let material {
                    Text("\(DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement)) in stock")
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            .onChange(of: row.materialID) { row.purchaseID = nil }
        }
        Button("Add material") {
            // With a single material in stock there is nothing to choose.
            let active = materials.filter { !$0.isArchived }
            rows.append(MaterialAmountRow(materialID: active.count == 1 && rows.isEmpty ? active[0].id : nil))
        }
        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        .accessibilityIdentifier("\(identifier).addMaterial")
    }

    private func choices(for row: MaterialAmountRow) -> [Material] {
        materials.filter { !$0.isArchived || $0.id == row.materialID }.sorted { $0.displayName < $1.displayName }
    }
}

struct JobEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    @Query(sort: \Printer.name) private var printers: [Printer]
    @Query(sort: \Calculation.updatedAt, order: .reverse) private var calculations: [Calculation]
    let part: ProjectPart
    let job: PrintJob?
    @State private var draft: JobDraft
    @State private var original: JobDraft
    @State private var errors: [JobDraft.Field: String] = [:]

    init(part: ProjectPart, job: PrintJob?) {
        self.part = part
        self.job = job
        let start = job.map { JobDraft(job: $0) } ?? JobDraft(part: part)
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var currency: String { job?.currencyCode ?? business.currencyCode }

    var body: some View {
        EditorSheet(title: job == nil ? "Add print job" : "Edit print job", hasChanges: draft != original, onSave: save) {
            CardView {
                if !calculations.isEmpty {
                    Menu {
                        ForEach(calculations.prefix(30)) { calculation in
                            Button(calculation.name) {
                                if let source = calculation.jobSource {
                                    draft.fill(from: source, name: calculation.name, currencyCode: currency)
                                }
                            }
                        }
                    } label: {
                        Label("Fill in from a calculation", systemImage: "function")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("job.fromCalculation")
                }
                SlicedFileButton { name, file in file.apply(to: &draft, name: name) }
                InputField(label: "Name", text: $draft.name, error: errors[.name], identifier: "job.name")
                InputField(label: "Pieces to print", text: $draft.quantity, unit: "pieces", error: errors[.quantity], keyboard: .numberPad, identifier: "job.quantity")
                FormRow(label: "Printer") {
                    Picker("Printer", selection: $draft.printerID) {
                        Text("Not chosen").tag(UUID?.none)
                        ForEach(printers.filter { !$0.isArchived || $0.id == draft.printerID }) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
            }
            CardView {
                SectionTitle(text: "Estimate for all pieces")
                InputField(label: "Print time", text: $draft.hours, unit: "h", error: errors[.hours], identifier: "job.hours")
                InputField(label: "Production cost", text: $draft.cost, unit: currency, error: errors[.cost], identifier: "job.cost")
            }
            CardView {
                SectionTitle(text: "Planned material")
                MaterialAmountFields(
                    rows: $draft.materials, choosesSpool: false, materialError: { errors[.material($0)] },
                    amountError: { errors[.amount($0)] }, identifier: "job"
                )
                Text("Planning does not change your stock. Recording a print does.").font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            CardView {
                InputField(label: "Notes (optional)", text: $draft.notes, isMultiline: true, identifier: "job.notes")
            }
        }
    }

    private func save() throws -> Bool {
        switch draft.validated(currencyCode: currency) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            try ProductionService(context: context).save(values, to: job, in: part, currencyCode: currency)
            return true
        }
    }
}

struct RunEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    @Query(sort: \Printer.name) private var printers: [Printer]
    let job: PrintJob
    @State private var draft: RunDraft
    @State private var original: RunDraft
    @State private var errors: [RunDraft.Field: String] = [:]

    private let onSaved: () -> Void

    init(job: PrintJob, printer: Printer? = nil, status: PrinterStatus? = nil, onSaved: @escaping () -> Void = {}) {
        self.job = job
        self.onSaved = onSaved
        var start = RunDraft(job: job)
        if let printer, let status { start.fill(from: status, on: printer) }
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var service: ProductionService { ProductionService(context: context) }

    var body: some View {
        EditorSheet(title: "Record a print", hasChanges: draft != original, onSave: save) {
            CardView {
                Picker("Result", selection: $draft.outcome) {
                    Text("Printed").tag(PrintOutcome.succeeded)
                    Text("Failed").tag(PrintOutcome.failed)
                    Text("Stopped").tag(PrintOutcome.cancelled)
                }
                .pickerStyle(.segmented)
                if draft.outcome == .succeeded {
                    InputField(label: "Good pieces", text: $draft.pieces, unit: "pieces", error: errors[.pieces], keyboard: .numberPad, identifier: "run.pieces")
                } else {
                    Text("Enter the time and material this attempt really used.").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
                Toggle("This is a reprint", isOn: $draft.isReprint).font(.subheadline).foregroundStyle(Palette.textSecondary).coloredControls()
                DatePicker("Finished", selection: $draft.date, in: ...Date.now).font(.subheadline).foregroundStyle(Palette.textSecondary).coloredControls()
            }
            CardView {
                SectionTitle(text: "Printer and time")
                FormRow(label: "Printer") {
                    Picker("Printer", selection: $draft.printerID) {
                        Text("Not chosen").tag(UUID?.none)
                        ForEach(printers.filter { !$0.isArchived || $0.id == draft.printerID }) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
                InputField(label: "Print time", text: $draft.hours, unit: "h", error: errors[.hours], identifier: "run.hours")
                InputField(label: "Your hands-on time", text: $draft.laborHours, unit: "h", error: errors[.labor], identifier: "run.labor")
                InputField(label: "Other costs", text: $draft.otherCosts, unit: business.currencyCode, error: errors[.other], identifier: "run.other")
            }
            CardView {
                SectionTitle(text: "Material used")
                MaterialAmountFields(
                    rows: $draft.uses, choosesSpool: true, materialError: { errors[.material($0)] },
                    amountError: { errors[.amount($0)] }, identifier: "run"
                )
                Text("Saving takes this out of your stock.").font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            costCard
            CardView {
                InputField(label: "Notes (optional)", text: $draft.notes, isMultiline: true, identifier: "run.notes")
            }
        }
    }

    @ViewBuilder
    private var costCard: some View {
        if case .success(let values) = draft.validated(currencyCode: business.currencyCode) {
            CardView {
                SectionTitle(text: "Cost of this print")
                switch Result(catching: { try service.plan(values, business: business) }) {
                case .success(let plan):
                    DetailRow(label: "Material", value: money(plan.materialMinor))
                    DetailRow(label: "Electricity and printer", value: money(plan.machineMinor))
                    DetailRow(label: "Labor and other", value: money(plan.laborAndOtherMinor))
                    HStack {
                        Text("Total")
                        Spacer()
                        Text(money(plan.totalMinor)).monospacedDigit().accessibilityIdentifier("run.total")
                    }
                    .font(.headline).foregroundStyle(Palette.textPrimary)
                    if plan.leavesOutOtherCurrencies {
                        Text("Material bought in another currency is not included.").font(.footnote).foregroundStyle(Palette.warning)
                    }
                case .failure(let error):
                    Label(stockMessage(error), systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(Palette.warning)
                }
            }
        }
    }

    private func stockMessage(_ error: Error) -> String {
        error as? ServiceError == .notEnoughStock
            ? "You do not have that much material in stock. Check the amount, choose another spool, or add stock first."
            : "These numbers are too large. Check for an extra digit."
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }

    private func save() throws -> Bool {
        switch draft.validated(currencyCode: business.currencyCode) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            errors = [:]
            try service.record(values, for: job, business: business)
            onSaved()
            return true
        }
    }
}
