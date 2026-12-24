import FilamentIQCore
import SwiftData
import SwiftUI

struct MaterialEditor: View {
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Query(sort: \MaterialProfile.createdAt) private var profiles: [MaterialProfile]

    let material: Material?
    private let prefill: LabelPrefill?
    @State private var draft: MaterialDraft
    @State private var original: MaterialDraft
    @State private var stock: PurchaseDraft
    @State private var hasStock = true
    @State private var errors: [MaterialDraft.Field: String] = [:]
    @State private var stockErrors: [PurchaseDraft.Field: String] = [:]

    init(material: Material?, prefill: LabelPrefill? = nil) {
        self.material = material
        self.prefill = prefill
        let start = material.map { MaterialDraft(material: $0) } ?? prefill?.draft ?? MaterialDraft()
        _stock = State(initialValue: prefill?.stock ?? PurchaseDraft())
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    var body: some View {
        EditorSheet(
            title: material == nil ? "Add material" : "Edit material",
            hasChanges: draft != original || prefill != nil || (material == nil && stock != PurchaseDraft()),
            onSave: save
        ) {
            if let prefill { labelCard(prefill) }
            productCard
            if material == nil { stockCard }
            propertiesCard
            CardView {
                SectionTitle(text: "Photo and notes")
                PhotoField(label: "Photo", data: $draft.photo)
                InputField(label: "Notes", text: $draft.notes, isMultiline: true, identifier: "material.notes")
            }
        }
    }

    private func labelCard(_ prefill: LabelPrefill) -> some View {
        CardView {
            SectionTitle(text: "Read from the label")
            Text("Check each value below. Anything not found was left empty.").font(.footnote).foregroundStyle(Palette.textSecondary)
            ForEach(prefill.findings) { FindingRow(finding: $0) }
        }
    }

    private var productCard: some View {
        CardView {
            SectionTitle(text: "Product")
            // Amounts are stored as grams or milliliters, so the kind is fixed once stock exists.
            if material == nil || material?.purchases.isEmpty == true {
                Picker("Kind", selection: technology) {
                    Text("Filament").tag(PrintTechnology.fdm)
                    Text("Resin").tag(PrintTechnology.resin)
                }
                .pickerStyle(.segmented)
            }
            FormRow(label: "Material") {
                Picker("Material", selection: type) {
                    ForEach(profiles.filter { $0.technology == draft.technology }) { Text($0.name).tag(Optional($0.name)) }
                    Text("Custom").tag(String?.none)
                }
                .labelsHidden()
            }
            if draft.isCustomType {
                InputField(label: "Custom material type", text: $draft.typeName, error: errors[.typeName], identifier: "material.customType")
            }
            InputField(label: "Brand", text: $draft.brand, error: errors[.brand], capitalization: .words, identifier: "material.brand")
            InputField(label: "Product name (optional)", text: $draft.productName, capitalization: .words, identifier: "material.product")
            InputField(label: "Color", text: $draft.colorName, error: errors[.colorName], capitalization: .words, identifier: "material.color")
            ColorPicker(selection: swatch, supportsOpacity: false) {
                Text("Color swatch").font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            .frame(minHeight: 44)
        }
    }

    private var stockCard: some View {
        CardView {
            Toggle("I have this in stock", isOn: $hasStock.animation())
                .font(.headline).foregroundStyle(Palette.textPrimary)
            if hasStock {
                PurchaseFields(
                    draft: $stock, errors: stockErrors, technology: draft.technology,
                    currencyCode: business.currencyCode, isNew: true, isLocked: false
                )
            }
        }
    }

    private var propertiesCard: some View {
        CardView {
            SectionTitle(text: "Properties")
            InputField(label: "Density", text: $draft.density, unit: "g/cm³", error: errors[.density], identifier: "material.density")
            Text("Starts at a typical value. Check the label or data sheet for yours.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
            if draft.technology == .fdm {
                InputField(label: "Diameter", text: $draft.diameter, unit: "mm", error: errors[.diameter], identifier: "material.diameter")
            }
            InputField(
                label: "Warn when stock falls to", text: $draft.lowStock,
                unit: draft.technology == .fdm ? "g" : "ml", error: errors[.lowStock], identifier: "material.lowStock"
            )
        }
    }

    private var technology: Binding<PrintTechnology> {
        Binding(get: { draft.technology }, set: { new in
            guard new != draft.technology else { return }
            draft.technology = new
            if let first = profiles.first(where: { $0.technology == new }) { select(first) }
        })
    }

    /// Nil stands for a custom type.
    private var type: Binding<String?> {
        Binding(get: { draft.isCustomType ? nil : draft.typeName }, set: { name in
            if let match = profiles.first(where: { $0.technology == draft.technology && $0.name == name }) {
                select(match)
            } else {
                draft.isCustomType = true
                draft.typeName = ""
                draft.density = ""
            }
        })
    }

    private var swatch: Binding<Color> {
        Binding(get: { Color(hexString: draft.colorHex) ?? .white }, set: { draft.colorHex = $0.hexString })
    }

    private func select(_ profile: MaterialProfile) {
        draft.isCustomType = false
        draft.typeName = profile.name
        draft.density = FormText.micros(profile.densityMicros)
    }

    private func save() throws -> Bool {
        errors = [:]
        stockErrors = [:]
        let includesStock = material == nil && hasStock
        let result = draft.validated()
        let stockResult = stock.validated(currencyCode: business.currencyCode)
        if case .failure(let problems) = result { errors = problems.messages }
        if includesStock, case .failure(let problems) = stockResult { stockErrors = problems.messages }
        guard errors.isEmpty, stockErrors.isEmpty else { return false }
        try InventoryService(context: context).save(
            result.get(), to: material, firstStock: includesStock ? stockResult.get() : nil,
            currencyCode: business.currencyCode
        )
        return true
    }
}

private struct PurchaseFields: View {
    @Binding var draft: PurchaseDraft
    let errors: [PurchaseDraft.Field: String]
    let technology: PrintTechnology
    let currencyCode: String
    let isNew: Bool
    /// Price and size cannot change after material has been used.
    let isLocked: Bool

    var body: some View {
        let isFilament = technology == .fdm
        if isNew {
            InputField(
                label: isFilament ? "Number of spools" : "Number of bottles", text: $draft.count,
                error: errors[.count], keyboard: .numberPad, identifier: "stock.count"
            )
        }
        if isLocked {
            Text("Price and size are locked because some of this has been used, and past costs depend on them.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        } else {
            InputField(label: isNew ? "Price of each" : "Price", text: $draft.price, unit: currencyCode, error: errors[.price], identifier: "stock.price")
            InputField(
                label: isFilament ? "Filament on a full spool" : "Resin in a full bottle", text: $draft.amount,
                unit: isFilament ? "g" : "ml", error: errors[.amount], identifier: "stock.amount"
            )
        }
        if isFilament {
            InputField(label: "Empty spool weight (optional)", text: $draft.emptyWeight, unit: "g", error: errors[.emptyWeight], identifier: "stock.empty")
        }
        FormRow(label: "Purchase date") {
            DatePicker("Purchase date", selection: $draft.date, in: ...Date.now, displayedComponents: .date).labelsHidden()
        }
        InputField(label: "Supplier (optional)", text: $draft.supplier, capitalization: .words, identifier: "stock.supplier")
        InputField(label: "Storage location (optional)", text: $draft.location, identifier: "stock.location")
    }
}

struct PurchaseEditor: View {
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    let material: Material
    let purchase: MaterialPurchase?
    @State private var draft: PurchaseDraft
    @State private var original: PurchaseDraft
    @State private var errors: [PurchaseDraft.Field: String] = [:]

    init(material: Material, purchase: MaterialPurchase?) {
        self.material = material
        self.purchase = purchase
        var start = purchase.map { PurchaseDraft(purchase: $0) } ?? PurchaseDraft()
        // Repeat orders usually match the last one, so start from its size and supplier.
        if purchase == nil, let last = material.purchases.max(by: { $0.createdAt < $1.createdAt }) {
            let previous = PurchaseDraft(purchase: last)
            start.amount = previous.amount
            start.emptyWeight = previous.emptyWeight
            start.supplier = previous.supplier
            start.location = previous.location
        }
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var currency: String { purchase?.currencyCode ?? business.currencyCode }

    var body: some View {
        EditorSheet(title: purchase == nil ? "Add stock" : "Edit stock", hasChanges: draft != original, onSave: save) {
            CardView {
                PurchaseFields(
                    draft: $draft, errors: errors, technology: material.technology, currencyCode: currency,
                    isNew: purchase == nil, isLocked: purchase.map { !$0.usages.isEmpty } ?? false
                )
                InputField(label: "Notes", text: $draft.notes, isMultiline: true, identifier: "stock.notes")
            }
        }
    }

    private func save() throws -> Bool {
        switch draft.validated(currencyCode: currency) {
        case .failure(let problems):
            errors = problems.messages
            return false
        case .success(let values):
            let service = InventoryService(context: context)
            if let purchase {
                try service.update(purchase, with: values)
            } else {
                try service.addStock(values, to: material, currencyCode: currency)
            }
            return true
        }
    }
}

struct RecordUseSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    let material: Material
    let purchase: MaterialPurchase
    @State private var amount = ""
    @State private var reason = UsageReason.print
    @State private var notes = ""
    @State private var error: String?

    var body: some View {
        EditorSheet(title: "Record use", hasChanges: !amount.isEmpty || !notes.isEmpty, onSave: save) {
            CardView {
                DetailRow(label: "Left now", value: DisplayFormat.quantity(
                    micros: purchase.remainingMicros, material.technology, business.measurement
                ))
                InputField(
                    label: "Amount used", text: $amount, unit: material.technology == .fdm ? "g" : "ml",
                    error: error, identifier: "use.amount"
                )
                FormRow(label: "Reason") {
                    Picker("Reason", selection: $reason) {
                        ForEach([UsageReason.print, .failedPrint, .reprint, .manual], id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                }
                InputField(label: "Notes", text: $notes, isMultiline: true, identifier: "use.notes")
            }
        }
    }

    private func save() throws -> Bool {
        var check = FormCheck<Int>()
        let micros = check.micros(amount, 0, maximum: 1_000_000, mustBePositive: true)
        if micros > purchase.remainingMicros { check.fail(0, ServiceError.notEnoughStock.localizedDescription) }
        error = check.messages[0]
        guard error == nil else { return false }
        try InventoryService(context: context).recordUse(of: purchase, amountMicros: micros, reason: reason, notes: notes.trimmed)
        return true
    }
}

struct SetRemainingSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.business) private var business
    let material: Material
    let purchase: MaterialPurchase
    @State private var amount = ""
    @State private var weighsSpool: Bool
    @State private var error: String?

    init(material: Material, purchase: MaterialPurchase) {
        self.material = material
        self.purchase = purchase
        _weighsSpool = State(initialValue: purchase.emptyContainerMicros > 0)
    }

    private var unit: String { material.technology == .fdm ? "g" : "ml" }

    var body: some View {
        EditorSheet(title: "Set amount left", hasChanges: !amount.isEmpty, onSave: save) {
            CardView {
                DetailRow(label: "Recorded now", value: quantity(purchase.remainingMicros))
                if purchase.emptyContainerMicros > 0 {
                    Picker("How you measured", selection: $weighsSpool) {
                        Text("Weighed on the spool").tag(true)
                        Text("Filament only").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if weighsSpool {
                        Text("The empty spool weight of \(quantity(purchase.emptyContainerMicros)) is taken off for you.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }
                InputField(
                    label: weighsSpool ? "Weight on the scale" : "Amount left", text: $amount,
                    unit: unit, error: error, identifier: "remaining.amount"
                )
            }
        }
    }

    private func quantity(_ micros: Int) -> String {
        DisplayFormat.quantity(micros: micros, material.technology, business.measurement)
    }

    private func save() throws -> Bool {
        var check = FormCheck<Int>()
        // An empty box must not be read as an empty spool.
        _ = check.required(amount, 0, "Enter the amount.")
        let entered = check.micros(amount, 0, maximum: 1_000_000)
        let target = weighsSpool ? entered - purchase.emptyContainerMicros : entered
        if target < 0 { check.fail(0, "That is less than the empty spool weighs.") }
        if target > purchase.originalMicros { check.fail(0, "That is more than a full \(material.technology == .fdm ? "spool" : "bottle") held.") }
        error = check.messages[0]
        guard error == nil else { return false }
        try InventoryService(context: context).setRemaining(purchase, toMicros: target)
        return true
    }
}
