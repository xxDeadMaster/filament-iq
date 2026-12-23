import FilamentIQCore
import Foundation

/// Every single-number box in the two calculators.
enum CalculatorNumber: String, CaseIterable {
    case printingHours, watts, electricityRate, hourlyRate
    case laborRate, designHours, slicingHours, additionalHours
    case postProcessingHours, washingHours, curingHours, finishingHours
    case hardware, packaging, finishing, maintenance, miscellaneous
    case alcohol, gloves, releaseFilm, otherConsumables, cleaning, supportMilliliters
    case wasteRate, markup, targetMargin, fixedPrice, taxRate

    var isPercent: Bool {
        switch self {
        case .wasteRate, .markup, .targetMargin, .taxRate: true
        default: false
        }
    }

    var maximum: Decimal {
        switch self {
        case .targetMargin: Decimal(9999) / 100
        case .wasteRate, .taxRate: 100
        case .markup: 10_000
        case .electricityRate: 1_000
        case .watts: 20_000
        default: 1_000_000
        }
    }

    // Computed rather than stored, because key paths are not safe to share between threads.
    static var fdmFields: [(CalculatorNumber, WritableKeyPath<FDMJob, Decimal>)] {
        [(.printingHours, \.printingHours), (.watts, \.machine.watts), (.electricityRate, \.machine.electricityRate),
         (.hourlyRate, \.machine.hourlyRate), (.laborRate, \.laborRate), (.designHours, \.designHours),
         (.slicingHours, \.slicingHours), (.additionalHours, \.additionalHours),
         (.postProcessingHours, \.postProcessingHours), (.hardware, \.hardware), (.packaging, \.packaging),
         (.finishing, \.finishing), (.maintenance, \.maintenance), (.miscellaneous, \.miscellaneous),
         (.wasteRate, \.wasteRate)]
    }

    static var resinFields: [(CalculatorNumber, WritableKeyPath<ResinJob, Decimal>)] {
        [(.printingHours, \.printingHours), (.watts, \.machine.watts), (.electricityRate, \.machine.electricityRate),
         (.hourlyRate, \.machine.hourlyRate), (.laborRate, \.laborRate), (.designHours, \.designHours),
         (.slicingHours, \.slicingHours), (.additionalHours, \.additionalHours), (.washingHours, \.washingHours),
         (.curingHours, \.curingHours), (.finishingHours, \.finishingHours), (.alcohol, \.alcohol),
         (.gloves, \.gloves), (.releaseFilm, \.releaseFilm), (.otherConsumables, \.otherConsumables),
         (.cleaning, \.cleaning), (.packaging, \.packaging), (.miscellaneous, \.miscellaneous),
         (.supportMilliliters, \.supportMilliliters), (.wasteRate, \.wasteRate)]
    }

    static var pricingFields: [(CalculatorNumber, WritableKeyPath<PricingInput, Decimal>)] {
        [(.markup, \.markup), (.targetMargin, \.targetMargin), (.fixedPrice, \.fixedPrice), (.taxRate, \.taxRate)]
    }
}

/// What is stored with a saved calculation: everything needed to reopen it.
struct SavedCalculation: Codable, Equatable {
    static let currentVersion = 1

    var fdm: FDMJob?
    var resin: ResinJob?
    var pricing: PricingInput
    var details: String
    var requirements: String
}

struct SavedResult: Codable, Equatable {
    var cost: CostBreakdown
    var price: PriceResult
}

/// The text being edited in a calculator, for either technology.
struct CalculatorDraft: Equatable {
    enum Field: Hashable {
        case name, quantity
        case number(CalculatorNumber)
        case price(UUID), bottle(UUID), amount(UUID), density(UUID), diameter(UUID)
        case tierQuantity(UUID), tierRate(UUID)
    }

    enum Source: Hashable {
        case custom, stock(UUID), type(String)
    }

