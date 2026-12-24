import FilamentIQCore
import Foundation
import SwiftData

/// Sample records for looking around. They live in their own database, never in the user's.
@MainActor
enum DemoData {
    static func fill(_ context: ModelContext, now: Date = .now) throws {
        let us = Locale(identifier: "en_US_POSIX")
        let calendar = Calendar.current
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? now }

        let settings = try SettingsService(context: context).current()
        var draft = SettingsDraft()
        draft.businessName = "Sample Print Shop"
        draft.electricityRate = "0.15"
        draft.laborRate = "25"
        draft.printerRate = "0.5"
        draft.markup = "60"
        draft.failureAllowance = "8"
        draft.taxName = "Sales tax"
        draft.taxRate = "8.25"
        draft.quoteTerms = "Half due on approval, the rest on delivery."
        try SettingsService(context: context).save(draft.validated(locale: us).get(), to: settings)
        try MaterialProfileService(context: context).addBuiltInTypes()
        let business = BusinessContext(settings)

        let inventory = InventoryService(context: context)
        func material(_ type: String, _ technology: PrintTechnology, _ color: String, _ hex: String, _ price: String, _ count: String, low: String) throws -> Material {
            var item = MaterialDraft(locale: us)
            item.technology = technology
            item.typeName = type
            item.brand = "Sample"
            item.colorName = color
            item.colorHex = hex
            item.density = technology == .fdm ? "1.24" : "1.1"
            item.lowStock = low
            var stock = PurchaseDraft()
            stock.price = price
            stock.count = count
            stock.supplier = "Sample supplier"
            stock.date = ago(80)
            return try inventory.save(
                item.validated(locale: us).get(), to: nil,
                firstStock: stock.validated(currencyCode: "USD", locale: us).get(), currencyCode: "USD"
            )
        }
        let black = try material("PLA", .fdm, "Black", "1A1A1A", "19.99", "3", low: "500")
        let orange = try material("PETG", .fdm, "Orange", "F97316", "23.50", "2", low: "1200")
        let resin = try material("Standard resin", .resin, "Grey", "8A8F98", "34", "2", low: "300")

        let printers = PrinterService(context: context)
        func printer(_ name: String, _ technology: PrintTechnology, _ watts: String) throws -> Printer {
            var item = PrinterDraft(defaultRateMicros: 500_000, locale: us)
            item.name = name
            item.technology = technology
            item.watts = watts
            item.price = "450"
            item.lifespan = "4000"
            item.startingHours = "320"
            return try printers.save(item.validated(currencyCode: "USD", locale: us).get(), to: nil, currencyCode: "USD")
        }
        let fdm = try printer("Sample FDM printer", .fdm, "150")
        let sla = try printer("Sample resin printer", .resin, "60")
        var care = MaintenanceDraft(printerHoursMicros: fdm.totalHoursMicros, locale: us)
        care.title = "Replace nozzle"
        care.cost = "8.50"
        care.date = ago(40)
        care.remindsByDate = true
        care.dueDate = calendar.date(byAdding: .day, value: 5, to: now) ?? now
        try printers.save(care.validated(currencyCode: "USD", locale: us).get(), to: nil, printer: fdm)

        func customer(_ name: String) throws -> Customer {
            var item = CustomerDraft()
            item.name = name
            item.notes = "Sample customer"
            return try CustomerService(context: context).save(item.validated().get(), to: nil)
        }
        let production = ProductionService(context: context)
        let quotes = QuoteService(context: context)
        let money = MoneyService(context: context)

