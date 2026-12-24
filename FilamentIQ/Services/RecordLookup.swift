import FilamentIQCore
import Foundation

/// Finds the records that matter for one question. The same facts go to the assistant and,
/// on iPhones without it, straight to the user.
@MainActor
struct RecordLookup {
    enum Topic: CaseIterable {
        case money, materials, printers, projects, customers, quotes, failures, expenses

        /// Beginnings of words that point to this topic.
        var words: [String] {
            switch self {
            case .money: ["business", "profit", "revenue", "money", "earn", "income", "margin", "sales", "made", "doing", "month", "year", "week"]
            case .materials: ["material", "filament", "resin", "spool", "bottle", "stock", "inventor", "pla ", "petg", "abs ", "tpu", "low ", "enough", "reorder", "restock", "buy", "run out", "running out"]
            case .printers: ["printer", "machine", "maintenance", "nozzle", "hours"]
            case .projects: ["project", "job", "order", "due", "late", "overdue", "work", "busy", "printing", "finish"]
            case .customers: ["customer", "client", "buyer", "who"]
            case .quotes: ["quote", "owe", "owing", "unpaid", "paid", "balance", "invoice", "waiting", "accept"]
            case .failures: ["fail", "waste", "reprint", "scrap"]
            case .expenses: ["expense", "spend", "spent", "cost", "bill"]
            }
        }

        var followUps: [String] {
            switch self {
            case .money: ["How does this compare with last month?", "Where did my money go this year?"]
            case .materials: ["Do I have enough material for my jobs?", "How do my material prices compare?"]
            case .printers: ["Which printer fails the most?", "Which maintenance is coming up?"]
            case .projects: ["Which projects made the most profit?", "What work is still open?"]
            case .customers: ["Which customers paid the most this year?", "Who still owes me money?"]
            case .quotes: ["Which quotes are waiting for an answer?", "Which customers paid the most this year?", "Who still owes me money?"]
            case .failures: ["Which printer fails the most?", "How much are failed prints costing me?"]
            case .expenses: ["What did I spend this month?", "How much did I spend on material this year?"]
            }
        }
    }

    let topics: Set<Topic>
    let facts: String
    let followUps: [String]

    /// Short enough for a model that runs on an iPhone.
    static let limit = 5_000

    init(
        _ question: String, earlier: String? = nil, records: ReportRecords, business: BusinessContext,
        now: Date = .now, calendar: Calendar = .current
    ) {
        var text = Self.simple(question)
        var found = Self.topics(in: text)
        var named = Named(text, records)
        // "And last month?" only makes sense together with the question before it.
        if let earlier, found.isEmpty || text.split(separator: " ").count <= 5, named.isEmpty {
            let before = Self.simple(earlier)
            found.formUnion(Self.topics(in: before))
            named = Named(before, records)
            if Self.periods(in: text, now: now, calendar: calendar).isEmpty { text += " " + before }
        }
        topics = found
        let periods = Self.periods(in: text, now: now, calendar: calendar)
        var writer = FactWriter(records: records, business: business, now: now, calendar: calendar)
        writer.lines = ["Today is \(DisplayFormat.date(now)). Amounts are in \(business.currencyCode)."]
        writer.write(named)

        let chosen = periods.isEmpty ? Self.usualPeriods(now: now, calendar: calendar) : periods
        let reports = chosen.map { ($0.name, AnalyticsReport(records, interval: $0.interval, currencyCode: business.currencyCode, now: now, calendar: calendar)) }
        // Words like "money" are in many questions, so a more exact topic decides when there is one.
        var wanted: Set<Topic> = found.isEmpty && named.isEmpty ? [.money] : found
        if wanted.count > 1 { wanted.remove(.money) }
        // "Who owes me" is about unpaid quotes, not about customers in general.
        if text.contains("owe") { wanted = [.quotes] }
        // A question about something with a name is already covered above.
        let isAboutNames = !named.isEmpty && found.isSubset(of: [.projects, .customers, .materials, .printers])
        let needsTotals = !periods.isEmpty || !wanted.isSubset(of: [.quotes, .materials]) || " \(text)".contains(" us")
        func writeTotals() {
            guard needsTotals && !isAboutNames else { return }
            for (name, report) in reports { writer.writeSummary(name, report, wanted) }
        }
        // What was asked comes first, and the wider picture after it.
        if wanted == [.money] { writeTotals() }
        if wanted.contains(.quotes) || wanted.contains(.customers) || wanted == [.money] { writer.writeQuotes() }
        if wanted.contains(.materials) && !isAboutNames { writer.writeMaterials() }
        if wanted.contains(.printers) || wanted.contains(.failures) { writer.writePrinters() }
        if wanted.contains(.projects) && !isAboutNames || wanted == [.money] { writer.writeOpenWork() }
        if wanted != [.money] { writeTotals() }

        var kept = ""
        var isCut = false
        for line in writer.lines {
            guard kept.count + line.count < Self.limit else { isCut = true; break }
            kept += (kept.isEmpty ? "" : "\n") + line
        }
        facts = isCut ? kept + "\nThere are more records than fit here." : kept
        followUps = Topic.allCases.filter(wanted.contains).flatMap(\.followUps)
            .filter { Self.simple($0) != Self.simple(question) }.uniqued().prefix(2).map { $0 }
    }

