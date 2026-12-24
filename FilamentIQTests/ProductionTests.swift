import FilamentIQCore
import Foundation
import PDFKit
import SwiftData
import Testing
import UIKit
@testable import FilamentIQ

/// Shared records for the project, quote and payment tests.
@MainActor
private final class Shop {
    let us = Locale(identifier: "en_US")
    let container: ModelContainer
    let business = BusinessContext(electricityRateMicros: 150_000, laborRateMicros: 25_000_000)
    var context: ModelContext { container.mainContext }
    var production: ProductionService { ProductionService(context: context) }
    var quotes: QuoteService { QuoteService(context: context) }
    var money: MoneyService { MoneyService(context: context) }

    init() throws {
        container = try AppDatabase.makeContainer(at: .inMemory)
    }

    func material(spools: [(grams: String, price: String)]) throws -> Material {
        var draft = MaterialDraft(locale: us)
        draft.brand = "Brand"
        draft.colorName = "Black"
        let service = InventoryService(context: context)
        let material = try service.save(draft.validated(locale: us).get(), to: nil, firstStock: nil, currencyCode: "USD")
        for (index, spool) in spools.enumerated() {
            var stock = PurchaseDraft()
            stock.amount = spool.grams
            stock.price = spool.price
            stock.date = Date(timeIntervalSinceReferenceDate: Double(index) * 86_400)
            try service.addStock(stock.validated(currencyCode: "USD", locale: us).get(), to: material, currencyCode: "USD")
        }
        return material
    }

    func printer() throws -> Printer {
        var draft = PrinterDraft(defaultRateMicros: 750_000, locale: us)
        draft.name = "Printer A"
        draft.watts = "200"
        return try PrinterService(context: context)
            .save(draft.validated(currencyCode: "USD", locale: us).get(), to: nil, currencyCode: "USD")
    }

    func customer() throws -> Customer {
        var draft = CustomerDraft()
        draft.name = "Dana Reyes"
        draft.address = "12 Main Street\nAustin, TX"
        return try CustomerService(context: context).save(draft.validated().get(), to: nil)
    }

    /// 250 g, 10 h at 200 W: $5.50 material, $0.30 electricity, $7.50 printer.
    func calculation(quantity: String = "1", fixedJobPrice: String? = nil, _ material: Material, _ printer: Printer) throws -> Calculation {
        var draft = CalculatorDraft(technology: .fdm, business: business, locale: us)
        draft.name = "Wall bracket"
        draft.details = "Black, 5 mm thick"
        draft.quantity = quantity
        draft.use(material, forRow: draft.materials[0].id, currencyCode: "USD", locale: us)
        draft.materials[0].amount = "250"
        draft.use(printer, currencyCode: "USD", locale: us)
        draft.numbers[.printingHours] = "10"
        draft.numbers[.markup] = "100"
        if let fixedJobPrice {
            draft.mode = .fixedJobPrice
            draft.numbers[.fixedPrice] = fixedJobPrice
        }
        let evaluation = draft.evaluate(currencyCode: "USD", locale: us)
        return try CalculationStore(context: context).save(
            name: draft.name, technology: .fdm, quantity: evaluation.quantity, saved: try #require(evaluation.saved),
            result: try #require(evaluation.result), currencyCode: "USD", to: nil
        )
    }

    func job(_ material: Material, _ printer: Printer?, grams: String = "250", quantity: String = "4") throws -> PrintJob {
        var project = ProjectDraft()
        project.name = "Project"
        let saved = try production.save(project.validated().get(), customer: nil, to: nil)
        var part = PartDraft()
        part.name = "Bracket"
        part.quantity = quantity
        try production.save(part.validated().get(), to: nil, in: saved)
        var draft = JobDraft(part: saved.parts[0])
        draft.hours = "10"
        draft.printerID = printer?.id
        draft.materials = [MaterialAmountRow(materialID: material.id, amount: grams)]
        return try production.save(
            draft.validated(currencyCode: "USD", locale: us).get(), to: nil, in: saved.parts[0], currencyCode: "USD"
        )
    }

    func record(_ job: PrintJob, _ change: (inout RunDraft) -> Void = { _ in }) throws -> PrintRun {
        var draft = RunDraft(job: job, locale: us)
        change(&draft)
        return try production.record(draft.validated(currencyCode: "USD", locale: us).get(), for: job, business: business)
    }
}

@MainActor
@Suite struct PrintRunTests {
    private let shop: Shop

    init() throws { shop = try Shop() }

