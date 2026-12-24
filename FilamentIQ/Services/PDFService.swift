import CoreText
import FilamentIQCore
import UIKit

/// Everything printed on a quote or invoice, already formatted.
struct QuoteDocument {
    enum Kind: String { case quote = "Quote", invoice = "Invoice" }

    struct Line { var title, details, quantity, unitPrice, discount, total: String }

    var kind = Kind.quote
    var businessName = ""
    var businessLines: [String] = []
    var logo: Data?
    var number = ""
    var title = ""
    var dates: [(label: String, value: String)] = []
    var customerLines: [String] = []
    var lines: [Line] = []
    var totals: [(label: String, value: String)] = []
    var total: (label: String, value: String) = ("Total", "")
    var notes = ""
    var terms = ""
}

@MainActor
extension QuoteDocument {
    /// An invoice uses the number of its quote, so the two can always be matched.
    init(quote: Quote, settings: BusinessSettings?, kind: Kind = .quote, now: Date = .now) {
        func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: quote.currencyCode) }
        let sums = quote.totals
        businessName = settings?.businessName ?? ""
        businessLines = [settings?.address, settings?.email, settings?.phone]
            .compactMap { $0 }.flatMap { $0.split(separator: "\n").map(String.init) }.filter { !$0.isEmpty }
        logo = settings?.logo
        self.kind = kind
        title = quote.title
        switch kind {
        case .quote:
            number = quote.number
            dates = [("Date", DisplayFormat.date(quote.issueDate))]
            if let end = quote.expirationDate { dates.append(("Valid until", DisplayFormat.date(end))) }
        case .invoice:
            number = quote.invoiceNumber
            dates = [("Date", DisplayFormat.date(now)), ("Quote", quote.number)]
        }
        if let customer = quote.customer {
            customerLines = ([customer.name, customer.businessName] + customer.address.split(separator: "\n").map(String.init)
                + [customer.email, customer.phone]).filter { !$0.isEmpty }
        }
        lines = zip(quote.sortedLines, sums.lineTotalsMinor).map { line, total in
            Line(
                title: line.title, details: line.details, quantity: line.quantity.formatted(),
                unitPrice: money(line.unitPriceMinor),
                discount: line.discountMinor > 0 ? "Discount \(money(line.discountMinor))" : "", total: money(total)
            )
        }
        if sums.discountMinor > 0 || sums.feesMinor > 0 || sums.taxMinor > 0 { totals.append(("Subtotal", money(sums.subtotalMinor))) }
        if sums.discountMinor > 0 { totals.append(("Discount", "−" + money(sums.discountMinor))) }
        if sums.feesMinor > 0 { totals.append((quote.feesLabel.isEmpty ? "Additional fees" : quote.feesLabel, money(sums.feesMinor))) }
        if sums.taxMinor > 0 {
            let name = quote.taxName.isEmpty ? "Tax" : quote.taxName
            totals.append(("\(name) (\(DisplayFormat.percent(micros: quote.taxRateMicros)))", money(sums.taxMinor)))
        }
        total = ("Total", money(sums.totalMinor))
        if kind == .invoice {
            totals.append(("Total", money(sums.totalMinor)))
            for payment in quote.revenue.sorted(by: { $0.receivedAt < $1.receivedAt }) {
                totals.append(("Paid \(DisplayFormat.date(payment.receivedAt))", "−" + money(payment.amountBeforeTaxMinor + payment.taxMinor)))
            }
            total = quote.balanceMinor > 0 ? ("Balance due", money(quote.balanceMinor)) : ("Paid in full", money(0))
        }
        notes = quote.notes
        terms = quote.terms
    }
}

extension Quote {
    var invoiceNumber: String { number.hasPrefix("Q-") ? "INV-" + number.dropFirst(2) : "INV-" + number }
}

/// Draws quotes and invoices as PDF pages. Long text and long item lists continue on further pages.
enum PDFService {
    static func pageSize(region: String? = Locale.current.region?.identifier) -> CGSize {
        let letterRegions: Set<String> = ["US", "CA", "MX", "PH", "CL", "CO", "PR"]
        return letterRegions.contains(region ?? "US") ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }

