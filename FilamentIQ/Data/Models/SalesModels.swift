import Foundation
import SwiftData

@Model
final class Customer {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var businessName: String = ""
    var email: String = ""
    var phone: String = ""
    var address: String = ""
    var notes: String = ""
    var isArchived: Bool = false
    var isDemo: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    @Relationship(deleteRule: .nullify, inverse: \Project.customer)
    var projects: [Project] = []

    @Relationship(deleteRule: .nullify, inverse: \Quote.customer)
    var quotes: [Quote] = []

    @Relationship(deleteRule: .nullify, inverse: \Calculation.customer)
    var calculations: [Calculation] = []

    @Relationship(deleteRule: .nullify, inverse: \RevenueRecord.customer)
    var revenue: [RevenueRecord] = []

    init(name: String) {
        self.name = name
    }
}

/// A saved calculator session. Inputs and result are frozen copies, so later
/// price changes never rewrite an old calculation.
@Model
final class Calculation {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var technologyRaw: String = PrintTechnology.fdm.rawValue
    var quantity: Int = 1
    var currencyCode: String = "USD"
    var totalCostMinor: Int = 0
    var totalPriceMinor: Int = 0
    var payloadVersion: Int = 1
    var inputPayload: Data = Data()
    var resultPayload: Data = Data()
    var isDemo: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var customer: Customer?

    @Relationship(deleteRule: .nullify, inverse: \QuoteLineItem.calculation)
    var quoteLines: [QuoteLineItem] = []

    init(name: String, technology: PrintTechnology, currencyCode: String) {
        self.name = name
        self.technologyRaw = technology.rawValue
        self.currencyCode = currencyCode
    }

    var technology: PrintTechnology {
        get { PrintTechnology(rawValue: technologyRaw) ?? .fdm }
        set { technologyRaw = newValue.rawValue }
    }
}

@Model
final class Quote {
    @Attribute(.unique) var id: UUID = UUID()
    var number: String = ""
    var title: String = ""
    var statusRaw: String = QuoteStatus.draft.rawValue
    var issueDate: Date = Date.now
    var expirationDate: Date?
    var currencyCode: String = "USD"
    var discountMinor: Int = 0
    var feesMinor: Int = 0
    var feesLabel: String = ""
    var taxName: String = ""
    var taxRateMicros: Int = 0
    var terms: String = ""
    var notes: String = ""
    var isDemo: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var customer: Customer?
    var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \QuoteLineItem.quote)
    var lineItems: [QuoteLineItem] = []

    @Relationship(deleteRule: .nullify, inverse: \RevenueRecord.quote)
    var revenue: [RevenueRecord] = []

    init(number: String, currencyCode: String) {
        self.number = number
        self.currencyCode = currencyCode
    }

    var status: QuoteStatus {
        get { QuoteStatus(rawValue: statusRaw) ?? .draft }
        set { statusRaw = newValue.rawValue }
    }
}

@Model
final class QuoteLineItem {
    @Attribute(.unique) var id: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var quantity: Int = 1
    var unitPriceMinor: Int = 0
    var discountMinor: Int = 0
    var sortOrder: Int = 0

    var quote: Quote?
    var calculation: Calculation?

    init(title: String, quantity: Int, unitPriceMinor: Int, sortOrder: Int = 0) {
        self.title = title
        self.quantity = quantity
        self.unitPriceMinor = unitPriceMinor
        self.sortOrder = sortOrder
    }
}

/// Money actually received. Quotes never count as revenue on their own.
@Model
final class RevenueRecord {
    @Attribute(.unique) var id: UUID = UUID()
    var receivedAt: Date = Date.now
    var amountBeforeTaxMinor: Int = 0
    var taxMinor: Int = 0
    var currencyCode: String = "USD"
    var notes: String = ""
    var isDemo: Bool = false

    var project: Project?
    var quote: Quote?
    var customer: Customer?

    init(amountBeforeTaxMinor: Int, taxMinor: Int, currencyCode: String, receivedAt: Date = .now) {
        self.amountBeforeTaxMinor = amountBeforeTaxMinor
        self.taxMinor = taxMinor
        self.currencyCode = currencyCode
        self.receivedAt = receivedAt
    }
}

@Model
final class Expense {
    @Attribute(.unique) var id: UUID = UUID()
    var date: Date = Date.now
    var title: String = ""
    var amountMinor: Int = 0
    var currencyCode: String = "USD"
    var categoryRaw: String = ExpenseCategory.other.rawValue
    /// True when job costs already include it, such as a power bill.
    /// Those expenses count as money spent but are not taken from profit again.
    var isCoveredByJobCosts: Bool = false
    var notes: String = ""
    var isDemo: Bool = false

    var project: Project?

    init(title: String, amountMinor: Int, currencyCode: String, category: ExpenseCategory, date: Date = .now) {
        self.title = title
        self.amountMinor = amountMinor
        self.currencyCode = currencyCode
        self.categoryRaw = category.rawValue
        self.date = date
    }

    var category: ExpenseCategory {
        get { ExpenseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
}