    @Test func recordingAPrintUpdatesStockCostHoursAndProgressTogether() throws {
        let material = try shop.material(spools: [("1000", "22")])
        let printer = try shop.printer()
        let job = try shop.job(material, printer)
        #expect(material.remainingMicros == 1_000_000_000, "Planning must not use stock")

        let run = try shop.record(job) {
            $0.laborHours = "0.5"
            $0.otherCosts = "1.20"
        }
        #expect(material.remainingMicros == 750_000_000)
        // 5.50 material + 0.30 electricity + 7.50 printer + 12.50 labor + 1.20 other.
        #expect(run.actualCostMinor == 2700)
        #expect(printer.totalHoursMicros == 10_000_000)
        #expect(job.status == .completed)
        #expect(job.part?.project?.status == .inProduction)
        #expect(run.usages.first?.reason == .print)
    }

    @Test func usesTheOldestSpoolFirstThenTheNext() throws {
        let material = try shop.material(spools: [("100", "5"), ("1000", "20")])
        let job = try shop.job(material, nil)
        let run = try shop.record(job)
        let byDate = material.purchases.sorted { $0.purchaseDate < $1.purchaseDate }
        #expect(byDate.map(\.remainingMicros) == [0, 850_000_000])
        // All of the $5 spool and 15% of the $20 one.
        #expect(run.actualCostMinor == 500 + 300)
        #expect(run.usages.count == 2)
    }

    @Test func aChosenSpoolIsTheOnlyOneUsed() throws {
        let material = try shop.material(spools: [("100", "5"), ("1000", "20")])
        let job = try shop.job(material, nil)
        let newer = try #require(material.purchases.max { $0.purchaseDate < $1.purchaseDate })
        _ = try shop.record(job) { $0.uses[0].purchaseID = newer.id }
        #expect(newer.remainingMicros == 750_000_000)
        #expect(material.remainingMicros == 850_000_000)
    }

    @Test func tooLittleStockChangesNothingAtAll() throws {
        let material = try shop.material(spools: [("200", "5")])
        let job = try shop.job(material, try shop.printer())
        #expect(throws: ServiceError.notEnoughStock) { try shop.record(job) }
        #expect(material.remainingMicros == 200_000_000)
        #expect(job.runs.isEmpty)
        #expect(job.status == .queued)
        #expect(job.part?.project?.status == .planning)
        #expect(try shop.context.fetchCount(FetchDescriptor<PrintRun>()) == 0)
        #expect(try shop.context.fetchCount(FetchDescriptor<MaterialUsage>()) == 0)
    }

    @Test func failedPrintsCostMoneyButMakeNoPieces() throws {
        let material = try shop.material(spools: [("1000", "22")])
        let job = try shop.job(material, nil)
        let failed = try shop.record(job) {
            $0.outcome = .failed
            $0.uses[0].amount = "100"
        }
        #expect(failed.goodPieces == 0)
        #expect(failed.usages.first?.reason == .failedPrint)
        #expect(job.status == .printing)

        let again = RunDraft(job: job, locale: shop.us)
        #expect(again.isReprint)
        #expect(again.pieces == "4")
        _ = try shop.record(job)
        let summary = ProjectSummary(try #require(job.part?.project), currencyCode: "USD")
        #expect(summary.failedCostMinor == 220)
        #expect(summary.actualCostMinor == 220 + 550)
        #expect(summary.piecesDone == 4)
    }

    @Test func removingAPrintPutsEverythingBack() throws {
        let material = try shop.material(spools: [("100", "5"), ("1000", "20")])
        let printer = try shop.printer()
        let job = try shop.job(material, printer)
        let run = try shop.record(job)
        try shop.production.undo(run)
        #expect(material.purchases.allSatisfy { $0.remainingMicros == $0.originalMicros })
        #expect(printer.totalHoursMicros == 0)
        #expect(job.status == .queued)
        #expect(job.runs.isEmpty)
        #expect(try shop.context.fetchCount(FetchDescriptor<MaterialUsage>()) == 0)
        #expect(try shop.context.fetchCount(FetchDescriptor<PrintRun>()) == 0)
    }

    @Test func workWithRecordedPrintsCannotBeDeleted() throws {
        let job = try shop.job(try shop.material(spools: [("1000", "22")]), nil)
        let project = try #require(job.part?.project)
        let run = try shop.record(job)
        #expect(throws: ServiceError.self) { try shop.production.delete(project) }
        #expect(throws: ServiceError.self) { try shop.production.delete(try #require(job.part)) }
        #expect(throws: ServiceError.self) { try shop.production.delete(job) }
        try shop.production.undo(run)
        try shop.production.delete(project)
        #expect(try shop.context.fetchCount(FetchDescriptor<PrintJob>()) == 0)
        #expect(try shop.context.fetchCount(FetchDescriptor<Material>()) == 1)
    }

    @Test func extraPiecesOfOnePartDoNotHideMissingOnes() throws {
        let job = try shop.job(try shop.material(spools: [("1000", "22")]), nil)
        let project = try #require(job.part?.project)
        var second = PartDraft()
        second.name = "Cover"
        second.quantity = "4"
        try shop.production.save(second.validated().get(), to: nil, in: project)
        _ = try shop.record(job) { $0.pieces = "10" }
        let summary = ProjectSummary(project, currencyCode: "USD")
        #expect(summary.piecesDone == 4)
        #expect(summary.piecesNeeded == 8)
    }
}

@MainActor
@Suite struct QuoteTests {
    private let shop: Shop

