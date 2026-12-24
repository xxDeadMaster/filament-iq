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
    let spentThisMonthMinor: Int
    /// Payments received this month, before tax.
    let revenueThisMonthMinor: Int
    /// Cost of prints finished this month, including failed ones.
    let productionThisMonthMinor: Int
    /// Expenses this month that job costs do not already include.
    let overheadThisMonthMinor: Int
    let activeProjects: [Project]
    let activeJobCount: Int
    let openQuotes: [Quote]
    let openQuotesMinor: Int
    let lowStock: [Material]
    let maintenanceDue: [(printer: Printer, record: PrinterMaintenance, status: MaintenanceStatus)]
    var profitThisMonthMinor: Int { revenueThisMonthMinor - productionThisMonthMinor - overheadThisMonthMinor }

    /// True when some records use another currency and were left out of the totals.
    let leavesOutOtherCurrencies: Bool

    init(
        materials: [Material], printers: [Printer], expenses: [Expense],
        projects: [Project] = [], quotes: [Quote] = [], runs: [PrintRun] = [], revenue: [RevenueRecord] = [],
        currencyCode: String, now: Date = .now, calendar: Calendar = .current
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

        // Archived records still count here: the money was spent.
        var spent = 0
        func isThisMonth(_ date: Date) -> Bool { calendar.isDate(date, equalTo: now, toGranularity: .month) }
        for purchase in materials.flatMap(\.purchases) where isThisMonth(purchase.purchaseDate) {
            spent += inCurrency(purchase.priceMinor, purchase.currencyCode)
        }
        for record in printers.flatMap(\.maintenance) where isThisMonth(record.date) {
            spent += inCurrency(record.costMinor, record.currencyCode)
        }
        var overhead = 0
        for expense in expenses where isThisMonth(expense.date) {
            let amount = inCurrency(expense.amountMinor, expense.currencyCode)
            spent += amount
            if !expense.isCoveredByJobCosts { overhead += amount }
        }
        overheadThisMonthMinor = overhead
        revenueThisMonthMinor = revenue.filter { isThisMonth($0.receivedAt) }
            .reduce(0) { $0 + inCurrency($1.amountBeforeTaxMinor, $1.currencyCode) }
        productionThisMonthMinor = runs.filter { isThisMonth($0.finishedAt) }
            .reduce(0) { $0 + inCurrency($1.actualCostMinor, $1.currencyCode) }

        let running = projects.filter(\.isActive).sorted {
            ($0.dueDate ?? .distantFuture, $0.name) < ($1.dueDate ?? .distantFuture, $1.name)
        }
        activeProjects = running
        activeJobCount = running.flatMap(\.jobs).filter { $0.status == .queued || $0.status == .printing }.count
        let open = quotes.filter { $0.displayStatus(now: now) == .sent }
        openQuotes = open
        openQuotesMinor = open.reduce(0) { $0 + inCurrency($1.totals.totalMinor, $1.currencyCode) }
        spentThisMonthMinor = spent

        lowStock = stocked.filter(\.isLowOnStock).sorted { $0.displayName < $1.displayName }
        maintenanceDue = active
            .flatMap { printer in
                printer.upcomingMaintenance(now: now).map { (printer: printer, record: $0.record, status: $0.status) }
            }
            .filter { $0.status != .scheduled }
            .sorted { ($0.status, $0.printer.name) < ($1.status, $1.printer.name) }
        leavesOutOtherCurrencies = skipped
    }
}
