import Foundation
import SwiftData

/// The single settings record. SettingsService creates it and hands it out.
@Model
final class BusinessSettings {
    @Attribute(.unique) var id: UUID = UUID()
    var businessName: String = ""
    var email: String = ""
    var phone: String = ""
    var address: String = ""
    @Attribute(.externalStorage) var logo: Data?

    var currencyCode: String = "USD"
    var measurementRaw: String = MeasurementSystem.metric.rawValue

    var electricityRateMicros: Int = 0
    var laborRateMicros: Int = 0
    var printerRateMicros: Int = 0
    var markupMicros: Int = 0
    var failureAllowanceMicros: Int = 0

    var taxName: String = ""
    var taxRateMicros: Int = 0
    var quoteTerms: String = ""
    var quoteValidityDays: Int = 30
    var nextQuoteNumber: Int = 1

    var notifyLowStock: Bool = false
    var notifyMaintenance: Bool = false
    var notifyQuoteExpiry: Bool = false

    var accentRaw: String = AccentChoice.violet.rawValue
    var usesHigherContrast: Bool = false

    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init() {}

    var accent: AccentChoice {
        get { AccentChoice(rawValue: accentRaw) ?? .violet }
        set { accentRaw = newValue.rawValue }
    }

    var measurement: MeasurementSystem {
        get { MeasurementSystem(rawValue: measurementRaw) ?? .metric }
        set { measurementRaw = newValue.rawValue }
    }
}

/// One line of recent activity on the dashboard.
@Model
final class ActivityEvent {
    @Attribute(.unique) var id: UUID = UUID()
    var date: Date = Date.now
    var kindRaw: String = ActivityKind.recordUpdated.rawValue
    var message: String = ""
    var relatedID: UUID?
    var isDemo: Bool = false

    init(kind: ActivityKind, message: String, relatedID: UUID? = nil, date: Date = .now) {
        self.kindRaw = kind.rawValue
        self.message = message
        self.relatedID = relatedID
        self.date = date
    }

    var kind: ActivityKind {
        get { ActivityKind(rawValue: kindRaw) ?? .recordUpdated }
        set { kindRaw = newValue.rawValue }
    }
}
