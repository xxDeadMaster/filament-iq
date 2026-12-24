import FilamentIQCore
import Foundation
import SwiftData

/// Saves and reopens calculations. Nothing here changes inventory.
@MainActor
struct CalculationStore {
    let context: ModelContext

    @discardableResult
    func save(
        name: String, technology: PrintTechnology, quantity: Int, saved: SavedCalculation, result: SavedResult,
        customer: Customer? = nil, currencyCode: String, to existing: Calculation?
    ) throws -> Calculation {
        let input = try JSONEncoder().encode(saved)
        let output = try JSONEncoder().encode(result)
        let record = existing ?? Calculation(name: name, technology: technology, currencyCode: currencyCode)
        if existing == nil { context.insert(record) }
        record.name = name
        record.quantity = quantity
        record.totalCostMinor = result.cost.totalMinor
        record.totalPriceMinor = result.price.priceMinor
        record.payloadVersion = SavedCalculation.currentVersion
        record.inputPayload = input
        record.resultPayload = output
        record.customer = customer
        record.updatedAt = .now
        context.log(existing == nil ? .recordAdded : .recordUpdated,
                    "\(name) \(existing == nil ? "calculated" : "recalculated")", record.id)
        try context.saveOrUndo()
        return record
    }

    func duplicate(_ original: Calculation) throws {
        let copy = Calculation(
            name: "\(original.name) copy", technology: original.technology, currencyCode: original.currencyCode
        )
        context.insert(copy)
        copy.quantity = original.quantity
        copy.totalCostMinor = original.totalCostMinor
        copy.totalPriceMinor = original.totalPriceMinor
        copy.payloadVersion = original.payloadVersion
        copy.inputPayload = original.inputPayload
        copy.resultPayload = original.resultPayload
        copy.customer = original.customer
        try context.saveOrUndo()
    }

    func delete(_ calculation: Calculation) throws {
        context.delete(calculation)
        try context.saveOrUndo()
    }
}

extension Calculation {
    /// Nil when the record was written by a newer version of the app.
    func draft(locale: Locale = .current) -> CalculatorDraft? {
        guard payloadVersion <= SavedCalculation.currentVersion,
              let saved = try? JSONDecoder().decode(SavedCalculation.self, from: inputPayload)
        else { return nil }
        return CalculatorDraft(saved: saved, name: name, locale: locale)
    }
}
