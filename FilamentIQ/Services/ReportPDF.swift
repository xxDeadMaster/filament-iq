import FilamentIQCore
import UIKit

/// One page about one period: profit, best sellers and costs. Every number comes from the records.
struct ReportDocument {
    struct Row { var name, value: String; var share: Double }

    var businessName = ""
    var logo: Data?
    var period = ""
    var made = ""
    var headline: [(label: String, value: String, note: String)] = []
    var sellers: [Row] = []
    var costs: [Row] = []
    var facts: [(label: String, value: String)] = []
    var notes: [String] = []
}

@MainActor
extension ReportDocument {
    init(_ report: AnalyticsReport, before: PeriodComparison, beforeName: String, records: ReportRecords, settings: BusinessSettings?, period: String, business: BusinessContext, now: Date = .now) {
        let code = business.currencyCode
        func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: code) }
        func change(_ value: Int, _ old: Int) -> String {
            guard old != 0 || value != 0 else { return "" }
            return "\(money(old)) in \(beforeName)"
        }
        businessName = settings?.businessName ?? ""
        logo = settings?.logo
        self.period = period
        made = "Made on \(DisplayFormat.date(now))" + (report.interval.contains(now) && now < report.interval.end ? ", before this period was over" : "")
        headline = [
            ("Revenue", money(report.revenueMinor), change(report.revenueMinor, before.revenueMinor)),
            ("Costs", money(report.costMinor), change(report.costMinor, before.costMinor)),
            ("Profit", money(report.profitMinor), change(report.profitMinor, before.profitMinor)),
            ("Margin", report.margin.map { "\(($0 * 100).rounded(toPlaces: 0).formatted()) %" } ?? "None", "Profit as a part of revenue")
        ]

        // Best sellers are what customers paid for in this period.
        var sold: [String: Int] = [:]
        for payment in records.revenue where payment.receivedAt >= report.interval.start && payment.receivedAt < report.interval.end && payment.currencyCode == code {
            let quoteTitle = payment.quote.map { $0.title.isEmpty ? $0.number : $0.title }
            sold[payment.project?.name ?? quoteTitle ?? "Other payments", default: 0] += payment.amountBeforeTaxMinor
        }
        sellers = Self.rows(sold.map { ($0.key, $0.value) }, limit: 6, rest: "All others", money: money)

        let materialCost = report.materialUse.reduce(0) { $0 + $1.costMinor }
        // Material use also counts samples and waste, which are no part of a print's cost.
        let printed = min(materialCost, report.productionCostMinor)
        var costs = [("Material in prints", printed), ("Machine time, power and labor", report.productionCostMinor - printed)]
        var expenses: [String: Int] = [:]
        for expense in records.expenses where expense.date >= report.interval.start && expense.date < report.interval.end
            && expense.currencyCode == code && !expense.isCoveredByJobCosts {
            expenses[expense.category.label, default: 0] += expense.amountMinor
        }
        costs += expenses.map { ($0.key, $0.value) }
        self.costs = Self.rows(costs, limit: 7, rest: "All other costs", money: money)

        let hours = report.printerUse.reduce(0) { $0 + $1.hoursMicros }
        facts = [
            ("Prints", report.failedCount == 0 ? report.runCount.formatted() : "\(report.runCount.formatted()), \(report.failedCount.formatted()) not successful"),
            ("Cost of failed prints", money(report.failedCostMinor)),
            ("Printing time", DisplayFormat.hours(micros: hours)),
            ("Best customer", report.customerSpending.first.map { "\($0.name), \(money($0.amountMinor))" } ?? "None"),
            ("Most used material", report.materialUse.first.map { "\($0.name), \(DisplayFormat.quantity(micros: $0.amountMicros, $0.technology, business.measurement))" } ?? "None"),
            ("Tax collected", money(report.taxCollectedMinor)),
            ("Spent on new stock", money(report.materialSpendingMinor)),
            ("Accepted, not paid yet", money(report.unpaidAcceptedMinor))
        ]
        notes = ["Revenue counts recorded payments, without tax. Costs count when a print or expense is recorded. New stock becomes a cost when it is printed."]
        if report.leavesOutOtherCurrencies { notes.append("Records in currencies other than \(code) are not included.") }
    }

    private static func rows(_ values: [(String, Int)], limit: Int, rest: String, money: (Int) -> String) -> [Row] {
        var sorted = values.filter { $0.1 != 0 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
        if sorted.count > limit {
            let others = sorted[(limit - 1)...].reduce(0) { $0 + $1.1 }
            sorted = Array(sorted.prefix(limit - 1)) + [(rest, others)]
        }
        let top = Double(max(sorted.map { abs($0.1) }.max() ?? 1, 1))
        return sorted.map { Row(name: $0.0, value: money($0.1), share: Double(max($0.1, 0)) / top) }
    }
}

@MainActor
enum ReportPDF {
    static func file(for document: ReportDocument) throws -> URL {
        let safe = document.period.filter { $0.isLetter || $0.isNumber || $0 == " " }
        let url = URL.temporaryDirectory.appending(path: "Report \(safe).pdf")
        try data(for: document).write(to: url, options: .atomic)
        return url
    }

