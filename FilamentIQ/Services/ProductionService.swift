import FilamentIQCore
import Foundation
import SwiftData

/// Projects, print jobs and the runs that turn plans into real costs.
@MainActor
struct ProductionService {
    let context: ModelContext

    // MARK: Projects

    @discardableResult
    func save(_ values: ProjectDraft.Values, customer: Customer?, to existing: Project?) throws -> Project {
        let project = existing ?? Project(name: values.name)
        if existing == nil { context.insert(project) }
        project.name = values.name
        project.details = values.details
        project.notes = values.notes
        project.dueDate = values.dueDate
        project.customer = customer
        project.updatedAt = .now
        context.log(existing == nil ? .recordAdded : .recordUpdated,
                    "\(project.name) \(existing == nil ? "started" : "updated")", project.id)
        try context.saveOrUndo()
        return project
    }

    func setStatus(_ status: ProjectStatus, _ project: Project) throws {
        guard status != project.status else { return }
        project.status = status
        project.completedAt = status == .completed ? .now : nil
        project.updatedAt = .now
        context.log(.recordUpdated, "\(project.name): \(status.label.lowercased())", project.id)
        try context.saveOrUndo()
    }

    /// Payments and expenses are kept, because that money really moved.
    func delete(_ project: Project) throws {
        guard project.runs.isEmpty else { throw ServiceError.hasPrintRuns(project.name) }
        context.log(.recordDeleted, "\(project.name) deleted", nil)
        context.delete(project)
        try context.saveOrUndo()
    }

    // MARK: Parts

    func save(_ values: PartDraft.Values, to existing: ProjectPart?, in project: Project) throws {
        let part = existing ?? ProjectPart(name: values.name)
        if existing == nil {
            context.insert(part)
            part.sortOrder = (project.parts.map(\.sortOrder).max() ?? -1) + 1
            part.project = project
        }
        part.name = values.name
        part.quantity = values.quantity
        part.notes = values.notes
        project.updatedAt = .now
        try context.saveOrUndo()
    }

    func delete(_ part: ProjectPart) throws {
        guard part.jobs.allSatisfy({ $0.runs.isEmpty }) else { throw ServiceError.hasPrintRuns(part.name) }
        context.delete(part)
        try context.saveOrUndo()
    }

    // MARK: Print jobs

    @discardableResult
    func save(
        _ values: JobDraft.Values, to existing: PrintJob?, in part: ProjectPart, currencyCode: String
    ) throws -> PrintJob {
        let job = existing ?? PrintJob(name: values.name, currencyCode: currencyCode)
        if existing == nil {
            context.insert(job)
            job.sortOrder = (part.jobs.map(\.sortOrder).max() ?? -1) + 1
            job.part = part
        }
        let printers = try context.fetch(FetchDescriptor<Printer>())
        let materials = try context.fetch(FetchDescriptor<Material>())
        job.name = values.name
        job.plannedQuantity = values.quantity
        job.estimatedHoursMicros = values.hoursMicros
        job.estimatedCostMinor = values.costMinor
        job.notes = values.notes
        job.printer = printers.first { $0.id == values.printerID }
        for old in job.materials { context.delete(old) }
        for (index, planned) in values.materials.enumerated() {
            let row = JobMaterial(plannedMicros: planned.micros, sortOrder: index)
            context.insert(row)
            row.material = materials.first { $0.id == planned.materialID }
            row.job = job
        }
        updateStatus(of: job)
        try context.saveOrUndo()
        return job
    }

    func delete(_ job: PrintJob) throws {
        guard job.runs.isEmpty else { throw ServiceError.hasPrintRuns(job.name) }
        context.delete(job)
        try context.saveOrUndo()
    }

    func setCancelled(_ cancelled: Bool, _ job: PrintJob) throws {
        job.status = cancelled ? .cancelled : .queued
        updateStatus(of: job)
        try context.saveOrUndo()
    }

    // MARK: Print runs

    /// What a run costs before it is recorded. The form shows this, and recording uses the same numbers.
    struct RunPlan {
        var stock: [(purchase: MaterialPurchase, amountMicros: Int)] = []
        var materialMinor = 0
        var machineMinor = 0
        var laborAndOtherMinor = 0
        /// True when a spool was bought in another currency, so its cost cannot be added.
        var leavesOutOtherCurrencies = false
        var totalMinor: Int { materialMinor + machineMinor + laborAndOtherMinor }
    }