    struct MaterialRow: Equatable, Identifiable {
        var id = UUID()
        var source = Source.custom
        var name = ""
        /// Per kilogram for filament, per bottle for resin.
        var price = ""
        var bottle = "1000"
        var amount = ""
        /// Filament entered in meters, or resin entered in grams.
        var usesOtherUnit = false
        var density = ""
        var diameter = "1.75"
    }

    struct Tier: Equatable, Identifiable {
        var id = UUID()
        var quantity = "10"
        var rate = ""
    }

    let technology: PrintTechnology
    var name = ""
    var quantity = "1"
    var details = ""
    var requirements = ""
    var basis = InputBasis.wholeJob
    var materials: [MaterialRow]
    var printerID: UUID?
    var printerName = ""
    var rateIncludesMaintenance = true
    var numbers: [CalculatorNumber: String] = [:]
    var wastePolicy = WastePolicy.materialAndMachine
    var mode = PricingMode.markup
    var rounding = RoundingRule.none
    var tiers: [Tier] = []

    init(technology: PrintTechnology, business: BusinessContext, locale: Locale = .current) {
        self.technology = technology
        var row = MaterialRow()
        row.diameter = FormText.micros(1_750_000, locale: locale)
        materials = [row]
        numbers[.electricityRate] = FormText.micros(business.electricityRateMicros, locale: locale)
        numbers[.hourlyRate] = FormText.micros(business.printerRateMicros, locale: locale)
        numbers[.laborRate] = FormText.micros(business.laborRateMicros, locale: locale)
        numbers[.markup] = FormText.micros(business.markupMicros, multiplier: 100, locale: locale)
        numbers[.wasteRate] = FormText.micros(business.failureAllowanceMicros, multiplier: 100, locale: locale)
        numbers[.taxRate] = FormText.micros(business.taxRateMicros, multiplier: 100, locale: locale)
    }

    // MARK: Filling in from stock, types and printers

    /// Uses the oldest open spool or bottle, which is the one to print from next.
    mutating func use(_ material: Material, forRow id: UUID, currencyCode: String, locale: Locale = .current) {
        guard let index = materials.firstIndex(where: { $0.id == id }) else { return }
        materials[index].source = .stock(material.id)
        materials[index].name = "\(material.displayName), \(material.colorName)"
        materials[index].density = FormText.micros(material.densityMicros, locale: locale)
        if technology == .fdm { materials[index].diameter = FormText.micros(material.diameterMicros, locale: locale) }
        let newest = material.purchases.max { $0.purchaseDate < $1.purchaseDate }
        guard let purchase = material.openPurchases.first ?? newest,
              purchase.currencyCode == currencyCode, purchase.originalMicros > 0
        else {
            materials[index].price = ""
            return
        }
        let price = Money(minorUnits: purchase.priceMinor, currencyCode: currencyCode).amount
        let size = Micros.decimal(purchase.originalMicros)
        if technology == .fdm {
            materials[index].price = DecimalInput.text(for: (price / size * 1000).rounded(toPlaces: 4), locale: locale)
        } else {
            materials[index].price = DecimalInput.text(for: price, locale: locale)
            materials[index].bottle = DecimalInput.text(for: size, locale: locale)
        }
    }

    mutating func use(typeNamed name: String, densityMicros: Int, forRow id: UUID, locale: Locale = .current) {
        guard let index = materials.firstIndex(where: { $0.id == id }) else { return }
        materials[index].source = .type(name)
        materials[index].name = name
        materials[index].density = FormText.micros(densityMicros, locale: locale)
    }

    mutating func use(_ printer: Printer?, currencyCode: String, locale: Locale = .current) {
        printerID = printer?.id
        guard let printer else { return }
        printerName = printer.name
        numbers[.watts] = FormText.whole(printer.powerWatts)
        if printer.currencyCode == currencyCode {
            numbers[.hourlyRate] = FormText.micros(printer.hourlyRateMicros, locale: locale)
        }
        rateIncludesMaintenance = printer.rateIncludesMaintenance
    }

