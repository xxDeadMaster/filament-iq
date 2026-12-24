import FilamentIQCore
import Foundation

enum ReportPeriod: String, CaseIterable {
    case week = "Week", month = "Month", year = "Year", custom = "Custom"

    /// The calendar period that contains a date. Custom ranges have no fixed period.
    func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .week: calendar.dateInterval(of: .weekOfYear, for: date)
        case .month: calendar.dateInterval(of: .month, for: date)
        case .year: calendar.dateInterval(of: .year, for: date)
        case .custom: nil
        }
    }

    func step(_ date: Date, by count: Int, calendar: Calendar = .current) -> Date {
        let component: Calendar.Component = switch self {
        case .week: .weekOfYear
        case .month, .custom: .month
        case .year: .year
        }
        return calendar.date(byAdding: component, value: count, to: date) ?? date
    }
}

/// Everything the reports need, read once from the database.
struct ReportRecords {
    var materials: [Material] = []
    var printers: [Printer] = []
    var projects: [Project] = []
    var quotes: [Quote] = []
    var runs: [PrintRun] = []
    var revenue: [RevenueRecord] = []
    var expenses: [Expense] = []
}

/// One report for one period. Only recorded transactions count; quotes appear separately as projections.
@MainActor
struct AnalyticsReport {
    struct Point: Identifiable, Equatable {
        let start: Date
        var revenueMinor = 0
        var costMinor = 0
        var id: Date { start }
        var profitMinor: Int { revenueMinor - costMinor }
    }

    struct NamedAmount: Identifiable, Equatable {
        let id: UUID
        let name: String
        let amountMinor: Int
    }

    struct MaterialUse: Identifiable, Equatable {
        let name: String
        let technology: PrintTechnology
        var amountMicros = 0
        var costMinor = 0
        var id: String { name }
    }

    struct PrinterUse: Identifiable, Equatable {
        let id: UUID
        let name: String
        var prints = 0
        var failed = 0
        var hoursMicros = 0
        var printCostMinor = 0
        var maintenanceMinor = 0
    }

    let interval: DateInterval
    /// The size of one step on the chart.
    let bucket: Calendar.Component
    let points: [Point]

    let revenueMinor: Int
    let taxCollectedMinor: Int
    let productionCostMinor: Int
    let otherExpensesMinor: Int
    let materialSpendingMinor: Int
    let failedCostMinor: Int
    let failedCount: Int
    let runCount: Int

    let materialUse: [MaterialUse]
    let printerUse: [PrinterUse]
    let projectProfit: [NamedAmount]
    let customerSpending: [NamedAmount]
    /// What the stock is worth now, not during the period.
    let inventoryValueMinor: Int
    /// Sent quotes that have not been answered. Not revenue.
    let openQuotesMinor: Int
    /// Accepted quotes that have not been paid yet, before tax. Not revenue.
    let unpaidAcceptedMinor: Int
    let leavesOutOtherCurrencies: Bool

    /// Revenue minus the cost of the prints made.
    var grossProfitMinor: Int { revenueMinor - productionCostMinor }
    var profitMinor: Int { grossProfitMinor - otherExpensesMinor }
    var margin: Decimal? { revenueMinor > 0 ? Decimal(profitMinor) / Decimal(revenueMinor) : nil }
    var hasActivity: Bool {
        revenueMinor != 0 || productionCostMinor != 0 || otherExpensesMinor != 0 || materialSpendingMinor != 0 || runCount > 0
    }

