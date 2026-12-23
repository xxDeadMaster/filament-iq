import FilamentIQCore
import Foundation
import SwiftData
import Testing
@testable import FilamentIQ

@MainActor
@Suite struct CalculatorTests {
    private let us = Locale(identifier: "en_US")
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try AppDatabase.makeContainer(at: .inMemory)
    }

    private func workedExample(locale: Locale = Locale(identifier: "en_US")) -> CalculatorDraft {
        var draft = CalculatorDraft(technology: .fdm, business: BusinessContext(), locale: locale)
        draft.name = "Bracket"
        draft.materials[0].price = "22"
        draft.materials[0].amount = "250"
        draft.numbers = [
            .printingHours: "10", .watts: "200", .electricityRate: "0.15", .hourlyRate: "0.75", .laborRate: "25",
            .designHours: "0.5", .packaging: "1.20", .wasteRate: "10", .markup: "30"
        ]
        return draft
    }

    private func addSpool(currency: String = "USD") throws -> Material {
        var material = MaterialDraft(locale: us)
        material.brand = "Brand"
        material.colorName = "Black"
        var stock = PurchaseDraft()
        stock.price = "18.75"
        stock.amount = "750"
        return try InventoryService(context: context).save(
            material.validated(locale: us).get(), to: nil,
            firstStock: stock.validated(currencyCode: currency, locale: us).get(), currencyCode: currency
        )
    }

    private func save(_ draft: CalculatorDraft, to existing: Calculation? = nil) throws -> Calculation {
        let evaluation = draft.evaluate(currencyCode: "USD", locale: us)
        return try CalculationStore(context: context).save(
            name: draft.name, technology: draft.technology, quantity: evaluation.quantity,
            saved: try #require(evaluation.saved), result: try #require(evaluation.result),
            currencyCode: "USD", to: existing
        )
    }

    @Test func typedTextGivesTheWorkedExample() throws {
        let price = try #require(workedExample().evaluate(currencyCode: "USD", locale: us).result?.price)
        #expect(price.costMinor == 2833)
        #expect(price.priceMinor == 3683)
    }

    @Test func startsFromTheBusinessDefaults() {
        let business = BusinessContext(
            printerRateMicros: 750_000, electricityRateMicros: 153_400, laborRateMicros: 25_000_000,
            markupMicros: 300_000, failureAllowanceMicros: 100_000, taxRateMicros: 82_500
        )
        let draft = CalculatorDraft(technology: .resin, business: business, locale: us)
        #expect(draft.numbers[.electricityRate] == "0.1534")
        #expect(draft.numbers[.markup] == "30")
        #expect(draft.numbers[.taxRate] == "8.25")
        #expect(draft.evaluate(currencyCode: "USD", locale: us).errors.isEmpty)
    }

    @Test func everyFieldReachesThePrice() throws {
        // A box that changed nothing would mean a cost the user typed was silently ignored.
        for technology in PrintTechnology.allCases {
            var base = CalculatorDraft(technology: technology, business: BusinessContext(), locale: us)
            base.materials[0].price = "50"
            base.materials[0].amount = "200"
            base.rateIncludesMaintenance = false
            base.wastePolicy = .everything
            for field in [CalculatorNumber.printingHours, .watts, .electricityRate, .hourlyRate, .laborRate, .designHours] {
                base.numbers[field] = "10"
            }
            let fields = technology == .fdm ? CalculatorNumber.fdmFields.map(\.0) : CalculatorNumber.resinFields.map(\.0)
            let before = try #require(base.evaluate(currencyCode: "USD", locale: us).result?.cost.totalMinor)
            for field in fields + (technology == .resin ? [] : [.maintenance]) {
                var changed = base
                changed.numbers[field] = "20"
                let after = try #require(changed.evaluate(currencyCode: "USD", locale: us).result?.cost.totalMinor)
                #expect(after > before, "\(technology) \(field) has no effect")
            }
        }
    }

    @Test func invalidFieldsGiveMessagesAndNoPrice() {
        var draft = workedExample()
        draft.quantity = "0"
        draft.numbers[.packaging] = "abc"
        draft.materials[0].usesOtherUnit = true
        draft.materials[0].density = ""
        draft.mode = .targetMargin
        draft.numbers[.targetMargin] = "100"
        let evaluation = draft.evaluate(currencyCode: "USD", locale: us)
        #expect(evaluation.result == nil)
        #expect(Set(evaluation.errors.keys) == [
            .quantity, .number(.packaging), .density(draft.materials[0].id), .number(.targetMargin)
        ])
    }

    @Test func hiddenFieldsCannotBlockThePrice() {
        var draft = workedExample()
        draft.numbers[.targetMargin] = "abc"
        draft.numbers[.maintenance] = "abc"
        #expect(draft.evaluate(currencyCode: "USD", locale: us).result != nil)
    }

    @Test func savedCalculationsReopenExactly() throws {
        var fdm = workedExample()
        fdm.details = "Wall bracket"
        fdm.requirements = "Heat resistant"
        fdm.rounding = .endIn99
        fdm.tiers = [.init(quantity: "10", rate: "12.5")]
        fdm.materials.append(.init(name: "Second", price: "30.5", amount: "12.25", usesOtherUnit: true, density: "1.27"))
        var resin = CalculatorDraft(technology: .resin, business: BusinessContext(), locale: us)
        resin.name = "Figure"
        resin.quantity = "3"
        resin.basis = .perPiece
        resin.materials[0].price = "35"
        resin.materials[0].amount = "80"
        resin.materials[0].usesOtherUnit = true
        resin.materials[0].density = "1.12"
        resin.numbers[.supportMilliliters] = "5"

        for draft in [fdm, resin] {
            let record = try save(draft)
            let reopened = try #require(record.draft(locale: us))
            let before = draft.evaluate(currencyCode: "USD", locale: us)
            let after = reopened.evaluate(currencyCode: "USD", locale: us)
            #expect(after.saved == before.saved)
            #expect(after.result == before.result)
            #expect(reopened.name == draft.name)
            #expect(record.totalPriceMinor == before.result?.price.priceMinor)
        }
    }

    @Test func editingUpdatesAndDuplicatingCopies() throws {
        let record = try save(workedExample())
        var draft = try #require(record.draft(locale: us))
        draft.numbers[.markup] = "100"
        _ = try save(draft, to: record)
        #expect(record.totalPriceMinor == 5666)
        #expect(try context.fetchCount(FetchDescriptor<Calculation>()) == 1)

        let store = CalculationStore(context: context)
        try store.duplicate(record)
        let names = try context.fetch(FetchDescriptor<Calculation>()).map(\.name).sorted()
        #expect(names == ["Bracket", "Bracket copy"])
        try store.delete(record)
        let left = try context.fetch(FetchDescriptor<Calculation>())
        #expect(left.map(\.name) == ["Bracket copy"])
        #expect(left.first?.draft(locale: us) != nil)
    }

    @Test func pricingAJobNeverChangesStock() throws {
        let spool = try addSpool()
        var draft = workedExample()
        draft.use(spool, forRow: draft.materials[0].id, currencyCode: "USD", locale: us)
        // $18.75 for 750 g is $25 per kilogram.
        #expect(draft.materials[0].price == "25")
        let record = try save(draft)
        #expect(spool.remainingMicros == 750_000_000)
        #expect(try context.fetchCount(FetchDescriptor<MaterialUsage>()) == 0)

        // Later stock changes must not rewrite the saved price.
        let total = record.totalPriceMinor
        try InventoryService(context: context).delete(spool)
        #expect(record.draft(locale: us)?.evaluate(currencyCode: "USD", locale: us).result?.price.priceMinor == total)
    }

    @Test func stockPricedInAnotherCurrencyIsNotMixedIn() throws {
        let spool = try addSpool(currency: "EUR")
        var draft = workedExample()
        draft.use(spool, forRow: draft.materials[0].id, currencyCode: "USD", locale: us)
        #expect(draft.materials[0].price.isEmpty)
    }

    @Test func newerFormatsAreRefusedNotGuessed() throws {
        let record = try save(workedExample())
        record.payloadVersion = SavedCalculation.currentVersion + 1
        #expect(record.draft(locale: us) == nil)
    }

    @Test func worksWithCommaDecimals() throws {
        let germany = Locale(identifier: "de_DE")
        var draft = CalculatorDraft(
            technology: .fdm, business: BusinessContext(electricityRateMicros: 153_400), locale: germany
        )
        draft.materials[0].price = "22,50"
        draft.materials[0].amount = "1000"
        #expect(draft.numbers[.electricityRate] == "0,1534")
        #expect(draft.evaluate(currencyCode: "EUR", locale: germany).result?.cost.totalMinor == 2250)
    }
}
