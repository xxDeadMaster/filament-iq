import Foundation
import Testing
@testable import FilamentIQCore

private func dec(_ text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
}

/// The worked example from the plan: 250 g at $22/kg, 10 h at 200 W and $0.15/kWh,
/// $0.75 per printer hour, half an hour of labor at $25, $1.20 packaging, 10% waste.
private func workedExample() -> FDMJob {
    var use = FilamentUse()
    use.pricePerKilogram = 22
    use.amount = 250
    var job = FDMJob()
    job.materials = [use]
    job.machine.watts = 200
    job.machine.electricityRate = dec("0.15")
    job.machine.hourlyRate = dec("0.75")
    job.printingHours = 10
    job.laborRate = 25
    job.designHours = dec("0.5")
    job.packaging = dec("1.20")
    job.wasteRate = dec("0.1")
    return job
}

@Suite struct CalculationTests {
    @Test func workedFDMExample() throws {
        let cost = try CalculationEngine.cost(of: workedExample(), currencyCode: "USD")
        #expect(cost[.material] == 550)
        #expect(cost[.electricity] == 30)
        #expect(cost[.printer] == 750)
        #expect(cost[.labor] == 1250)
        #expect(cost[.extras] == 120)
        #expect(cost[.waste] == 133)
        #expect(cost.totalMinor == 2833)
    }

    @Test func resinWeightIsConvertedWithDensity() throws {
        var use = ResinUse()
        use.bottlePrice = 35
        use.unit = .grams
        use.amount = 80
        use.density = dec("1.12")
        var job = ResinJob()
        job.resins = [use]
        #expect(try CalculationEngine.cost(of: job, currencyCode: "USD").totalMinor == 250)
    }

    @Test func wasteAlreadyIncludedAddsNothing() throws {
        var job = workedExample()
        job.wastePolicy = .alreadyIncluded
        #expect(try CalculationEngine.cost(of: job, currencyCode: "USD").totalMinor == 2700)
        job.wastePolicy = .material
        #expect(try CalculationEngine.cost(of: job, currencyCode: "USD")[.waste] == 55)
        job.wastePolicy = .everything
        #expect(try CalculationEngine.cost(of: job, currencyCode: "USD")[.waste] == 270)
    }

    @Test func maintenanceIsNotCountedTwice() throws {
        var job = workedExample()
        job.maintenance = 5
        #expect(try CalculationEngine.cost(of: job, currencyCode: "USD")[.extras] == 120)
        job.machine.rateIncludesMaintenance = false
        #expect(try CalculationEngine.cost(of: job, currencyCode: "USD")[.extras] == 620)
    }

    @Test func perPieceScalesEverythingExceptOneTimeLabor() throws {
        var job = workedExample()
        job.quantity = 4
        job.basis = .perPiece
        let cost = try CalculationEngine.cost(of: job, currencyCode: "USD")
        #expect(cost[.material] == 2200)
        #expect(cost[.printer] == 3000)
        #expect(cost[.labor] == 1250)
        #expect(cost[.extras] == 480)
    }

    @Test func reportsHowMuchStockIsNeeded() throws {
        let id = UUID()
        var first = ResinUse()
        first.materialID = id
        first.amount = 30
        first.bottlePrice = 10
        var second = first
        second.materialID = nil
        second.amount = 10
        var job = ResinJob()
        job.resins = [first, second]
        job.supportMilliliters = 4
        job.quantity = 2
        job.basis = .perPiece
        let needs = try CalculationEngine.cost(of: job, currencyCode: "USD").needs
        #expect(needs.count == 1)
        #expect(needs.first?.amount == 66)
    }

    @Test func refusesImpossibleInputs() {
        var job = workedExample()
        job.quantity = 0
        #expect(throws: CalculationError.quantityMustBePositive) { try CalculationEngine.cost(of: job, currencyCode: "USD") }
        job = workedExample()
        job.packaging = -1
        #expect(throws: CalculationError.negativeValue) { try CalculationEngine.cost(of: job, currencyCode: "USD") }
        job = workedExample()
        job.materials[0].unit = .meters
        #expect(throws: UnitConversionError.densityMustBePositive) { try CalculationEngine.cost(of: job, currencyCode: "USD") }
        var resin = ResinJob()
        var use = ResinUse()
        use.bottleMilliliters = 0
        resin.resins = [use]
        #expect(throws: CalculationError.bottleSizeMustBePositive) { try CalculationEngine.cost(of: resin, currencyCode: "USD") }
        job = workedExample()
        job.materials[0].pricePerKilogram = dec("1e30")
        #expect(throws: CalculationError.amountOutOfRange) { try CalculationEngine.cost(of: job, currencyCode: "USD") }
    }

    @Test func savedJobsReopenExactly() throws {
        var job = workedExample()
        job.machine.electricityRate = dec("0.1534")
        job.printingHours = dec("3.333333")
        #expect(try JSONDecoder().decode(FDMJob.self, from: JSONEncoder().encode(job)) == job)
    }
}

@Suite struct PricingTests {
    private func price(
        _ cost: Int, quantity: Int = 1, currency: String = "USD", _ change: (inout PricingInput) -> Void
    ) throws -> PriceResult {
        var pricing = PricingInput()
        change(&pricing)
        return try PricingService.price(costMinor: cost, quantity: quantity, pricing: pricing, currencyCode: currency)
    }

