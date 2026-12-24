import Foundation
import SwiftData

@MainActor
struct SettingsService {
    let context: ModelContext

    /// Returns the one settings record, creating it on first launch.
    func current() throws -> BusinessSettings {
        var request = FetchDescriptor<BusinessSettings>(sortBy: [SortDescriptor(\.createdAt)])
        request.fetchLimit = 1
        if let existing = try context.fetch(request).first { return existing }

        let settings = BusinessSettings()
        settings.currencyCode = SettingsDraft.defaultCurrency
        context.insert(settings)
        try context.saveOrUndo()
        return settings
    }

    /// Saves every change in the draft together, or none of them.
    func save(_ values: SettingsDraft.Values, to settings: BusinessSettings) throws {
        settings.businessName = values.businessName
        settings.email = values.email
        settings.phone = values.phone
        settings.currencyCode = values.currencyCode
        settings.electricityRateMicros = values.electricityRateMicros
        settings.laborRateMicros = values.laborRateMicros
        settings.printerRateMicros = values.printerRateMicros
        settings.markupMicros = values.markupMicros
        settings.failureAllowanceMicros = values.failureAllowanceMicros
        settings.accent = values.accent
        settings.address = values.address
        settings.logo = values.logo
        settings.measurement = values.measurement
        settings.taxName = values.taxName
        settings.taxRateMicros = values.taxRateMicros
        settings.quoteTerms = values.quoteTerms
        settings.quoteValidityDays = values.quoteValidityDays
        settings.notifyLowStock = values.notifyLowStock
        settings.notifyMaintenance = values.notifyMaintenance
        settings.notifyQuoteExpiry = values.notifyQuoteExpiry
        settings.updatedAt = .now
        context.insert(ActivityEvent(
            kind: .settingsUpdated, message: "Business settings updated", relatedID: settings.id
        ))
        try context.saveOrUndo()
    }
}
