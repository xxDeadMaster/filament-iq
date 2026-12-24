import FilamentIQCore
import Foundation
import SwiftData
import Testing
import UIKit
@testable import FilamentIQ

@MainActor
@Suite struct InventoryTests {
    private let us = Locale(identifier: "en_US")
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private var service: InventoryService { InventoryService(context: context) }

    init() throws {
        container = try AppDatabase.makeContainer(at: .inMemory)
        try MaterialProfileService(context: container.mainContext).addBuiltInTypes()
    }

    private func addMaterial(
        type: String = "PLA", brand: String = "Brand A", color: String = "Black", spools: String = "1",
        price: String = "22", lowStock: String = "", currency: String = "USD"
    ) throws -> Material {
        var draft = MaterialDraft(locale: us)
        draft.typeName = type
        draft.brand = brand
        draft.colorName = color
        draft.lowStock = lowStock
        var stock = PurchaseDraft()
        stock.count = spools
        stock.price = price
        stock.emptyWeight = "200"
        return try service.save(
            draft.validated(locale: us).get(), to: nil,
            firstStock: stock.validated(currencyCode: currency, locale: us).get(), currencyCode: currency
        )
    }

    @Test func eachSpoolIsTrackedSeparately() throws {
        let material = try addMaterial(spools: "3")
        #expect(material.purchases.count == 3)
        #expect(material.remainingMicros == 3_000_000_000)
        #expect(material.profile?.name == "PLA")
        #expect(material.profile?.isCustom == false)
    }

    @Test func recordingUseReducesStockAndCostsTheRightAmount() throws {
        let material = try addMaterial()
        let spool = try #require(material.purchases.first)
        try service.recordUse(of: spool, amountMicros: 250_000_000, reason: .print, notes: "")
        #expect(spool.remainingMicros == 750_000_000)
        #expect(spool.usages.first?.costMinor == 550)
        #expect(spool.remainingValueMinor == 1650)
    }

