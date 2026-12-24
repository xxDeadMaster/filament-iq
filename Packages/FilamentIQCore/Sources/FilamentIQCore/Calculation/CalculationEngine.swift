import Foundation

public enum CalculationError: Error, Equatable {
    case quantityMustBePositive
    case negativeValue
    case bottleSizeMustBePositive
    case marginMustBeBelowOneHundredPercent
    case amountOutOfRange
    case discountTooLarge
}

public enum CostKind: String, Codable, CaseIterable, Sendable {
    case material, supports, electricity, printer, labor, consumables, extras, waste
}

public struct CostLine: Codable, Hashable, Sendable {
    public let kind: CostKind
    public let amountMinor: Int
}

/// How much of one stocked material the whole job needs, in grams or milliliters.
public struct MaterialNeed: Codable, Hashable, Sendable {
    public let materialID: UUID
    @Exact public var amount: Decimal
}

/// Each line is rounded to the currency's smallest unit first, and the total is the
/// sum of those lines. What is on screen therefore always adds up.
public struct CostBreakdown: Codable, Hashable, Sendable {
    public let lines: [CostLine]
    public let totalMinor: Int
    public let needs: [MaterialNeed]

    public subscript(kind: CostKind) -> Int {
        lines.first { $0.kind == kind }?.amountMinor ?? 0
    }
}

public enum CalculationEngine {
    /// Design, slicing and additional labor count once per job. With the per-piece
    /// basis, everything else is multiplied by the quantity.
    public static func cost(of job: FDMJob, currencyCode: String) throws -> CostBreakdown {
        let scale = try scale(quantity: job.quantity, basis: job.basis)
        try requireNotNegative(
            [job.designHours, job.slicingHours, job.postProcessingHours, job.additionalHours,
             job.hardware, job.packaging, job.finishing, job.maintenance, job.miscellaneous]
            + job.materials.flatMap { [$0.amount, $0.pricePerKilogram] }
        )
        var material: Decimal = 0
        var needs: [UUID: Decimal] = [:]
        for use in job.materials {
            let grams = try use.grams() * scale
            material += grams / 1000 * use.pricePerKilogram
            if let id = use.materialID { needs[id, default: 0] += grams }
        }
        let maintenance = job.machine.rateIncludesMaintenance ? 0 : job.maintenance
        return try assemble(
            material: material, supports: 0,
            machine: job.machine, printingHours: job.printingHours * scale,
            laborHours: job.designHours + job.slicingHours + job.additionalHours + job.postProcessingHours * scale,
            laborRate: job.laborRate, consumables: 0,
            extras: (job.hardware + job.packaging + job.finishing + maintenance + job.miscellaneous) * scale,
            wastePolicy: job.wastePolicy, wasteRate: job.wasteRate, needs: needs, currencyCode: currencyCode
        )
    }

    public static func cost(of job: ResinJob, currencyCode: String) throws -> CostBreakdown {
        let scale = try scale(quantity: job.quantity, basis: job.basis)
        try requireNotNegative(
            [job.supportMilliliters, job.designHours, job.slicingHours, job.washingHours, job.curingHours,
             job.finishingHours, job.additionalHours, job.alcohol, job.gloves, job.releaseFilm,
             job.otherConsumables, job.cleaning, job.packaging, job.miscellaneous]
            + job.resins.flatMap { [$0.amount, $0.bottlePrice] }
        )
        var material: Decimal = 0
        var volume: Decimal = 0
        var needs: [UUID: Decimal] = [:]
        for use in job.resins {
            guard use.bottleMilliliters > 0 else { throw CalculationError.bottleSizeMustBePositive }
            let milliliters = try use.milliliters() * scale
            material += milliliters * use.bottlePrice / use.bottleMilliliters
            volume += milliliters
            if let id = use.materialID { needs[id, default: 0] += milliliters }
        }
        // Lost resin costs the average price of the resins in this job, and uses them in proportion.
        let lost = job.supportMilliliters * scale
        let supports = volume > 0 ? material / volume * lost : 0
        if volume > 0 { needs = needs.mapValues { $0 + $0 / volume * lost } }

        let handsOn = job.washingHours + job.curingHours + job.finishingHours
        return try assemble(
            material: material, supports: supports,
            machine: job.machine, printingHours: job.printingHours * scale,
            laborHours: job.designHours + job.slicingHours + job.additionalHours + handsOn * scale,
            laborRate: job.laborRate,
            consumables: (job.alcohol + job.gloves + job.releaseFilm + job.otherConsumables + job.cleaning) * scale,
            extras: (job.packaging + job.miscellaneous) * scale,
            wastePolicy: job.wastePolicy, wasteRate: job.wasteRate, needs: needs, currencyCode: currencyCode
        )
    }

    private static func scale(quantity: Int, basis: InputBasis) throws -> Decimal {
        guard quantity > 0 else { throw CalculationError.quantityMustBePositive }
        return basis == .perPiece ? Decimal(quantity) : 1
    }

    private static func requireNotNegative(_ values: [Decimal]) throws {
        guard values.allSatisfy({ $0 >= 0 }) else { throw CalculationError.negativeValue }
    }

    private static func assemble(
        material: Decimal, supports: Decimal, machine: MachineInput, printingHours: Decimal,
        laborHours: Decimal, laborRate: Decimal, consumables: Decimal, extras: Decimal,
        wastePolicy: WastePolicy, wasteRate: Decimal, needs: [UUID: Decimal], currencyCode: String
    ) throws -> CostBreakdown {
        try requireNotNegative(
            [printingHours, laborRate, wasteRate, machine.watts, machine.electricityRate, machine.hourlyRate]
        )
        func minor(_ amount: Decimal) throws -> Int {
            do { return try Money(amount: amount, currencyCode: currencyCode).minorUnits } catch {
                throw CalculationError.amountOutOfRange
            }
        }
        var amounts: [CostKind: Int] = [
            .material: try minor(material),
            .supports: try minor(supports),
            .electricity: try minor(machine.watts / 1000 * printingHours * machine.electricityRate),
            .printer: try minor(printingHours * machine.hourlyRate),
            .labor: try minor(laborHours * laborRate),
            .consumables: try minor(consumables),
            .extras: try minor(extras)
        ]
        let covered: [CostKind] = switch wastePolicy {
        case .alreadyIncluded: []
        case .material: [.material, .supports]
        case .materialAndMachine: [.material, .supports, .electricity, .printer]
        case .everything: Array(amounts.keys)
        }
        let base = try sum(covered.map { amounts[$0] ?? 0 })
        amounts[.waste] = try minor(Money(minorUnits: base, currencyCode: currencyCode).amount * wasteRate)

        return CostBreakdown(
            lines: CostKind.allCases.map { CostLine(kind: $0, amountMinor: amounts[$0] ?? 0) },
            totalMinor: try sum(Array(amounts.values)),
            needs: needs.map { MaterialNeed(materialID: $0.key, amount: $0.value) }
                .sorted { $0.materialID.uuidString < $1.materialID.uuidString }
        )
    }

    private static func sum(_ values: [Int]) throws -> Int {
        try values.reduce(0) { total, value in
            let (next, overflow) = total.addingReportingOverflow(value)
            guard !overflow else { throw CalculationError.amountOutOfRange }
            return next
        }
    }
}
