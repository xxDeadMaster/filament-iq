import FilamentIQCore
import Foundation
import SwiftData

/// The only place that changes how much stock remains.
@MainActor
struct InventoryService {
    let context: ModelContext

    // MARK: Materials

    @discardableResult
    func save(
        _ values: MaterialDraft.Values, to existing: Material?, firstStock: PurchaseDraft.Values?, currencyCode: String
    ) throws -> Material {
        let material = existing ?? Material(
            brand: values.brand, typeName: values.typeName, colorName: values.colorName, technology: values.technology
        )
        if existing == nil { context.insert(material) }
        material.technology = values.technology
        material.typeName = values.typeName
        material.brand = values.brand
        material.productName = values.productName
        material.colorName = values.colorName
        material.colorHex = values.colorHex
        material.densityMicros = values.densityMicros
        material.diameterMicros = values.diameterMicros
        material.lowStockThresholdMicros = values.lowStockMicros
        material.notes = values.notes
        material.photo = values.photo
        material.updatedAt = .now
        material.profile = try MaterialProfileService(context: context).profile(
            named: values.typeName, technology: values.technology, densityMicros: values.densityMicros
        )
        if let firstStock { insert(firstStock, into: material, currencyCode: currencyCode) }
        context.log(existing == nil ? .recordAdded : .recordUpdated,
                    "\(material.displayName) \(existing == nil ? "added" : "updated")", material.id)
        try context.saveOrUndo()
        return material
    }

    func setArchived(_ archived: Bool, _ material: Material) throws {
        material.isArchived = archived
        material.updatedAt = .now
        context.log(archived ? .recordArchived : .recordUpdated,
                    "\(material.displayName) \(archived ? "archived" : "restored")", material.id)
        try context.saveOrUndo()
    }

    func delete(_ material: Material) throws {
        guard material.canBeDeleted else { throw ServiceError.hasHistory(material.displayName) }
        context.log(.recordDeleted, "\(material.displayName) deleted", nil)
        context.delete(material)
        try context.saveOrUndo()
    }

    // MARK: Spools and bottles

    func addStock(_ values: PurchaseDraft.Values, to material: Material, currencyCode: String) throws {
        insert(values, into: material, currencyCode: currencyCode)
        context.log(.recordAdded, "\(values.count) × \(material.displayName) added to stock", material.id)
        try context.saveOrUndo()
    }

    /// The original size is locked once stock has been used, because past costs depend on it.
    func update(_ purchase: MaterialPurchase, with values: PurchaseDraft.Values) throws {
        if purchase.usages.isEmpty {
            purchase.originalMicros = values.amountMicros
            purchase.remainingMicros = values.amountMicros
            purchase.priceMinor = values.priceMinor
        }
        apply(details: values, to: purchase)
        try context.saveOrUndo()
    }

    func delete(_ purchase: MaterialPurchase) throws {
        guard purchase.usages.isEmpty else { throw ServiceError.hasHistory("This purchase") }
        context.delete(purchase)
        try context.saveOrUndo()
    }

    // MARK: Usage

    func recordUse(
        of purchase: MaterialPurchase, amountMicros: Int, reason: UsageReason, notes: String, date: Date = .now
    ) throws {
        guard amountMicros > 0 else { throw ServiceError.amountOutOfRange }
        guard amountMicros <= purchase.remainingMicros else { throw ServiceError.notEnoughStock }
        change(purchase, remainingTo: purchase.remainingMicros - amountMicros, reason: reason, notes: notes, date: date)
        let name = purchase.material?.displayName ?? "Material"
        context.log(.stockUsed, "\(name) used", purchase.material?.id)
        try context.saveOrUndo()
    }

    /// Corrects stock to a measured amount and keeps the difference in the history.
    func setRemaining(_ purchase: MaterialPurchase, toMicros target: Int) throws {
        guard (0...purchase.originalMicros).contains(target) else { throw ServiceError.amountOutOfRange }
        guard target != purchase.remainingMicros else { return }
        change(purchase, remainingTo: target, reason: .stockCorrection, notes: "", date: .now)
        try context.saveOrUndo()
    }

    /// Removes a mistaken entry and puts its material back.
    func undo(_ usage: MaterialUsage) throws {
        if let purchase = usage.purchase {
            let restored = purchase.remainingMicros + usage.amountMicros
            guard (0...purchase.originalMicros).contains(restored) else { throw ServiceError.amountOutOfRange }
            purchase.remainingMicros = restored
        }
        context.delete(usage)
        try context.saveOrUndo()
    }

    // MARK: Used by print runs, which save everything together

    /// Decides which spools or bottles an amount comes from. Without a chosen one,
    /// it empties the oldest first.
    static func allocate(
        _ amountMicros: Int, of material: Material, from chosen: MaterialPurchase?
    ) throws -> [(purchase: MaterialPurchase, amountMicros: Int)] {
        guard amountMicros > 0 else { return [] }
        var left = amountMicros
        var plan: [(purchase: MaterialPurchase, amountMicros: Int)] = []
        for purchase in chosen.map({ [$0] }) ?? material.openPurchases where left > 0 {
            let part = min(left, purchase.remainingMicros)
            if part > 0 { plan.append((purchase, part)) }
            left -= part
        }
        guard left == 0 else { throw ServiceError.notEnoughStock }
        return plan
    }

    /// Does not save. The caller saves the run and its stock changes in one step.
    func consume(
        _ amountMicros: Int, from purchase: MaterialPurchase, for run: PrintRun, reason: UsageReason, date: Date
    ) {
        change(purchase, remainingTo: purchase.remainingMicros - amountMicros, reason: reason, notes: "", date: date)
            .run = run
    }

    // MARK: Private