    @Test func usingMoreThanIsLeftChangesNothing() throws {
        let spool = try #require(try addMaterial().purchases.first)
        #expect(throws: ServiceError.notEnoughStock) {
            try service.recordUse(of: spool, amountMicros: 1_000_000_001, reason: .print, notes: "")
        }
        #expect(throws: ServiceError.amountOutOfRange) {
            try service.recordUse(of: spool, amountMicros: 0, reason: .print, notes: "")
        }
        #expect(spool.remainingMicros == 1_000_000_000)
        #expect(spool.usages.isEmpty)
    }

    /// The stored amount must always equal the original size minus the history.
    @Test func remainingAlwaysMatchesTheHistory() throws {
        let spool = try #require(try addMaterial(price: "19.99").purchases.first)
        try service.recordUse(of: spool, amountMicros: 333_300_000, reason: .print, notes: "")
        try service.recordUse(of: spool, amountMicros: 100_700_000, reason: .failedPrint, notes: "")
        try service.setRemaining(spool, toMicros: 600_000_000)
        try service.recordUse(of: spool, amountMicros: 600_000_000, reason: .print, notes: "")
        #expect(spool.remainingMicros == 0)
        #expect(spool.usages.reduce(0) { $0 + $1.amountMicros } == spool.originalMicros)
        #expect(spool.usages.reduce(0) { $0 + $1.costMinor } == 1999)
    }

    @Test func undoPutsMaterialBack() throws {
        let spool = try #require(try addMaterial().purchases.first)
        try service.recordUse(of: spool, amountMicros: 400_000_000, reason: .manual, notes: "")
        try service.undo(try #require(spool.usages.first))
        #expect(spool.remainingMicros == 1_000_000_000)
        #expect(try context.fetchCount(FetchDescriptor<MaterialUsage>()) == 0)
    }

    @Test func usedStockCannotBeDeletedOrRepriced() throws {
        let material = try addMaterial()
        let spool = try #require(material.purchases.first)
        try service.recordUse(of: spool, amountMicros: 1_000_000, reason: .print, notes: "")
        #expect(throws: ServiceError.self) { try service.delete(material) }
        #expect(throws: ServiceError.self) { try service.delete(spool) }

        var change = PurchaseDraft(purchase: spool, locale: us)
        change.price = "99"
        change.location = "Shelf 2"
        try service.update(spool, with: change.validated(currencyCode: "USD", locale: us).get())
        #expect(spool.priceMinor == 2200)
        #expect(spool.storageLocation == "Shelf 2")
        #expect(spool.remainingMicros == 999_000_000)
    }

    @Test func unusedMaterialIsDeletedWithItsStock() throws {
        try service.delete(try addMaterial(spools: "2"))
        #expect(try context.fetchCount(FetchDescriptor<Material>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<MaterialPurchase>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<MaterialProfile>()) == MaterialProfileService.builtIn.count)
    }

    @Test func customTypesAreRememberedOnce() throws {
        _ = try addMaterial(type: "Carbon PETG")
        let second = try addMaterial(type: "carbon petg", color: "Grey")
        #expect(second.profile?.isCustom == true)
        #expect(try context.fetchCount(FetchDescriptor<MaterialProfile>()) == MaterialProfileService.builtIn.count + 1)
    }

    @Test func filterSearchesAndSorts() throws {
        let black = try addMaterial(brand: "Zeta", color: "Black", lowStock: "2000")
        let petg = try addMaterial(type: "PETG", brand: "Alpha", color: "Red", spools: "2")
        let old = try addMaterial(brand: "Old", color: "Blue")
        try service.setArchived(true, old)
        let all = [black, petg, old]

        var filter = MaterialFilter()
        #expect(filter.apply(to: all).map(\.brand) == ["Alpha", "Zeta"])
        filter.sort = .remaining
        #expect(filter.apply(to: all).map(\.brand) == ["Zeta", "Alpha"])
        filter.search = "red petg"
        #expect(filter.apply(to: all).map(\.brand) == ["Alpha"])
        filter.search = ""
        filter.show = .low
        #expect(filter.apply(to: all).map(\.brand) == ["Zeta"])
        filter.show = .archived
        #expect(filter.apply(to: all).map(\.brand) == ["Old"])
    }

    @Test func dashboardTotalsMatchTheRecords() throws {
        let pla = try addMaterial(spools: "2", price: "22")
        _ = try addMaterial(type: "PETG", brand: "B", price: "30")
        _ = try addMaterial(brand: "Euro", price: "50", currency: "EUR")
        try service.recordUse(of: try #require(pla.purchases.first), amountMicros: 500_000_000, reason: .print, notes: "")

        let summary = DashboardSummary(
            materials: try context.fetch(FetchDescriptor<Material>()), printers: [], currencyCode: "USD"
        )
        #expect(summary.inventoryValueMinor == 3300 + 3000)
        #expect(summary.valueByType == [.init(name: "PLA", valueMinor: 3300), .init(name: "PETG", valueMinor: 3000)])
        #expect(summary.filamentMicros == 3_500_000_000)
        #expect(summary.leavesOutOtherCurrencies)
    }

    @Test func forecastsStockFromRealUse() throws {
        let now = Date.now
        func ago(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now }
        let material = try addMaterial(price: "20")
        let spool = try #require(material.purchases.first)
        for (days, grams) in [(20, 100), (2, 100)] {
            try service.recordUse(of: spool, amountMicros: grams * 1_000_000, reason: .print, notes: "", date: ago(days))
        }
        // 200 g in 20 days is 10 g a day, so 800 g lasts 80 days.
        #expect(material.remainingMicros == 800_000_000)
        #expect(material.daysLeft(now: now) == 80)
        #expect(material.neededMicros == 0)
        // Counting the spool again is not use, so the pace stays the same.
        try service.setRemaining(spool, toMicros: 400_000_000)
        #expect(material.daysLeft(now: now) == 40)
    }

    @Test func formsRejectImpossibleValues() {
        var draft = MaterialDraft(locale: us)
        draft.density = "0"
        guard case .failure(let problems) = draft.validated(locale: us) else {
            Issue.record("Accepted a material without a brand, color or density")
            return
        }
        #expect(Set(problems.messages.keys) == [.brand, .colorName, .density])

        var stock = PurchaseDraft()
        stock.count = "0"
        stock.amount = ""
        guard case .failure(let stockProblems) = stock.validated(currencyCode: "USD", locale: us) else {
            Issue.record("Accepted zero spools of nothing")
            return
        }
        #expect(Set(stockProblems.messages.keys) == [.count, .amount])
    }
}

@MainActor
@Suite struct PrinterTests {
    private let us = Locale(identifier: "en_US")
    private let container: ModelContainer
    private var service: PrinterService { PrinterService(context: container.mainContext) }

    init() throws {
        container = try AppDatabase.makeContainer(at: .inMemory)
    }

    private func addPrinter() throws -> Printer {
        var draft = PrinterDraft(defaultRateMicros: 750_000, locale: us)
        draft.name = "Printer A"
        draft.price = "700"
        draft.salvage = "100"
        draft.lifespan = "3000"
        draft.startingHours = "500"
        return try service.save(draft.validated(currencyCode: "USD", locale: us).get(), to: nil, currencyCode: "USD")
    }

    private func maintain(
        _ printer: Printer, _ title: String, day: Double, dueInHours: String? = nil, dueDate: Date? = nil
    ) throws {
        var draft = MaintenanceDraft(printerHoursMicros: printer.totalHoursMicros, locale: us)
        draft.title = title
        draft.cost = "50"
        draft.date = Date(timeIntervalSinceReferenceDate: day * 86_400)
        draft.remindsByHours = dueInHours != nil
        draft.hoursUntilDue = dueInHours ?? ""
        draft.remindsByDate = dueDate != nil
        draft.dueDate = dueDate ?? .now
        try service.save(draft.validated(currencyCode: "USD", locale: us).get(), to: nil, printer: printer)
    }

    @Test func suggestsARateFromRealCosts() throws {
        let printer = try addPrinter()
        try maintain(printer, "Nozzle", day: 1)
        #expect(printer.cost.suggestedRate(includingMaintenance: true) == Decimal(3) / 10)
        #expect(printer.hourlyRateMicros == 750_000)
    }

    @Test func hourRemindersFollowPrinterHours() throws {
        let printer = try addPrinter()
        try maintain(printer, "Nozzle", day: 1, dueInHours: "100")
        #expect(printer.upcomingMaintenance().first?.status == .scheduled)
        printer.startingHoursMicros = 585_000_000
        #expect(printer.upcomingMaintenance().first?.status == .dueSoon)
        printer.startingHoursMicros = 600_000_000
        #expect(printer.upcomingMaintenance().first?.status == .overdue)
    }

    @Test func repeatingATaskReplacesItsReminder() throws {
        let printer = try addPrinter()
        try maintain(printer, "Grease rails", day: 1, dueDate: Date(timeIntervalSinceReferenceDate: 0))
        #expect(printer.upcomingMaintenance().first?.status == .overdue)
        try maintain(printer, "grease rails", day: 2)
        #expect(printer.upcomingMaintenance().isEmpty)
    }

    @Test func dateRemindersUseWholeDays() throws {
        let printer = try addPrinter()
        let now = Date.now
        let calendar = Calendar.current
        try maintain(printer, "Today", day: 1, dueDate: now)
        try maintain(printer, "Later", day: 1, dueDate: calendar.date(byAdding: .day, value: 30, to: now))
        let statuses = printer.upcomingMaintenance(now: now)
        #expect(statuses.map(\.record.title) == ["Today", "Later"])
        #expect(statuses.map(\.status) == [.dueSoon, .scheduled])
    }

    @Test func printersWithRecordsAreArchivedNotDeleted() throws {
        let printer = try addPrinter()
        try maintain(printer, "Nozzle", day: 1)
        #expect(throws: ServiceError.self) { try service.delete(printer) }
        try service.setArchived(true, printer)
        #expect(printer.isArchived)
        let fresh = try addPrinter()
        try service.delete(fresh)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Printer>()) == 1)
    }
}

