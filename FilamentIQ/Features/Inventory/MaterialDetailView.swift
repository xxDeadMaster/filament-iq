import FilamentIQCore
import SwiftData
import SwiftUI

struct MaterialDetailView: View {
    private enum Sheet: Identifiable {
        case edit, addStock
        case labels([MaterialPurchase]), editPurchase(MaterialPurchase), use(MaterialPurchase), setRemaining(MaterialPurchase)

        var id: String {
            switch self {
            case .edit: "edit"
            case .addStock: "add"
            case .labels: "labels"
            case .editPurchase(let item): "purchase\(item.id)"
            case .use(let item): "use\(item.id)"
            case .setRemaining(let item): "set\(item.id)"
            }
        }
    }

    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let material: Material

    @State private var sheet: Sheet?
    @State private var confirmsDelete = false
    @State private var purchaseToDelete: MaterialPurchase?
    @State private var usageToUndo: MaterialUsage?
    @State private var failure: String?
    @State private var perPrint = ""

    private var service: InventoryService { InventoryService(context: context) }
    private var unit: String { material.technology == .fdm ? "g" : "ml" }

    var body: some View {
        ScreenBackground {
            // A deleted record must not be read while the screen animates away.
            if material.modelContext != nil && !material.isDeleted { content }
        }
        .navigationBarTitleDisplayMode(.inline)
        .failureAlert("That did not work", message: $failure)
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                summaryCard
                stockCard
                estimateCard
                factsCard
                historyCard
            }
            .padding(Spacing.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .navigationTitle(material.displayName)
        .toolbar { ToolbarItem(placement: .primaryAction) { actionsMenu } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: MaterialEditor(material: material)
            case .addStock: PurchaseEditor(material: material, purchase: nil)
            case .labels(let purchases): SpoolLabelSheet(purchases: purchases)
            case .editPurchase(let purchase): PurchaseEditor(material: material, purchase: purchase)
            case .use(let purchase): RecordUseSheet(material: material, purchase: purchase)
            case .setRemaining(let purchase): SetRemainingSheet(material: material, purchase: purchase)
            }
        }
        .confirmationDialog("Delete \(material.displayName)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete material and its stock", role: .destructive) {
                attempt { try service.delete(material); dismiss() }
            }
        } message: {
            Text("This cannot be undone.")
        }
        .confirmationDialog("Delete this \(containerName)?", isPresented: isSet($purchaseToDelete), titleVisibility: .visible, presenting: purchaseToDelete) { purchase in
            Button("Delete", role: .destructive) { attempt { try service.delete(purchase) } }
        } message: { _ in
            Text("This cannot be undone.")
        }
        .confirmationDialog("Remove this entry?", isPresented: isSet($usageToUndo), titleVisibility: .visible, presenting: usageToUndo) { usage in
            Button("Remove and restore stock", role: .destructive) { attempt { try service.undo(usage) } }
        } message: { _ in
            Text("The stock goes back to what it was before this entry.")
        }
    }

    private var actionsMenu: some View {
        Menu("Actions", systemImage: "ellipsis.circle") {
            Button("Edit material", systemImage: "pencil") { sheet = .edit }
            if !material.openPurchases.isEmpty {
                Button("Print labels", systemImage: "qrcode") { sheet = .labels(material.openPurchases) }
            }
            if let link = material.buyAgainLink { Link(destination: link) { Label("Buy again", systemImage: "cart") } }
            if material.isArchived {
                Button("Restore", systemImage: "arrow.uturn.backward") { attempt { try service.setArchived(false, material) } }
            } else {
                Button("Archive", systemImage: "archivebox") { attempt { try service.setArchived(true, material) } }
            }
            if material.canBeDeleted {
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            }
        }
        .accessibilityIdentifier("material.actions")
    }

    private var summaryCard: some View {
        CardView {
            HStack(spacing: Spacing.m) {
                ColorSwatch(hex: material.colorHex, size: 44)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(material.colorName).font(.headline).foregroundStyle(Palette.textPrimary)
                    Text(material.typeName).font(.subheadline).foregroundStyle(Palette.textSecondary)
                }
            }
            TileGrid {
                MetricTile(
                    label: "Remaining",
                    value: DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement),
                    unit: material.remainingMeters.map { "about \(DisplayFormat.length(meters: $0, business.measurement))" }
                )
                MetricTile(label: "Value left", value: valueText)
            }
            if let days = material.daysLeft() {
                Label("Lasts about \(days) more \(days == 1 ? "day" : "days") at your pace of the last two months", systemImage: "calendar")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
            if material.neededMicros > 0 {
                let short = material.shortfallMicros
                Label(
                    "Open jobs need \(quantity(material.neededMicros))" + (short > 0 ? ", \(quantity(short)) more than you have" : ""),
                    systemImage: short > 0 ? StatusBadge.Tone.critical.symbol : "square.stack.3d.up"
                )
                .font(.subheadline).foregroundStyle(short > 0 ? Palette.critical : Palette.textSecondary)
            }
            if material.isArchived { StatusBadge(text: "Archived", tone: .warning) }
            if material.isLowOnStock { StatusBadge(text: "Low stock", tone: .warning) }
        }
    }

    /// One line per currency, because amounts in different currencies cannot be added.
    private var valueText: String {
        let totals = Dictionary(grouping: material.purchases, by: \.currencyCode)
            .mapValues { $0.reduce(0) { $0 + $1.remainingValueMinor } }
            .filter { $0.value > 0 }
        if totals.isEmpty { return DisplayFormat.money(minor: 0, currencyCode: business.currencyCode) }
        return totals.sorted { $0.key < $1.key }
            .map { DisplayFormat.money(minor: $0.value, currencyCode: $0.key) }.joined(separator: " + ")
    }

    private var containerName: String { material.technology == .fdm ? "spool" : "bottle" }

    private var stockCard: some View {
        CardView {
            SectionTitle(text: material.technology == .fdm ? "Spools" : "Bottles")
            if material.purchases.isEmpty {
                Text("None in stock.").foregroundStyle(Palette.textSecondary)
            }
            ForEach(sortedPurchases) { purchase in
                purchaseRow(purchase)
                Divider().overlay(Palette.border)
            }
            Button("Add \(containerName)") { sheet = .addStock }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("material.addStock")
        }
    }

    /// Open containers first, oldest at the top. Empty ones go last.
    private var sortedPurchases: [MaterialPurchase] {
        material.openPurchases + material.purchases.filter { $0.remainingMicros == 0 }
            .sorted { $0.purchaseDate > $1.purchaseDate }
    }

    private func purchaseRow(_ purchase: MaterialPurchase) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(purchase.remainingMicros == 0 ? "Empty" :
                    "\(quantity(purchase.remainingMicros)) of \(quantity(purchase.originalMicros))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Menu {
                    Button("Record use", systemImage: "minus.circle") { sheet = .use(purchase) }
                        .disabled(purchase.remainingMicros == 0)
                    Button("Set amount left", systemImage: "scalemass") { sheet = .setRemaining(purchase) }
                    Button("Print label", systemImage: "qrcode") { sheet = .labels([purchase]) }
                    Button("Edit", systemImage: "pencil") { sheet = .editPurchase(purchase) }
                    if purchase.usages.isEmpty {
                        Button("Delete", systemImage: "trash", role: .destructive) { purchaseToDelete = purchase }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(.rect)
                }
                .accessibilityLabel("Actions for this \(containerName)")
                .accessibilityIdentifier("purchase.actions")
            }
            ProgressView(value: Double(purchase.remainingMicros), total: Double(max(purchase.originalMicros, 1)))
                .tint(purchase.remainingMicros * 5 < purchase.originalMicros ? Palette.warning : nil)
                .accessibilityHidden(true)
            Text([
                DisplayFormat.money(minor: purchase.priceMinor, currencyCode: purchase.currencyCode),
                DisplayFormat.date(purchase.purchaseDate), purchase.supplier, purchase.storageLocation
            ].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var estimateCard: some View {
        CardView {
            SectionTitle(text: "Prints you can still make")
            if let grams = try? DecimalInput.parse(perPrint, maximum: 1_000_000), let micros = Micros.from(grams),
               let prints = StockMath.printsAvailable(remainingMicros: material.remainingMicros, perPrintMicros: micros) {
                Text("About \(prints) \(prints == 1 ? "print" : "prints"), if every \(containerName) can be used up.")
                    .foregroundStyle(Palette.textPrimary)
                    .accessibilityIdentifier("material.printsLeft")
            }
            InputField(label: "Used per print", text: $perPrint, unit: unit, identifier: "material.perPrint")
        }
    }

    private var factsCard: some View {
        CardView {
            SectionTitle(text: "Details")
            DetailRow(label: "Density", value: "\(DecimalInput.text(for: Micros.decimal(material.densityMicros))) g/cm³")
            if material.technology == .fdm {
                DetailRow(label: "Diameter", value: "\(DecimalInput.text(for: Micros.decimal(material.diameterMicros))) mm")
            }
            DetailRow(label: "Low-stock warning", value: material.lowStockThresholdMicros == 0
                ? "Off" : "At \(quantity(material.lowStockThresholdMicros))")
            DetailRow(label: "Notes", value: material.notes)
            if let photo = material.photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: Radius.control))
                    .accessibilityLabel("Photo of \(material.displayName)")
            }
        }
    }

    @ViewBuilder
    private var historyCard: some View {
        let usages = material.purchases.flatMap(\.usages).sorted { $0.date > $1.date }
        if !usages.isEmpty {
            CardView {
                SectionTitle(text: "Usage history")
                ForEach(usages.prefix(50)) { usage in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text(usage.reason.label).foregroundStyle(Palette.textPrimary)
                            Text([DisplayFormat.date(usage.date), usage.notes].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        Spacer(minLength: Spacing.s)
                        VStack(alignment: .trailing, spacing: Spacing.xs) {
                            Text("\(usage.amountMicros > 0 ? "−" : "+")\(quantity(abs(usage.amountMicros)))")
                                .foregroundStyle(Palette.textPrimary)
                            Text(DisplayFormat.money(minor: usage.costMinor, currencyCode: usage.currencyCode))
                                .font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        .monospacedDigit()
                        if usage.run == nil {
                            Button("Remove entry", systemImage: "arrow.uturn.backward") { usageToUndo = usage }
                                .buttonStyle(IconButtonStyle())
                        }
                    }
                    .font(.subheadline)
                }
                if usages.count > 50 {
                    Text("Showing the latest 50 of \(usages.count) entries.")
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
        }
    }

    private func quantity(_ micros: Int) -> String {
        DisplayFormat.quantity(micros: micros, material.technology, business.measurement)
    }

    private func attempt(_ action: () throws -> Void) {
        do { try action() } catch { failure = error.localizedDescription }
    }

    private func isSet<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

extension UsageReason {
    var label: String {
        switch self {
        case .print: "Print"
        case .failedPrint: "Failed print"
        case .reprint: "Reprint"
        case .manual: "Other use"
        case .stockCorrection: "Stock correction"
        }
    }
}
