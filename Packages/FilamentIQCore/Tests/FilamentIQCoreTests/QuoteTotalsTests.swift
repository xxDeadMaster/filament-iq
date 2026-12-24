import Foundation
import Testing
@testable import FilamentIQCore

@Suite struct QuoteTotalsTests {
    private func totals(
        _ lines: [(Int, Int, Int)], discount: Int = 0, fees: Int = 0, tax: Decimal = 0
    ) throws -> QuoteTotals {
        try QuoteTotals(
            lines: lines.map { QuoteLineAmount(quantity: $0.0, unitPriceMinor: $0.1, discountMinor: $0.2) },
            discountMinor: discount, feesMinor: fees, taxRate: tax, currencyCode: "USD"
        )
    }

    /// 10 × $36.83 less $18.30 is $350.00; plus 2 × $25.00 is $400.00;
    /// less $40.00 plus $15.00 is $375.00; 8.25% tax is $30.94.
    @Test func workedQuote() throws {
        let result = try totals([(10, 3683, 1830), (2, 2500, 0)], discount: 4000, fees: 1500, tax: Decimal(825) / 10_000)
        #expect(result.lineTotalsMinor == [35_000, 5_000])
        #expect(result.subtotalMinor == 40_000)
        #expect(result.beforeTaxMinor == 37_500)
        #expect(result.taxMinor == 3_094)
        #expect(result.totalMinor == 40_594)
    }

    @Test func refusesImpossibleQuotes() {
        #expect(throws: CalculationError.discountTooLarge) { try totals([(1, 100, 101)]) }
        #expect(throws: CalculationError.discountTooLarge) { try totals([(1, 100, 0)], discount: 101) }
        #expect(throws: CalculationError.quantityMustBePositive) { try totals([(0, 100, 0)]) }
        #expect(throws: CalculationError.negativeValue) { try totals([(1, -100, 0)]) }
        #expect(throws: CalculationError.amountOutOfRange) { try totals([(Int.max, 2, 0)]) }
    }

    @Test func partPaymentsAddUpToTheExactTax() throws {
        let quote = try totals([(1, 9_999, 0)], tax: Decimal(825) / 10_000)
        for pieces in [2, 3, 7] {
            var paid = 0
            var tax = 0
            for index in 0..<pieces {
                let amount = index == pieces - 1 ? quote.totalMinor - paid : quote.totalMinor / pieces
                tax += quote.taxMinor(inPayment: amount, alreadyPaidMinor: paid)
                paid += amount
            }
            #expect(tax == quote.taxMinor)
        }
        #expect(QuoteTotals.zero.taxMinor(inPayment: 100, alreadyPaidMinor: 0) == 0)
    }
}