@MainActor
@Suite struct DisplayTests {
    private let us = Locale(identifier: "en_US")

    @Test func showsAmountsInTheChosenUnits() {
        #expect(DisplayFormat.quantity(micros: 750_000_000, .fdm, .metric, locale: us) == "750 g")
        #expect(DisplayFormat.quantity(micros: 1_500_000_000, .fdm, .metric, locale: us) == "1.5 kg")
        #expect(DisplayFormat.quantity(micros: 1_000_000_000, .fdm, .imperial, locale: us) == "2.2 lb")
        #expect(DisplayFormat.quantity(micros: 28_349_523, .fdm, .imperial, locale: us) == "1 oz")
        #expect(DisplayFormat.quantity(micros: 1_000_000_000, .resin, .metric, locale: us) == "1 L")
        #expect(DisplayFormat.quantity(micros: 29_573_530, .resin, .imperial, locale: us) == "1 fl oz")
        #expect(DisplayFormat.length(meters: 100, .imperial, locale: us) == "328 ft")
    }

    @Test func shrinksLargePictures() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: format)
            .pngData { $0.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500)) }
        let small = try #require(PhotoField.prepare(big, keepsTransparency: false).flatMap(UIImage.init))
        #expect(small.size == CGSize(width: 1200, height: 600))
        #expect(PhotoField.prepare(Data("not a picture".utf8), keepsTransparency: false) == nil)
    }
}
