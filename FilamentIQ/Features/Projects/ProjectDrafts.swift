import FilamentIQCore
import Foundation

struct ProjectDraft: Equatable {
    enum Field: Hashable { case name }
    struct Values {
        var name, details, notes: String
        var dueDate: Date?
    }

    var name = ""
    var customerID: UUID?
    var details = ""
    var hasDueDate = false
    var dueDate = Calendar.current.startOfDay(for: .now)
    var notes = ""

    init(customerID: UUID? = nil) { self.customerID = customerID }

    init(project: Project) {
        name = project.name
        customerID = project.customer?.id
        details = project.details
        hasDueDate = project.dueDate != nil
        dueDate = project.dueDate ?? dueDate
        notes = project.notes
    }

    func validated() -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>()
        let values = Values(
            name: check.required(name, .name, "Enter a project name."), details: details.trimmed, notes: notes.trimmed,
            dueDate: hasDueDate ? Calendar.current.startOfDay(for: dueDate) : nil
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

struct PartDraft: Equatable {
    enum Field: Hashable { case name, quantity }
    struct Values {
        var name, notes: String
        var quantity: Int
    }

    var name = ""
    var quantity = "1"
    var notes = ""

    init() {}

    init(part: ProjectPart) {
        name = part.name
        quantity = String(part.quantity)
        notes = part.notes
    }

    func validated() -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>()
        let values = Values(
            name: check.required(name, .name, "Enter a part name."), notes: notes.trimmed,
            quantity: check.wholeNumber(quantity, .quantity, range: 1...1_000_000)
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

/// A material and an amount in grams or milliliters, used by plans and by recorded prints.
struct MaterialAmountRow: Equatable, Identifiable {
    var id = UUID()
    var materialID: UUID?
    /// Nil uses the oldest spools or bottles first.
    var purchaseID: UUID?
    var amount = ""
}

struct JobDraft: Equatable {
    enum Field: Hashable { case name, quantity, hours, cost, material(UUID), amount(UUID) }
    struct Values {
        var name, notes: String
        var quantity, hoursMicros, costMinor: Int
        var printerID: UUID?
        var materials: [(materialID: UUID, micros: Int)]
    }

    var name = ""
    var quantity = "1"
    var printerID: UUID?
    var hours = ""
    var cost = ""
    var notes = ""
    var materials: [MaterialAmountRow] = []

    init(part: ProjectPart) {
        name = part.name
        let planned = part.jobs.filter { $0.status != .cancelled }.reduce(0) { $0 + $1.plannedQuantity }
        quantity = String(max(part.quantity - planned, 1))
    }

    init(job: PrintJob, locale: Locale = .current) {
        name = job.name
        quantity = String(job.plannedQuantity)
        printerID = job.printer?.id
        hours = FormText.micros(job.estimatedHoursMicros, locale: locale)
        cost = FormText.money(job.estimatedCostMinor, currencyCode: job.currencyCode, locale: locale)
        notes = job.notes
        materials = job.sortedMaterials.map {
            MaterialAmountRow(materialID: $0.material?.id, amount: FormText.micros($0.plannedMicros, locale: locale))
        }
    }

    mutating func fill(from source: JobSource, name: String, currencyCode: String, locale: Locale = .current) {
        self.name = name
        quantity = String(source.quantity)
        printerID = source.printerID
        hours = FormText.micros(source.hoursMicros, locale: locale)
        if source.currencyCode == currencyCode {
            cost = FormText.money(source.costMinor, currencyCode: currencyCode, locale: locale)
        }
        materials = source.materials.map {
            MaterialAmountRow(materialID: $0.materialID, amount: FormText.micros($0.micros, locale: locale))
        }
    }

    /// What a printer said about a finished print replaces the plan where it is known.
    mutating func fill(from status: PrinterStatus, on printer: Printer, locale: Locale = .current) {
        printerID = printer.id
        if status.state == .failed { outcome = .failed }
        if let seconds = status.secondsPrinted, seconds > 0 {
            hours = DecimalInput.text(for: (Decimal(seconds) / 3600).rounded(toPlaces: 2), locale: locale)
        }
        if let grams = status.plannedGrams, outcome == .succeeded, uses.count == 1 { uses[0].amount = DecimalInput.text(for: grams, locale: locale) }
    }

    func validated(currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        var seen: Set<UUID> = []
        var planned: [(materialID: UUID, micros: Int)] = []
        for row in materials {
            let micros = check.micros(row.amount, .amount(row.id), maximum: 1_000_000, mustBePositive: true)
            guard let id = row.materialID else {
                check.fail(.material(row.id), "Choose a material, or remove this row.")
                continue
            }
            if !seen.insert(id).inserted { check.fail(.material(row.id), "This material is already listed.") }
            planned.append((id, micros))
        }
        let values = Values(
            name: check.required(name, .name, "Enter a name for this print job."), notes: notes.trimmed,
            quantity: check.wholeNumber(quantity, .quantity, range: 1...1_000_000),
            hoursMicros: check.micros(hours, .hours, maximum: 100_000),
            costMinor: check.money(cost, .cost, currencyCode: currencyCode),
            printerID: printerID, materials: planned
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

struct RunDraft: Equatable {
    enum Field: Hashable { case pieces, hours, labor, other, material(UUID), amount(UUID) }
    struct Values {
        var outcome: PrintOutcome
        var isReprint: Bool
        var goodPieces, hoursMicros, laborHoursMicros, otherMinor: Int
        var printerID: UUID?
        var date: Date
        var notes: String
        var uses: [(materialID: UUID, purchaseID: UUID?, micros: Int)]
    }

    var outcome = PrintOutcome.succeeded
    var isReprint = false
    var pieces = ""
    var hours = ""
    var laborHours = ""
    var otherCosts = ""
    var printerID: UUID?
    var date = Date.now
    var notes = ""
    var uses: [MaterialAmountRow] = []

    /// Starts from the plan, so a print that went as expected takes one tap to save.
    init(job: PrintJob, locale: Locale = .current) {
        pieces = String(max(job.plannedQuantity - job.goodPieces, 1))
        hours = FormText.micros(job.estimatedHoursMicros, locale: locale)
        printerID = job.printer?.id
        isReprint = job.runs.contains { $0.outcome != .succeeded }
        uses = job.sortedMaterials.map {
            MaterialAmountRow(materialID: $0.material?.id, amount: FormText.micros($0.plannedMicros, locale: locale))
        }
    }

    func validated(currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        var seen: Set<UUID> = []
        var used: [(materialID: UUID, purchaseID: UUID?, micros: Int)] = []
        for row in uses {
            let micros = check.micros(row.amount, .amount(row.id), maximum: 1_000_000)
            guard let id = row.materialID else {
                check.fail(.material(row.id), "Choose a material, or remove this row.")
                continue
            }
            if !seen.insert(id).inserted { check.fail(.material(row.id), "This material is already listed.") }
            if micros > 0 { used.append((id, row.purchaseID, micros)) }
        }
        let values = Values(
            outcome: outcome, isReprint: isReprint,
            goodPieces: outcome == .succeeded ? check.wholeNumber(pieces, .pieces, range: 1...1_000_000) : 0,
            hoursMicros: check.micros(hours, .hours, maximum: 100_000),
            laborHoursMicros: check.micros(laborHours, .labor, maximum: 100_000),
            otherMinor: check.money(otherCosts, .other, currencyCode: currencyCode),
            printerID: printerID, date: date, notes: notes.trimmed, uses: used
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}
