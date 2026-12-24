import Foundation
import SwiftData

/// One stored value. JSON keeps whole numbers, text and doubles exactly.
enum BackupValue: Codable, Equatable {
    case none, flag(Bool), whole(Int), number(Double), text(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .none
        } else if let value = try? container.decode(Bool.self) {
            self = .flag(value)
        } else if let value = try? container.decode(Int.self) {
            self = .whole(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .none: try container.encodeNil()
        case .flag(let value): try container.encode(value)
        case .whole(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        }
    }
}

/// Types that can be written to a backup.
protocol BackupScalar {
    var backupValue: BackupValue { get }
    init?(backupValue: BackupValue)
}

extension String: BackupScalar {
    var backupValue: BackupValue { .text(self) }
    init?(backupValue: BackupValue) {
        guard case .text(let value) = backupValue else { return nil }
        self = value
    }
}

extension Int: BackupScalar {
    var backupValue: BackupValue { .whole(self) }
    init?(backupValue: BackupValue) {
        guard case .whole(let value) = backupValue else { return nil }
        self = value
    }
}

extension Bool: BackupScalar {
    var backupValue: BackupValue { .flag(self) }
    init?(backupValue: BackupValue) {
        guard case .flag(let value) = backupValue else { return nil }
        self = value
    }
}

extension Date: BackupScalar {
    /// JSON has one kind of number, so whole seconds are stored the way they will be read back.
    var backupValue: BackupValue {
        let seconds = timeIntervalSinceReferenceDate
        return Int(exactly: seconds).map(BackupValue.whole) ?? .number(seconds)
    }
    init?(backupValue: BackupValue) {
        switch backupValue {
        case .number(let value): self.init(timeIntervalSinceReferenceDate: value)
        case .whole(let value): self.init(timeIntervalSinceReferenceDate: Double(value))
        default: return nil
        }
    }
}

extension UUID: BackupScalar {
    var backupValue: BackupValue { .text(uuidString) }
    init?(backupValue: BackupValue) {
        guard case .text(let value) = backupValue else { return nil }
        self.init(uuidString: value)
    }
}

extension Data: BackupScalar {
    var backupValue: BackupValue { .text(base64EncodedString()) }
    init?(backupValue: BackupValue) {
        guard case .text(let value) = backupValue else { return nil }
        self.init(base64Encoded: value)
    }
}

extension Optional: BackupScalar where Wrapped: BackupScalar {
    var backupValue: BackupValue { self?.backupValue ?? .none }
    init?(backupValue: BackupValue) {
        if backupValue == .none {
            self = Optional<Wrapped>.none
        } else {
            guard let value = Wrapped(backupValue: backupValue) else { return nil }
            self = value
        }
    }
}

protocol BackupRecord: PersistentModel {
    var id: UUID { get set }
    /// An empty record for a restore to fill in.
    static func blank() -> Self
    static var backupFields: [BackupField<Self>] { get }
}

/// A named property that a backup reads and a restore writes.
struct BackupField<Record: BackupRecord> {
    let name: String
    let read: (Record) -> BackupValue
    let write: (Record, BackupValue, BackupLinks) throws -> Void

    static func value<Value: BackupScalar>(_ name: String, _ path: ReferenceWritableKeyPath<Record, Value>) -> Self {
        Self(name: name, read: { $0[keyPath: path].backupValue }) { record, stored, _ in
            guard let value = Value(backupValue: stored) else { throw BackupError.damaged("\(Record.self).\(name)") }
            record[keyPath: path] = value
        }
    }

    /// A link to one other record, stored as that record's id.
    static func link<Other: BackupRecord>(_ name: String, _ path: ReferenceWritableKeyPath<Record, Other?>) -> Self {
        Self(name: name, read: { ($0[keyPath: path]?.id).backupValue }) { record, stored, links in
            guard let id = Optional<UUID>(backupValue: stored) else { throw BackupError.damaged("\(Record.self).\(name)") }
            guard let id else { return }
            guard let other = links.record(id, as: Other.self) else { throw BackupError.missingLink("\(Record.self).\(name)") }
            record[keyPath: path] = other
        }
    }
}

/// Records already created during a restore, found by type and id.
final class BackupLinks {
    private var records: [String: [UUID: any BackupRecord]] = [:]

    func add<Record: BackupRecord>(_ record: Record, id: UUID) throws {
        let table = String(describing: Record.self)
        guard records[table, default: [:]].updateValue(record, forKey: id) == nil else {
            throw BackupError.damaged("\(table) has the same record twice")
        }
    }

    func record<Record: BackupRecord>(_ id: UUID, as type: Record.Type) -> Record? {
        records[String(describing: type)]?[id] as? Record
    }
}

enum BackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion
    case damaged(String)
    case missingLink(String)
    case checkFailed

    var errorDescription: String? {
        switch self {
        case .notABackup: "This file is not a Filament IQ backup."
        case .newerVersion: "This backup was made by a newer version of Filament IQ. Update the app, then try again."
        case .damaged(let place), .missingLink(let place):
            "This backup is damaged and was not restored. Your current records have not changed. (\(place))"
        case .checkFailed:
            "The restored records did not match the backup, so nothing was changed. Try again."
        }
    }
}

struct BackupFile: Codable, Equatable {
    static let format = "filament-iq-backup"
    static let currentVersion = 1

    var format = BackupFile.format
    var version = BackupFile.currentVersion
    var appVersion = ""
    var createdAt = Date.now
    var tables: [String: [[String: BackupValue]]] = [:]

    /// Records the user would recognize, for the message shown before restoring.
    func count(_ table: String) -> Int { tables[table]?.count ?? 0 }
}