    static func data(for document: QuoteDocument, pageSize: CGSize = pageSize()) -> Data {
        // The first pass only counts pages, so the second can print "Page 1 of 3".
        var pages = 1
        for _ in 0..<2 {
            let format = UIGraphicsPDFRendererFormat()
            format.documentInfo = [
                kCGPDFContextTitle as String: "\(document.kind.rawValue) \(document.number)",
                kCGPDFContextCreator as String: document.businessName.isEmpty ? "Filament IQ" : document.businessName
            ]
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)
            var drawn = 1
            let data = renderer.pdfData { context in
                var painter = QuotePainter(context: context, size: pageSize, document: document, pageCount: pages)
                painter.draw()
                drawn = painter.page
            }
            if drawn == pages { return data }
            pages = drawn
        }
        return Data()
    }

    /// A file with a readable name, for the share sheet.
    static func file(for document: QuoteDocument) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "Quotes", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = document.number.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let url = folder.appending(path: "\(document.kind.rawValue) \(safe).pdf")
        try data(for: document).write(to: url, options: .atomic)
        return url
    }
}

private struct QuotePainter {
    let context: UIGraphicsPDFRendererContext
    let size: CGSize
    let document: QuoteDocument
    let pageCount: Int
    private(set) var page = 0
    private var y: CGFloat = 0

    private let margin: CGFloat = 48
    private let ink = UIColor(white: 0.12, alpha: 1)
    private let quiet = UIColor(white: 0.40, alpha: 1)
    private let rule = UIColor(white: 0.82, alpha: 1)
    private let accent = UIColor(red: 0.427, green: 0.157, blue: 0.851, alpha: 1)
    private let body = UIFont.systemFont(ofSize: 10)
    private let bold = UIFont.systemFont(ofSize: 10, weight: .semibold)
    private let small = UIFont.systemFont(ofSize: 8.5)

    private var right: CGFloat { size.width - margin }
    private var bottom: CGFloat { size.height - margin - 24 }
    private var quantityRight: CGFloat { right - 180 }
    private var priceRight: CGFloat { right - 90 }
    private var descriptionWidth: CGFloat { quantityRight - 50 - margin }

    init(context: UIGraphicsPDFRendererContext, size: CGSize, document: QuoteDocument, pageCount: Int) {
        self.context = context
        self.size = size
        self.document = document
        self.pageCount = pageCount
    }

    mutating func draw() {
        newPage()
        header()
        table()
        totals()
        section("Notes", document.notes)
        section("Terms and conditions", document.terms)
    }

    private mutating func newPage() {
        context.beginPage()
        page += 1
        y = margin
        text("\(document.kind.rawValue) \(document.number)", x: margin, at: size.height - margin, font: small, color: quiet)
        textRight("Page \(page) of \(pageCount)", right: right, at: size.height - margin, font: small, color: quiet)
    }

    private mutating func header() {
        let half = (right - margin) / 2 - 12
        var leftY = margin
        if let data = document.logo, let logo = UIImage(data: data), logo.size.width > 0, logo.size.height > 0 {
            let scale = min(160 / logo.size.width, 56 / logo.size.height, 1)
            let box = CGRect(x: margin, y: leftY, width: logo.size.width * scale, height: logo.size.height * scale)
            logo.draw(in: box)
            leftY = box.maxY + 10
        }
        for line in wrap(document.businessName, .systemFont(ofSize: 15, weight: .bold), half) {
            text(line, x: margin, at: leftY, font: .systemFont(ofSize: 15, weight: .bold), color: ink)
            leftY += 19
        }
        for line in document.businessLines.flatMap({ wrap($0, body, half) }) {
            text(line, x: margin, at: leftY, font: body, color: quiet)
            leftY += 13
        }

        var rightY = margin
        let heading = UIFont.systemFont(ofSize: 24, weight: .bold)
        textRight(document.kind.rawValue.uppercased(), right: right, at: rightY, font: heading, color: accent)
        rightY += 32
        textRight(document.number, right: right, at: rightY, font: bold, color: ink)
        rightY += 16
        for item in document.dates {
            textRight("\(item.label): \(item.value)", right: right, at: rightY, font: body, color: quiet)
            rightY += 13
        }
        y = max(leftY, rightY) + 20

        if !document.customerLines.isEmpty {
            text(document.kind == .invoice ? "BILL TO" : "PREPARED FOR", x: margin, at: y, font: small, color: quiet)
            y += 13
            for (index, line) in document.customerLines.enumerated() {
                for part in wrap(line, index == 0 ? bold : body, right - margin) {
                    makeRoom(13)
                    text(part, x: margin, at: y, font: index == 0 ? bold : body, color: index == 0 ? ink : quiet)
                    y += 13
                }
            }
            y += 12
        }
        for line in wrap(document.title, .systemFont(ofSize: 13, weight: .semibold), right - margin) {
            text(line, x: margin, at: y, font: .systemFont(ofSize: 13, weight: .semibold), color: ink)
            y += 18
        }
        y += 6
    }