    /// $10 cost with 30% markup is $13, and the margin is 23.08%, not 30%.
    @Test func markupIsNotMargin() throws {
        let result = try price(1000) { $0.markup = dec("0.3") }
        #expect(result.priceMinor == 1300)
        #expect(result.markup?.wrappedValue == dec("0.3"))
        #expect(result.margin?.wrappedValue.rounded(toPlaces: 4) == dec("0.2308"))
    }

    @Test func workedExamplePrices() throws {
        #expect(try price(2833) { $0.markup = dec("0.3") }.priceMinor == 3683)
        let margin = try price(2833) { $0.mode = .targetMargin; $0.targetMargin = dec("0.3") }
        #expect(margin.priceMinor == 4047)
        #expect(margin.profitMinor == 1214)
        #expect(margin.margin?.wrappedValue.rounded(toPlaces: 3) == dec("0.3"))
    }

    @Test func largestReachedDiscountApplies() throws {
        func result(_ quantity: Int) throws -> PriceResult {
            try price(10_000, quantity: quantity) {
                for (minimum, rate) in [(50, "0.2"), (10, "0.1")] {
                    var tier = QuantityDiscount()
                    tier.minimumQuantity = minimum
                    tier.rate = dec(rate)
                    $0.discounts.append(tier)
                }
            }
        }
        #expect(try result(9).discountRate == 0)
        #expect(try result(10).discountRate == dec("0.1"))
        #expect(try result(50).discountRate == dec("0.2"))
        #expect(try result(50).isBelowCost)
    }

    @Test func roundingGoesUpAndPiecesAlwaysMultiplyToTheTotal() throws {
        let nickel = try price(2833, quantity: 8) { $0.markup = dec("0.3"); $0.rounding = .upTo5Cents }
        #expect(nickel.unitPriceMinor == 465)
        #expect(nickel.priceMinor == 3720)
        #expect(try price(1000) { $0.rounding = .upToWhole }.priceMinor == 1000)
        #expect(try price(1001) { $0.rounding = .upToWhole }.priceMinor == 1100)
        #expect(try price(1000) { $0.rounding = .endIn99 }.priceMinor == 1099)
        #expect(try price(1099) { $0.rounding = .endIn99 }.priceMinor == 1099)
        #expect(try price(500, currency: "JPY") { $0.rounding = .endIn99 }.priceMinor == 500)
    }

    @Test func fixedPricesAreUsedAsEntered() throws {
        let job = try price(500, quantity: 3) { $0.mode = .fixedJobPrice; $0.fixedPrice = 100; $0.rounding = .upTo5Whole }
        #expect(job.priceMinor == 10_000)
        #expect(job.unitPriceMinor == 3333)
        #expect(!job.unitPriceIsExact)
        #expect(try price(500, quantity: 3) { $0.mode = .fixedPiecePrice; $0.fixedPrice = 4 }.priceMinor == 1200)
    }

    @Test func taxIsNeverProfit() throws {
        let result = try price(1000) { $0.markup = 1; $0.taxRate = dec("0.0825") }
        #expect(result.taxMinor == 165)
        #expect(result.totalMinor == 2165)
        #expect(result.profitMinor == 1000)
    }

    @Test func edgeCases() throws {
        #expect(throws: CalculationError.marginMustBeBelowOneHundredPercent) {
            try price(1000) { $0.mode = .targetMargin; $0.targetMargin = 1 }
        }
        #expect(throws: CalculationError.quantityMustBePositive) { try price(1000, quantity: 0) { _ in } }
        #expect(try price(1, quantity: 1000) { _ in }.unitPriceMinor == 1)
        let free = try price(0) { $0.markup = 1 }
        #expect(free.priceMinor == 0)
        #expect(free.markup == nil)
        #expect(free.margin == nil)
    }
}

/// 160 random jobs priced by a separate program (Tests/Tools/make-pricing-cases.py).
@Suite struct IndependentCheck {
    private struct Case: Decodable {
        struct Result: Decodable { let unit, price, profit, tax, total: Int; let exact: Bool }
        let kind, currency, job: String
        let pricing: PricingInput
        let costs: [String: Int]
        let cost: Int
        let result: Result
    }

    @Test func matchesASeparateImplementation() throws {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/pricing-cases", withExtension: "json"))
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        #expect(cases.count == 160)
        for (index, item) in cases.enumerated() {
            let job = Data(item.job.utf8)
            let cost: CostBreakdown
            let quantity: Int
            if item.kind == "fdm" {
                let input = try JSONDecoder().decode(FDMJob.self, from: job)
                cost = try CalculationEngine.cost(of: input, currencyCode: item.currency)
                quantity = input.quantity
            } else {
                let input = try JSONDecoder().decode(ResinJob.self, from: job)
                cost = try CalculationEngine.cost(of: input, currencyCode: item.currency)
                quantity = input.quantity
            }
            for line in cost.lines {
                #expect(line.amountMinor == item.costs[line.kind.rawValue], "case \(index) \(line.kind)")
            }
            #expect(cost.totalMinor == item.cost, "case \(index)")
            #expect(cost.lines.reduce(0) { $0 + $1.amountMinor } == cost.totalMinor)
            let result = try PricingService.price(
                costMinor: cost.totalMinor, quantity: quantity, pricing: item.pricing, currencyCode: item.currency
            )
            #expect(result.unitPriceMinor == item.result.unit, "case \(index)")
            #expect(result.priceMinor == item.result.price, "case \(index)")
            #expect(result.profitMinor == item.result.profit, "case \(index)")
            #expect(result.taxMinor == item.result.tax, "case \(index)")
            #expect(result.totalMinor == item.result.total, "case \(index)")
            #expect(result.unitPriceIsExact == item.result.exact, "case \(index)")
        }
    }
}
