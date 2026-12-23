import Foundation

/// Suggests an hourly rate from what a printer costs to own. Electricity is never included.
public struct PrinterCost: Equatable, Sendable {
    /// Nil until a lifespan is known.
    public let depreciationPerHour: Decimal?
    /// Nil until the printer has hours and maintenance costs.
    public let maintenancePerHour: Decimal?

    public init(
        purchasePrice: Decimal, salvageValue: Decimal, lifespanHours: Int,
        maintenanceTotal: Decimal, hoursOnPrinter: Decimal
    ) {
        depreciationPerHour = lifespanHours > 0 && purchasePrice > 0
            ? max(purchasePrice - salvageValue, 0) / Decimal(lifespanHours) : nil
        maintenancePerHour = hoursOnPrinter > 0 && maintenanceTotal > 0
            ? maintenanceTotal / hoursOnPrinter : nil
    }

    public func suggestedRate(includingMaintenance: Bool) -> Decimal? {
        let maintenance = includingMaintenance ? maintenancePerHour : nil
        guard depreciationPerHour != nil || maintenance != nil else { return nil }
        return ((depreciationPerHour ?? 0) + (maintenance ?? 0)).rounded(toPlaces: 4)
    }
}
