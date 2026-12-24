import Foundation

/// Exact storage for rates, percentages and quantities.
///
/// The database stores these as whole millionths, so a value such as
/// $0.1534 per kWh or 8.875% never picks up floating-point error.
/// Percentages are stored as fractions: 8.875% is 0.08875.
public enum Micros {
    public static let perUnit = 1_000_000

    /// Returns nil when the value is not a number or is too large to store.
    public static func from(_ value: Decimal) -> Int? {
        (value * Decimal(perUnit)).roundedToInt()
    }

    public static func decimal(_ micros: Int) -> Decimal {
        Decimal(micros) / Decimal(perUnit)
    }
}

extension Decimal {
    /// Rounds half away from zero to the given number of decimal places.
    public func rounded(toPlaces places: Int) -> Decimal {
        var input = self
        var output = Decimal()
        NSDecimalRound(&output, &input, places, .plain)
        return output
    }

    /// Rounds to a whole number, or returns nil when it does not fit in Int.
    public func roundedToInt() -> Int? {
        guard !isNaN else { return nil }
        let whole = rounded(toPlaces: 0)
        guard whole <= Decimal(Int.max), whole >= Decimal(Int.min) else { return nil }
        return NSDecimalNumber(decimal: whole).intValue
    }
}
