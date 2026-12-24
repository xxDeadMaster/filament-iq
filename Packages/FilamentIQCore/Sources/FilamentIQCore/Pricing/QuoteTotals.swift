import Foundation

public struct QuoteLineAmount: Hashable, Sendable {
    public let quantity: Int
    public let unitPriceMinor: Int
    /// Taken off the whole line.
    public let discountMinor: Int

    public init(quantity: Int, unitPriceMinor: Int, discountMinor: Int) {
        self.quantity = quantity
        self.unitPriceMinor = unitPriceMinor
        self.discountMinor = discountMinor
    }
}

/// Order: lines after their own discounts, quote discount, fees, then tax on all of it.
public struct QuoteTotals: Hashable, Sendable {
    public let lineTotalsMinor: [Int]
    public let subtotalMinor: Int
    public let discountMinor: Int
    public let feesMinor: Int
    public let taxMinor: Int

    public var beforeTaxMinor: Int { subtotalMinor - discountMinor + feesMinor }
    public var totalMinor: Int { beforeTaxMinor + taxMinor }

    public static let zero = QuoteTotals()

    private init() {
        lineTotalsMinor = []
        subtotalMinor = 0
        discountMinor = 0
        feesMinor = 0
        taxMinor = 0
    }

    public init(
        lines: [QuoteLineAmount], discountMinor: Int, feesMinor: Int, taxRate: Decimal, currencyCode: String
    ) throws {
        guard discountMinor >= 0, feesMinor >= 0, taxRate >= 0,
              lines.allSatisfy({ $0.unitPriceMinor >= 0 && $0.discountMinor >= 0 })
        else { throw CalculationError.negativeValue }

        var totals: [Int] = []
        var subtotal = 0
        for line in lines {
            guard line.quantity > 0 else { throw CalculationError.quantityMustBePositive }
            let (gross, tooBig) = line.quantity.multipliedReportingOverflow(by: line.unitPriceMinor)
            guard !tooBig else { throw CalculationError.amountOutOfRange }
            guard line.discountMinor <= gross else { throw CalculationError.discountTooLarge }
            totals.append(gross - line.discountMinor)
            let (sum, overflow) = subtotal.addingReportingOverflow(gross - line.discountMinor)
            guard !overflow else { throw CalculationError.amountOutOfRange }
            subtotal = sum
        }
        guard discountMinor <= subtotal else { throw CalculationError.discountTooLarge }
        let (beforeTax, overflow) = (subtotal - discountMinor).addingReportingOverflow(feesMinor)
        guard !overflow, beforeTax < Int.max / 4 else { throw CalculationError.amountOutOfRange }

        lineTotalsMinor = totals
        subtotalMinor = subtotal
        self.discountMinor = discountMinor
        self.feesMinor = feesMinor
        do {
            taxMinor = try Money(
                amount: Money(minorUnits: beforeTax, currencyCode: currencyCode).amount * taxRate,
                currencyCode: currencyCode
            ).minorUnits
        } catch {
            throw CalculationError.amountOutOfRange
        }
    }

    /// Tax inside a payment. Worked out from the running total paid, so that several
    /// part payments always add up to exactly the tax on the quote.
    public func taxMinor(inPayment paymentMinor: Int, alreadyPaidMinor: Int) -> Int {
        func taxIn(_ paid: Int) -> Int {
            guard totalMinor > 0 else { return 0 }
            return (Decimal(taxMinor) * Decimal(paid) / Decimal(totalMinor)).roundedToInt() ?? 0
        }
        return taxIn(alreadyPaidMinor + paymentMinor) - taxIn(alreadyPaidMinor)
    }
}