    // MARK: Working out the price

    struct Evaluation {
        var errors: [Field: String] = [:]
        var saved: SavedCalculation?
        var result: SavedResult?
        var quantity = 1
        /// A problem that belongs to no single field.
        var problem: String?
    }

    /// Runs on every keystroke. There is a result only when every field is valid.
    func evaluate(currencyCode: String, locale: Locale = .current) -> Evaluation {
        var check = FormCheck<Field>(locale: locale)
        func number(_ field: CalculatorNumber, _ check: inout FormCheck<Field>) -> Decimal {
            let value = check.decimal(numbers[field] ?? "", .number(field), maximum: field.maximum)
            return field.isPercent ? value / 100 : value
        }

        let count = check.wholeNumber(quantity, .quantity, range: 1...1_000_000)
        var pricing = PricingInput()
        pricing.mode = mode
        pricing.rounding = rounding
        for (field, path) in CalculatorNumber.pricingFields where isShown(field) {
            pricing[keyPath: path] = number(field, &check)
        }
        pricing.discounts = usesTiers ? tiers.map { tier in
            var discount = QuantityDiscount()
            discount.id = tier.id
            discount.minimumQuantity = check.wholeNumber(tier.quantity, .tierQuantity(tier.id), range: 2...1_000_000)
            discount.rate = check.decimal(tier.rate, .tierRate(tier.id), maximum: 100) / 100
            return discount
        } : []

        var machine = MachineInput()
        machine.printerID = printerID
        machine.name = printerName
        machine.rateIncludesMaintenance = rateIncludesMaintenance

        var saved = SavedCalculation(
            pricing: pricing, details: details.trimmed, requirements: requirements.trimmed
        )
        if technology == .fdm {
            var job = FDMJob()
            job.quantity = count
            job.basis = basis
            job.machine = machine
            job.wastePolicy = wastePolicy
            for (field, path) in CalculatorNumber.fdmFields where isShown(field) {
                job[keyPath: path] = number(field, &check)
            }
            job.materials = materials.map { row in
                var use = FilamentUse()
                use.id = row.id
                use.materialID = row.stockID
                use.name = row.name.trimmed
                use.pricePerKilogram = check.decimal(row.price, .price(row.id), maximum: 1_000_000)
                use.unit = row.usesOtherUnit ? .meters : .grams
                use.amount = check.decimal(row.amount, .amount(row.id), maximum: 10_000_000)
                if row.usesOtherUnit {
                    use.density = check.decimal(row.density, .density(row.id), maximum: 25, mustBePositive: true)
                    use.diameter = check.decimal(row.diameter, .diameter(row.id), maximum: 10, mustBePositive: true)
                }
                return use
            }
            saved.fdm = job
        } else {
            var job = ResinJob()
            job.quantity = count
            job.basis = basis
            job.machine = machine
            job.wastePolicy = wastePolicy
            for (field, path) in CalculatorNumber.resinFields where isShown(field) {
                job[keyPath: path] = number(field, &check)
            }
            job.resins = materials.map { row in
                var use = ResinUse()
                use.id = row.id
                use.materialID = row.stockID
                use.name = row.name.trimmed
                use.bottlePrice = check.decimal(row.price, .price(row.id), maximum: 1_000_000)
                use.bottleMilliliters = check.decimal(row.bottle, .bottle(row.id), maximum: 1_000_000, mustBePositive: true)
                use.unit = row.usesOtherUnit ? .grams : .milliliters
                use.amount = check.decimal(row.amount, .amount(row.id), maximum: 10_000_000)
                if row.usesOtherUnit {
                    use.density = check.decimal(row.density, .density(row.id), maximum: 25, mustBePositive: true)
                }
                return use
            }
            saved.resin = job
        }

        var evaluation = Evaluation(errors: check.messages, quantity: count)
        guard check.messages.isEmpty else { return evaluation }
        do {
            let cost = if let job = saved.fdm {
                try CalculationEngine.cost(of: job, currencyCode: currencyCode)
            } else {
                try CalculationEngine.cost(of: saved.resin ?? ResinJob(), currencyCode: currencyCode)
            }
            let price = try PricingService.price(
                costMinor: cost.totalMinor, quantity: count, pricing: pricing, currencyCode: currencyCode
            )
            evaluation.saved = saved
            evaluation.result = SavedResult(cost: cost, price: price)
        } catch {
            evaluation.problem = "These numbers are too large to price. Check for an extra digit."
        }
        return evaluation
    }