    // MARK: - Reading the question

    struct Period: Equatable {
        let name: String
        let interval: DateInterval
    }

    private static func simple(_ text: String) -> String {
        let letters = text.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(letters).split(separator: " ").joined(separator: " ")
    }

    private static func topics(in text: String) -> Set<Topic> {
        let padded = " \(text) "
        return Set(Topic.allCases.filter { topic in topic.words.contains { padded.contains(" " + $0) } })
    }

    static func usualPeriods(now: Date, calendar: Calendar) -> [Period] {
        [("This month", ReportPeriod.month), ("This year", .year)].compactMap { name, period in
            period.interval(containing: now, calendar: calendar).map { Period(name: name, interval: $0) }
        }
    }

    /// Understands today, yesterday, this and last week, month and year, and month names.
    static func periods(in text: String, now: Date, calendar: Calendar) -> [Period] {
        let padded = " \(text) "
        var found: [Period] = []
        func add(_ name: String, _ interval: DateInterval?) {
            if let interval { found.append(Period(name: name, interval: interval)) }
        }
        if padded.contains(" today ") { add("Today", calendar.dateInterval(of: .day, for: now)) }
        if padded.contains(" yesterday "), let day = calendar.date(byAdding: .day, value: -1, to: now) {
            add("Yesterday", calendar.dateInterval(of: .day, for: day))
        }
        for (word, period) in [("week", ReportPeriod.week), ("month", .month), ("year", .year)] {
            let isLast = padded.contains(" last \(word) ") || padded.contains(" previous \(word) ")
            // A comparison needs both sides.
            if padded.contains(" this \(word) ") || (isLast && padded.contains(" compare")) {
                add("This \(word)", period.interval(containing: now, calendar: calendar))
            }
            if isLast { add("Last \(word)", period.interval(containing: period.step(now, by: -1, calendar: calendar), calendar: calendar)) }
        }
        var english = Calendar(identifier: .gregorian)
        english.locale = Locale(identifier: "en_US_POSIX")
        for (index, month) in english.monthSymbols.enumerated() where padded.contains(" \(month.lowercased()) ") {
            // "May" is usually the verb, so it needs a word such as "in" before it.
            if month == "May" && !["in", "for", "during", "since", "last"].contains(where: { padded.contains(" \($0) may ") }) { continue }
            var parts = calendar.dateComponents([.year], from: now)
            parts.month = index + 1
            guard var date = calendar.date(from: parts) else { continue }
            // The most recent one, never a month that has not come yet.
            if date > now { date = calendar.date(byAdding: .year, value: -1, to: date) ?? date }
            add(DisplayFormat.month(date), calendar.dateInterval(of: .month, for: date))
        }
        return found
    }

    /// Records whose name is mentioned in the question.
    @MainActor
    struct Named {
        var materials: [Material] = []
        var printers: [Printer] = []
        var projects: [Project] = []
        var customers: [Customer] = []
        var isEmpty: Bool { materials.isEmpty && printers.isEmpty && projects.isEmpty && customers.isEmpty }

        init(_ text: String, _ records: ReportRecords) {
            let asked = Set(text.split(separator: " ").map(String.init))
            let common: Set<String> = ["the", "and", "for", "customer", "project", "printer", "material", "print", "prints", "resin", "filament", "sample", "order", "standard", "fdm", "set"]
            /// The records that share the most words with the question.
            func best<Record>(_ all: [Record], _ name: (Record) -> String) -> [Record] {
                let scored = all.map { record -> (record: Record, score: Int) in
                    let full = RecordLookup.simple(name(record))
                    if full.count >= 3, " \(text) ".contains(" \(full) ") { return (record, 100) }
                    let words = Set(full.split(separator: " ").map(String.init)).filter { $0.count >= 3 && !common.contains($0) }
                    return (record, words.intersection(asked).count)
                }
                let top = scored.map(\.score).max() ?? 0
                return top == 0 ? [] : scored.filter { $0.score == top }.prefix(4).map(\.record)
            }
            materials = best(records.materials.filter { !$0.isArchived }) { "\($0.displayName) \($0.typeName) \($0.colorName)" }
            printers = best(records.printers, \.name)
            projects = best(records.projects.sorted { $0.createdAt > $1.createdAt }, \.name)
            let buyers = records.projects.compactMap(\.customer) + records.quotes.compactMap(\.customer)
            var seen: Set<UUID> = []
            customers = best(buyers.filter { seen.insert($0.id).inserted }, \.name)
        }
    }
}

