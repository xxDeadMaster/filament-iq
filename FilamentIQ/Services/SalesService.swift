import FilamentIQCore
import Foundation
import SwiftData

@MainActor
struct CustomerService {
    let context: ModelContext

    @discardableResult
    func save(_ values: CustomerDraft.Values, to existing: Customer?) throws -> Customer {
        let customer = existing ?? Customer(name: values.name)
        if existing == nil { context.insert(customer) }
        customer.name = values.name
        customer.businessName = values.businessName
        customer.email = values.email
        customer.phone = values.phone
        customer.address = values.address
        customer.notes = values.notes
        customer.updatedAt = .now
        context.log(existing == nil ? .recordAdded : .recordUpdated,
                    "\(customer.name) \(existing == nil ? "added" : "updated")", customer.id)
        try context.saveOrUndo()
        return customer
    }

    func setArchived(_ archived: Bool, _ customer: Customer) throws {
        customer.isArchived = archived
        customer.updatedAt = .now
        try context.saveOrUndo()
    }

    func delete(_ customer: Customer) throws {
        guard customer.canBeDeleted else { throw ServiceError.hasHistory(customer.name) }
        context.log(.recordDeleted, "\(customer.name) deleted", nil)
        context.delete(customer)
        try context.saveOrUndo()
    }
}

extension Customer {
    var canBeDeleted: Bool { projects.isEmpty && quotes.isEmpty && revenue.isEmpty && calculations.isEmpty }
}

@MainActor
struct QuoteService {
    let context: ModelContext

    /// New quotes take the next number, which is never handed out twice.
    @discardableResult
    func save(
        _ values: QuoteDraft.Values, customer: Customer?, to existing: Quote?, currencyCode: String
    ) throws -> Quote {
        if existing?.status == .accepted { throw ServiceError.quoteIsLocked }
        let quote: Quote
        if let existing {
            quote = existing
        } else {
            quote = Quote(number: try nextNumber(), currencyCode: currencyCode)
            context.insert(quote)
        }
        quote.title = values.title
        quote.customer = customer
        quote.issueDate = values.issueDate
        quote.expirationDate = values.expirationDate
        quote.discountMinor = values.discountMinor
        quote.feesMinor = values.feesMinor
        quote.feesLabel = values.feesLabel
        quote.taxName = values.taxName
        quote.taxRateMicros = values.taxRateMicros
        quote.terms = values.terms
        quote.notes = values.notes
        quote.updatedAt = .now

        let calculations = try context.fetch(FetchDescriptor<Calculation>())
        for old in quote.lineItems { context.delete(old) }
        for (index, line) in values.lines.enumerated() {
            let item = QuoteLineItem(
                title: line.title, quantity: line.quantity, unitPriceMinor: line.unitPriceMinor, sortOrder: index
            )
            context.insert(item)
            item.details = line.details
            item.discountMinor = line.discountMinor
            item.calculation = calculations.first { $0.id == line.calculationID }
            item.quote = quote
        }
        context.log(existing == nil ? .recordAdded : .recordUpdated,
                    "Quote \(quote.number) \(existing == nil ? "created" : "updated")", quote.id)
        try context.saveOrUndo()
        return quote
    }

    func setStatus(_ status: QuoteStatus, _ quote: Quote) throws {
        guard status != quote.status else { return }
        quote.status = status
        quote.updatedAt = .now
        context.log(.quoteStatusChanged, "Quote \(quote.number): \(status.label.lowercased())", quote.id)
        try context.saveOrUndo()
    }

    func duplicate(_ original: Quote, now: Date = .now) throws -> Quote {
        let copy = Quote(number: try nextNumber(), currencyCode: original.currencyCode)
        context.insert(copy)
        copy.title = original.title
        copy.customer = original.customer
        copy.issueDate = Calendar.current.startOfDay(for: now)
        // Keep the same number of days to decide, counted from today.
        if let end = original.expirationDate {
            copy.expirationDate = copy.issueDate.addingTimeInterval(max(0, end.timeIntervalSince(original.issueDate)))
        }
        copy.discountMinor = original.discountMinor
        copy.feesMinor = original.feesMinor
        copy.feesLabel = original.feesLabel
        copy.taxName = original.taxName
        copy.taxRateMicros = original.taxRateMicros
        copy.terms = original.terms
        copy.notes = original.notes
        for line in original.sortedLines {
            let item = QuoteLineItem(
                title: line.title, quantity: line.quantity, unitPriceMinor: line.unitPriceMinor, sortOrder: line.sortOrder
            )
            context.insert(item)
            item.details = line.details
            item.discountMinor = line.discountMinor
            item.calculation = line.calculation
            item.quote = copy
        }
        context.log(.recordAdded, "Quote \(copy.number) copied from \(original.number)", copy.id)
        try context.saveOrUndo()
        return copy
    }

