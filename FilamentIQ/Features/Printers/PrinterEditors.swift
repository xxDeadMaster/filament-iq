import FilamentIQCore
import SwiftData
import SwiftUI

struct PrinterEditor: View {
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    let printer: Printer?
    @State private var draft: PrinterDraft
    @State private var original: PrinterDraft
    @State private var hasLoadedDefaults = false
    @State private var errors: [PrinterDraft.Field: String] = [:]

    init(printer: Printer?) {
        self.printer = printer
        let start = printer.map { PrinterDraft(printer: $0) } ?? PrinterDraft()
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var currency: String { printer?.currencyCode ?? business.currencyCode }

    var body: some View {
        EditorSheet(title: printer == nil ? "Add printer" : "Edit printer", hasChanges: draft != original, onSave: save) {
            CardView {
                SectionTitle(text: "Printer")
                Picker("Type", selection: $draft.technology) {
                    Text("FDM").tag(PrintTechnology.fdm)
                    Text("Resin").tag(PrintTechnology.resin)
                }
                .pickerStyle(.segmented)
                InputField(label: "Name", text: $draft.name, error: errors[.name], capitalization: .words, identifier: "printer.name")
                InputField(label: "Manufacturer (optional)", text: $draft.manufacturer, capitalization: .words, identifier: "printer.make")
                InputField(label: "Model (optional)", text: $draft.modelName, capitalization: .words, identifier: "printer.model")
            }
            CardView {
                SectionTitle(text: "Running")
                InputField(label: "Power use while printing", text: $draft.watts, unit: "W", error: errors[.watts], keyboard: .numberPad, identifier: "printer.watts")
                InputField(label: "Hours already on it", text: $draft.startingHours, unit: "h", error: errors[.hours], identifier: "printer.hours")
                InputField(label: "Hourly rate", text: $draft.rate, unit: "\(currency) per hour", error: errors[.rate], identifier: "printer.rate")
                Toggle("Rate includes maintenance", isOn: $draft.rateIncludesMaintenance).coloredControls()
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                if let suggested {
                    Button("Use suggested rate of \(DisplayFormat.rate(micros: suggested, currencyCode: currency))") {
                        draft.rate = FormText.micros(suggested)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("printer.useSuggested")
                }
                Text("Leave electricity out of the rate, because it is added separately. Fill in price and expected life below to get a suggestion.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            CardView {
                SectionTitle(text: "Ownership")
                InputField(label: "Purchase price", text: $draft.price, unit: currency, error: errors[.price], identifier: "printer.price")
                InputField(label: "Expected life", text: $draft.lifespan, unit: "h", error: errors[.lifespan], keyboard: .numberPad, identifier: "printer.lifespan")
                InputField(label: "Resale value at the end", text: $draft.salvage, unit: currency, error: errors[.salvage], identifier: "printer.salvage")
                Toggle("Purchase date", isOn: $draft.hasPurchaseDate.animation()).coloredControls()
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
                if draft.hasPurchaseDate {
                    DatePicker("Purchased", selection: $draft.purchaseDate, in: ...Date.now, displayedComponents: .date).coloredControls()
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
            }
            CardView {
                SectionTitle(text: "Photo and notes")
                PhotoField(label: "Photo", data: $draft.photo)
                InputField(label: "Notes", text: $draft.notes, isMultiline: true, identifier: "printer.notes")
            }
        }
        .onAppear {
            guard printer == nil, !hasLoadedDefaults else { return }
            hasLoadedDefaults = true
            draft = PrinterDraft(defaultRateMicros: business.printerRateMicros)
            original = draft
        }
    }

    /// Worked out from what is typed right now, so it updates as the form is filled in.
    private var suggested: Int? {
        guard case .success(let values) = numbersOnly.validated(currencyCode: currency) else { return nil }
        func amount(_ minor: Int) -> Decimal { Money(minorUnits: minor, currencyCode: currency).amount }
        let runHours = (printer?.totalHoursMicros ?? 0) - (printer?.startingHoursMicros ?? 0)
        let rate = PrinterCost(
            purchasePrice: amount(values.priceMinor), salvageValue: amount(values.salvageMinor),
            lifespanHours: values.lifespanHours, maintenanceTotal: amount(printer?.maintenanceTotalMinor ?? 0),
            hoursOnPrinter: Micros.decimal(values.startingHoursMicros + runHours)
        ).suggestedRate(includingMaintenance: draft.rateIncludesMaintenance)
        guard let rate, let micros = Micros.from(rate), micros > 0, micros != values.hourlyRateMicros else { return nil }
        return micros
    }

    private var numbersOnly: PrinterDraft {
        var copy = draft
        copy.name = "Printer"
        return copy
    }

    private func save() throws -> Bool {
        switch draft.validated(currencyCode: currency) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            try PrinterService(context: context).save(values, to: printer, currencyCode: currency)
            return true
        }
    }
}

struct MaintenanceEditor: View {
    @Environment(\.modelContext) private var context
    let printer: Printer
    let record: PrinterMaintenance?
    @State private var draft: MaintenanceDraft
    @State private var original: MaintenanceDraft
    @State private var errors: [MaintenanceDraft.Field: String] = [:]

    init(printer: Printer, record: PrinterMaintenance?) {
        self.printer = printer
        self.record = record
        let start = record.map { MaintenanceDraft(record: $0) }
            ?? MaintenanceDraft(printerHoursMicros: printer.totalHoursMicros)
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    var body: some View {
        EditorSheet(title: record == nil ? "Record maintenance" : "Edit maintenance", hasChanges: draft != original, onSave: save) {
            CardView {
                SectionTitle(text: "Work done")
                InputField(label: "What was done", text: $draft.title, error: errors[.title], identifier: "maintenance.title")
                FormRow(label: "Date") {
                    DatePicker("Date", selection: $draft.date, in: ...Date.now, displayedComponents: .date).labelsHidden().coloredControls()
                }
                InputField(label: "Cost", text: $draft.cost, unit: printer.currencyCode, error: errors[.cost], identifier: "maintenance.cost")
                InputField(label: "Printer hours at the time", text: $draft.hours, unit: "h", error: errors[.hours], identifier: "maintenance.hours")
                InputField(label: "Notes", text: $draft.notes, isMultiline: true, identifier: "maintenance.notes")
            }
            CardView {
                SectionTitle(text: "Next time")
                Toggle("Due on a date", isOn: $draft.remindsByDate.animation()).coloredControls()
                if draft.remindsByDate {
                    DatePicker("Due date", selection: $draft.dueDate, displayedComponents: .date).coloredControls()
                }
                Toggle("Due after printing hours", isOn: $draft.remindsByHours.animation()).coloredControls()
                    .accessibilityIdentifier("maintenance.byHours")
                if draft.remindsByHours {
                    InputField(label: "Hours until due", text: $draft.hoursUntilDue, unit: "h", error: errors[.dueHours], identifier: "maintenance.dueHours")
                }
                Text("Due work shows on the dashboard and on the printer. Recording the same task again replaces its reminder.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            .font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
    }

    private func save() throws -> Bool {
        switch draft.validated(currencyCode: printer.currencyCode) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            try PrinterService(context: context).save(values, to: record, printer: printer)
            return true
        }
    }
}