    @discardableResult
    private func change(
        _ purchase: MaterialPurchase, remainingTo target: Int, reason: UsageReason, notes: String, date: Date
    ) -> MaterialUsage {
        let usage = MaterialUsage(
            amountMicros: purchase.remainingMicros - target,
            costMinor: StockMath.costMinor(
                priceMinor: purchase.priceMinor, originalMicros: purchase.originalMicros,
                remainingBefore: purchase.remainingMicros, remainingAfter: target
            ),
            currencyCode: purchase.currencyCode, reason: reason, date: date
        )
        usage.notes = notes
        context.insert(usage)
        usage.purchase = purchase
        purchase.remainingMicros = target
        return usage
    }

    private func insert(_ values: PurchaseDraft.Values, into material: Material, currencyCode: String) {
        for _ in 0..<values.count {
            let purchase = MaterialPurchase(
                priceMinor: values.priceMinor, currencyCode: currencyCode, originalMicros: values.amountMicros
            )
            context.insert(purchase)
            apply(details: values, to: purchase)
            purchase.material = material
        }
    }

    private func apply(details values: PurchaseDraft.Values, to purchase: MaterialPurchase) {
        purchase.emptyContainerMicros = values.emptyMicros
        purchase.supplier = values.supplier
        purchase.storageLocation = values.location
        purchase.purchaseDate = values.date
        purchase.notes = values.notes
    }
}

/// Built-in material types. Densities are typical values that the user can change per material.
@MainActor
struct MaterialProfileService {
    let context: ModelContext

    nonisolated static let builtIn: [(name: String, technology: PrintTechnology, densityMicros: Int)] = [
        ("PLA", .fdm, 1_240_000), ("PLA+", .fdm, 1_240_000), ("PETG", .fdm, 1_270_000),
        ("ABS", .fdm, 1_040_000), ("ASA", .fdm, 1_070_000), ("TPU", .fdm, 1_210_000),
        ("Nylon", .fdm, 1_140_000), ("PC", .fdm, 1_200_000), ("PVA", .fdm, 1_230_000),
        ("Standard resin", .resin, 1_100_000), ("ABS-like resin", .resin, 1_100_000),
        ("Water-washable resin", .resin, 1_100_000), ("Tough resin", .resin, 1_100_000),
        ("Flexible resin", .resin, 1_100_000)
    ]

    func addBuiltInTypes() throws {
        guard try context.fetchCount(FetchDescriptor<MaterialProfile>()) == 0 else { return }
        for type in Self.builtIn {
            context.insert(MaterialProfile(
                name: type.name, technology: type.technology, densityMicros: type.densityMicros
            ))
        }
        try context.saveOrUndo()
    }

    /// Finds the type, or remembers a new custom one. The caller saves.
    func profile(named name: String, technology: PrintTechnology, densityMicros: Int) throws -> MaterialProfile {
        let raw = technology.rawValue
        let all = try context.fetch(FetchDescriptor<MaterialProfile>(predicate: #Predicate { $0.technologyRaw == raw }))
        if let match = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return match }
        let custom = MaterialProfile(name: name, technology: technology, densityMicros: densityMicros, isCustom: true)
        context.insert(custom)
        return custom
    }
}

// MARK: - Values worked out from stock

extension Material {
    var displayName: String {
        [brand, productName.isEmpty ? typeName : productName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    var remainingMicros: Int { purchases.reduce(0) { $0 + $1.remainingMicros } }

    var isLowOnStock: Bool {
        lowStockThresholdMicros > 0 && remainingMicros <= lowStockThresholdMicros
    }

    /// Days until this runs out at the pace of the last two months, or nil without enough history.
    func daysLeft(now: Date = .now, calendar: Calendar = .current) -> Int? {
        let today = calendar.startOfDay(for: now)
        // Corrections fix a count. They say nothing about how fast material is used.
        let uses = purchases.flatMap(\.usages).filter { $0.reason != .stockCorrection && $0.date <= now }.map { usage in
            let day = calendar.startOfDay(for: usage.date)
            return StockForecast.Use(
                daysAgo: calendar.dateComponents([.day], from: day, to: today).day ?? 0, micros: usage.amountMicros
            )
        }
        return StockForecast.daysLeft(remainingMicros: remainingMicros, uses: uses)
    }

    /// What queued and running jobs still need.
    var neededMicros: Int {
        plannedUses.reduce(0) { total, use in
            guard let job = use.job, job.status == .queued || job.status == .printing,
                  job.part?.project?.isActive ?? false else { return total }
            return total + StockForecast.stillNeeded(
                plannedMicros: use.plannedMicros, plannedPieces: job.plannedQuantity, donePieces: job.goodPieces
            )
        }
    }

    /// How much is missing for the jobs already planned. Zero when there is enough.
    var shortfallMicros: Int { max(0, neededMicros - remainingMicros) }

    var canBeDeleted: Bool { plannedUses.isEmpty && purchases.allSatisfy { $0.usages.isEmpty } }

    /// Meters of filament left, or nil for resin and materials without a density.
    var remainingMeters: Decimal? {
        guard technology == .fdm else { return nil }
        return try? UnitConverter.filamentMeters(
            grams: Micros.decimal(remainingMicros), density: Micros.decimal(densityMicros),
            diameterMillimeters: Micros.decimal(diameterMicros)
        )
    }

    /// Unfinished spools and bottles, oldest first, so old stock is used before new.
    var openPurchases: [MaterialPurchase] {
        purchases.filter { $0.remainingMicros > 0 }.sorted { $0.purchaseDate < $1.purchaseDate }
    }
}

extension MaterialPurchase {
    var remainingValueMinor: Int {
        StockMath.remainingValueMinor(
            priceMinor: priceMinor, originalMicros: originalMicros, remainingMicros: remainingMicros
        )
    }
}
