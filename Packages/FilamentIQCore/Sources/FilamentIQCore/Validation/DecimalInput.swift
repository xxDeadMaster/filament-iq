import Foundation

public enum DecimalInputError: Error, Equatable {
    case notANumber
    case negative
    case tooLarge(maximum: Decimal)
}

/// Turns typed text into a number without guessing.
///
/// `Decimal(string:)` accepts "12abc" as 12, so the text is checked first.
/// Thousands separators are refused because "1,500" means 1.5 in some regions.
public enum DecimalInput {
    /// An empty field counts as zero.
    public static func parse(
        _ text: String,
        maximum: Decimal,
        locale: Locale = .current
    ) throws -> Decimal {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return 0 }

        if cleaned.hasPrefix("-") { throw DecimalInputError.negative }

        let separator = locale.decimalSeparator ?? "."
        if separator != "." {
            cleaned = cleaned.replacingOccurrences(of: separator, with: ".")
        }

        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        let digits = parts.joined()
        guard parts.count <= 2,
              !digits.isEmpty,
              digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
        else {
            throw DecimalInputError.notANumber
        }
        guard value <= maximum else { throw DecimalInputError.tooLarge(maximum: maximum) }
        return value
    }

    /// Text for an editable field, using the locale's decimal separator and no grouping.
    public static func text(for value: Decimal, locale: Locale = .current) -> String {
        let plain = NSDecimalNumber(decimal: value).description(withLocale: Locale(identifier: "en_US_POSIX"))
        guard let separator = locale.decimalSeparator, separator != "." else { return plain }
        return plain.replacingOccurrences(of: ".", with: separator)
    }
}
