import FilamentIQCore
import Foundation

struct PrinterDraft: Equatable {
    enum Field: Hashable { case name, price, watts, hours, rate, lifespan, salvage }

    struct Values {
        var name, manufacturer, modelName, notes: String
        var technology: PrintTechnology
        var priceMinor, powerWatts, startingHoursMicros, hourlyRateMicros, lifespanHours, salvageMinor: Int
        var purchaseDate: Date?
        var rateIncludesMaintenance: Bool
        var photo: Data?
    }

    var name = ""
    var manufacturer = ""
    var modelName = ""
    var technology = PrintTechnology.fdm
    var price = ""
    var hasPurchaseDate = false
    var purchaseDate = Calendar.current.startOfDay(for: .now)
    var watts = ""
    var startingHours = ""
    var rate = ""
    var rateIncludesMaintenance = true
    var lifespan = ""
    var salvage = ""
    var notes = ""
    var photo: Data?

    init(defaultRateMicros: Int = 0, locale: Locale = .current) {
        rate = FormText.micros(defaultRateMicros, locale: locale)
    }

    init(printer: Printer, locale: Locale = .current) {
        name = printer.name
        manufacturer = printer.manufacturer
        modelName = printer.modelName
        technology = printer.technology
        price = FormText.money(printer.purchasePriceMinor, currencyCode: printer.currencyCode, locale: locale)
        hasPurchaseDate = printer.purchaseDate != nil
        purchaseDate = printer.purchaseDate ?? purchaseDate
        watts = FormText.whole(printer.powerWatts)
        startingHours = FormText.micros(printer.startingHoursMicros, locale: locale)
        rate = FormText.micros(printer.hourlyRateMicros, locale: locale)
        rateIncludesMaintenance = printer.rateIncludesMaintenance
        lifespan = FormText.whole(printer.lifespanHours)
        salvage = FormText.money(printer.salvageValueMinor, currencyCode: printer.currencyCode, locale: locale)
        notes = printer.notes
        photo = printer.photo
    }

    func validated(currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        let values = Values(
            name: check.required(name, .name, "Enter a name for this printer."),
            manufacturer: manufacturer.trimmed, modelName: modelName.trimmed, notes: notes.trimmed,
            technology: technology,
            priceMinor: check.money(price, .price, currencyCode: currencyCode),
            powerWatts: check.wholeNumber(watts, .watts, range: 0...20_000),
            startingHoursMicros: check.micros(startingHours, .hours, maximum: 1_000_000),
            hourlyRateMicros: check.micros(rate, .rate, maximum: 100_000),
            lifespanHours: check.wholeNumber(lifespan, .lifespan, range: 0...1_000_000),
            salvageMinor: check.money(salvage, .salvage, currencyCode: currencyCode),
            purchaseDate: hasPurchaseDate ? purchaseDate : nil,
            rateIncludesMaintenance: rateIncludesMaintenance,
            photo: photo
        )
        if values.salvageMinor > values.priceMinor {
            check.fail(.salvage, "Enter the purchase price or less.")
        }
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}

struct MaintenanceDraft: Equatable {
    enum Field: Hashable { case title, cost, hours, dueHours }

    struct Values {
        var title, notes: String
        var date: Date
        var costMinor, hoursMicros: Int
        var nextDueDate: Date?
        var nextDueHoursMicros: Int?
    }

    var title = ""
    var date = Calendar.current.startOfDay(for: .now)
    var cost = ""
    var hours = ""
    var remindsByDate = false
    var dueDate = Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now
    var remindsByHours = false
    var hoursUntilDue = ""
    var notes = ""

    init(printerHoursMicros: Int, locale: Locale = .current) {
        hours = FormText.micros(printerHoursMicros, locale: locale)
    }

    init(record: PrinterMaintenance, locale: Locale = .current) {
        title = record.title
        date = record.date
        cost = FormText.money(record.costMinor, currencyCode: record.currencyCode, locale: locale)
        hours = FormText.micros(record.printerHoursMicros, locale: locale)
        remindsByDate = record.nextDueDate != nil
        dueDate = record.nextDueDate ?? dueDate
        remindsByHours = record.nextDueHoursMicros != nil
        hoursUntilDue = FormText.micros((record.nextDueHoursMicros ?? 0) - (record.nextDueHoursMicros == nil ? 0 : record.printerHoursMicros), locale: locale)
        notes = record.notes
    }

    func validated(currencyCode: String, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        let hoursMicros = check.micros(hours, .hours, maximum: 1_000_000)
        let interval = remindsByHours
            ? check.micros(hoursUntilDue, .dueHours, maximum: 100_000, mustBePositive: true) : 0
        let values = Values(
            title: check.required(title, .title, "Enter what was done, such as Nozzle replaced."),
            notes: notes.trimmed, date: date,
            costMinor: check.money(cost, .cost, currencyCode: currencyCode),
            hoursMicros: hoursMicros,
            nextDueDate: remindsByDate ? Calendar.current.startOfDay(for: dueDate) : nil,
            nextDueHoursMicros: remindsByHours ? hoursMicros + interval : nil
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }
}