/// Turns records into short sentences. Every total is worked out here, by the app.
@MainActor
private struct FactWriter {
    let records: ReportRecords
    let business: BusinessContext
    let now: Date
    let calendar: Calendar
    var lines: [String] = []

    private func money(_ minor: Int, _ code: String? = nil) -> String {
        DisplayFormat.money(minor: minor, currencyCode: code ?? business.currencyCode)
    }

    private func amount(_ micros: Int, _ technology: PrintTechnology) -> String {
        DisplayFormat.quantity(micros: micros, technology, business.measurement)
    }

    private func prints(_ count: Int) -> String { "\(count) \(count == 1 ? "print" : "prints")" }

    /// Names are typed by people, so line breaks that could look like new facts are removed.
    private func clean(_ text: String) -> String {
        String(text.components(separatedBy: .newlines).joined(separator: " ").prefix(60))
    }

    private mutating func add(_ parts: [String?]) { lines.append(parts.compactMap { $0 }.joined(separator: ", ") + ".") }

    mutating func write(_ named: RecordLookup.Named) {
        for project in named.projects { describe(project) }
        for customer in named.customers { describe(customer) }
        for material in named.materials { describe(material) }
        for printer in named.printers { describe(printer) }
    }

    private mutating func describe(_ project: Project) {
        let summary = ProjectSummary(project, currencyCode: business.currencyCode)
        add([
            "Project \(clean(project.name)): \(project.status.label.lowercased())",
            project.customer.map { "for \(clean($0.name))" },
            project.dueDate.map { "due \(DisplayFormat.date($0))\(project.isOverdue(now: now) ? " (overdue)" : "")" },
            summary.piecesNeeded > 0 ? "\(summary.piecesDone) of \(summary.piecesNeeded) pieces printed" : nil,
            summary.quotedMinor.map { "quoted \(money($0)) before tax" }, "received \(money(summary.receivedMinor)) before tax",
            "print costs so far \(money(summary.actualCostMinor)) (estimated \(money(summary.estimatedCostMinor)))",
            summary.failedCostMinor > 0 ? "failed prints \(money(summary.failedCostMinor))" : nil,
            "profit so far \(money(summary.profitSoFarMinor))"
        ])
    }

    private mutating func describe(_ customer: Customer) {
        let paid = customer.revenue.filter { $0.currencyCode == business.currencyCode }.reduce(0) { $0 + $1.amountBeforeTaxMinor }
        let owed = customer.quotes.filter { $0.status == .accepted && $0.currencyCode == business.currencyCode }.reduce(0) { $0 + max(0, $1.balanceMinor) }
        add([
            "Customer \(clean(customer.name)): paid \(money(paid)) before tax in total", "still owes \(money(owed)) with tax",
            "\(customer.projects.count) \(customer.projects.count == 1 ? "project" : "projects")",
            customer.projects.isEmpty ? nil : "including \(customer.projects.prefix(4).map { clean($0.name) }.joined(separator: " and "))"
        ])
    }

    private mutating func describe(_ material: Material) {
        let last = material.purchases.max { $0.purchaseDate < $1.purchaseDate }
        let perLarge = last.flatMap { purchase -> String? in
            guard purchase.originalMicros > 0 else { return nil }
            let price = Decimal(purchase.priceMinor) * 1_000_000_000 / Decimal(purchase.originalMicros)
            return price.roundedToInt().map { "\(money($0, purchase.currencyCode)) per \(material.technology == .fdm ? "kg" : "liter")" }
        }
        add([
            "Material \(clean(material.displayName)), \(clean(material.colorName)): \(amount(material.remainingMicros, material.technology)) left",
            material.isLowOnStock ? "LOW" : nil,
            material.daysLeft(now: now, calendar: calendar).map { "lasts about \($0) days at the recent pace" },
            material.neededMicros > 0 ? "open jobs need \(amount(material.neededMicros, material.technology))" : nil,
            material.shortfallMicros > 0 ? "NOT ENOUGH, \(amount(material.shortfallMicros, material.technology)) short" : nil,
            perLarge.map { "last bought at \($0)" }
        ])
    }

    private mutating func describe(_ printer: Printer) {
        let failed = printer.runs.filter { $0.outcome == .failed }.count
        add([
            "Printer \(clean(printer.name)): \(DisplayFormat.hours(micros: printer.totalHoursMicros)) in total", prints(printer.runs.count) + " recorded",
            "\(failed) failed"
        ] + printer.upcomingMaintenance(now: now).map { item in
            "\(clean(item.record.title)) \(item.status == .overdue ? "overdue" : item.status == .dueSoon ? "due soon" : "planned")\(item.record.nextDueDate.map { " on \(DisplayFormat.date($0))" } ?? "")"
        })
    }