    init() throws { shop = try Shop() }

    private func quote(_ change: (inout QuoteDraft) -> Void) throws -> Quote {
        var draft = QuoteDraft(settings: try SettingsService(context: shop.context).current(), locale: shop.us)
        change(&draft)
        let customer = try shop.context.fetch(FetchDescriptor<Customer>()).first { $0.id == draft.customerID }
        return try shop.quotes.save(
            try #require(draft.evaluate(currencyCode: "USD", locale: shop.us).values),
            customer: customer, to: nil, currencyCode: "USD"
        )
    }

    private func pay(_ quote: Quote, _ amount: String? = nil) throws {
        var draft = PaymentDraft(quote: quote, locale: shop.us)
        if let amount { draft.amount = amount }
        try shop.money.recordPayment(
            draft.validated(quote: quote, currencyCode: "USD", locale: shop.us).get(),
            quote: quote, project: nil, currencyCode: "USD"
        )
    }

    /// The exit check for this phase: quote, project, print and payment, with stock used once.
    @Test func quoteToProjectToPrintToPayment() throws {
        let material = try shop.material(spools: [("1000", "22")])
        let calculation = try shop.calculation(quantity: "2", material, try shop.printer())
        #expect(calculation.totalCostMinor == 1330)
        let customer = try shop.customer()
        let quote = try quote {
            $0.add(calculation, currencyCode: "USD", locale: shop.us)
            $0.customerID = customer.id
            $0.taxRate = "8.25"
        }
        #expect(quote.number == "Q-0001")
        #expect(quote.totals.beforeTaxMinor == 2660)
        #expect(quote.totals.taxMinor == 219)

        try shop.quotes.setStatus(.sent, quote)
        let project = try shop.quotes.startProject(from: quote)
        #expect(quote.status == .accepted)
        #expect(project.customer?.name == "Dana Reyes")
        #expect(try shop.quotes.startProject(from: quote).id == project.id, "A second tap must not make a second project")
        let job = try #require(project.jobs.first)
        #expect(job.plannedQuantity == 2)
        #expect(job.estimatedCostMinor == 1330)
        #expect(job.materials.first?.plannedMicros == 250_000_000)
        #expect(material.remainingMicros == 1_000_000_000)
        #expect(material.neededMicros == 250_000_000)
        #expect(material.shortfallMicros == 0)
        job.materials.first?.plannedMicros = 1_200_000_000
        #expect(material.shortfallMicros == 200_000_000)
        #expect(DashboardSummary(materials: [material], printers: [], currencyCode: "USD").shortForJobs.map(\.id) == [material.id])
        job.materials.first?.plannedMicros = 250_000_000

        // Nothing is revenue until money arrives.
        #expect(ProjectSummary(project, currencyCode: "USD").receivedMinor == 0)
        _ = try shop.record(job)
        #expect(material.remainingMicros == 750_000_000)

        #expect(material.neededMicros == 0, "Finished pieces need no more material")

        try pay(quote, "10")
        let invoice = QuoteDocument(quote: quote, settings: nil, kind: .invoice)
        #expect(invoice.number == "INV-0001")
        #expect(invoice.total.label == "Balance due")
        #expect(invoice.total.value == DisplayFormat.money(minor: quote.balanceMinor, currencyCode: "USD"))
        #expect(invoice.totals.contains { $0.label.hasPrefix("Paid") && $0.value.contains("10") })
        let pages = try #require(PDFDocument(data: PDFService.data(for: invoice)))
        let words = pages.page(at: 0)?.string ?? ""
        for expected in ["INVOICE", "INV-0001", "BILL TO", "Balance due"] { #expect(words.contains(expected), "\(expected) is missing") }
        try pay(quote)
        #expect(QuoteDocument(quote: quote, settings: nil, kind: .invoice).total.label == "Paid in full")
        #expect(QuoteDocument(quote: quote, settings: nil).total.label == "Total")
        #expect(quote.balanceMinor == 0)
        #expect(quote.revenue.reduce(0) { $0 + $1.taxMinor } == 219)
        let summary = ProjectSummary(project, currencyCode: "USD")
        #expect(summary.receivedMinor == 2660)
        #expect(summary.actualCostMinor == 1330)
        #expect(summary.profitSoFarMinor == 1330)

        let dashboard = DashboardSummary(
            materials: [material], printers: [], projects: [project], quotes: [quote], currencyCode: "USD"
        )
        let month = try #require(ReportPeriod.month.interval(containing: .now))
        let report = AnalyticsReport(
            ReportRecords(materials: [material], projects: [project], quotes: [quote], runs: project.runs, revenue: quote.revenue),
            interval: month, currencyCode: "USD"
        )
        #expect(report.revenueMinor == 2660)
        #expect(report.productionCostMinor == 1330)
        #expect(report.profitMinor == 1330)
        #expect(dashboard.openQuotes.isEmpty)
    }

    @Test func overpaymentAndDeletingPaidQuotesAreRefused() throws {
        let quote = try quote { $0.lines[0].title = "Print"; $0.lines[0].price = "50" }
        #expect(throws: (any Error).self) { try pay(quote, "50.01") }
        try pay(quote, "20")
        #expect(quote.balanceMinor == 3000)
        #expect(throws: ServiceError.self) { try shop.quotes.delete(quote) }
        try shop.money.delete(try #require(quote.revenue.first))
        #expect(quote.balanceMinor == 5000)
        try shop.quotes.delete(quote)
        #expect(try shop.context.fetchCount(FetchDescriptor<QuoteLineItem>()) == 0)
    }

    @Test func acceptedQuotesAreLocked() throws {
        let quote = try quote { $0.lines[0].title = "Print"; $0.lines[0].price = "50" }
        try shop.quotes.setStatus(.accepted, quote)
        let values = try #require(QuoteDraft(quote: quote, locale: shop.us).evaluate(currencyCode: "USD", locale: shop.us).values)
        #expect(throws: ServiceError.quoteIsLocked) {
            try shop.quotes.save(values, customer: nil, to: quote, currencyCode: "USD")
        }
    }

    @Test func numbersAreNeverReused() throws {
        let first = try quote { $0.lines[0].title = "A"; $0.lines[0].price = "1" }
        try shop.quotes.delete(first)
        let second = try quote { $0.lines[0].title = "B"; $0.lines[0].price = "2" }
        #expect(second.number == "Q-0002")
        let copy = try shop.quotes.duplicate(second)
        #expect(copy.number == "Q-0003")
        #expect(copy.status == .draft)
        #expect(copy.totals.totalMinor == second.totals.totalMinor)
        #expect(second.lineItems.count == 1)
    }

    @Test func sentQuotesExpireAfterTheirLastDay() throws {
        let quote = try quote { $0.lines[0].title = "A"; $0.lines[0].price = "1" }
        let end = try #require(quote.expirationDate)
        try shop.quotes.setStatus(.sent, quote)
        #expect(quote.displayStatus(now: end.addingTimeInterval(3600)) == .sent)
        #expect(quote.displayStatus(now: end.addingTimeInterval(3 * 86_400)) == .expired)
        try shop.quotes.setStatus(.accepted, quote)
        #expect(quote.displayStatus(now: end.addingTimeInterval(3 * 86_400)) == .accepted)
    }

    @Test func aLotPriceKeepsItsExactTotal() throws {
        let calculation = try shop.calculation(quantity: "3", fixedJobPrice: "100", try shop.material(spools: [("1000", "22")]), try shop.printer())
        let quote = try quote { $0.add(calculation, currencyCode: "USD", locale: shop.us) }
        #expect(quote.totals.totalMinor == 10_000)
        let project = try shop.quotes.startProject(from: quote)
        #expect(project.parts.first?.quantity == 3)
        #expect(project.jobs.first?.estimatedCostMinor == calculation.totalCostMinor)
    }

    @Test func editingKeepsTheCalculationLinkAndOrder() throws {
        let calculation = try shop.calculation(try shop.material(spools: [("1000", "22")]), try shop.printer())
        let quote = try quote {
            $0.add(calculation, currencyCode: "USD", locale: shop.us)
            $0.lines.append(.init(title: "Shipping box", price: "3"))
        }
        var draft = QuoteDraft(quote: quote, locale: shop.us)
        draft.lines[1].quantity = "2"
        try shop.quotes.save(
            try #require(draft.evaluate(currencyCode: "USD", locale: shop.us).values), customer: nil, to: quote, currencyCode: "USD"
        )
        #expect(quote.sortedLines.map(\.title) == ["Wall bracket", "Shipping box"])
        #expect(quote.sortedLines[0].calculation?.id == calculation.id)
        #expect(quote.sortedLines[1].quantity == 2)
        #expect(try shop.context.fetchCount(FetchDescriptor<QuoteLineItem>()) == 2)
    }

    @Test func badQuotesExplainWhatToFix() {
        var draft = QuoteDraft(settings: nil, locale: shop.us)
        draft.lines[0].price = "10"
        draft.lines[0].discount = "11"
        draft.discount = "5"
        draft.taxRate = "101"
        let evaluation = draft.evaluate(currencyCode: "USD", locale: shop.us)
        #expect(evaluation.values == nil)
        let id = draft.lines[0].id
        #expect(Set(evaluation.errors.keys) == [.title(id), .lineDiscount(id), .discount, .tax])
    }

    @Test func coveredExpensesLowerProfitOnlyOnce() throws {
        for (title, covered) in [("Power bill", true), ("Software", false)] {
            var draft = ExpenseDraft()
            draft.title = title
            draft.amount = "40"
            draft.isCoveredByJobCosts = covered
            try shop.money.save(draft.validated(currencyCode: "USD", locale: shop.us).get(), project: nil, to: nil, currencyCode: "USD")
        }
        let report = AnalyticsReport(
            ReportRecords(expenses: try shop.context.fetch(FetchDescriptor<Expense>())),
            interval: try #require(ReportPeriod.month.interval(containing: .now)), currencyCode: "USD"
        )
        #expect(report.paidOutMinor == 8000)
        #expect(report.profitMinor == -4000)
    }
}

@MainActor
@Suite struct PDFTests {
    private func sample(items: Int, longText: Bool) -> QuoteDocument {
        var document = QuoteDocument()
        document.businessName = "Test Prints"
        document.businessLines = ["100 Market Street", "Austin, TX 78701", "hello@example.com"]
        document.logo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 90)).pngData { context in
            UIColor.systemIndigo.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 300, height: 90), cornerRadius: 20).fill()
        }
        document.number = "Q-0042"
        document.title = "Replacement brackets"
        document.dates = [("Date", "Dec 23, 2026"), ("Valid until", "Jan 22, 2027")]
        document.customerLines = ["Dana Reyes", "Reyes Workshop", "12 Main Street", "Austin, TX"]
        document.lines = (1...items).map {
            .init(
                title: "Item \($0)", details: $0 % 3 == 0 ? "Black PETG, 5 mm walls, printed flat for strength, edges cleaned by hand and checked against the drawing" : "",
                quantity: "10", unitPrice: "$36.83", discount: $0 == 1 ? "Discount $18.30" : "", total: "$368.30"
            )
        }
        document.totals = [("Subtotal", "$400.00"), ("Discount", "−$40.00"), ("Shipping", "$15.00"), ("Sales tax (8.25%)", "$30.94")]
        document.total = ("Total", "$405.94")
        document.notes = "Ready about two weeks after approval."
        document.terms = longText
            ? (1...60).map { "\($0). This term is long enough to wrap onto a second line so that the page break logic is tested with ordinary wrapped paragraphs of text." }.joined(separator: "\n")
            : "Half due on approval, the rest on delivery."
        return document
    }

    private func text(_ document: PDFDocument) -> String {
        (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
    }

    @Test func shortQuoteFitsOnePage() throws {
        let data = PDFService.data(for: sample(items: 3, longText: false), pageSize: PDFService.pageSize(region: "US"))
        Attachment.record([UInt8](data), named: "quote-short.pdf")
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount == 1)
        let words = text(pdf)
        for expected in ["Test Prints", "Q-0042", "Dana Reyes", "$405.94", "Sales tax (8.25%)", "Page 1 of 1", "Half due on approval"] {
            #expect(words.contains(expected), "\(expected) is missing")
        }
    }

    @Test func longQuotesLoseNothingAcrossPages() throws {
        let data = PDFService.data(for: sample(items: 45, longText: true), pageSize: PDFService.pageSize(region: "DE"))
        Attachment.record([UInt8](data), named: "quote-long.pdf")
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount > 2)
        let words = text(pdf)
        for item in 1...45 { #expect(words.contains("Item \(item)"), "Item \(item) is missing") }
        for term in 1...60 { #expect(words.contains("\(term). This term"), "Term \(term) is missing") }
        #expect(words.contains("Page \(pdf.pageCount) of \(pdf.pageCount)"))
        #expect(pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 595, height: 842))
    }
}
