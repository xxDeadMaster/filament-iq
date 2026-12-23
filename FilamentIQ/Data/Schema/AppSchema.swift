import Foundation
import SwiftData

/// Version 1 of the database.
///
/// Before changing any stored property after release: copy the current models
/// into a frozen enum for this version, add SchemaV2, and add a migration stage
/// with a test that opens a version 1 database.
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            MaterialProfile.self, Material.self, MaterialPurchase.self, MaterialUsage.self,
            Printer.self, PrinterMaintenance.self,
            Customer.self, Project.self, ProjectPart.self, PrintJob.self, JobMaterial.self, PrintRun.self,
            Calculation.self, Quote.self, QuoteLineItem.self, RevenueRecord.self, Expense.self,
            BusinessSettings.self, ActivityEvent.self
        ]
    }
}

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum AppDatabase {
    enum Location {
        case inMemory
        case file(URL)
    }

    static func makeContainer(at location: Location) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration: ModelConfiguration
        switch location {
        case .inMemory:
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .file(let url):
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        }
        return try ModelContainer(
            for: schema, migrationPlan: AppMigrationPlan.self, configurations: [configuration]
        )
    }

    static func storeURL(folder: String = "Database") -> URL {
        URL.applicationSupportDirectory
            .appending(path: folder, directoryHint: .isDirectory)
            .appending(path: "FilamentIQ.store")
    }
}
