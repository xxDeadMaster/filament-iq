import FilamentIQCore
import SwiftData
import SwiftUI

struct CalculatorEditor: View {
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Query private var allMaterials: [Material]
    @Query private var customers: [Customer]
    @Query(sort: \Printer.name) private var allPrinters: [Printer]
    @Query(sort: \MaterialProfile.createdAt) private var profiles: [MaterialProfile]

    private let calculation: Calculation?
    @State private var draft: CalculatorDraft
    @State private var original: CalculatorDraft
    @State private var needsDefaults: Bool
    @State private var nameError: String?
    @State private var customerID: UUID?
    private let originalCustomerID: UUID?

    init(technology: PrintTechnology) {
        calculation = nil
        originalCustomerID = nil
        let start = CalculatorDraft(technology: technology, business: BusinessContext())
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
        _needsDefaults = State(initialValue: true)
    }

    init(calculation: Calculation, draft: CalculatorDraft) {
        self.calculation = calculation
        originalCustomerID = calculation.customer?.id
        _customerID = State(initialValue: calculation.customer?.id)
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
        _needsDefaults = State(initialValue: false)
    }

    private var isFDM: Bool { draft.technology == .fdm }
    /// A saved calculation keeps the currency it was made in.
    private var currency: String { calculation?.currencyCode ?? business.currencyCode }

    var body: some View {
        let evaluation = draft.evaluate(currencyCode: currency)
        EditorSheet(
            title: isFDM ? "FDM calculator" : "Resin calculator", hasChanges: draft != original || customerID != originalCustomerID,
            footer: AnyView(PriceBar(evaluation: evaluation, currencyCode: currency)), onSave: save
        ) {
            jobCard(evaluation)
            ForEach($draft.materials) { $row in materialCard($row, evaluation) }
            Button(isFDM ? "Add another filament" : "Add another resin") {
                draft.materials.append(CalculatorDraft.MaterialRow())
            }
            .buttonStyle(SecondaryButtonStyle())
            printerCard(evaluation)
            timeCard(evaluation)
            costsCard(evaluation)
            wasteCard(evaluation)
            pricingCard(evaluation)
            if let result = evaluation.result {
                BreakdownCard(result: result, quantity: evaluation.quantity, currencyCode: currency)
            }
        }
        .onAppear {
            guard needsDefaults else { return }
            needsDefaults = false
            draft = CalculatorDraft(technology: draft.technology, business: business)
            original = draft
        }
        .onChange(of: draft.name) { nameError = nil }
    }

    // MARK: Cards