        struct Order {
            let customer, title: String
            let material: Material
            let printer: Printer
            let quantity, amount, hours, price: String
            let day: Int
            let fails: Bool
            let paid: Bool
        }
        let orders = [
            Order(customer: "Sample Customer A", title: "Cable clips", material: black, printer: fdm, quantity: "40", amount: "320", hours: "14", price: "2.50", day: 62, fails: false, paid: true),
            Order(customer: "Sample Customer B", title: "Drone mounts", material: orange, printer: fdm, quantity: "6", amount: "450", hours: "22", price: "24", day: 35, fails: true, paid: true),
            Order(customer: "Sample Customer A", title: "Miniature set", material: resin, printer: sla, quantity: "12", amount: "260", hours: "9", price: "11", day: 6, fails: false, paid: true),
            Order(customer: "Sample Customer C", title: "Enclosure lids", material: orange, printer: fdm, quantity: "10", amount: "380", hours: "18", price: "16", day: 2, fails: false, paid: false)
        ]
        var customers: [String: Customer] = [:]
        for order in orders {
            let buyer = try customers[order.customer] ?? customer(order.customer)
            customers[order.customer] = buyer
            var quote = QuoteDraft(settings: settings, customerID: buyer.id, locale: us)
            quote.title = order.title
            quote.issueDate = calendar.startOfDay(for: ago(order.day + 5))
            quote.lines[0].title = order.title
            quote.lines[0].quantity = order.quantity
            quote.lines[0].price = order.price
            guard let values = quote.evaluate(currencyCode: "USD", locale: us).values else { continue }
            let saved = try quotes.save(values, customer: buyer, to: nil, currencyCode: "USD")
            let project = try quotes.startProject(from: saved)
            guard let part = project.parts.first else { continue }
            var job = JobDraft(part: part)
            job.printerID = order.printer.id
            job.hours = order.hours
            job.cost = "20"
            job.materials = [MaterialAmountRow(materialID: order.material.id, amount: order.amount)]
            let saved2 = try production.save(job.validated(currencyCode: "USD", locale: us).get(), to: nil, in: part, currencyCode: "USD")
            if order.fails {
                var failed = RunDraft(job: saved2, locale: us)
                failed.outcome = .failed
                failed.hours = "3"
                failed.uses[0].amount = "70"
                failed.date = ago(order.day + 1)
                _ = try production.record(failed.validated(currencyCode: "USD", locale: us).get(), for: saved2, business: business)
            }
            guard order.paid else { continue }
            var run = RunDraft(job: saved2, locale: us)
            run.laborHours = "0.5"
            run.date = ago(order.day)
            _ = try production.record(run.validated(currencyCode: "USD", locale: us).get(), for: saved2, business: business)
            var payment = PaymentDraft(quote: saved, locale: us)
            payment.date = ago(max(order.day - 2, 0))
            try money.recordPayment(
                payment.validated(quote: saved, currencyCode: "USD", locale: us).get(), quote: saved, project: project, currencyCode: "USD"
            )
            try production.setStatus(.completed, project)
        }

        var open = QuoteDraft(settings: settings, customerID: customers["Sample Customer B"]?.id, locale: us)
        open.title = "Replacement gears"
        open.lines[0].title = "Gear, 32 teeth"
        open.lines[0].quantity = "20"
        open.lines[0].price = "4.75"
        if let values = open.evaluate(currencyCode: "USD", locale: us).values {
            let saved = try quotes.save(values, customer: customers["Sample Customer B"], to: nil, currencyCode: "USD")
            try quotes.setStatus(.sent, saved)
        }
        var priced = CalculatorDraft(technology: .fdm, business: business, locale: us)
        priced.name = "Cable clips"
        priced.quantity = "40"
        priced.use(black, forRow: priced.materials[0].id, currencyCode: "USD", locale: us)
        priced.materials[0].amount = "320"
        priced.use(fdm, currencyCode: "USD", locale: us)
        priced.numbers[.printingHours] = "14"
        priced.numbers[.postProcessingHours] = "0.5"
        let evaluation = priced.evaluate(currencyCode: "USD", locale: us)
        if let input = evaluation.saved, let result = evaluation.result {
            try CalculationStore(context: context).save(
                name: priced.name, technology: .fdm, quantity: evaluation.quantity, saved: input, result: result,
                customer: customers["Sample Customer A"], currencyCode: "USD", to: nil
            )
        }

        var expense = ExpenseDraft()
        expense.title = "Slicer subscription"
        expense.amount = "12"
        expense.category = .software
        expense.date = ago(3)
        try money.save(expense.validated(currencyCode: "USD", locale: us).get(), project: nil, to: nil, currencyCode: "USD")
    }
}
