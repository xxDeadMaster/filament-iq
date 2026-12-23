import Foundation

public enum PricingMode: String, Codable, CaseIterable, Sendable {
    case markup, targetMargin, fixedJobPrice, fixedPiecePrice
}

/// Always rounds up, so rounding never eats into profit.
public enum RoundingRule: String, Codable, CaseIterable, Sendable {
    case none, upTo5Cents, upTo10Cents, upTo50Cents, upToWhole, upTo5Whole, endIn99

    var step: Decimal? {
        switch self {
        case .none, .endIn99: nil
        case .upTo5Cents: Decimal(5) / 100
        case .upTo10Cents: Decimal(10) / 100
        case .upTo50Cents: Decimal(50) / 100
        case .upToWhole: 1
        case .upTo5Whole: 5
        }
    }
}

/// Percent off once the quantity reaches a minimum.
public struct QuantityDiscount: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var minimumQuantity = 10
    @Exact public var rate: Decimal = 0

    public init() {}
}

public struct PricingInput: Codable, Hashable, Sendable {
    public var mode = PricingMode.markup
    @Exact public var markup: Decimal = 0
    @Exact public var targetMargin: Decimal = 0
    /// Used by both fixed modes: the job's price or one piece's price.
    @Exact public var fixedPrice: Decimal = 0
    public var discounts: [QuantityDiscount] = []
    public var rounding = RoundingRule.none
    @Exact public var taxRate: Decimal = 0

    public init() {}
}

public struct PriceResult: Codable, Hashable, Sendable {
    public let costMinor: Int
    /// The discount that applied, as a fraction.
    @Exact public var discountRate: Decimal
    public let unitPriceMinor: Int
    /// False when a fixed job price does not divide evenly between the pieces.
    public let unitPriceIsExact: Bool
    /// Price before tax.
    public let priceMinor: Int
    public let profitMinor: Int
    /// Profit as a share of cost. Nil when there is no cost.
    public let markup: Exact?
    /// Profit as a share of price. Nil when the price is zero.
    public let margin: Exact?
    public let taxMinor: Int
    public let totalMinor: Int

    public var isBelowCost: Bool { profitMinor < 0 }
}

public enum PricingService {
    /// Order: cost, markup or margin, quantity discount, rounding per piece, tax.
    /// Fixed prices are used exactly as entered, so discounts and rounding leave them alone.
    public static func price(
        costMinor: Int, quantity: Int, pricing: PricingInput, currencyCode: String
    ) throws -> PriceResult {
        guard quantity > 0 else { throw CalculationError.quantityMustBePositive }
        guard costMinor >= 0, pricing.markup >= 0, pricing.targetMargin >= 0, pricing.fixedPrice >= 0,
              pricing.taxRate >= 0, pricing.discounts.allSatisfy({ $0.rate >= 0 && $0.rate <= 1 })
        else { throw CalculationError.negativeValue }

        let cost = Money(minorUnits: costMinor, currencyCode: currencyCode).amount
        let pieces = Decimal(quantity)
        var discount: Decimal = 0
        let unitMinor: Int
        let priceMinor: Int
        var unitIsExact = true

        switch pricing.mode {
        case .markup, .targetMargin:
            let target: Decimal
            if pricing.mode == .markup {
                target = cost * (1 + pricing.markup)
            } else {
                guard pricing.targetMargin < 1 else { throw CalculationError.marginMustBeBelowOneHundredPercent }
                target = cost / (1 - pricing.targetMargin)
            }
            discount = pricing.discounts
                .filter { $0.minimumQuantity <= quantity }
                .max { ($0.minimumQuantity, $0.rate) < ($1.minimumQuantity, $1.rate) }?.rate ?? 0
            let unit = target / pieces * (1 - discount)
            let rounded = try minor(round(unit, pricing.rounding, currencyCode: currencyCode), currencyCode)
            // Very cheap pieces must not round down to free.
            unitMinor = rounded == 0 && unit > 0 ? 1 : rounded
            priceMinor = try multiply(unitMinor, quantity)
        case .fixedPiecePrice:
            unitMinor = try minor(pricing.fixedPrice, currencyCode)
            priceMinor = try multiply(unitMinor, quantity)
        case .fixedJobPrice:
            priceMinor = try minor(pricing.fixedPrice, currencyCode)
            unitMinor = try minor(pricing.fixedPrice / pieces, currencyCode)
            unitIsExact = priceMinor % quantity == 0
        }

        let price = Money(minorUnits: priceMinor, currencyCode: currencyCode).amount
        let profitMinor = priceMinor - costMinor
        let tax = try minor(price * pricing.taxRate, currencyCode)
        return PriceResult(
            costMinor: costMinor, discountRate: discount,
            unitPriceMinor: unitMinor, unitPriceIsExact: unitIsExact,
            priceMinor: priceMinor, profitMinor: profitMinor,
            markup: costMinor > 0 ? Exact(wrappedValue: Decimal(profitMinor) / Decimal(costMinor)) : nil,
            margin: priceMinor > 0 ? Exact(wrappedValue: Decimal(profitMinor) / Decimal(priceMinor)) : nil,
            taxMinor: tax, totalMinor: priceMinor + tax
        )
    }

    private static func round(_ value: Decimal, _ rule: RoundingRule, currencyCode: String) -> Decimal {
        guard value > 0 else { return value }
        if let step = rule.step { return ceiling(value / step) * step }
        // Currencies without cents cannot end in .99.
        if rule == .endIn99 && Money.decimalPlaces(for: currencyCode) >= 2 {
            let cent = Decimal(1) / 100
            return ceiling(value + cent) - cent
        }
        return value
    }

    /// Rounds up, ignoring differences too small to be real money.
    private static func ceiling(_ value: Decimal) -> Decimal {
        var input = value.rounded(toPlaces: 9)
        var output = Decimal()
        NSDecimalRound(&output, &input, 0, .up)
        return output
    }

    private static func minor(_ amount: Decimal, _ currencyCode: String) throws -> Int {
        do { return try Money(amount: amount, currencyCode: currencyCode).minorUnits } catch {
            throw CalculationError.amountOutOfRange
        }
    }

    private static func multiply(_ unit: Int, _ quantity: Int) throws -> Int {
        let (result, overflow) = unit.multipliedReportingOverflow(by: quantity)
        guard !overflow else { throw CalculationError.amountOutOfRange }
        return result
    }
}