    private mutating func tableHeader() {
        text("DESCRIPTION", x: margin, at: y, font: small, color: quiet)
        textRight("QTY", right: quantityRight, at: y, font: small, color: quiet)
        textRight("UNIT PRICE", right: priceRight, at: y, font: small, color: quiet)
        textRight("AMOUNT", right: right, at: y, font: small, color: quiet)
        y += 14
        line(at: y, color: ink)
        y += 8
    }

    private mutating func table() {
        makeRoom(60)
        tableHeader()
        for item in document.lines {
            var rows = wrap(item.title, bold, descriptionWidth).map { ($0, bold, ink) }
            rows += wrap(item.details, body, descriptionWidth).map { ($0, body, quiet) }
            if !item.discount.isEmpty { rows.append((item.discount, body, quiet)) }
            // Keep a short item together. A very long one flows onto the next page.
            if makeRoom(min(CGFloat(rows.count) * 13 + 8, 200)) { tableHeader() }
            textRight(item.quantity, right: quantityRight, at: y, font: body, color: ink)
            textRight(item.unitPrice, right: priceRight, at: y, font: body, color: ink)
            textRight(item.total, right: right, at: y, font: body, color: ink)
            for row in rows {
                if makeRoom(13) { tableHeader() }
                text(row.0, x: margin, at: y, font: row.1, color: row.2)
                y += 13
            }
            y += 5
            line(at: y, color: rule)
            y += 7
        }
    }

    private mutating func totals() {
        makeRoom(CGFloat(document.totals.count) * 16 + 40)
        y += 4
        for item in document.totals {
            textRight(item.label, right: priceRight, at: y, font: body, color: quiet)
            textRight(item.value, right: right, at: y, font: body, color: ink)
            y += 16
        }
        let font = UIFont.systemFont(ofSize: 14, weight: .bold)
        textRight(document.total.label, right: priceRight - 10, at: y + 2, font: font, color: ink)
        textRight(document.total.value, right: right, at: y + 2, font: font, color: accent)
        y += 34
    }

    private mutating func section(_ title: String, _ content: String) {
        guard !content.isEmpty else { return }
        makeRoom(42)
        text(title, x: margin, at: y, font: bold, color: ink)
        y += 15
        for part in wrap(content, body, right - margin) {
            makeRoom(13)
            text(part, x: margin, at: y, font: body, color: quiet)
            y += 13
        }
        y += 14
    }

    /// Starts a new page when the next block does not fit. Returns true if it did.
    @discardableResult
    private mutating func makeRoom(_ height: CGFloat) -> Bool {
        guard y + height > bottom else { return false }
        newPage()
        return true
    }

    /// Splits text into lines that fit, keeping the line breaks the user typed.
    private func wrap(_ string: String, _ font: UIFont, _ width: CGFloat) -> [String] {
        guard !string.isEmpty else { return [] }
        return string.components(separatedBy: .newlines).flatMap { paragraph -> [String] in
            guard !paragraph.isEmpty else { return [""] }
            let attributed = NSAttributedString(string: paragraph, attributes: [.font: font])
            let setter = CTTypesetterCreateWithAttributedString(attributed)
            let source = paragraph as NSString
            var result: [String] = []
            var start = 0
            while start < source.length {
                let count = max(CTTypesetterSuggestLineBreak(setter, start, Double(width)), 1)
                result.append(source.substring(with: NSRange(location: start, length: min(count, source.length - start)))
                    .trimmingCharacters(in: .whitespaces))
                start += count
            }
            return result
        }
    }

    private func text(_ string: String, x: CGFloat, at y: CGFloat, font: UIFont, color: UIColor) {
        (string as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
    }

    private func textRight(_ string: String, right: CGFloat, at y: CGFloat, font: UIFont, color: UIColor) {
        let width = (string as NSString).size(withAttributes: [.font: font]).width
        text(string, x: right - width, at: y, font: font, color: color)
    }

    private func line(at y: CGFloat, color: UIColor) {
        color.setFill()
        UIRectFill(CGRect(x: margin, y: y, width: right - margin, height: 0.75))
    }
}
