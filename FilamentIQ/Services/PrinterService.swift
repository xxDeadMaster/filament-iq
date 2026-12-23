import FilamentIQCore
import Foundation
import SwiftData

@MainActor
struct PrinterService {
    let context: ModelContext

    @discardableResult
    func save(_ values: PrinterDraft.Values, to existing: Printer?, currencyCode: String) throws -> Printer {
        let printer = existing ?? Printer(name: values.name, technology: values.technology)
        if existing == nil {
            context.insert(printer)
            printer.currencyCode = currencyCode
        }
        printer.name = values.name
        printer.manufacturer = values.manufacturer
        printer.modelName = values.modelName
        printer.technology = values.technology
        printer.purchasePriceMinor = values.priceMinor
        printer.purchaseDate = values.purchaseDate
        printer.powerWatts = values.powerWatts
        printer.startingHoursMicros = values.startingHoursMicros
        printer.hourlyRateMicros = values.hourlyRateMicros
        printer.rateIncludesMaintenance = values.rateIncludesMaintenance
        printer.lifespanHours = values.lifespanHours
        printer.salvageValueMinor = values.salvageMinor
        printer.notes = values.notes
        printer.photo = values.photo
        printer.updatedAt = .now
        context.log(existing == nil ? .recordAdded : .recordUpdated,
                    "\(printer.name) \(existing == nil ? "added" : "updated")", printer.id)
        try context.saveOrUndo()
        return printer
    }

    func setArchived(_ archived: Bool, _ printer: Printer) throws {
        printer.isArchived = archived
        printer.updatedAt = .now
        context.log(archived ? .recordArchived : .recordUpdated,
                    "\(printer.name) \(archived ? "archived" : "restored")", printer.id)
        try context.saveOrUndo()
    }

    func delete(_ printer: Printer) throws {
        guard printer.canBeDeleted else { throw ServiceError.hasHistory(printer.name) }
        context.log(.recordDeleted, "\(printer.name) deleted", nil)
        context.delete(printer)
        try context.saveOrUndo()
    }

    func save(_ values: MaintenanceDraft.Values, to existing: PrinterMaintenance?, printer: Printer) throws {
        let record = existing ?? PrinterMaintenance(
            title: values.title, costMinor: values.costMinor, currencyCode: printer.currencyCode
        )
        if existing == nil { context.insert(record) }
        record.printer = printer
        record.title = values.title
        record.date = values.date
        record.costMinor = values.costMinor
        record.printerHoursMicros = values.hoursMicros
        record.nextDueDate = values.nextDueDate
        record.nextDueHoursMicros = values.nextDueHoursMicros
        record.notes = values.notes
        if existing == nil { context.log(.recordAdded, "\(values.title) on \(printer.name)", printer.id) }
        try context.saveOrUndo()
    }

    func delete(_ record: PrinterMaintenance) throws {
        context.delete(record)
        try context.saveOrUndo()
    }
}

enum MaintenanceStatus: Int, Comparable {
    case overdue, dueSoon, scheduled

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Printer {
    /// Starting hours plus every recorded print run.
    var totalHoursMicros: Int { startingHoursMicros + runs.reduce(0) { $0 + $1.actualHoursMicros } }

    var canBeDeleted: Bool { jobs.isEmpty && runs.isEmpty && maintenance.isEmpty }

    var makeAndModel: String { [manufacturer, modelName].filter { !$0.isEmpty }.joined(separator: " ") }

    var maintenanceTotalMinor: Int { maintenance.reduce(0) { $0 + $1.costMinor } }

    var cost: PrinterCost {
        func amount(_ minor: Int) -> Decimal { Money(minorUnits: minor, currencyCode: currencyCode).amount }
        return PrinterCost(
            purchasePrice: amount(purchasePriceMinor), salvageValue: amount(salvageValueMinor),
            lifespanHours: lifespanHours, maintenanceTotal: amount(maintenanceTotalMinor),
            hoursOnPrinter: Micros.decimal(totalHoursMicros)
        )
    }

    /// Upcoming work. Doing a task again replaces its earlier reminder.
    func upcomingMaintenance(now: Date = .now) -> [(record: PrinterMaintenance, status: MaintenanceStatus)] {
        var latest: [String: PrinterMaintenance] = [:]
        for record in maintenance {
            let key = record.title.lowercased()
            if let known = latest[key], known.date >= record.date { continue }
            latest[key] = record
        }
        return latest.values
            .compactMap { record in record.status(printerHours: totalHoursMicros, now: now).map { (record: record, status: $0) } }
            .sorted { ($0.status, $0.record.title) < ($1.status, $1.record.title) }
    }
}

extension PrinterMaintenance {
    /// Nil when no next service was set.
    func status(printerHours: Int, now: Date) -> MaintenanceStatus? {
        var found: [MaintenanceStatus] = []
        if let nextDueDate {
            let today = Calendar.current.startOfDay(for: now)
            let soon = Calendar.current.date(byAdding: .day, value: 7, to: today) ?? today
            found.append(nextDueDate < today ? .overdue : nextDueDate <= soon ? .dueSoon : .scheduled)
        }
        if let nextDueHoursMicros {
            let left = nextDueHoursMicros - printerHours
            found.append(left <= 0 ? .overdue : left <= 20 * Micros.perUnit ? .dueSoon : .scheduled)
        }
        return found.min()
    }
}
