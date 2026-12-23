import Foundation

/// Cost and value of a partly used spool or bottle.
///
/// Costs are worked out from the running total used, not use by use. That way the
/// costs of every use always add up to exactly the price paid, with no lost cents.
public enum StockMath {
    /// Cost of moving from one remaining amount to another. Negative when stock is added back.
    public static func costMinor(
        priceMinor: Int, originalMicros: Int, remainingBefore: Int, remainingAfter: Int
    ) -> Int {
        remainingValueMinor(priceMinor: priceMinor, originalMicros: originalMicros, remainingMicros: remainingBefore)
            - remainingValueMinor(priceMinor: priceMinor, originalMicros: originalMicros, remainingMicros: remainingAfter)
    }

    /// Share of the purchase price still on the shelf.
    public static func remainingValueMinor(priceMinor: Int, originalMicros: Int, remainingMicros: Int) -> Int {
        guard originalMicros > 0 else { return 0 }
        let remaining = min(max(remainingMicros, 0), originalMicros)
        return (Decimal(priceMinor) * Decimal(remaining) / Decimal(originalMicros)).roundedToInt() ?? 0
    }

    /// Whole prints possible, or nil when the amount per print is not above zero.
    public static func printsAvailable(remainingMicros: Int, perPrintMicros: Int) -> Int? {
        guard perPrintMicros > 0 else { return nil }
        return max(remainingMicros, 0) / perPrintMicros
    }
}
