import FilamentIQCore
import Foundation

/// Every dashboard number, worked out from stored records.
@MainActor
struct DashboardSummary {
    struct TypeValue: Identifiable, Equatable {
        let name: String
        let valueMinor: Int
        var id: String { name }
    }

    let printerCount: Int
    let filamentMicros: Int
    let resinMicros: Int
    let inventoryValueMinor: Int
    let valueByType: [TypeValue]
    let activeProjects: [Project]
    let activeJobCount: Int
    let openQuotes: [Quote]
    let openQuotesMinor: Int
    let lowStock: [Material]
    let maintenanceDue: [(printer: Printer, record: PrinterMaintenance, status: MaintenanceStatus)]
    /// Materials with too little left for the jobs already planned.
    let shortForJobs: [Material]
    /// Not low yet, but gone within ten days at the recent pace.
    let runningOut: [(material: Material, days: Int)]

    /// True when some records use another currency and were left out of the totals.
    let leavesOutOtherCurrencies: Bool

    init(
        materials: [Material], printers: [Printer], projects: [Project] = [], quotes: [Quote] = [],
        currencyCode: String, now: Date = .now
    ) {
        let stocked = materials.filter { !$0.isArchived }
        let active = printers.filter { !$0.isArchived }
        printerCount = active.count
        filamentMicros = stocked.filter { $0.technology == .fdm }.reduce(0) { $0 + $1.remainingMicros }
        resinMicros = stocked.filter { $0.technology == .resin }.reduce(0) { $0 + $1.remainingMicros }

        var skipped = false
        func inCurrency(_ minor: Int, _ code: String) -> Int {
            if code == currencyCode { return minor }
            if minor != 0 { skipped = true }
            return 0
        }

        var byType: [String: Int] = [:]
        for material in stocked {
            for purchase in material.purchases {
                byType[material.typeName, default: 0] += inCurrency(purchase.remainingValueMinor, purchase.currencyCode)
            }
        }
        valueByType = byType.filter { $0.value > 0 }
            .map { TypeValue(name: $0.key, valueMinor: $0.value) }
            .sorted { ($1.valueMinor, $0.name) < ($0.valueMinor, $1.name) }
        inventoryValueMinor = byType.values.reduce(0, +)

        let running = projects.filter(\.isActive).sorted {
            ($0.dueDate ?? .distantFuture, $0.name) < ($1.dueDate ?? .distantFuture, $1.name)
        }
        activeProjects = running
        activeJobCount = running.flatMap(\.jobs).filter { $0.status == .queued || $0.status == .printing }.count
        let open = quotes.filter { $0.displayStatus(now: now) == .sent }
        openQuotes = open
        openQuotesMinor = open.reduce(0) { $0 + inCurrency($1.totals.totalMinor, $1.currencyCode) }

        let short = stocked.filter { $0.shortfallMicros > 0 }.sorted { $0.displayName < $1.displayName }
        shortForJobs = short
        // Each material is listed once, with its most serious problem.
        lowStock = stocked.filter { material in material.isLowOnStock && !short.contains { $0.id == material.id } }
            .sorted { $0.displayName < $1.displayName }
        runningOut = stocked.compactMap { material in
            guard material.shortfallMicros == 0, !material.isLowOnStock, let days = material.daysLeft(now: now), days <= 10 else { return nil }
            return (material: material, days: days)
        }
        .sorted { $0.days < $1.days }
        maintenanceDue = active
            .flatMap { printer in
                printer.upcomingMaintenance(now: now).map { (printer: printer, record: $0.record, status: $0.status) }
            }
            .filter { $0.status != .scheduled }
            .sorted { ($0.status, $0.printer.name) < ($1.status, $1.printer.name) }
        leavesOutOtherCurrencies = skipped
    }
}