    func delete(_ quote: Quote) throws {
        guard quote.revenue.isEmpty else { throw ServiceError.hasPayments("Quote \(quote.number)") }
        context.log(.recordDeleted, "Quote \(quote.number) deleted", nil)
        context.delete(quote)
        try context.saveOrUndo()
    }

    /// Accepts the quote and sets up the work: a part for each line, and a print job for
    /// each line that came from a saved calculation.
    func startProject(from quote: Quote) throws -> Project {
        if let project = quote.project { return project }
        let project = Project(name: quote.title.isEmpty ? "Quote \(quote.number)" : quote.title)
        context.insert(project)
        project.customer = quote.customer
        project.status = .approved
        project.acceptedQuote = quote
        if quote.status != .accepted { quote.status = .accepted }
        for payment in quote.revenue { payment.project = project }

        let materials = try context.fetch(FetchDescriptor<Material>())
        let printers = try context.fetch(FetchDescriptor<Printer>())
        for line in quote.sortedLines {
            let source = line.calculation?.jobSource
            // A line sold as one lot still needs every piece in the lot printed.
            let isLot = line.calculation?.savedResult?.price.unitPriceIsExact == false
            let pieces = isLot ? line.quantity * (source?.quantity ?? 1) : line.quantity
            let part = ProjectPart(name: line.title, quantity: pieces, sortOrder: line.sortOrder)
            context.insert(part)
            part.project = project
            guard let source else { continue }
            let job = PrintJob(name: line.title, currencyCode: source.currencyCode)
            context.insert(job)
            job.plannedQuantity = part.quantity
            // The estimate was made for the calculation's quantity, so scale it to this line.
            let scale = Decimal(part.quantity) / Decimal(source.quantity)
            func scaled(_ value: Int) -> Int { NSDecimalNumber(decimal: (Decimal(value) * scale).rounded(toPlaces: 0)).intValue }
            job.estimatedHoursMicros = scaled(source.hoursMicros)
            job.estimatedCostMinor = scaled(source.costMinor)
            job.printer = printers.first { $0.id == source.printerID }
            for (index, need) in source.materials.enumerated() {
                guard let material = materials.first(where: { $0.id == need.materialID }) else { continue }
                let row = JobMaterial(plannedMicros: scaled(need.micros), sortOrder: index)
                context.insert(row)
                row.material = material
                row.job = job
            }
            job.part = part
        }
        context.log(.recordAdded, "\(project.name) started from quote \(quote.number)", project.id)
        try context.saveOrUndo()
        return project
    }

    private func nextNumber() throws -> String {
        let settings = try SettingsService(context: context).current()
        let taken = Set(try context.fetch(FetchDescriptor<Quote>()).map(\.number))
        var next = max(settings.nextQuoteNumber, 1)
        func text(_ value: Int) -> String { "Q-" + String(format: "%04d", value) }
        while taken.contains(text(next)) { next += 1 }
        settings.nextQuoteNumber = next + 1
        return text(next)
    }
}

/// The parts of a saved calculation that a print job needs.
struct JobSource {
    var quantity: Int
    var currencyCode: String
    var hoursMicros: Int
    var costMinor: Int
    var printerID: UUID?
    var materials: [(materialID: UUID, micros: Int)]
}

extension Calculation {
    var savedInput: SavedCalculation? {
        guard payloadVersion <= SavedCalculation.currentVersion else { return nil }
        return try? JSONDecoder().decode(SavedCalculation.self, from: inputPayload)
    }

