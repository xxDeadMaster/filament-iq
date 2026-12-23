import Foundation

/// A recorded amount, held as whole minor units (cents for US dollars).
public struct Money: Hashable, Sendable, Codable {
    public let minorUnits: Int
    public let currencyCode: String

    public init(minorUnits: Int, currencyCode: String) {
        self.minorUnits = minorUnits
        self.currencyCode = currencyCode
    }

    /// Rounds the amount to the currency's smallest unit, halves away from zero.
    public init(amount: Decimal, currencyCode: String) throws {
        let scale = Self.scale(for: currencyCode)
        guard let units = (amount * scale).roundedToInt() else {
            throw MoneyError.amountOutOfRange
        }
        self.init(minorUnits: units, currencyCode: currencyCode)
    }

    public var amount: Decimal {
        Decimal(minorUnits) / Self.scale(for: currencyCode)
    }

    public static func sum(_ values: [Money], currencyCode: String) throws -> Money {
        var total = 0
        for value in values {
            guard value.currencyCode == currencyCode else { throw MoneyError.mixedCurrencies }
            let (next, overflow) = total.addingReportingOverflow(value.minorUnits)
            guard !overflow else { throw MoneyError.amountOutOfRange }
            total = next
        }
        return Money(minorUnits: total, currencyCode: currencyCode)
    }

    /// Number of decimal places the currency uses.
    public static func decimalPlaces(for currencyCode: String) -> Int {
        switch currencyCode {
        case "JPY", "KRW", "VND", "CLP", "ISK", "PYG", "UGX", "XAF", "XOF", "XPF":
            0
        case "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND":
            3
        default:
            2
        }
    }

    private static func scale(for currencyCode: String) -> Decimal {
        switch decimalPlaces(for: currencyCode) {
        case 0: 1
        case 3: 1000
        default: 100
        }
    }
}

public enum MoneyError: Error, Equatable {
    case mixedCurrencies
    case amountOutOfRange
}
