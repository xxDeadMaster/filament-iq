import Foundation

/// Saves a decimal as text, so reopening a calculation gives exactly the same number.
@propertyWrapper
public struct Exact: Codable, Hashable, Sendable {
    public var wrappedValue: Decimal

    public init(wrappedValue: Decimal) { self.wrappedValue = wrappedValue }

    private static let locale = Locale(identifier: "en_US_POSIX")

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = Decimal(string: text, locale: Self.locale) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a decimal: \(text)")
        }
        wrappedValue = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(NSDecimalNumber(decimal: wrappedValue).description(withLocale: Self.locale))
    }
}