    func plan(_ values: RunDraft.Values, business: BusinessContext) throws -> RunPlan {
        let materials = try context.fetch(FetchDescriptor<Material>())
        let printer = try context.fetch(FetchDescriptor<Printer>()).first { $0.id == values.printerID }
        var plan = RunPlan()
        for use in values.uses {
            guard let material = materials.first(where: { $0.id == use.materialID }) else { continue }
            let chosen = material.purchases.first { $0.id == use.purchaseID }
            for part in try InventoryService.allocate(use.micros, of: material, from: chosen) {
                plan.stock.append(part)
                guard part.purchase.currencyCode == business.currencyCode else {
                    plan.leavesOutOtherCurrencies = true
                    continue
                }
                plan.materialMinor += StockMath.costMinor(
                    priceMinor: part.purchase.priceMinor, originalMicros: part.purchase.originalMicros,
                    remainingBefore: part.purchase.remainingMicros,
                    remainingAfter: part.purchase.remainingMicros - part.amountMicros
                )
            }
        }
        // The calculator's engine does the rest, so estimates and actual costs use the same rules.
        var job = FDMJob()
        job.printingHours = Micros.decimal(values.hoursMicros)
        job.machine.watts = Decimal(printer?.powerWatts ?? 0)
        job.machine.electricityRate = Micros.decimal(business.electricityRateMicros)
        if let printer, printer.currencyCode == business.currencyCode {
            job.machine.hourlyRate = Micros.decimal(printer.hourlyRateMicros)
        }
        job.additionalHours = Micros.decimal(values.laborHoursMicros)
        job.laborRate = Micros.decimal(business.laborRateMicros)
        job.miscellaneous = Money(minorUnits: values.otherMinor, currencyCode: business.currencyCode).amount
        let cost = try CalculationEngine.cost(of: job, currencyCode: business.currencyCode)
        plan.machineMinor = cost[.electricity] + cost[.printer]
        plan.laborAndOtherMinor = cost[.labor] + cost[.extras]
        return plan
    }

    /// Records a finished or failed print: stock, cost, printer hours and progress change together.
    @discardableResult
    func record(_ values: RunDraft.Values, for job: PrintJob, business: BusinessContext) throws -> PrintRun {
        // Everything that can fail happens before anything changes.
        let plan = try plan(values, business: business)
        let printer = try context.fetch(FetchDescriptor<Printer>()).first { $0.id == values.printerID }

        let run = PrintRun(outcome: values.outcome, currencyCode: business.currencyCode, finishedAt: values.date)
        context.insert(run)
        run.isReprint = values.isReprint
        run.goodPieces = values.outcome == .succeeded ? values.goodPieces : 0
        run.actualHoursMicros = values.hoursMicros
        run.actualCostMinor = plan.totalMinor
        run.notes = values.notes
        run.job = job
        run.printer = printer

        let reason: UsageReason = values.outcome != .succeeded ? .failedPrint : values.isReprint ? .reprint : .print
        let inventory = InventoryService(context: context)
        for part in plan.stock {
            inventory.consume(part.amountMicros, from: part.purchase, for: run, reason: reason, date: values.date)
        }
        if job.status == .cancelled { job.status = .queued }
        updateStatus(of: job)
        if let project = job.part?.project {
            if [.planning, .quoted, .approved].contains(project.status) { project.status = .inProduction }
            project.updatedAt = .now
        }
        context.log(.printFinished, "\(job.name): \(values.outcome.label.lowercased())", job.part?.project?.id)
        try context.saveOrUndo()
        return run
    }

    /// Removes a run entered by mistake and puts all of its material back.
    func undo(_ run: PrintRun) throws {
        for usage in run.usages {
            if let purchase = usage.purchase {
                let restored = purchase.remainingMicros + usage.amountMicros
                guard (0...purchase.originalMicros).contains(restored) else { throw ServiceError.amountOutOfRange }
            }
        }
        for usage in run.usages {
            usage.purchase?.remainingMicros += usage.amountMicros
            context.delete(usage)
        }
        let job = run.job
        run.job = nil
        context.delete(run)
        if let job { updateStatus(of: job, without: run) }
        try context.saveOrUndo()
    }

    private func updateStatus(of job: PrintJob, without removed: PrintRun? = nil) {
        guard job.status != .cancelled else { return }
        let runs = job.runs.filter { $0.id != removed?.id }
        let good = runs.reduce(0) { $0 + $1.goodPieces }
        job.status = good >= job.plannedQuantity ? .completed : runs.isEmpty ? .queued : .printing
    }
}

// MARK: - Values worked out from jobs and runs

extension PrintJob {
    var goodPieces: Int { runs.reduce(0) { $0 + $1.goodPieces } }
    var actualHoursMicros: Int { runs.reduce(0) { $0 + $1.actualHoursMicros } }

    var sortedMaterials: [JobMaterial] { materials.sorted { $0.sortOrder < $1.sortOrder } }

