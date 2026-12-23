import SwiftUI

/// The settings most screens need, passed down from the root view.
struct BusinessContext: Equatable {
    var currencyCode = "USD"
    var measurement = MeasurementSystem.metric
    var printerRateMicros = 0
}

extension EnvironmentValues {
    @Entry var business = BusinessContext()
}

extension BusinessContext {
    init(_ settings: BusinessSettings?) {
        guard let settings else { return }
        currencyCode = settings.currencyCode
        measurement = settings.measurement
        printerRateMicros = settings.printerRateMicros
    }
}
