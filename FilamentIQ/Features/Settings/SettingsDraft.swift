import FilamentIQCore
import Foundation

/// The text being edited on the settings screen, kept apart from the saved record
/// so that leaving the screen discards unfinished changes.
struct SettingsDraft: Equatable {
    enum Field: String, CaseIterable, Hashable {
        case businessName, email, phone
        case electricityRate, laborRate, printerRate, markup, failureAllowance
        case taxRate, quoteValidity
    }

    /// Checked values, ready to store.
    struct Values: Equatable {
        var businessName: String
        var email: String
        var phone: String
        var currencyCode: String
        var electricityRateMicros: Int
        var laborRateMicros: Int
        var printerRateMicros: Int
        var markupMicros: Int
        var failureAllowanceMicros: Int
        var accent: AccentChoice
        var address: String
        var logo: Data?
        var measurement: MeasurementSystem
        var taxName: String
        var taxRateMicros: Int
        var quoteTerms: String
        var quoteValidityDays: Int
        var notifyLowStock, notifyMaintenance, notifyQuoteExpiry: Bool
    }

    static let supportedCurrencies = [
        "USD", "EUR", "GBP", "CAD", "AUD", "NZD", "JPY", "CHF", "SEK", "NOK", "DKK",
        "PLN", "CZK", "MXN", "BRL", "INR", "SGD", "ZAR"
    ]

    static var defaultCurrency: String { "USD" }

    var businessName = ""
    var email = ""
    var phone = ""
    var currencyCode = SettingsDraft.defaultCurrency
    var electricityRate = ""
    var laborRate = ""
    var printerRate = ""
    var markup = ""
    var failureAllowance = ""
    var accent = AccentChoice.violet
    var address = ""
    var logo: Data?
    var measurement = MeasurementSystem.metric
    var taxName = ""
    var taxRate = ""
    var quoteTerms = ""
    var quoteValidity = "30"
    var notifyLowStock = false
    var notifyMaintenance = false
    var notifyQuoteExpiry = false

    init() {}

    init(settings: BusinessSettings, locale: Locale = .current) {
        businessName = settings.businessName
        email = settings.email
        phone = settings.phone
        currencyCode = settings.currencyCode
        electricityRate = FormText.micros(settings.electricityRateMicros, locale: locale)
        laborRate = FormText.micros(settings.laborRateMicros, locale: locale)
        printerRate = FormText.micros(settings.printerRateMicros, locale: locale)
        markup = FormText.micros(settings.markupMicros, multiplier: 100, locale: locale)
        failureAllowance = FormText.micros(settings.failureAllowanceMicros, multiplier: 100, locale: locale)
        accent = settings.accent
        address = settings.address
        logo = settings.logo
        measurement = settings.measurement
        taxName = settings.taxName
        taxRate = FormText.micros(settings.taxRateMicros, multiplier: 100, locale: locale)
        quoteTerms = settings.quoteTerms
        quoteValidity = String(settings.quoteValidityDays)
        notifyLowStock = settings.notifyLowStock
        notifyMaintenance = settings.notifyMaintenance
        notifyQuoteExpiry = settings.notifyQuoteExpiry
    }

    /// Returns checked values, or a message for each field that needs fixing.
    /// The business name is needed only on the page that asks for it.
    func validated(for page: SettingsPage = .business, locale: Locale = .current) -> Result<Values, FieldErrors<Field>> {
        var check = FormCheck<Field>(locale: locale)
        if !email.trimmed.isEmpty && !Self.looksLikeEmail(email.trimmed) {
            check.fail(.email, "Enter an address such as name@example.com.")
        }
        let values = Values(
            businessName: page == .business
                ? check.required(businessName, .businessName, "Enter your business name.") : businessName.trimmed,
            email: email.trimmed,
            phone: phone.trimmed,
            currencyCode: currencyCode,
            electricityRateMicros: check.micros(electricityRate, .electricityRate, maximum: 1_000),
            laborRateMicros: check.micros(laborRate, .laborRate, maximum: 100_000),
            printerRateMicros: check.micros(printerRate, .printerRate, maximum: 100_000),
            markupMicros: check.percentMicros(markup, .markup, maximum: 10_000),
            failureAllowanceMicros: check.percentMicros(failureAllowance, .failureAllowance, maximum: 100),
            accent: accent,
            address: address.trimmed,
            logo: logo,
            measurement: measurement,
            taxName: taxName.trimmed,
            taxRateMicros: check.percentMicros(taxRate, .taxRate, maximum: 100),
            quoteTerms: quoteTerms.trimmed,
            quoteValidityDays: check.wholeNumber(quoteValidity, .quoteValidity, range: 1...365),
            notifyLowStock: notifyLowStock, notifyMaintenance: notifyMaintenance, notifyQuoteExpiry: notifyQuoteExpiry
        )
        return check.messages.isEmpty ? .success(values) : .failure(FieldErrors(messages: check.messages))
    }

    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !text.contains(" ") else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }
}
