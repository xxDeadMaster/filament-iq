import Foundation
import SwiftData

@Model
final class Project {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var details: String = ""
    var statusRaw: String = ProjectStatus.planning.rawValue
    var dueDate: Date?
    var completedAt: Date?
    var notes: String = ""
    var isDemo: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var customer: Customer?

    @Relationship(deleteRule: .nullify, inverse: \Quote.project)
    var acceptedQuote: Quote?

    @Relationship(deleteRule: .cascade, inverse: \ProjectPart.project)
    var parts: [ProjectPart] = []

    @Relationship(deleteRule: .nullify, inverse: \RevenueRecord.project)
    var revenue: [RevenueRecord] = []

    @Relationship(deleteRule: .nullify, inverse: \Expense.project)
    var expenses: [Expense] = []

    init(name: String) {
        self.name = name
    }

    var status: ProjectStatus {
        get { ProjectStatus(rawValue: statusRaw) ?? .planning }
        set { statusRaw = newValue.rawValue }
    }
}

@Model
final class ProjectPart {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var quantity: Int = 1
    var notes: String = ""
    var sortOrder: Int = 0

    var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \PrintJob.part)
    var jobs: [PrintJob] = []

    init(name: String, quantity: Int = 1, sortOrder: Int = 0) {
        self.name = name
        self.quantity = quantity
        self.sortOrder = sortOrder
    }
}

/// The plan for a print. Each attempt at it is a PrintRun.
@Model
final class PrintJob {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var statusRaw: String = PrintJobStatus.queued.rawValue
    var plannedQuantity: Int = 1
    var estimatedHoursMicros: Int = 0
    var estimatedCostMinor: Int = 0
    var currencyCode: String = "USD"
    var notes: String = ""
    var sortOrder: Int = 0
    var createdAt: Date = Date.now

    var part: ProjectPart?
    var printer: Printer?

    @Relationship(deleteRule: .cascade, inverse: \JobMaterial.job)
    var materials: [JobMaterial] = []

    /// Runs carry real costs, so deleting a job never deletes them.
    @Relationship(deleteRule: .nullify, inverse: \PrintRun.job)
    var runs: [PrintRun] = []

    init(name: String, currencyCode: String) {
        self.name = name
        self.currencyCode = currencyCode
    }

    var status: PrintJobStatus {
        get { PrintJobStatus(rawValue: statusRaw) ?? .queued }
        set { statusRaw = newValue.rawValue }
    }
}

/// The planned amount of one material for one job.
@Model
final class JobMaterial {
    @Attribute(.unique) var id: UUID = UUID()
    var plannedMicros: Int = 0
    var sortOrder: Int = 0

    var job: PrintJob?
    var material: Material?

    init(plannedMicros: Int, sortOrder: Int = 0) {
        self.plannedMicros = plannedMicros
        self.sortOrder = sortOrder
    }
}

/// One real attempt at a print job, with what it actually used and cost.
@Model
final class PrintRun {
    @Attribute(.unique) var id: UUID = UUID()
    var finishedAt: Date = Date.now
    var outcomeRaw: String = PrintOutcome.succeeded.rawValue
    var isReprint: Bool = false
    var goodPieces: Int = 0
    var actualHoursMicros: Int = 0
    /// Total cost of the run, including the material in its usage records.
    var actualCostMinor: Int = 0
    var currencyCode: String = "USD"
    var notes: String = ""

    var job: PrintJob?
    var printer: Printer?

    @Relationship(deleteRule: .nullify, inverse: \MaterialUsage.run)
    var usages: [MaterialUsage] = []

    init(outcome: PrintOutcome, currencyCode: String, finishedAt: Date = .now) {
        self.outcomeRaw = outcome.rawValue
        self.currencyCode = currencyCode
        self.finishedAt = finishedAt
    }

    var outcome: PrintOutcome {
        get { PrintOutcome(rawValue: outcomeRaw) ?? .succeeded }
        set { outcomeRaw = newValue.rawValue }
    }
}
