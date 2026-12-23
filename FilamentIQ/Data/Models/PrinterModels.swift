import Foundation
import SwiftData

@Model
final class Printer {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var manufacturer: String = ""
    var modelName: String = ""
    var technologyRaw: String = PrintTechnology.fdm.rawValue
    var purchasePriceMinor: Int = 0
    var currencyCode: String = "USD"
    var purchaseDate: Date?
    var powerWatts: Int = 0
    /// Hours already on the machine when it was added. Recorded runs add to this.
    var startingHoursMicros: Int = 0
    var hourlyRateMicros: Int = 0
    /// When true, the calculator hides its separate maintenance line.
    var rateIncludesMaintenance: Bool = true
    var lifespanHours: Int = 0
    var salvageValueMinor: Int = 0
    var notes: String = ""
    @Attribute(.externalStorage) var photo: Data?
    var isArchived: Bool = false
    var isDemo: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    @Relationship(deleteRule: .cascade, inverse: \PrinterMaintenance.printer)
    var maintenance: [PrinterMaintenance] = []

    @Relationship(deleteRule: .nullify, inverse: \PrintJob.printer)
    var jobs: [PrintJob] = []

    @Relationship(deleteRule: .nullify, inverse: \PrintRun.printer)
    var runs: [PrintRun] = []

    init(name: String, technology: PrintTechnology) {
        self.name = name
        self.technologyRaw = technology.rawValue
    }

    var technology: PrintTechnology {
        get { PrintTechnology(rawValue: technologyRaw) ?? .fdm }
        set { technologyRaw = newValue.rawValue }
    }
}

@Model
final class PrinterMaintenance {
    @Attribute(.unique) var id: UUID = UUID()
    var date: Date = Date.now
    var title: String = ""
    var notes: String = ""
    var costMinor: Int = 0
    var currencyCode: String = "USD"
    var printerHoursMicros: Int = 0
    var nextDueDate: Date?
    var nextDueHoursMicros: Int?

    var printer: Printer?

    init(title: String, costMinor: Int, currencyCode: String, date: Date = .now) {
        self.title = title
        self.costMinor = costMinor
        self.currencyCode = currencyCode
        self.date = date
    }
}
