import Foundation
import Testing
@testable import FilamentIQCore

@Suite struct StockMathTests {
    @Test func quarterOfASpoolCostsAQuarterOfThePrice() {
        #expect(StockMath.costMinor(
            priceMinor: 2200, originalMicros: 1_000_000_000,
            remainingBefore: 1_000_000_000, remainingAfter: 750_000_000
        ) == 550)
    }

    /// $10.00 in three equal uses is 3.33 + 3.34 + 3.33, never 9.99.
    @Test func manyUsesAddUpToThePriceExactly() {
        for pieces in [3, 7, 11, 333] {
            let original = pieces * 1_000
            var total = 0
            for used in 0..<pieces {
                total += StockMath.costMinor(
                    priceMinor: 1000, originalMicros: original,
                    remainingBefore: original - used * 1_000, remainingAfter: original - (used + 1) * 1_000
                )
            }
            #expect(total == 1000)
        }
    }

    @Test func addingStockBackReversesTheCost() {
        let out = StockMath.costMinor(priceMinor: 999, originalMicros: 1000, remainingBefore: 1000, remainingAfter: 333)
        let back = StockMath.costMinor(priceMinor: 999, originalMicros: 1000, remainingBefore: 333, remainingAfter: 1000)
        #expect(out == -back)
    }

    @Test func countsWholePrintsOnly() {
        #expect(StockMath.printsAvailable(remainingMicros: 999, perPrintMicros: 250) == 3)
        #expect(StockMath.printsAvailable(remainingMicros: 999, perPrintMicros: 0) == nil)
        #expect(StockMath.remainingValueMinor(priceMinor: 500, originalMicros: 0, remainingMicros: 5) == 0)
    }
}

@Suite struct PrinterCostTests {
    @Test func combinesDepreciationAndMaintenance() {
        let cost = PrinterCost(
            purchasePrice: 700, salvageValue: 100, lifespanHours: 3000, maintenanceTotal: 50, hoursOnPrinter: 500
        )
        #expect(cost.suggestedRate(includingMaintenance: true) == Decimal(3) / 10)
        #expect(cost.suggestedRate(includingMaintenance: false) == Decimal(2) / 10)
    }

    @Test func suggestsNothingWithoutEnoughInformation() {
        let cost = PrinterCost(
            purchasePrice: 700, salvageValue: 0, lifespanHours: 0, maintenanceTotal: 0, hoursOnPrinter: 0
        )
        #expect(cost.suggestedRate(includingMaintenance: true) == nil)
    }
}