    init(_ records: ReportRecords, interval: DateInterval, currencyCode: String, now: Date = .now, calendar: Calendar = .current) {
        self.interval = interval
        var skipped = false
        func money(_ minor: Int, _ code: String) -> Int {
            if code == currencyCode { return minor }
            if minor != 0 { skipped = true }
            return 0
        }
        // The end of a period is the first moment of the next one, so it is left out.
        func inside(_ date: Date) -> Bool { date >= interval.start && date < interval.end }

        let days = interval.duration / 86_400
        let bucket: Calendar.Component = days <= 14 ? .day : days <= 100 ? .weekOfYear : .month
        self.bucket = bucket
        var starts: [Date] = []
        var cursor = interval.start
        while cursor < interval.end && starts.count < 1_000 {
            starts.append(cursor)
            let next = calendar.dateInterval(of: bucket, for: cursor)?.end ?? interval.end
            cursor = next > cursor ? next : interval.end
        }
        var buckets = starts.map { Point(start: $0) }
        func add(_ date: Date, _ change: (inout Point) -> Void) {
            guard let index = starts.lastIndex(where: { $0 <= date }) else { return }
            change(&buckets[index])
        }

        var customers: [UUID: (String, Int)] = [:]
        var income = 0, tax = 0
        for payment in records.revenue where inside(payment.receivedAt) {
            let amount = money(payment.amountBeforeTaxMinor, payment.currencyCode)
            income += amount
            tax += money(payment.taxMinor, payment.currencyCode)
            add(payment.receivedAt) { $0.revenueMinor += amount }
            if let customer = payment.customer, amount != 0 { customers[customer.id, default: (customer.name, 0)].1 += amount }
        }
        revenueMinor = income
        taxCollectedMinor = tax
        customerSpending = customers.map { NamedAmount(id: $0.key, name: $0.value.0, amountMinor: $0.value.1) }.byAmount()

        var printers: [UUID: PrinterUse] = [:]
        var uses: [String: MaterialUse] = [:]
        var production = 0, failed = 0, failures = 0, count = 0
        for run in records.runs where inside(run.finishedAt) {
            let cost = money(run.actualCostMinor, run.currencyCode)
            count += 1
            production += cost
            add(run.finishedAt) { $0.costMinor += cost }
            if run.outcome != .succeeded {
                failed += cost
                failures += 1
            }
            if let printer = run.printer {
                var use = printers[printer.id] ?? PrinterUse(id: printer.id, name: printer.name)
                use.prints += 1
                use.failed += run.outcome == .succeeded ? 0 : 1
                use.hoursMicros += run.actualHoursMicros
                use.printCostMinor += cost
                printers[printer.id] = use
            }
        }
        productionCostMinor = production
        failedCostMinor = failed
        failedCount = failures
        runCount = count

        var bought = 0
        for material in records.materials {
            for purchase in material.purchases {
                if inside(purchase.purchaseDate) { bought += money(purchase.priceMinor, purchase.currencyCode) }
                // Stock corrections fix the count. They are not material that was used.
                for usage in purchase.usages where inside(usage.date) && usage.reason != .stockCorrection {
                    var use = uses[material.typeName] ?? MaterialUse(name: material.typeName, technology: material.technology)
                    use.amountMicros += usage.amountMicros
                    use.costMinor += money(usage.costMinor, usage.currencyCode)
                    uses[material.typeName] = use
                }
            }
        }
        materialSpendingMinor = bought
        materialUse = uses.values.sorted { ($1.costMinor, $0.name) < ($0.costMinor, $1.name) }

        for printer in records.printers {
            for record in printer.maintenance where inside(record.date) {
                var use = printers[printer.id] ?? PrinterUse(id: printer.id, name: printer.name)
                use.maintenanceMinor += money(record.costMinor, record.currencyCode)
                printers[printer.id] = use
            }
        }
        printerUse = printers.values.sorted { ($1.hoursMicros, $0.name) < ($0.hoursMicros, $1.name) }

        var other = 0
        for expense in records.expenses where inside(expense.date) && !expense.isCoveredByJobCosts {
            let amount = money(expense.amountMinor, expense.currencyCode)
            other += amount
            add(expense.date) { $0.costMinor += amount }
        }
        otherExpensesMinor = other
        points = buckets

        // Projects are judged over their whole life, because cost and payment often fall in different months.
        projectProfit = records.projects.compactMap { project in
            let isActive = project.runs.contains { inside($0.finishedAt) } || project.revenue.contains { inside($0.receivedAt) }
            guard isActive else { return nil }
            let summary = ProjectSummary(project, currencyCode: currencyCode)
            if summary.leavesOutOtherCurrencies { skipped = true }
            return NamedAmount(id: project.id, name: project.name, amountMinor: summary.profitSoFarMinor)
        }.byAmount()

        inventoryValueMinor = records.materials.filter { !$0.isArchived }.flatMap(\.purchases)
            .reduce(0) { $0 + money($1.remainingValueMinor, $1.currencyCode) }
        openQuotesMinor = records.quotes.filter { $0.displayStatus(now: now) == .sent }
            .reduce(0) { $0 + money($1.totals.beforeTaxMinor, $1.currencyCode) }
        unpaidAcceptedMinor = records.quotes.filter { $0.status == .accepted }.reduce(0) { total, quote in
            let received = quote.revenue.reduce(0) { $0 + $1.amountBeforeTaxMinor }
            return total + money(max(0, quote.totals.beforeTaxMinor - received), quote.currencyCode)
        }
        leavesOutOtherCurrencies = skipped
    }
}

private extension Array where Element == AnalyticsReport.NamedAmount {
    func byAmount() -> [Element] { sorted { ($1.amountMinor, $0.name) < ($0.amountMinor, $1.name) } }
}
