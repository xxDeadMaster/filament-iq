import Foundation

/// Whether amounts and print hours were entered for one piece or for the full quantity.
public enum InputBasis: String, Codable, CaseIterable, Sendable {
    case wholeJob, perPiece
}

/// What the failure allowance is added to. `alreadyIncluded` adds nothing,
/// for users whose slicer weights already contain waste.
public enum WastePolicy: String, Codable, CaseIterable, Sendable {
    case alreadyIncluded, material, materialAndMachine, everything
}

/// The printer figures used by a job, copied so that later printer edits do not change it.
public struct MachineInput: Codable, Hashable, Sendable {
    public var printerID: UUID?
    public var name = ""
    @Exact public var watts: Decimal = 0
    @Exact public var electricityRate: Decimal = 0
    @Exact public var hourlyRate: Decimal = 0
    /// When true, a separate maintenance cost would be counted twice, so it is ignored.
    public var rateIncludesMaintenance = true

    public init() {}
}

public enum FilamentUnit: String, Codable, CaseIterable, Sendable {
    case grams, meters
}

public struct FilamentUse: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var materialID: UUID?
    public var name = ""
    @Exact public var pricePerKilogram: Decimal = 0
    public var unit = FilamentUnit.grams
    @Exact public var amount: Decimal = 0
    /// Only needed when the amount is a length.
    @Exact public var density: Decimal = 0
    @Exact public var diameter: Decimal = 0

    public init() {}

    func grams() throws -> Decimal {
        switch unit {
        case .grams: amount
        case .meters:
            try UnitConverter.filamentGrams(meters: amount, density: density, diameterMillimeters: diameter)
        }
    }
}

public struct FDMJob: Codable, Hashable, Sendable {
    public var quantity = 1
    public var basis = InputBasis.wholeJob
    public var materials: [FilamentUse] = []
    public var machine = MachineInput()
    @Exact public var printingHours: Decimal = 0

    @Exact public var laborRate: Decimal = 0
    @Exact public var designHours: Decimal = 0
    @Exact public var slicingHours: Decimal = 0
    @Exact public var postProcessingHours: Decimal = 0
    @Exact public var additionalHours: Decimal = 0

    @Exact public var hardware: Decimal = 0
    @Exact public var packaging: Decimal = 0
    @Exact public var finishing: Decimal = 0
    @Exact public var maintenance: Decimal = 0
    @Exact public var miscellaneous: Decimal = 0

    public var wastePolicy = WastePolicy.materialAndMachine
    /// A fraction: 10% is 0.1.
    @Exact public var wasteRate: Decimal = 0

    public init() {}
}

public enum ResinUnit: String, Codable, CaseIterable, Sendable {
    case milliliters, grams
}

public struct ResinUse: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var materialID: UUID?
    public var name = ""
    @Exact public var bottlePrice: Decimal = 0
    @Exact public var bottleMilliliters: Decimal = 1000
    public var unit = ResinUnit.milliliters
    @Exact public var amount: Decimal = 0
    /// Only needed when the amount is a weight.
    @Exact public var density: Decimal = 0

    public init() {}

    func milliliters() throws -> Decimal {
        switch unit {
        case .milliliters: amount
        case .grams: try UnitConverter.milliliters(fromGrams: amount, density: density)
        }
    }
}

public struct ResinJob: Codable, Hashable, Sendable {
    public var quantity = 1
    public var basis = InputBasis.wholeJob
    public var resins: [ResinUse] = []
    /// Resin lost to supports and cleaning, when the amounts above leave it out.
    @Exact public var supportMilliliters: Decimal = 0
    public var machine = MachineInput()
    @Exact public var printingHours: Decimal = 0

    @Exact public var laborRate: Decimal = 0
    @Exact public var designHours: Decimal = 0
    @Exact public var slicingHours: Decimal = 0
    @Exact public var washingHours: Decimal = 0
    @Exact public var curingHours: Decimal = 0
    @Exact public var finishingHours: Decimal = 0
    @Exact public var additionalHours: Decimal = 0

    @Exact public var alcohol: Decimal = 0
    @Exact public var gloves: Decimal = 0
    @Exact public var releaseFilm: Decimal = 0
    @Exact public var otherConsumables: Decimal = 0
    @Exact public var cleaning: Decimal = 0
    @Exact public var packaging: Decimal = 0
    @Exact public var miscellaneous: Decimal = 0

    public var wastePolicy = WastePolicy.materialAndMachine
    @Exact public var wasteRate: Decimal = 0

    public init() {}
}
