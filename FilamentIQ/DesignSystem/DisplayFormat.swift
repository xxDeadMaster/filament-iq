import FilamentIQCore
import Foundation

/// Turns stored values into text for display, in the user's region format.
enum DisplayFormat {
    /// Rates keep up to four decimals, because electricity prices need them.
    static func rate(micros: Int, currencyCode: String, locale: Locale = .current) -> String {
        let places = Money.decimalPlaces(for: currencyCode)
        return Micros.decimal(micros).formatted(
            .currency(code: currencyCode)
                .precision(.fractionLength(places...max(places, 4)))
                .locale(locale)
        )
    }

    static func percent(micros: Int, locale: Locale = .current) -> String {
        Micros.decimal(micros).formatted(
            .percent.precision(.fractionLength(0...3)).locale(locale)
        )
    }
}