    /// Hidden fields are neither checked nor used.
    func isShown(_ field: CalculatorNumber) -> Bool {
        switch field {
        case .maintenance: !rateIncludesMaintenance
        case .wasteRate: wastePolicy != .alreadyIncluded
        case .markup: mode == .markup
        case .targetMargin: mode == .targetMargin
        case .fixedPrice: mode == .fixedJobPrice || mode == .fixedPiecePrice
        default: true
        }
    }

    var usesTiers: Bool { mode == .markup || mode == .targetMargin }
}

extension CalculatorDraft.MaterialRow {
    var stockID: UUID? {
        if case .stock(let id) = source { id } else { nil }
    }
}

// MARK: - Reopening

extension CalculatorDraft {
    init?(saved: SavedCalculation, name: String, locale: Locale = .current) {
        func text(_ value: Decimal) -> String { value == 0 ? "" : DecimalInput.text(for: value, locale: locale) }
        func fill<Job>(_ job: Job, _ fields: [(CalculatorNumber, WritableKeyPath<Job, Decimal>)]) -> [CalculatorNumber: String] {
            var result: [CalculatorNumber: String] = [:]
            for (field, path) in fields { result[field] = text(job[keyPath: path] * (field.isPercent ? 100 : 1)) }
            return result
        }
        let machine: MachineInput
        if let job = saved.fdm {
            technology = .fdm
            quantity = String(job.quantity)
            basis = job.basis
            wastePolicy = job.wastePolicy
            machine = job.machine
            numbers = fill(job, CalculatorNumber.fdmFields)
            materials = job.materials.map { use in
                var row = MaterialRow(id: use.id, name: use.name, price: text(use.pricePerKilogram), amount: text(use.amount))
                row.source = use.materialID.map(Source.stock) ?? .custom
                row.usesOtherUnit = use.unit == .meters
                row.density = text(use.density)
                if use.diameter > 0 { row.diameter = text(use.diameter) }
                return row
            }
        } else if let job = saved.resin {
            technology = .resin
            quantity = String(job.quantity)
            basis = job.basis
            wastePolicy = job.wastePolicy
            machine = job.machine
            numbers = fill(job, CalculatorNumber.resinFields)
            materials = job.resins.map { use in
                var row = MaterialRow(id: use.id, name: use.name, price: text(use.bottlePrice), amount: text(use.amount))
                row.source = use.materialID.map(Source.stock) ?? .custom
                row.bottle = text(use.bottleMilliliters)
                row.usesOtherUnit = use.unit == .grams
                row.density = text(use.density)
                return row
            }
        } else {
            return nil
        }
        self.name = name
        details = saved.details
        requirements = saved.requirements
        printerID = machine.printerID
        printerName = machine.name
        rateIncludesMaintenance = machine.rateIncludesMaintenance
        mode = saved.pricing.mode
        rounding = saved.pricing.rounding
        numbers.merge(fill(saved.pricing, CalculatorNumber.pricingFields)) { $1 }
        tiers = saved.pricing.discounts.map {
            Tier(id: $0.id, quantity: String($0.minimumQuantity), rate: text($0.rate * 100))
        }
    }
}
