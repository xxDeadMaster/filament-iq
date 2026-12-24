import Foundation
import SwiftData
import Testing
@testable import FilamentIQ

@MainActor
@Suite struct DatabaseTests {
    private func inMemory() throws -> ModelContainer {
        try AppDatabase.makeContainer(at: .inMemory)
    }

    @Test func schemaHasEveryPlannedEntity() {
        #expect(SchemaV1.models.count == 19)
    }

    @Test func fullChainSurvivesReopeningTheFile() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let url = folder.appending(path: "Test.store")
        defer { try? FileManager.default.removeItem(at: folder) }

        do {
            let container = try AppDatabase.makeContainer(at: .file(url))
            let context = container.mainContext
            try insertFullChain(into: context)
            try context.save()
        }

        let reopened = try AppDatabase.makeContainer(at: .file(url))
        let context = reopened.mainContext
        let usage = try #require(try context.fetch(FetchDescriptor<MaterialUsage>()).first)
        #expect(usage.amountMicros == 250_000_000)
        #expect(usage.purchase?.material?.brand == "Test Brand")
        #expect(usage.purchase?.material?.profile?.name == "PLA")
        #expect(usage.run?.printer?.name == "Printer 1")
        #expect(usage.run?.job?.part?.project?.customer?.name == "Customer 1")
        #expect(usage.run?.job?.part?.project?.acceptedQuote?.lineItems.first?.calculation?.name == "Calc 1")
        #expect(usage.run?.job?.materials.first?.material?.typeName == "PLA")
        #expect(usage.run?.printer?.maintenance.count == 1)

        for model in SchemaV1.models {
            #expect(try count(model, in: context) == 1, "\(model) should have one saved record")
        }
    }

    @Test func deletingAProjectKeepsMoneyAndRunHistory() throws {
        let container = try inMemory()
        let context = container.mainContext
        try insertFullChain(into: context)
        try context.save()

        let project = try #require(try context.fetch(FetchDescriptor<Project>()).first)
        context.delete(project)
        try context.save()

        #expect(try context.fetchCount(FetchDescriptor<ProjectPart>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<PrintJob>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<JobMaterial>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<PrintRun>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<MaterialUsage>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<RevenueRecord>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Expense>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Quote>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Material>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Customer>()) == 1)
    }

    @Test func deletingAQuoteRemovesOnlyItsLines() throws {
        let container = try inMemory()
        let context = container.mainContext
        try insertFullChain(into: context)
        try context.save()

        let quote = try #require(try context.fetch(FetchDescriptor<Quote>()).first)
        context.delete(quote)
        try context.save()

        #expect(try context.fetchCount(FetchDescriptor<QuoteLineItem>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Calculation>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<RevenueRecord>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Project>()) == 1)
    }

    private func count<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<T>())
    }

    /// One record of every entity, linked the way the app will link them.
    private func insertFullChain(into context: ModelContext) throws {
        context.insert(BusinessSettings())
        context.insert(ActivityEvent(kind: .recordAdded, message: "Added"))

        let profile = MaterialProfile(name: "PLA", technology: .fdm, densityMicros: 1_240_000)
        let material = Material(brand: "Test Brand", typeName: "PLA", colorName: "Black", technology: .fdm)
        let purchase = MaterialPurchase(priceMinor: 2200, currencyCode: "USD", originalMicros: 1_000_000_000)
        let printer = Printer(name: "Printer 1", technology: .fdm)
        let maintenance = PrinterMaintenance(title: "Nozzle", costMinor: 900, currencyCode: "USD")
        let customer = Customer(name: "Customer 1")
        let calculation = Calculation(name: "Calc 1", technology: .fdm, currencyCode: "USD")
        let quote = Quote(number: "Q-0001", currencyCode: "USD")
        let line = QuoteLineItem(title: "Bracket", quantity: 4, unitPriceMinor: 921)
        let project = Project(name: "Project 1")
        let part = ProjectPart(name: "Bracket", quantity: 4)
        let job = PrintJob(name: "Plate 1", currencyCode: "USD")
        let planned = JobMaterial(plannedMicros: 240_000_000)
        let run = PrintRun(outcome: .succeeded, currencyCode: "USD")
        let usage = MaterialUsage(amountMicros: 250_000_000, costMinor: 550, currencyCode: "USD", reason: .print)
        let revenue = RevenueRecord(amountBeforeTaxMinor: 3683, taxMinor: 0, currencyCode: "USD")
        let expense = Expense(title: "Screws", amountMinor: 300, currencyCode: "USD", category: .hardware)

        let models: [any PersistentModel] = [
            profile, material, purchase, printer, maintenance, customer, calculation, quote, line,
            project, part, job, planned, run, usage, revenue, expense
        ]
        for model in models { context.insert(model) }

        material.profile = profile
        purchase.material = material
        maintenance.printer = printer
        calculation.customer = customer
        quote.customer = customer
        line.quote = quote
        line.calculation = calculation
        project.customer = customer
        project.acceptedQuote = quote
        part.project = project
        job.part = part
        job.printer = printer
        planned.job = job
        planned.material = material
        run.job = job
        run.printer = printer
        usage.purchase = purchase
        usage.run = run
        revenue.project = project
        revenue.quote = quote
        revenue.customer = customer
        expense.project = project
    }
}

