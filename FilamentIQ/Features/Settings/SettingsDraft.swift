import FilamentIQCore
import Foundation

/// The text being edited on the settings screen, kept apart from the saved record
/// so that leaving the screen discards unfinished changes.
struct SettingsDraft: Equatable {
    enum Field: String, CaseIterable, Hashable {
        case businessName, email, phone
        case electricityRate, laborRate, printerRate, markup, failureAllowance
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

    init() {}

    init(settings: BusinessSettings, locale: Locale = .current) {
        func text(_ micros: Int, multiplier: Decimal = 1) -> String {
            micros == 0 ? "" : DecimalInput.text(for: Micros.decimal(micros) * multiplier, locale: locale)
        }
        businessName = settings.businessName
        email = settings.email
        phone = settings.phone
        currencyCode = settings.currencyCode
        electricityRate = text(settings.electricityRateMicros)
        laborRate = text(settings.laborRateMicros)
        printerRate = text(settings.printerRateMicros)
        markup = text(settings.markupMicros, multiplier: 100)
        failureAllowance = text(settings.failureAllowanceMicros, multiplier: 100)
        accent = settings.accent
    }

    /// Returns checked values, or a message for each field that needs fixing.
    func validated(locale: Locale = .current) -> Result<Values, ValidationErrors> {
        var errors: [Field: String] = [:]

        func micros(_ text: String, _ field: Field, maximum: Decimal, isPercent: Bool = false) -> Int {
            do {
                let number = try DecimalInput.parse(text, maximum: maximum, locale: locale)
                return Micros.from(isPercent ? number / 100 : number) ?? 0
            } catch DecimalInputError.negative {
                errors[field] = "Enter zero or more."
            } catch DecimalInputError.tooLarge(let limit) {
                errors[field] = "Enter \(DecimalInput.text(for: limit, locale: locale)) or less."
            } catch {
                errors[field] = "Enter a number, such as \(DecimalInput.text(for: Decimal(15) / 10, locale: locale))."
            }
            return 0
        }

        let name = businessName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { errors[.businessName] = "Enter your business name." }

        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedEmail.isEmpty && !Self.looksLikeEmail(trimmedEmail) {
            errors[.email] = "Enter an address such as name@example.com."
        }

        let values = Values(
            businessName: name,
            email: trimmedEmail,
            phone: phone.trimmingCharacters(in: .whitespacesAndNewlines),
            currencyCode: currencyCode,
            electricityRateMicros: micros(electricityRate, .electricityRate, maximum: 1_000),
            laborRateMicros: micros(laborRate, .laborRate, maximum: 100_000),
            printerRateMicros: micros(printerRate, .printerRate, maximum: 100_000),
            markupMicros: micros(markup, .markup, maximum: 10_000, isPercent: true),
            failureAllowanceMicros: micros(failureAllowance, .failureAllowance, maximum: 100, isPercent: true),
            accent: accent
        )
        return errors.isEmpty ? .success(values) : .failure(ValidationErrors(messages: errors))
    }

    struct ValidationErrors: Error, Equatable {
        var messages: [Field: String]
    }

    private static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !text.contains(" ") else { return false }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }
}