    mutating func writeSummary(_ name: String, _ report: AnalyticsReport, _ topics: Set<RecordLookup.Topic>) {
        add([
            "\(name): revenue \(money(report.revenueMinor)) before tax", "production cost \(money(report.productionCostMinor))",
            "other expenses \(money(report.otherExpensesMinor))", "profit \(money(report.profitMinor))",
            report.margin.map { "margin \($0.formatted(.percent.precision(.fractionLength(0...1))))" },
            "spent on new material \(money(report.materialSpendingMinor))", prints(report.runCount),
            "\(report.failedCount) failed costing \(money(report.failedCostMinor))"
        ])
        if topics.contains(.projects) || topics.contains(.money) {
            for item in report.projectProfit.prefix(6) { lines.append("\(name), project \(clean(item.name)): profit so far \(money(item.amountMinor)).") }
        }
        if topics.contains(.customers) {
            for item in report.customerSpending.prefix(6) { lines.append("\(name), customer \(clean(item.name)): paid \(money(item.amountMinor)) before tax.") }
        }
        if topics.contains(.printers) || topics.contains(.failures) {
            for item in report.printerUse.prefix(6) {
                lines.append("\(name), printer \(clean(item.name)): \(prints(item.prints)), \(item.failed) failed, \(DisplayFormat.hours(micros: item.hoursMicros)), print costs \(money(item.printCostMinor)), maintenance \(money(item.maintenanceMinor)).")
            }
        }
        if topics.contains(.materials) || topics.contains(.expenses) {
            for item in report.materialUse.prefix(6) {
                lines.append("\(name), \(clean(item.name)) used: \(amount(item.amountMicros, item.technology)) worth \(money(item.costMinor)).")
            }
        }
        if topics.contains(.expenses) {
            let recent = records.expenses.filter { $0.currencyCode == business.currencyCode && $0.date >= report.interval.start && $0.date < report.interval.end }
            for (category, items) in Dictionary(grouping: recent, by: \.category).sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                lines.append("\(name), \(category.label.lowercased()) expenses: \(money(items.reduce(0) { $0 + $1.amountMinor })).")
            }
        }
    }

    mutating func writeQuotes() {
        let unpaid = records.quotes.filter { $0.status == .accepted && $0.balanceMinor > 0 }
        let own = unpaid.filter { $0.currencyCode == business.currencyCode }
        lines.append(own.isEmpty ? "Nobody owes money on accepted quotes." : "Still to be paid in total: \(money(own.reduce(0) { $0 + $1.balanceMinor })) with tax.")
        for quote in unpaid.prefix(8) {
            lines.append("\(clean(quote.customer?.name ?? "No customer")) owes \(money(quote.balanceMinor, quote.currencyCode)) with tax on quote \(quote.number), \(clean(quote.title)).")
        }
        let open = records.quotes.filter { $0.displayStatus(now: now) == .sent }
        if open.isEmpty { lines.append("No quotes are waiting for an answer.") }
        for quote in open.prefix(8) {
            lines.append("Quote \(quote.number) for \(clean(quote.customer?.name ?? "no customer")), \(clean(quote.title)): \(money(quote.totals.totalMinor, quote.currencyCode)), waiting for an answer\(quote.expirationDate.map { ", valid until \(DisplayFormat.date($0))" } ?? ""). Not revenue.")
        }
    }

    mutating func writeMaterials() {
        let stock = records.materials.filter { !$0.isArchived }
        if stock.isEmpty { lines.append("No materials are recorded.") }
        // Problems first, in case the list has to be cut short.
        func rank(_ material: Material) -> Int { material.shortfallMicros > 0 ? 0 : material.isLowOnStock ? 1 : 2 }
        let ranked = stock.map { (rank($0), $0) }.sorted { ($0.0, $0.1.displayName) < ($1.0, $1.1.displayName) }
        for (_, material) in ranked.prefix(15) { describe(material) }
        if ranked.count > 15 { lines.append("\(ranked.count - 15) more materials are not listed here.") }
    }

    mutating func writePrinters() {
        for printer in records.printers.filter({ !$0.isArchived }).sorted(by: { $0.name < $1.name }).prefix(8) { describe(printer) }
    }

    mutating func writeOpenWork() {
        let open = records.projects.filter(\.isActive).sorted { ($0.dueDate ?? .distantFuture, $0.name) < ($1.dueDate ?? .distantFuture, $1.name) }
        if open.isEmpty { lines.append("No projects are open.") }
        for project in open.prefix(6) { describe(project) }
        if open.count > 6 { lines.append("\(open.count - 6) more open projects are not listed here.") }
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
