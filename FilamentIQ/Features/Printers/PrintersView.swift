import FilamentIQCore
import SwiftData
import SwiftUI

struct PrintersView: View {
    @Query(sort: \Printer.name) private var printers: [Printer]
    @State private var search = ""
    @State private var showsArchived = false
    @State private var isAdding = false
    @State private var isConnecting = false
    @Environment(PrinterMonitor.self) private var monitor

    var body: some View {
        ScreenBackground {
            ScrollView {
                LazyVStack(spacing: Spacing.m) {
                    if printers.isEmpty {
                        CardView {
                            EmptyStateView(
                                symbol: "printer", title: "No printers yet",
                                message: "Connect a printer over Wi-Fi to see what it prints and how long it takes, or add one by hand.",
                                actionTitle: "Connect a printer", action: { isConnecting = true }
                            )
                        }
                    } else if shown.isEmpty {
                        Text(search.isEmpty ? "Nothing in this list." : "No printers match \u{201C}\(search)\u{201D}.")
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.vertical, Spacing.xxl)
                    }
                    ForEach(shown) { printer in
                        NavigationLink(value: printer) { row(printer) }.buttonStyle(PressableStyle())
                    }
                    if printers.contains(where: \.isArchived) {
                        Button(showsArchived ? "Show active printers" : "Show archived printers") { showsArchived.toggle() }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Printers")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, make or model")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Add printer", systemImage: "plus") {
                    Button("Connect over Wi-Fi", systemImage: "wifi") { isConnecting = true }.accessibilityIdentifier("printers.connect")
                    Button("Add by hand", systemImage: "square.and.pencil") { isAdding = true }.accessibilityIdentifier("printers.byHand")
                }
                .accessibilityIdentifier("printers.add")
            }
        }
        .sheet(isPresented: $isAdding) { PrinterEditor(printer: nil) }
        .sheet(isPresented: $isConnecting) { ConnectPrinterView(printer: nil) }
    }

    private var shown: [Printer] {
        let words = search.lowercased().split(separator: " ")
        return printers.filter { printer in
            let text = "\(printer.name) \(printer.makeAndModel)".lowercased()
            return printer.isArchived == showsArchived && words.allSatisfy { text.contains($0) }
        }
    }

    private func row(_ printer: Printer) -> some View {
        CardView {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(printer.name).font(.headline).foregroundStyle(Palette.textPrimary)
                    Text([printer.technology.label, printer.makeAndModel].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    if let next = printer.upcomingMaintenance().first, next.status != .scheduled {
                        MaintenanceBadge(status: next.status)
                    }
                }
                Spacer(minLength: Spacing.s)
                Text(DisplayFormat.hours(micros: printer.totalHoursMicros))
                    .font(.headline.monospacedDigit()).foregroundStyle(Palette.textPrimary)
            }
            if let live = monitor.live[printer.id] { LivePrinterLines(live: live) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct MaintenanceBadge: View {
    let status: MaintenanceStatus

    var body: some View {
        switch status {
        case .overdue: StatusBadge(text: "Maintenance overdue", tone: .critical)
        case .dueSoon: StatusBadge(text: "Maintenance due soon", tone: .warning)
        case .scheduled: StatusBadge(text: "Scheduled", tone: .good)
        }
    }
}

extension PrintTechnology {
    var label: String { self == .fdm ? "FDM" : "Resin" }
}

struct PrinterDetailView: View {
    @Environment(PrinterMonitor.self) private var monitor
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let printer: Printer
    @State private var isEditing = false
    @State private var isAddingMaintenance = false
    @State private var recordToEdit: PrinterMaintenance?
    @State private var recordToDelete: PrinterMaintenance?
    @State private var confirmsDelete = false
    @State private var failure: String?

    private var service: PrinterService { PrinterService(context: context) }

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if printer.modelContext != nil && !printer.isDeleted { content }
        }
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert("That did not work", message: $failure)
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                if !printer.isArchived { LivePrinterCard(printer: printer) }
                overviewCard
                maintenanceCard
                runsCard
                factsCard
            }
            .padding(Spacing.l)
        }
        .navigationTitle(printer.name)
        .toolbar { ToolbarItem(placement: .primaryAction) { actionsMenu } }
        .sheet(isPresented: $isEditing) { PrinterEditor(printer: printer) }
        .sheet(isPresented: $isAddingMaintenance) { MaintenanceEditor(printer: printer, record: nil) }
        .sheet(item: $recordToEdit) { MaintenanceEditor(printer: printer, record: $0) }
        .confirmationDialog("Delete \(printer.name)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete printer", role: .destructive) { attempt {
                    let id = printer.id
                    try service.delete(printer)
                    monitor.disconnect(id)
                    monitor.cancelTimer(id)
                    dismiss()
                } }
        } message: {
            Text("This cannot be undone.")
        }
        .confirmationDialog(
            "Delete this maintenance record?",
            isPresented: Binding(get: { recordToDelete != nil }, set: { if !$0 { recordToDelete = nil } }),
            titleVisibility: .visible, presenting: recordToDelete
        ) { record in
            Button("Delete record", role: .destructive) { attempt { try service.delete(record) } }
        } message: { _ in
            Text("Its cost is also removed from your totals. This cannot be undone.")
        }
    }

    private var actionsMenu: some View {
        Menu("Actions", systemImage: "ellipsis.circle") {
            Button("Edit printer", systemImage: "pencil") { isEditing = true }
            if printer.isArchived {
                Button("Restore", systemImage: "arrow.uturn.backward") { attempt { try service.setArchived(false, printer) } }
            } else {
                Button("Archive", systemImage: "archivebox") { attempt { try service.setArchived(true, printer) } }
            }
            if printer.canBeDeleted {
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            }
        }
        .accessibilityIdentifier("printer.actions")
    }

    private var overviewCard: some View {
        CardView {
            if printer.isArchived { StatusBadge(text: "Archived", tone: .warning) }
            if let photo = printer.photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200)
                    .clipShape(.rect(cornerRadius: Radius.control))
                    .accessibilityLabel("Photo of \(printer.name)")
            }
            TileGrid {
                MetricTile(label: "Hours", value: DisplayFormat.hours(micros: printer.totalHoursMicros))
                MetricTile(
                    label: "Hourly rate",
                    value: printer.hourlyRateMicros == 0 ? "Not set"
                        : DisplayFormat.rate(micros: printer.hourlyRateMicros, currencyCode: printer.currencyCode),
                    unit: printer.rateIncludesMaintenance ? "includes maintenance" : "without maintenance"
                )
            }
        }
    }

    private var maintenanceCard: some View {
        CardView {
            SectionTitle(text: "Maintenance")
            if printer.maintenance.isEmpty {
                Text("No maintenance recorded.").foregroundStyle(Palette.textSecondary)
            }
            ForEach(printer.upcomingMaintenance(), id: \.record.id) { item in
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    MaintenanceBadge(status: item.status)
                    Text("\(item.record.title): \(dueText(item.record))")
                        .font(.subheadline).foregroundStyle(Palette.textPrimary)
                }
            }
            ForEach(printer.maintenance.sorted { $0.date > $1.date }) { record in
                Divider().overlay(Palette.border)
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(record.title).foregroundStyle(Palette.textPrimary)
                        Text([
                            DisplayFormat.date(record.date), DisplayFormat.hours(micros: record.printerHoursMicros), record.notes
                        ].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer(minLength: Spacing.s)
                    Text(DisplayFormat.money(minor: record.costMinor, currencyCode: record.currencyCode))
                        .monospacedDigit().foregroundStyle(Palette.textPrimary)
                    Menu {
                        Button("Edit", systemImage: "pencil") { recordToEdit = record }
                        Button("Delete", systemImage: "trash", role: .destructive) { recordToDelete = record }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(.rect)
                    }
                    .accessibilityLabel("Actions for \(record.title)")
                }
                .font(.subheadline)
            }
            Button("Record maintenance") { isAddingMaintenance = true }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("printer.addMaintenance")
        }
    }

    @ViewBuilder
    private var runsCard: some View {
        let runs = printer.runs.sorted { $0.finishedAt > $1.finishedAt }
        if !runs.isEmpty {
            CardView {
                SectionTitle(text: "Recent prints")
                ForEach(runs.prefix(10)) { run in
                    DetailRow(
                        label: run.job?.name ?? "Print",
                        value: "\(run.outcome.label) · \(DisplayFormat.hours(micros: run.actualHoursMicros)) · \(DisplayFormat.date(run.finishedAt))"
                    )
                }
                if runs.count > 10 {
                    Text("Showing the latest 10 of \(runs.count) prints.").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
        }
    }

    private var factsCard: some View {
        CardView {
            SectionTitle(text: "Details")
            DetailRow(label: "Type", value: printer.technology.label)
            DetailRow(label: "Make and model", value: printer.makeAndModel)
            DetailRow(label: "Power", value: printer.powerWatts == 0 ? "Not set" : "\(printer.powerWatts) W")
            DetailRow(label: "Purchase price", value: printer.purchasePriceMinor == 0 ? "Not set" : money(printer.purchasePriceMinor))
            DetailRow(label: "Purchased", value: printer.purchaseDate.map(DisplayFormat.date) ?? "")
            DetailRow(label: "Expected life", value: printer.lifespanHours == 0 ? "Not set" : "\(printer.lifespanHours.formatted()) h")
            DetailRow(label: "Maintenance spending", value: money(printer.maintenanceTotalMinor))
            DetailRow(label: "Wear per hour", value: rate(printer.cost.depreciationPerHour))
            DetailRow(label: "Maintenance per hour", value: rate(printer.cost.maintenancePerHour))
            DetailRow(label: "Notes", value: printer.notes)
        }
    }

    private func dueText(_ record: PrinterMaintenance) -> String {
        var parts: [String] = []
        if let date = record.nextDueDate { parts.append("due \(DisplayFormat.date(date))") }
        if let hours = record.nextDueHoursMicros { parts.append("due at \(DisplayFormat.hours(micros: hours))") }
        return parts.joined(separator: " or ")
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: printer.currencyCode) }

    private func rate(_ value: Decimal?) -> String {
        guard let value, let micros = Micros.from(value) else { return "" }
        return DisplayFormat.rate(micros: micros, currencyCode: printer.currencyCode)
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }
}
