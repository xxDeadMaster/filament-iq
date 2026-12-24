import FilamentIQCore
import Foundation

struct CustomerDraft: Equatable {
    enum Field: Hashable { case name, email }
    struct Values { var name, businessName, email, phone, address, notes: String }

    var name = ""
    var businessName = ""
    var email = ""
    var phone = ""
    var address = ""
    var notes = ""

    init() {}

    init(customer: Customer) {
        name = customer.name
        businessName = customer.businessName
        email = customer.email
        phone = customer.phone
        address = customer.address
        notes = customer.notes
    }

    func validated() -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>()
        if !email.trimmed.isEmpty && !SettingsDraft.looksLikeEmail(email.trimmed) {
            check.fail(.email, "Enter an address such as name@example.com.")
        }
        let values = Values(
            name: check.required(name, .name, "Enter the customer's name."), businessName: businessName.trimmed,
            email: email.trimmed, phone: phone.trimmed, address: address.trimmed, notes: notes.trimmed
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

struct QuoteDraft: Equatable {
    enum Field: Hashable {
        case lines, discount, fees, tax, expiration
        case title(UUID), quantity(UUID), price(UUID), lineDiscount(UUID)
    }

    struct Line: Equatable, Identifiable {
        var id = UUID()
        var title = ""
        var details = ""
        var quantity = "1"
        var price = ""
        var discount = ""
        var calculationID: UUID?
    }

    struct LineValues {
        var title, details: String
        var quantity, unitPriceMinor, discountMinor: Int
        var calculationID: UUID?
    }

    struct Values {
        var title, feesLabel, taxName, terms, notes: String
        var issueDate: Date
        var expirationDate: Date?
        var discountMinor, feesMinor, taxRateMicros: Int
        var lines: [LineValues]
        var totals: QuoteTotals
    }

    var title = ""
    var customerID: UUID?
    var issueDate = Calendar.current.startOfDay(for: .now)
    var expires = true
    var expirationDate = Calendar.current.startOfDay(for: .now)
    var lines: [Line] = []
    var discount = ""
    var fees = ""
    var feesLabel = ""
    var taxName = ""
    var taxRate = ""
    var terms = ""
    var notes = ""

    init(settings: BusinessSettings?, customerID: UUID? = nil, locale: Locale = .current) {
        self.customerID = customerID
        lines = [Line()]
        guard let settings else { return }
        expirationDate = Calendar.current.date(byAdding: .day, value: settings.quoteValidityDays, to: issueDate) ?? issueDate
        taxName = settings.taxName
        taxRate = FormText.micros(settings.taxRateMicros, multiplier: 100, locale: locale)
        terms = settings.quoteTerms
    }

    init(quote: Quote, locale: Locale = .current) {
        title = quote.title
        customerID = quote.customer?.id
        issueDate = quote.issueDate
        expires = quote.expirationDate != nil
        expirationDate = quote.expirationDate ?? quote.issueDate
        lines = quote.sortedLines.map {
            Line(
                id: $0.id, title: $0.title, details: $0.details, quantity: String($0.quantity),
                price: FormText.money($0.unitPriceMinor, currencyCode: quote.currencyCode, locale: locale),
                discount: FormText.money($0.discountMinor, currencyCode: quote.currencyCode, locale: locale),
                calculationID: $0.calculation?.id
            )
        }
        discount = FormText.money(quote.discountMinor, currencyCode: quote.currencyCode, locale: locale)
        fees = FormText.money(quote.feesMinor, currencyCode: quote.currencyCode, locale: locale)
        feesLabel = quote.feesLabel
        taxName = quote.taxName
        taxRate = FormText.micros(quote.taxRateMicros, multiplier: 100, locale: locale)
        terms = quote.terms
        notes = quote.notes
    }

    /// Adds the price a calculation reached. Returns false when it uses another currency.
    @discardableResult
    mutating func add(_ calculation: Calculation, currencyCode: String, locale: Locale = .current) -> Bool {
        guard calculation.currencyCode == currencyCode else { return false }
        var line = Line()
        line.title = calculation.name
        line.details = calculation.savedInput?.details ?? ""
        line.calculationID = calculation.id
        if let price = calculation.savedResult?.price, price.unitPriceIsExact {
            line.quantity = String(calculation.quantity)
            line.price = FormText.money(price.unitPriceMinor, currencyCode: currencyCode, locale: locale)
        } else {
            // A job price that does not divide evenly is quoted as one lot, so the total stays right.
            line.title += " (\(calculation.quantity) pieces)"
            line.price = FormText.money(calculation.totalPriceMinor, currencyCode: currencyCode, locale: locale)
        }
        if lines.count == 1, lines[0] == Line(id: lines[0].id) { lines = [] }
        lines.append(line)
        if customerID == nil { customerID = calculation.customer?.id }
        if title.isEmpty { title = calculation.name }
        return true
    }

    struct Evaluation {
        var errors: [Field: String] = [:]
        var values: Values?
    }

    func evaluate(currencyCode: String, locale: Locale = .current) -> Evaluation {
        var check = FormCheck<Field>(locale: locale)
        if lines.isEmpty { check.fail(.lines, "Add at least one item.") }
        let checked = lines.map { line -> LineValues in
            let quantity = check.wholeNumber(line.quantity, .quantity(line.id), range: 1...1_000_000)
            let price = check.money(line.price, .price(line.id), currencyCode: currencyCode)
            let discount = check.money(line.discount, .lineDiscount(line.id), currencyCode: currencyCode)
            if discount > quantity * price { check.fail(.lineDiscount(line.id), "Enter the item total or less.") }
            return LineValues(
                title: check.required(line.title, .title(line.id), "Enter what this item is."),
                details: line.details.trimmed, quantity: quantity, unitPriceMinor: price, discountMinor: discount,
                calculationID: line.calculationID
            )
        }
        let subtotal = checked.reduce(0) { $0 + max(0, $1.quantity * $1.unitPriceMinor - $1.discountMinor) }
        let discountMinor = check.money(discount, .discount, currencyCode: currencyCode)
        if discountMinor > subtotal { check.fail(.discount, "Enter the subtotal or less.") }
        let feesMinor = check.money(fees, .fees, currencyCode: currencyCode)
        let tax = check.percentMicros(taxRate, .tax, maximum: 100)
        if expires && expirationDate < issueDate { check.fail(.expiration, "Choose a date after the quote date.") }

        let totals = try? QuoteTotals(
            lines: checked.map {
                QuoteLineAmount(quantity: $0.quantity, unitPriceMinor: $0.unitPriceMinor, discountMinor: $0.discountMinor)
            },
            discountMinor: discountMinor, feesMinor: feesMinor, taxRate: Micros.decimal(tax), currencyCode: currencyCode
        )
        if totals == nil && check.messages.isEmpty { check.fail(.lines, "These amounts are too large.") }
        guard check.messages.isEmpty, let totals else { return Evaluation(errors: check.messages) }
        return Evaluation(values: Values(
            title: title.trimmed, feesLabel: feesLabel.trimmed, taxName: taxName.trimmed, terms: terms.trimmed,
            notes: notes.trimmed, issueDate: issueDate, expirationDate: expires ? expirationDate : nil,
            discountMinor: discountMinor, feesMinor: feesMinor, taxRateMicros: tax, lines: checked, totals: totals
        ))
    }
}

struct PaymentDraft: Equatable {
    enum Field: Hashable { case amount, tax }
    struct Values {
        var amountMinor, taxMinor: Int
        var date: Date
        var notes: String
    }

    var amount = ""
    /// Nil until the user types here. Until then the quote's share of tax is used.
    var tax: String?
    var date = Date.now
    var notes = ""

    init(quote: Quote? = nil, locale: Locale = .current) {
        guard let quote else { return }
        amount = FormText.money(max(quote.balanceMinor, 0), currencyCode: quote.currencyCode, locale: locale)
    }

    func suggestedTax(quote: Quote?, currencyCode: String, locale: Locale = .current) -> Int {
        guard let quote, let value = try? DecimalInput.parse(amount, maximum: 10_000_000, locale: locale),
              let minor = try? Money(amount: value, currencyCode: currencyCode).minorUnits
        else { return 0 }
        return quote.totals.taxMinor(inPayment: minor, alreadyPaidMinor: quote.paidMinor)
    }

    func validated(quote: Quote?, currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        let amountMinor = check.money(amount, .amount, currencyCode: currencyCode)
        if amountMinor <= 0 { check.fail(.amount, "Enter the amount received.") }
        if let quote, amountMinor > quote.balanceMinor {
            check.fail(.amount, ServiceError.moreThanBalance.localizedDescription)
        }
        let taxMinor = tax.map { check.money($0, .tax, currencyCode: currencyCode) }
            ?? suggestedTax(quote: quote, currencyCode: currencyCode, locale: locale)
        if taxMinor > amountMinor { check.fail(.tax, "Enter the amount received or less.") }
        let values = Values(amountMinor: amountMinor, taxMinor: taxMinor, date: date, notes: notes.trimmed)
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

struct ExpenseDraft: Equatable {
    enum Field: Hashable { case title, amount }
    struct Values {
        var title, notes: String
        var amountMinor: Int
        var category: ExpenseCategory
        var date: Date
        var isCoveredByJobCosts: Bool
    }

    var title = ""
    var amount = ""
    var category = ExpenseCategory.other
    var date = Date.now
    var isCoveredByJobCosts = false
    var notes = ""
    var projectID: UUID?

    init(projectID: UUID? = nil) { self.projectID = projectID }

    init(expense: Expense, locale: Locale = .current) {
        title = expense.title
        amount = FormText.money(expense.amountMinor, currencyCode: expense.currencyCode, locale: locale)
        category = expense.category
        date = expense.date
        isCoveredByJobCosts = expense.isCoveredByJobCosts
        notes = expense.notes
        projectID = expense.project?.id
    }

    func validated(currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        let amountMinor = check.money(amount, .amount, currencyCode: currencyCode)
        if amountMinor <= 0 { check.fail(.amount, "Enter the amount spent.") }
        let values = Values(
            title: check.required(title, .title, "Enter what this was for."), notes: notes.trimmed,
            amountMinor: amountMinor, category: category, date: date, isCoveredByJobCosts: isCoveredByJobCosts
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}
