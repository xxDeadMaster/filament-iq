import FilamentIQCore
import Foundation
import SwiftData

@MainActor
struct BackupService {
    /// Every kind of record. Linked records come after the ones they point to.
    static let types: [any BackupRecord.Type] = [
        BusinessSettings.self, ActivityEvent.self, MaterialProfile.self, Material.self, MaterialPurchase.self,
        Printer.self, PrinterMaintenance.self, Customer.self, Calculation.self, Project.self, Quote.self,
        QuoteLineItem.self, ProjectPart.self, PrintJob.self, JobMaterial.self, PrintRun.self, MaterialUsage.self,
        RevenueRecord.self, Expense.self
    ]

    // MARK: Making a backup

    static func makeFile(from context: ModelContext, now: Date = .now) throws -> BackupFile {
        var file = BackupFile()
        file.createdAt = now
        file.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        func table<Record: BackupRecord>(_ type: Record.Type) throws -> [[String: BackupValue]] {
            let fields = Record.backupFields
            return try context.fetch(FetchDescriptor<Record>())
                .sorted { $0.id.uuidString < $1.id.uuidString }
                .map { record in
                    Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.read(record)) })
                }
        }
        for type in types { file.tables[String(describing: type)] = try table(type) }
        return file
    }

    static func encode(_ file: BackupFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    // MARK: Reading a backup

    static func decode(_ data: Data) throws -> BackupFile {
        struct Header: Decodable { let format: String; let version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == BackupFile.format else {
            throw BackupError.notABackup
        }
        guard header.version <= BackupFile.currentVersion else { throw BackupError.newerVersion }
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: data) else {
            throw BackupError.damaged("unreadable")
        }
        return file
    }

    /// Fills an empty database. Nothing is saved if any part of the backup is wrong.
    static func fill(_ context: ModelContext, from file: BackupFile) throws {
        let links = BackupLinks()
        func create<Record: BackupRecord>(_ type: Record.Type) throws {
            let name = String(describing: type)
            guard let rows = file.tables[name] else { throw BackupError.damaged("\(name) is missing") }
            for row in rows {
                guard let stored = row["id"], let id = UUID(backupValue: stored) else {
                    throw BackupError.damaged("\(name) has no id")
                }
                let record = Record.blank()
                record.id = id
                context.insert(record)
                try links.add(record, id: id)
            }
        }
        /// Runs after every record exists, so that links always have something to point to.
        func setValues<Record: BackupRecord>(_ type: Record.Type) throws {
            let name = String(describing: type)
            let fields = Record.backupFields
            for row in file.tables[name] ?? [] {
                guard let stored = row["id"], let id = UUID(backupValue: stored), let record = links.record(id, as: type) else {
                    throw BackupError.damaged("\(name) has no id")
                }
                for field in fields {
                    guard let value = row[field.name] else { throw BackupError.damaged("\(name).\(field.name) is missing") }
                    try field.write(record, value, links)
                }
            }
        }
        do {
            for type in types { try create(type) }
            for type in types { try setValues(type) }
        } catch {
            context.rollback()
            throw error
        }
        try context.saveOrUndo()
    }

    /// Restores into a new database beside the current one, reads it back, and switches
    /// only when every value matches the backup.
    static func restore(_ data: Data, library: StoreLibrary) throws {
        let file = try decode(data)
        let folder = StoreLibrary.newFolderName()
        do {
            try autoreleasepool {
                let container = try AppDatabase.makeContainer(at: .file(library.storeURL(inFolder: folder)))
                container.mainContext.autosaveEnabled = false
                try fill(container.mainContext, from: file)
            }
            // A second container reads from the file, not from memory.
            let check = try AppDatabase.makeContainer(at: .file(library.storeURL(inFolder: folder)))
            guard try makeFile(from: check.mainContext).tables == file.tables else { throw BackupError.checkFailed }
            try library.activate(folder)
        } catch {
            library.removeFolder(folder)
            throw error
        }
    }
}

/// Payments and expenses as a table for a spreadsheet or an accountant.
@MainActor
enum TransactionExport {
    static func csv(payments: [RevenueRecord], expenses: [Expense], purchases: [MaterialPurchase], maintenance: [PrinterMaintenance]) -> String {
        func amount(_ minor: Int, _ code: String) -> String {
            NSDecimalNumber(decimal: Money(minorUnits: minor, currencyCode: code).amount)
                .description(withLocale: Locale(identifier: "en_US_POSIX"))
        }
        var rows: [(date: Date, cells: [String])] = []
        for item in payments {
            rows.append((item.receivedAt, [
                "Payment", item.quote.map { "Quote \($0.number)" } ?? item.project?.name ?? "Other income",
                item.customer?.name ?? "", amount(item.amountBeforeTaxMinor, item.currencyCode),
                amount(item.taxMinor, item.currencyCode), item.currencyCode, item.notes
            ]))
        }
        for item in expenses {
            rows.append((item.date, [
                "Expense: \(item.category.label)", item.title, "", amount(-item.amountMinor, item.currencyCode), "0",
                item.currencyCode, item.notes
            ]))
        }
        for item in purchases {
            rows.append((item.purchaseDate, [
                "Material", item.material?.displayName ?? "", item.supplier, amount(-item.priceMinor, item.currencyCode), "0",
                item.currencyCode, item.notes
            ]))
        }
        for item in maintenance where item.costMinor != 0 {
            rows.append((item.date, [
                "Maintenance", "\(item.printer?.name ?? ""): \(item.title)", "", amount(-item.costMinor, item.currencyCode), "0",
                item.currencyCode, item.notes
            ]))
        }
        let style = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let header = ["Date", "Type", "Description", "Customer or supplier", "Amount before tax", "Tax", "Currency", "Notes"]
        return ([header] + rows.sorted { $0.date < $1.date }.map { [$0.date.formatted(style)] + $0.cells })
            .map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes text safely. Text that a spreadsheet would run as a formula is marked as text.
    private static func cell(_ value: String) -> String {
        var text = value
        if let first = text.first, "=+-@\t\r".contains(first), Double(text) == nil { text = "'" + text }
        guard text.contains(where: { ",\"\n\r".contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
