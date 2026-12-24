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

    static func amount(minor: Int, currencyCode: String) -> Decimal {
        Money(minorUnits: minor, currencyCode: currencyCode).amount
    }

    static func money(minor: Int, currencyCode: String, locale: Locale = .current) -> String {
        Money(minorUnits: minor, currencyCode: currencyCode).amount.formatted(
            .currency(code: currencyCode).locale(locale)
        )
    }

    /// Filament weight or resin volume in the unit system chosen in Settings.
    static func quantity(
        micros: Int, _ technology: PrintTechnology, _ system: MeasurementSystem, locale: Locale = .current
    ) -> String {
        let base = Micros.decimal(micros)
        let large = abs(base) >= 1000
        let (value, unit): (Decimal, String) = switch (technology, system) {
        case (.fdm, .metric): large ? (base / 1000, "kg") : (base, "g")
        case (.resin, .metric): large ? (base / 1000, "L") : (base, "ml")
        case (.fdm, .imperial):
            abs(base) >= gramsPerPound ? (base / gramsPerPound, "lb") : (base * 16 / gramsPerPound, "oz")
        case (.resin, .imperial): (base / millilitersPerFluidOunce, "fl oz")
        }
        let places = unit == "g" || unit == "ml" ? 0...1 : 0...2
        return "\(value.formatted(.number.precision(.fractionLength(places)).locale(locale))) \(unit)"
    }

    static func length(meters: Decimal, _ system: MeasurementSystem, locale: Locale = .current) -> String {
        let value = system == .metric ? meters : meters / metersPerFoot
        let number = value.formatted(.number.precision(.fractionLength(0)).locale(locale))
        return "\(number) \(system == .metric ? "m" : "ft")"
    }

    static func hours(micros: Int, locale: Locale = .current) -> String {
        "\(Micros.decimal(micros).formatted(.number.precision(.fractionLength(0...1)).locale(locale))) h"
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    static func month(_ date: Date) -> String { date.formatted(.dateTime.month(.wide).year()) }

    private static let gramsPerPound = Decimal(45_359_237) / 100_000
    private static let millilitersPerFluidOunce = Decimal(295_735_295_625) / 10_000_000_000
    private static let metersPerFoot = Decimal(3048) / 10_000
}
