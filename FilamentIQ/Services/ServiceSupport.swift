import FilamentIQCore
import Foundation
import SwiftData

enum ServiceError: LocalizedError, Equatable {
    case notEnoughStock
    case amountOutOfRange
    case hasHistory(String)
    case hasPrintRuns(String)
    case hasPayments(String)
    case quoteIsLocked
    case moreThanBalance

    var errorDescription: String? {
        switch self {
        case .notEnoughStock:
            "That is more than this spool or bottle has left."
        case .amountOutOfRange:
            "Enter an amount between zero and the original size."
        case .hasHistory(let name):
            "\(name) has history that your costs depend on. Archive it instead."
        case .hasPrintRuns(let name):
            "\(name) has recorded prints that your costs depend on. Remove those prints first, or set the status to Cancelled."
        case .hasPayments(let name):
            "\(name) has recorded payments. Remove those payments first."
        case .quoteIsLocked:
            "This quote was accepted, so its amounts are locked. Move it back to draft to change it."
        case .moreThanBalance:
            "That is more than the balance left on this quote."
        }
    }
}

extension ModelContext {
    /// Saves all pending changes, or puts everything back as it was.
    func saveOrUndo() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }

    func log(_ kind: ActivityKind, _ message: String, _ id: UUID?) {
        insert(ActivityEvent(kind: kind, message: message, relatedID: id))
    }
}

/// Collects a message for each field that needs fixing while a form is read.
struct FormCheck<Field: Hashable & Sendable> {
    private(set) var messages: [Field: String] = [:]
    let locale: Locale

    init(locale: Locale = .current) { self.locale = locale }

    mutating func fail(_ field: Field, _ message: String) {
        if messages[field] == nil { messages[field] = message }
    }

    mutating func required(_ text: String, _ field: Field, _ message: String) -> String {
        let trimmed = text.trimmed
        if trimmed.isEmpty { fail(field, message) }
        return trimmed
    }

    mutating func decimal(
        _ text: String, _ field: Field, maximum: Decimal, mustBePositive: Bool = false
    ) -> Decimal {
        do {
            let value = try DecimalInput.parse(text, maximum: maximum, locale: locale)
            if mustBePositive && value <= 0 { fail(field, "Enter more than zero.") }
            return value
        } catch DecimalInputError.negative {
            fail(field, "Enter zero or more.")
        } catch DecimalInputError.tooLarge(let limit) {
            fail(field, "Enter \(DecimalInput.text(for: limit, locale: locale)) or less.")
        } catch {
            fail(field, "Enter a number, such as \(DecimalInput.text(for: Decimal(15) / 10, locale: locale)).")
        }
        return 0
    }

    mutating func micros(
        _ text: String, _ field: Field, maximum: Decimal, mustBePositive: Bool = false
    ) -> Int {
        Micros.from(decimal(text, field, maximum: maximum, mustBePositive: mustBePositive)) ?? 0
    }

    mutating func percentMicros(_ text: String, _ field: Field, maximum: Decimal) -> Int {
        Micros.from(decimal(text, field, maximum: maximum) / 100) ?? 0
    }

    mutating func money(_ text: String, _ field: Field, currencyCode: String) -> Int {
        let value = decimal(text, field, maximum: 10_000_000)
        return (try? Money(amount: value, currencyCode: currencyCode).minorUnits) ?? 0
    }

    mutating func wholeNumber(_ text: String, _ field: Field, range: ClosedRange<Int>) -> Int {
        let trimmed = text.trimmed
        if trimmed.isEmpty && range.contains(0) { return 0 }
        guard let value = Int(trimmed), range.contains(value) else {
            fail(field, "Enter a whole number from \(range.lowerBound) to \(range.upperBound).")
            return range.lowerBound
        }
        return value
    }
}

/// Text for editable number fields. Zero shows as an empty field.
enum FormText {
    static func micros(_ value: Int, multiplier: Decimal = 1, locale: Locale = .current) -> String {
        value == 0 ? "" : DecimalInput.text(for: Micros.decimal(value) * multiplier, locale: locale)
    }

    static func money(_ minor: Int, currencyCode: String, locale: Locale = .current) -> String {
        guard minor != 0 else { return "" }
        return DecimalInput.text(for: Money(minorUnits: minor, currencyCode: currencyCode).amount, locale: locale)
    }

    static func whole(_ value: Int) -> String { value == 0 ? "" : String(value) }
}

struct FieldErrors<Field: Hashable & Sendable>: Error, Equatable {
    var messages: [Field: String]
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
