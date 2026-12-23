import SwiftUI

/// The settings most screens need, passed down from the root view.
struct BusinessContext: Equatable {
    var currencyCode = "USD"
    var measurement = MeasurementSystem.metric
    var printerRateMicros = 0
    var electricityRateMicros = 0
    var laborRateMicros = 0
    var markupMicros = 0
    var failureAllowanceMicros = 0
    var taxRateMicros = 0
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
        electricityRateMicros = settings.electricityRateMicros
        laborRateMicros = settings.laborRateMicros
        markupMicros = settings.markupMicros
        failureAllowanceMicros = settings.failureAllowanceMicros
        taxRateMicros = settings.taxRateMicros
    }
}