    private func jobCard(_ evaluation: CalculatorDraft.Evaluation) -> some View {
        CardView {
            SectionTitle(text: "Job")
            if isFDM { SlicedFileButton { name, file in file.apply(to: &draft, name: name) } }
            InputField(label: "Job name", text: $draft.name, error: nameError, identifier: "calc.name")
            CustomerPicker(customerID: $customerID)
            InputField(label: "Quantity", text: $draft.quantity, unit: "pieces", error: evaluation.errors[.quantity], keyboard: .numberPad, identifier: "calc.quantity")
            Picker("Numbers below are for", selection: $draft.basis) {
                Text("The whole job").tag(InputBasis.wholeJob)
                Text("One piece").tag(InputBasis.perPiece)
            }
            .pickerStyle(.segmented)
            Text(draft.basis == .wholeJob
                 ? "Enter material, time and costs for all pieces together."
                 : "Material, print time, finishing and costs are multiplied by the quantity. Design, slicing and other labor count once.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
            InputField(label: "Description (optional)", text: $draft.details, isMultiline: true, identifier: "calc.details")
            if isFDM {
                InputField(label: "Special requirements (optional)", text: $draft.requirements, isMultiline: true, identifier: "calc.requirements")
            }
        }
    }

    private func materialCard(_ row: Binding<CalculatorDraft.MaterialRow>, _ evaluation: CalculatorDraft.Evaluation) -> some View {
        let id = row.wrappedValue.id
        let index = draft.materials.firstIndex { $0.id == id } ?? 0
        let errors = evaluation.errors
        return CardView {
            HStack {
                SectionTitle(text: draft.materials.count == 1 ? (isFDM ? "Filament" : "Resin") : "\(isFDM ? "Filament" : "Resin") \(index + 1)")
                Spacer()
                if draft.materials.count > 1 {
                    Button("Remove", role: .destructive) { draft.materials.removeAll { $0.id == id } }
                        .font(.subheadline)
                }
            }
            FormRow(label: "Material") {
                Picker("Material", selection: source(for: row.wrappedValue)) {
                    Text("Enter by hand").tag(CalculatorDraft.Source.custom)
                    if !stock(for: row.wrappedValue).isEmpty {
                        Section("Your inventory") {
                            ForEach(stock(for: row.wrappedValue)) {
                                Text("\($0.displayName), \($0.colorName)").tag(CalculatorDraft.Source.stock($0.id))
                            }
                        }
                    }
                    Section("Types") {
                        ForEach(profiles.filter { $0.technology == draft.technology }) {
                            Text($0.name).tag(CalculatorDraft.Source.type($0.name))
                        }
                    }
                }
                .labelsHidden()
            }
            if row.wrappedValue.stockID == nil {
                InputField(label: "Name, brand and color (optional)", text: row.name, identifier: "calc.material\(index).name")
            }
            InputField(
                label: isFDM ? "Price" : "Bottle price", text: row.price, unit: isFDM ? "\(currency) per kg" : currency,
                error: errors[.price(id)], identifier: "calc.material\(index).price"
            )
            if !isFDM {
                InputField(label: "Bottle size", text: row.bottle, unit: "ml", error: errors[.bottle(id)], identifier: "calc.material\(index).bottle")
            }
            Picker("Measure by", selection: row.usesOtherUnit) {
                Text(isFDM ? "Weight" : "Volume").tag(false)
                Text(isFDM ? "Length" : "Weight").tag(true)
            }
            .pickerStyle(.segmented)
            InputField(
                label: "Amount used", text: row.amount,
                unit: isFDM ? (row.wrappedValue.usesOtherUnit ? "m" : "g") : (row.wrappedValue.usesOtherUnit ? "g" : "ml"),
                error: errors[.amount(id)], identifier: "calc.material\(index).amount"
            )
            if row.wrappedValue.usesOtherUnit {
                InputField(label: "Density", text: row.density, unit: "g/cm³", error: errors[.density(id)], identifier: "calc.material\(index).density")
                if isFDM {
                    InputField(label: "Diameter", text: row.diameter, unit: "mm", error: errors[.diameter(id)], identifier: "calc.material\(index).diameter")
                }
            }
            if let shortage = shortage(for: row.wrappedValue, evaluation) {
                Label(shortage, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Palette.warning)
            }
        }
    }

    private func printerCard(_ evaluation: CalculatorDraft.Evaluation) -> some View {
        CardView {
            SectionTitle(text: "Printer")
            if !printers.isEmpty {
                FormRow(label: "Printer") {
                    Picker("Printer", selection: Binding(
                        get: { printers.contains { $0.id == draft.printerID } ? draft.printerID : nil },
                        set: { id in draft.use(printers.first { $0.id == id }, currencyCode: currency) }
                    )) {
                        Text("Enter by hand").tag(UUID?.none)
                        ForEach(printers) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
            }
            number("Total printing time", .printingHours, "h", evaluation)
            number("Power use", .watts, "W", evaluation)
            number("Electricity rate", .electricityRate, "\(currency) per kWh", evaluation)
            number("Printer rate", .hourlyRate, "\(currency) per hour", evaluation)
            Toggle("Printer rate includes maintenance", isOn: $draft.rateIncludesMaintenance.animation()).coloredControls()
                .font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
    }

    private func timeCard(_ evaluation: CalculatorDraft.Evaluation) -> some View {
        CardView {
            SectionTitle(text: "Your time")
            number("Labor rate", .laborRate, "\(currency) per hour", evaluation)
            number(isFDM ? "Design" : "Design and preparation", .designHours, "h", evaluation)
            number("Slicing", .slicingHours, "h", evaluation)
            if isFDM {
                number("Post-processing", .postProcessingHours, "h", evaluation)
            } else {
                number("Washing", .washingHours, "h", evaluation)
                number("Curing", .curingHours, "h", evaluation)
                number("Finishing", .finishingHours, "h", evaluation)
            }
            number("Other labor", .additionalHours, "h", evaluation)
            Text("Count only hands-on time, not time a machine runs by itself.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func costsCard(_ evaluation: CalculatorDraft.Evaluation) -> some View {
        CardView {
            SectionTitle(text: "Other costs")
            if isFDM {
                number("Hardware", .hardware, currency, evaluation)
                number("Paint and finishing", .finishing, currency, evaluation)
                if draft.isShown(.maintenance) { number("Maintenance share", .maintenance, currency, evaluation) }
            } else {
                number("Resin lost to supports", .supportMilliliters, "ml", evaluation)
                Text("Leave this empty if your slicer already counts supports.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
                number("Isopropyl alcohol", .alcohol, currency, evaluation)
                number("Gloves", .gloves, currency, evaluation)
                number("Release film wear", .releaseFilm, currency, evaluation)
                number("Cleaning", .cleaning, currency, evaluation)
                number("Other consumables", .otherConsumables, currency, evaluation)
            }
            number("Packaging", .packaging, currency, evaluation)
            number("Miscellaneous", .miscellaneous, currency, evaluation)
        }
    }

    private func wasteCard(_ evaluation: CalculatorDraft.Evaluation) -> some View {
        CardView {
            SectionTitle(text: "Failures and waste")
            FormRow(label: "Add allowance to") {
                Picker("Add allowance to", selection: $draft.wastePolicy) {
                    Text("Nothing, already counted").tag(WastePolicy.alreadyIncluded)
                    Text("Material").tag(WastePolicy.material)
                    Text("Material and machine").tag(WastePolicy.materialAndMachine)
                    Text("All costs").tag(WastePolicy.everything)
                }
                .labelsHidden()
            }
            if draft.isShown(.wasteRate) { number("Allowance", .wasteRate, "%", evaluation) }
        }
    }

    private func pricingCard(_ evaluation: CalculatorDraft.Evaluation) -> some View {
        CardView {
            SectionTitle(text: "Pricing")
            FormRow(label: "Set price by") {
                Picker("Set price by", selection: $draft.mode) {
                    Text("Markup on cost").tag(PricingMode.markup)
                    Text("Target margin").tag(PricingMode.targetMargin)
                    Text("Fixed job price").tag(PricingMode.fixedJobPrice)
                    Text("Fixed piece price").tag(PricingMode.fixedPiecePrice)
                }
                .labelsHidden()
                .accessibilityIdentifier("calc.mode")
            }
            switch draft.mode {
            case .markup: number("Markup", .markup, "%", evaluation)
            case .targetMargin: number("Target margin", .targetMargin, "%", evaluation)
            case .fixedJobPrice: number("Job price before tax", .fixedPrice, currency, evaluation)
            case .fixedPiecePrice: number("Piece price before tax", .fixedPrice, currency, evaluation)
            }
            if draft.usesTiers {
                FormRow(label: "Round each piece up to") {
                    Picker("Round each piece up to", selection: $draft.rounding) {
                        ForEach(roundingChoices, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .labelsHidden()
                }
                ForEach($draft.tiers) { $tier in tierRow($tier, evaluation) }
                Button("Add quantity discount") { draft.tiers.append(CalculatorDraft.Tier()) }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            number("Tax rate", .taxRate, "%", evaluation)
        }
    }

    private func tierRow(_ tier: Binding<CalculatorDraft.Tier>, _ evaluation: CalculatorDraft.Evaluation) -> some View {
        let id = tier.wrappedValue.id
        let index = draft.tiers.firstIndex { $0.id == id } ?? 0
        return VStack(alignment: .trailing, spacing: Spacing.xs) {
            HStack(alignment: .top, spacing: Spacing.m) {
                InputField(label: "From", text: tier.quantity, unit: "pieces", error: evaluation.errors[.tierQuantity(id)], keyboard: .numberPad, identifier: "calc.tier\(index).quantity")
                InputField(label: "Discount", text: tier.rate, unit: "%", error: evaluation.errors[.tierRate(id)], identifier: "calc.tier\(index).rate")
            }
            Button("Remove discount", role: .destructive) { draft.tiers.removeAll { $0.id == id } }
                .font(.subheadline).frame(minHeight: 44)
        }
    }

    private func number(_ label: String, _ field: CalculatorNumber, _ unit: String, _ evaluation: CalculatorDraft.Evaluation) -> some View {
        InputField(
            label: label,
            text: Binding(get: { draft.numbers[field] ?? "" }, set: { draft.numbers[field] = $0 }),
            unit: unit, error: evaluation.errors[.number(field)], identifier: "calc.\(field.rawValue)"
        )
    }

    // MARK: Choices

    private var roundingChoices: [(RoundingRule, String)] {
        let cents: [(RoundingRule, String)] = [(.upTo5Cents, "0.05"), (.upTo10Cents, "0.10"), (.upTo50Cents, "0.50")]
        let hasCents = Money.decimalPlaces(for: currency) > 0
        return [(.none, "No rounding")] + (hasCents ? cents : [])
            + [(.upToWhole, "1"), (.upTo5Whole, "5")] + (hasCents ? [(.endIn99, "End in .99")] : [])
    }

    /// Active printers of this kind, plus the one already chosen even if it was archived since.
    private var printers: [Printer] {
        allPrinters.filter { ($0.technology == draft.technology && !$0.isArchived) || $0.id == draft.printerID }
    }

    private func stock(for row: CalculatorDraft.MaterialRow) -> [Material] {
        allMaterials
            .filter { ($0.technology == draft.technology && !$0.isArchived) || $0.id == row.stockID }
            .sorted { $0.displayName < $1.displayName }
    }

    private func source(for row: CalculatorDraft.MaterialRow) -> Binding<CalculatorDraft.Source> {
        Binding(get: {
            // A material deleted since then falls back to its saved name and price.
            if let id = row.stockID, !allMaterials.contains(where: { $0.id == id }) { return .custom }
            return row.source
        }, set: { choice in
            switch choice {
            case .stock(let id):
                if let material = allMaterials.first(where: { $0.id == id }) {
                    draft.use(material, forRow: row.id, currencyCode: currency)
                }
            case .type(let name):
                let match = profiles.first { $0.name == name && $0.technology == draft.technology }
                draft.use(typeNamed: name, densityMicros: match?.densityMicros ?? 0, forRow: row.id)
            case .custom:
                if let index = draft.materials.firstIndex(where: { $0.id == row.id }) { draft.materials[index].source = .custom }
            }
        })
    }

    private func shortage(for row: CalculatorDraft.MaterialRow, _ evaluation: CalculatorDraft.Evaluation) -> String? {
        guard let id = row.stockID, let material = allMaterials.first(where: { $0.id == id }),
              let need = evaluation.result?.cost.needs.first(where: { $0.materialID == id }),
              let micros = Micros.from(need.amount), micros > material.remainingMicros
        else { return nil }
        func show(_ value: Int) -> String {
            DisplayFormat.quantity(micros: value, material.technology, business.measurement)
        }
        return "This job needs \(show(micros)). You have \(show(material.remainingMicros)) in stock."
    }

    private func save() throws -> Bool {
        let evaluation = draft.evaluate(currencyCode: currency)
        nameError = draft.name.trimmed.isEmpty ? "Enter a name so you can find this again." : nil
        guard nameError == nil, let saved = evaluation.saved, let result = evaluation.result else { return false }
        try CalculationStore(context: context).save(
            name: draft.name.trimmed, technology: draft.technology, quantity: evaluation.quantity,
            saved: saved, result: result, customer: customers.first { $0.id == customerID }, currencyCode: currency, to: calculation
        )
        return true
    }
}

/// Always visible under the form, so the price can be watched while numbers change.
private struct PriceBar: View {
    let evaluation: CalculatorDraft.Evaluation
    let currencyCode: String

    var body: some View {
        Group {
            if let price = evaluation.result?.price {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Price before tax").font(.caption).foregroundStyle(Palette.textSecondary)
                        Text(money(price.priceMinor))
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(Palette.textPrimary)
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("calc.price")
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Cost \(money(price.costMinor))")
                        Text(price.isBelowCost ? "Loss \(money(-price.profitMinor))" : "Profit \(money(price.profitMinor))")
                            .foregroundStyle(price.isBelowCost ? Palette.critical : Palette.good)
                    }
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Palette.textSecondary)
                }
            } else {
                Label(evaluation.problem ?? "Fix the fields marked in red to see the price.", systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline).foregroundStyle(Palette.critical)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.m)
        .background(Palette.surface)
        .overlay(alignment: .top) { Palette.border.frame(height: 1) }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: currencyCode) }
}

private struct BreakdownCard: View {
    let result: SavedResult
    let quantity: Int
    let currencyCode: String

    var body: some View {
        let price = result.price
        CardView {
            SectionTitle(text: "Where the price comes from")
            ForEach(result.cost.lines.filter { $0.amountMinor != 0 }, id: \.kind) { line in
                DetailRow(label: line.kind.label, value: money(line.amountMinor))
            }
            total("Production cost", money(price.costMinor))
            if price.discountRate > 0 { DetailRow(label: "Quantity discount applied", value: percent(price.discountRate)) }
            if quantity > 1 {
                DetailRow(label: "Price per piece", value: (price.unitPriceIsExact ? "" : "about ") + money(price.unitPriceMinor))
            }
            total("Price before tax", money(price.priceMinor))
            DetailRow(label: price.isBelowCost ? "Loss" : "Profit", value: money(abs(price.profitMinor)))
            DetailRow(label: "Markup (profit ÷ cost)", value: price.markup.map { percent($0.wrappedValue) } ?? "Not available")
            DetailRow(label: "Margin (profit ÷ price)", value: price.margin.map { percent($0.wrappedValue) } ?? "Not available")
            if price.taxMinor > 0 {
                DetailRow(label: "Tax", value: money(price.taxMinor))
                total("Customer pays", money(price.totalMinor))
            }
            if price.isBelowCost { StatusBadge(text: "This price is below your cost", tone: .critical) }
        }
        .accessibilityIdentifier("calc.breakdown")
    }

    private func total(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.headline)
        .foregroundStyle(Palette.textPrimary)
        .padding(.vertical, Spacing.xs)
        .overlay(alignment: .top) { Palette.border.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: currencyCode) }

    private func percent(_ value: Decimal) -> String {
        value.formatted(.percent.precision(.fractionLength(0...2)))
    }
}

extension CostKind {
    var label: String {
        switch self {
        case .material: "Material"
        case .supports: "Resin lost to supports"
        case .electricity: "Electricity"
        case .printer: "Printer operation"
        case .labor: "Labor"
        case .consumables: "Consumables"
        case .extras: "Other costs"
        case .waste: "Failure and waste allowance"
        }
    }
}
