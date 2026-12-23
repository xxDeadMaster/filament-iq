import Foundation

public enum UnitConversionError: Error, Equatable {
    case densityMustBePositive
    case diameterMustBePositive
}

/// Conversions between weight, volume and filament length.
/// Density is in grams per cubic centimeter, which equals grams per milliliter.
public enum UnitConverter {
    public static func milliliters(fromGrams grams: Decimal, density: Decimal) throws -> Decimal {
        guard density > 0 else { throw UnitConversionError.densityMustBePositive }
        return grams / density
    }

    public static func grams(fromMilliliters milliliters: Decimal, density: Decimal) throws -> Decimal {
        guard density > 0 else { throw UnitConversionError.densityMustBePositive }
        return milliliters * density
    }

    /// Length in meters of a round filament with the given weight.
    public static func filamentMeters(
        grams: Decimal,
        density: Decimal,
        diameterMillimeters: Decimal
    ) throws -> Decimal {
        try grams / gramsPerMeter(density: density, diameterMillimeters: diameterMillimeters)
    }

    public static func filamentGrams(
        meters: Decimal,
        density: Decimal,
        diameterMillimeters: Decimal
    ) throws -> Decimal {
        try meters * gramsPerMeter(density: density, diameterMillimeters: diameterMillimeters)
    }

    /// One meter has a volume of pi * r^2 cubic centimeters when r is in millimeters.
    private static func gramsPerMeter(density: Decimal, diameterMillimeters: Decimal) throws -> Decimal {
        guard density > 0 else { throw UnitConversionError.densityMustBePositive }
        guard diameterMillimeters > 0 else { throw UnitConversionError.diameterMustBePositive }
        let radius = diameterMillimeters / 2
        return Decimal.pi * radius * radius * density
    }
}