    var savedResult: SavedResult? {
        guard payloadVersion <= SavedCalculation.currentVersion else { return nil }
        return try? JSONDecoder().decode(SavedResult.self, from: resultPayload)
    }

    var jobSource: JobSource? {
        guard let input = savedInput, let result = savedResult else { return nil }
        let basis = input.fdm?.basis ?? input.resin?.basis ?? .wholeJob
        let hours = (input.fdm?.printingHours ?? input.resin?.printingHours ?? 0) * (basis == .perPiece ? Decimal(quantity) : 1)
        return JobSource(
            quantity: max(quantity, 1), currencyCode: currencyCode, hoursMicros: Micros.from(hours) ?? 0,
            costMinor: totalCostMinor, printerID: input.fdm?.machine.printerID ?? input.resin?.machine.printerID,
            materials: result.cost.needs.compactMap { need in
                Micros.from(need.amount).map { (materialID: need.materialID, micros: $0) }
            }
        )
    }
}

enum QuoteDisplayStatus: String, CaseIterable {
    case draft = "Draft", sent = "Sent", accepted = "Accepted", rejected = "Rejected", expired = "Expired"
}

extension Quote {
    var sortedLines: [QuoteLineItem] { lineItems.sorted { $0.sortOrder < $1.sortOrder } }

    var totals: QuoteTotals {
        (try? QuoteTotals(
            lines: sortedLines.map {
                QuoteLineAmount(quantity: $0.quantity, unitPriceMinor: $0.unitPriceMinor, discountMinor: $0.discountMinor)
            },
            discountMinor: discountMinor, feesMinor: feesMinor, taxRate: Micros.decimal(taxRateMicros),
            currencyCode: currencyCode
        )) ?? .zero
    }

    var paidMinor: Int { revenue.reduce(0) { $0 + $1.amountBeforeTaxMinor + $1.taxMinor } }
    var balanceMinor: Int { totals.totalMinor - paidMinor }

    /// A sent quote expires by itself the day after its last valid day.
    func displayStatus(now: Date = .now) -> QuoteDisplayStatus {
        switch status {
        case .draft: .draft
        case .accepted: .accepted
        case .rejected: .rejected
        case .sent:
            if let expirationDate, expirationDate < Calendar.current.startOfDay(for: now) { .expired } else { .sent }
        }
    }
}

extension QuoteStatus {
    var label: String { rawValue.capitalized }
}

/// Money in and money out.
@MainActor
struct MoneyService {
    let context: ModelContext

    func recordPayment(_ values: PaymentDraft.Values, quote: Quote?, project: Project?, currencyCode: String) throws {
        if let quote, values.amountMinor > quote.balanceMinor { throw ServiceError.moreThanBalance }
        guard values.amountMinor > 0, (0...values.amountMinor).contains(values.taxMinor) else {
            throw ServiceError.amountOutOfRange
        }
        let payment = RevenueRecord(
            amountBeforeTaxMinor: values.amountMinor - values.taxMinor, taxMinor: values.taxMinor,
            currencyCode: currencyCode, receivedAt: values.date
        )
        context.insert(payment)
        payment.notes = values.notes
        payment.quote = quote
        payment.project = project ?? quote?.project
        payment.customer = quote?.customer ?? project?.customer
        let source = quote.map { "quote \($0.number)" } ?? project?.name ?? "other income"
        context.log(.paymentRecorded, "Payment received for \(source)", quote?.id ?? project?.id)
        try context.saveOrUndo()
    }

    func delete(_ payment: RevenueRecord) throws {
        context.delete(payment)
        try context.saveOrUndo()
    }

    func save(_ values: ExpenseDraft.Values, project: Project?, to existing: Expense?, currencyCode: String) throws {
        let expense = existing ?? Expense(
            title: values.title, amountMinor: values.amountMinor, currencyCode: currencyCode, category: values.category
        )
        if existing == nil { context.insert(expense) }
        expense.title = values.title
        expense.amountMinor = values.amountMinor
        expense.category = values.category
        expense.date = values.date
        expense.isCoveredByJobCosts = values.isCoveredByJobCosts
        expense.notes = values.notes
        expense.project = project
        try context.saveOrUndo()
    }

    func delete(_ expense: Expense) throws {
        context.delete(expense)
        try context.saveOrUndo()
    }
}