    /// Planned and actual amounts of every material the job planned or used.
    var materialComparison: [(material: Material, plannedMicros: Int, actualMicros: Int)] {
        var order: [UUID] = []
        var found: [UUID: (material: Material, plannedMicros: Int, actualMicros: Int)] = [:]
        func add(_ material: Material, planned: Int, actual: Int) {
            if found[material.id] == nil {
                order.append(material.id)
                found[material.id] = (material, 0, 0)
            }
            found[material.id]?.plannedMicros += planned
            found[material.id]?.actualMicros += actual
        }
        for row in sortedMaterials { if let material = row.material { add(material, planned: row.plannedMicros, actual: 0) } }
        for usage in runs.flatMap(\.usages) {
            if let material = usage.purchase?.material { add(material, planned: 0, actual: usage.amountMicros) }
        }
        return order.compactMap { found[$0] }
    }
}

extension Project {
    var sortedParts: [ProjectPart] { parts.sorted { $0.sortOrder < $1.sortOrder } }
    var jobs: [PrintJob] { sortedParts.flatMap { $0.jobs.sorted { $0.sortOrder < $1.sortOrder } } }
    var runs: [PrintRun] { parts.flatMap(\.jobs).flatMap(\.runs) }

    var isActive: Bool { status != .completed && status != .cancelled }

    func isOverdue(now: Date = .now) -> Bool {
        guard isActive, let dueDate else { return false }
        return dueDate < Calendar.current.startOfDay(for: now)
    }
}

/// A project's progress and money, worked out from its records.
@MainActor
struct ProjectSummary {
    let piecesNeeded: Int
    let piecesDone: Int
    let estimatedCostMinor: Int
    let actualCostMinor: Int
    let failedCostMinor: Int
    let otherExpensesMinor: Int
    let receivedMinor: Int
    /// The accepted quote before tax. Nil without one, or when it uses another currency.
    let quotedMinor: Int?
    let leavesOutOtherCurrencies: Bool

    /// Money in, minus what the work has cost so far.
    var profitSoFarMinor: Int { receivedMinor - actualCostMinor - otherExpensesMinor }
    var expectedProfitMinor: Int? { quotedMinor.map { $0 - estimatedCostMinor - otherExpensesMinor } }
    var progress: Double { piecesNeeded == 0 ? 0 : Double(piecesDone) / Double(piecesNeeded) }

    init(_ project: Project, currencyCode: String) {
        // Extra pieces of one part cannot stand in for missing pieces of another.
        piecesNeeded = project.parts.reduce(0) { $0 + $1.quantity }
        piecesDone = project.parts.reduce(0) { total, part in
            total + min(part.quantity, part.jobs.reduce(0) { $0 + $1.goodPieces })
        }
        var skipped = false
        func inCurrency(_ minor: Int, _ code: String) -> Int {
            if code == currencyCode { return minor }
            if minor != 0 { skipped = true }
            return 0
        }
        var estimated = 0, actual = 0, failed = 0, other = 0, received = 0
        for job in project.jobs where job.status != .cancelled { estimated += inCurrency(job.estimatedCostMinor, job.currencyCode) }
        for run in project.runs {
            let cost = inCurrency(run.actualCostMinor, run.currencyCode)
            actual += cost
            if run.outcome != .succeeded { failed += cost }
        }
        for expense in project.expenses where !expense.isCoveredByJobCosts { other += inCurrency(expense.amountMinor, expense.currencyCode) }
        for payment in project.revenue { received += inCurrency(payment.amountBeforeTaxMinor, payment.currencyCode) }
        estimatedCostMinor = estimated
        actualCostMinor = actual
        failedCostMinor = failed
        otherExpensesMinor = other
        receivedMinor = received
        if let quote = project.acceptedQuote, quote.currencyCode == currencyCode {
            quotedMinor = quote.totals.beforeTaxMinor
        } else {
            if project.acceptedQuote != nil { skipped = true }
            quotedMinor = nil
        }
        leavesOutOtherCurrencies = skipped
    }
}

extension ProjectStatus {
    var label: String {
        switch self {
        case .planning: "Planning"
        case .quoted: "Quoted"
        case .approved: "Approved"
        case .inProduction: "In production"
        case .completed: "Completed"
        case .cancelled: "Cancelled"
        }
    }
}

extension PrintJobStatus {
    var label: String {
        switch self {
        case .queued: "Queued"
        case .printing: "In progress"
        case .completed: "Completed"
        case .cancelled: "Cancelled"
        }
    }
}

extension PrintOutcome {
    var label: String {
        switch self {
        case .succeeded: "Printed"
        case .failed: "Failed"
        case .cancelled: "Stopped"
        }
    }
}