@MainActor
@Suite struct SettingsTests {
    private let us = Locale(identifier: "en_US")

    private func filledDraft() -> SettingsDraft {
        var draft = SettingsDraft()
        draft.businessName = "  Test Prints  "
        draft.electricityRate = "0.1534"
        draft.laborRate = "25"
        draft.printerRate = "0.75"
        draft.markup = "30"
        draft.failureAllowance = "8.875"
        draft.taxRate = "8.25"
        return draft
    }

    @Test func createsOnlyOneSettingsRecord() throws {
        let container = try AppDatabase.makeContainer(at: .inMemory)
        let service = SettingsService(context: container.mainContext)
        let first = try service.current()
        let second = try service.current()
        #expect(first.id == second.id)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<BusinessSettings>()) == 1)
    }

    @Test func savesExactRatesAndLogsActivity() throws {
        let container = try AppDatabase.makeContainer(at: .inMemory)
        let service = SettingsService(context: container.mainContext)
        let settings = try service.current()
        try service.save(try filledDraft().validated(locale: us).get(), to: settings)

        #expect(settings.businessName == "Test Prints")
        #expect(settings.electricityRateMicros == 153_400)
        #expect(settings.markupMicros == 300_000)
        #expect(settings.failureAllowanceMicros == 88_750)
        #expect(settings.taxRateMicros == 82_500)
        #expect(settings.quoteValidityDays == 30)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ActivityEvent>()) == 1)

        let reloaded = SettingsDraft(settings: settings, locale: us)
        #expect(reloaded.electricityRate == "0.1534")
        #expect(reloaded.failureAllowance == "8.875")
    }

    @Test func reportsEveryInvalidField() {
        var draft = filledDraft()
        draft.businessName = " "
        draft.email = "not an email"
        draft.laborRate = "abc"
        draft.failureAllowance = "101"
        guard case .failure(let errors) = draft.validated(locale: us) else {
            Issue.record("Invalid settings were accepted")
            return
        }
        #expect(Set(errors.messages.keys) == [.businessName, .email, .laborRate, .failureAllowance])

        // Rates can be saved before the business has a name.
        var nameless = filledDraft()
        nameless.businessName = ""
        guard case .success = nameless.validated(for: .rates, locale: us) else {
            Issue.record("A missing name must not block the rates page")
            return
        }
    }

    @Test func formatsRatesForDisplay() {
        #expect(DisplayFormat.rate(micros: 153_400, currencyCode: "USD", locale: us) == "$0.1534")
        #expect(DisplayFormat.rate(micros: 25_000_000, currencyCode: "USD", locale: us) == "$25.00")
        #expect(DisplayFormat.percent(micros: 88_750, locale: us) == "8.875%")
    }
}
