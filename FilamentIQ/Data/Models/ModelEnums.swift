import Foundation

// Raw values are stored in the database. Never rename one after release.

enum PrintTechnology: String, CaseIterable, Codable, Sendable {
    case fdm, resin
}

enum UsageReason: String, CaseIterable, Codable, Sendable {
    case print, failedPrint, reprint, manual, stockCorrection
}

enum ProjectStatus: String, CaseIterable, Codable, Sendable {
    case planning, quoted, approved, inProduction, completed, cancelled
}

enum PrintJobStatus: String, CaseIterable, Codable, Sendable {
    case queued, printing, completed, cancelled
}

enum PrintOutcome: String, CaseIterable, Codable, Sendable {
    case succeeded, failed, cancelled
}

/// Expired is worked out from the expiration date, so it is never stored.
enum QuoteStatus: String, CaseIterable, Codable, Sendable {
    case draft, sent, accepted, rejected
}

enum ExpenseCategory: String, CaseIterable, Codable, Sendable {
    case hardware, packaging, utilities, software, shipping, rent, marketing, other
}

enum ActivityKind: String, CaseIterable, Codable, Sendable {
    case settingsUpdated, recordAdded, recordUpdated, recordArchived, recordDeleted
    case stockUsed, printFinished, quoteStatusChanged, paymentRecorded
}

enum MeasurementSystem: String, CaseIterable, Codable, Sendable {
    case metric, imperial
}

enum AccentChoice: String, CaseIterable, Codable, Sendable {
    case violet, cyan
}