    static func data(for document: ReportDocument, pageSize: CGSize = PDFService.pageSize()) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Report \(document.period)", kCGPDFContextCreator as String: "Filament IQ"]
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format).pdfData { context in
            context.beginPage()
            draw(document, size: pageSize)
        }
    }

    private static let ink = UIColor(white: 0.12, alpha: 1)
    private static let quiet = UIColor(white: 0.40, alpha: 1)
    private static let accent = UIColor(red: 0.427, green: 0.157, blue: 0.851, alpha: 1)

    private static func draw(_ document: ReportDocument, size: CGSize) {
        let margin: CGFloat = 48, right = size.width - margin, width = right - margin
        var y = margin
        var titleX = margin
        if let logo = document.logo.flatMap(UIImage.init(data:)), logo.size.width > 0, logo.size.height > 0 {
            let scale = min(110 / logo.size.width, 48 / logo.size.height, 1)
            let box = CGRect(x: margin, y: y, width: logo.size.width * scale, height: logo.size.height * scale)
            logo.draw(in: box)
            titleX = box.maxX + 14
        }
        text(document.period, in: CGRect(x: titleX, y: y, width: right - titleX, height: 30), .systemFont(ofSize: 24, weight: .bold), ink)
        text([document.businessName, document.made].filter { !$0.isEmpty }.joined(separator: " · "),
             in: CGRect(x: titleX, y: y + 32, width: right - titleX, height: 14), .systemFont(ofSize: 10), quiet)
        y += 72

        let tile = (width - 30) / 4
        for (index, item) in document.headline.enumerated() {
            let box = CGRect(x: margin + CGFloat(index) * (tile + 10), y: y, width: tile, height: 74)
            UIColor(white: 0.96, alpha: 1).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 8).fill()
            let inner = box.insetBy(dx: 10, dy: 10)
            text(item.label, in: CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: 13), .systemFont(ofSize: 9.5), quiet)
            text(item.value, in: CGRect(x: inner.minX, y: inner.minY + 14, width: inner.width, height: 21), .systemFont(ofSize: 16, weight: .bold), item.label == "Profit" ? accent : ink, shrinks: true)
            text(item.note, in: CGRect(x: inner.minX, y: inner.minY + 38, width: inner.width, height: 11), .systemFont(ofSize: 8), quiet, shrinks: true)
        }
        y += 100

        bars("Best sellers", "Payments in this period, without tax", document.sellers, empty: "No payments were recorded.", margin: margin, width: width, y: &y)
        bars("Where the money went", "Costs of prints and business expenses", document.costs, empty: "No costs were recorded.", margin: margin, width: width, y: &y)

        text("At a glance", in: CGRect(x: margin, y: y, width: width, height: 18), .systemFont(ofSize: 13, weight: .semibold), ink)
        y += 24
        let half = (width - 24) / 2
        for (index, fact) in document.facts.enumerated() {
            let x = margin + CGFloat(index % 2) * (half + 24)
            text(fact.label, in: CGRect(x: x, y: y, width: half * 0.45, height: 13), .systemFont(ofSize: 9.5), quiet)
            text(fact.value, in: CGRect(x: x + half * 0.45, y: y, width: half * 0.55, height: 13), .systemFont(ofSize: 9.5, weight: .medium), ink, alignment: .right, shrinks: true)
            if index % 2 == 1 { y += 20 }
        }

        var bottom = size.height - margin
        for note in document.notes.reversed() {
            let height: CGFloat = note.count > 110 ? 22 : 11
            bottom -= height + 3
            text(note, in: CGRect(x: margin, y: bottom, width: width, height: height), .systemFont(ofSize: 8), quiet, wraps: true)
        }
    }

    private static func bars(_ title: String, _ detail: String, _ rows: [ReportDocument.Row], empty: String, margin: CGFloat, width: CGFloat, y: inout CGFloat) {
        text(title, in: CGRect(x: margin, y: y, width: width, height: 18), .systemFont(ofSize: 13, weight: .semibold), ink)
        text(detail, in: CGRect(x: margin, y: y + 17, width: width, height: 12), .systemFont(ofSize: 8.5), quiet)
        y += 36
        if rows.isEmpty {
            text(empty, in: CGRect(x: margin, y: y, width: width, height: 13), .systemFont(ofSize: 10), quiet)
            y += 18
        }
        let nameWidth = width * 0.38, valueWidth = width * 0.17
        for row in rows {
            text(row.name, in: CGRect(x: margin, y: y, width: nameWidth - 10, height: 14), .systemFont(ofSize: 10), ink)
            let full = CGRect(x: margin + nameWidth, y: y + 2, width: width - nameWidth - valueWidth, height: 9)
            accent.withAlphaComponent(0.85).setFill()
            if row.share > 0 {
                UIBezierPath(roundedRect: CGRect(x: full.minX, y: full.minY, width: max(full.width * row.share, 3), height: full.height), cornerRadius: 2).fill()
            }
            text(row.value, in: CGRect(x: margin + width - valueWidth, y: y, width: valueWidth, height: 14), .monospacedDigitSystemFont(ofSize: 10, weight: .medium), ink, alignment: .right)
            y += 19
        }
        y += 16
    }

    private static func text(
        _ string: String, in box: CGRect, _ font: UIFont, _ color: UIColor, alignment: NSTextAlignment = .left, shrinks: Bool = false, wraps: Bool = false
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        var font = font
        // Long amounts get smaller instead of losing digits.
        if shrinks {
            let needed = (string as NSString).size(withAttributes: [.font: font]).width
            if needed > box.width { font = font.withSize(max(font.pointSize * box.width / needed * 0.98, 6)) }
        }
        (string as NSString).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style], context: nil)
    }
}
