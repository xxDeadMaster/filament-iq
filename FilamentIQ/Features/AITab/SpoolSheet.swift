import SwiftData
import SwiftUI

/// What appears after scanning a spool's own label: what it is, what is left, and how to get it again.
struct SpoolSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    let purchase: MaterialPurchase
    @State private var confirmsEmpty = false
    @State private var showsUse = false
    @State private var showsLabel = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    if let material = purchase.material, purchase.modelContext != nil { content(material).padding(Spacing.l) }
                }
            }
            .navigationTitle("Your spool")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .tint(accent.foreground)
        .confirmationDialog("Mark this one as empty?", isPresented: $confirmsEmpty, titleVisibility: .visible) {
            Button("Mark as empty") {
                do { try InventoryService(context: context).setRemaining(purchase, toMicros: 0) } catch { failure = error.localizedDescription }
            }
        } message: {
            Text("The amount left becomes zero. The history keeps the change.")
        }
        .sheet(isPresented: $showsUse) { if let material = purchase.material { RecordUseSheet(material: material, purchase: purchase) } }
        .sheet(isPresented: $showsLabel) { SpoolLabelSheet(purchases: [purchase]) }
        .failureAlert("That did not work", message: $failure)
    }

    private func content(_ material: Material) -> some View {
        let left = DisplayFormat.quantity(micros: purchase.remainingMicros, material.technology, business.measurement)
        return VStack(spacing: Spacing.l) {
            CardView {
                HStack(spacing: Spacing.m) {
                    ColorSwatch(hex: material.colorHex, size: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(material.displayName).font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                        Text("\(material.typeName) · \(material.colorName)").foregroundStyle(Palette.textSecondary)
                    }
                }
                TileGrid {
                    MetricTile(label: "Left on this one", value: purchase.remainingMicros == 0 ? "Empty" : left)
                    MetricTile(label: "Left in total", value: DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement))
                }
                if let hint = material.printHint { Text(hint).font(.subheadline).foregroundStyle(Palette.textSecondary) }
            }
            CardView {
                SectionTitle(text: "Order the same again")
                DetailRow(label: "Size", value: DisplayFormat.quantity(micros: purchase.originalMicros, material.technology, business.measurement))
                DetailRow(label: "You paid", value: purchase.priceMinor > 0 ? DisplayFormat.money(minor: purchase.priceMinor, currencyCode: purchase.currencyCode) : "")
                DetailRow(label: "From", value: purchase.supplier)
                if let link = material.buyAgainLink {
                    Link(material.hasSavedShop ? "Open the shop page" : "Search for it online", destination: link)
                        .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("spool.buy")
                }
                if material.hasSavedShop {
                    Text("Shops change. Check the color and size before you order.").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            if purchase.remainingMicros > 0 {
                Button("Record use") { showsUse = true }.buttonStyle(SecondaryButtonStyle())
                Button("Mark as empty") { confirmsEmpty = true }.buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("spool.empty")
            }
            Button("Print its label") { showsLabel = true }.buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("spool.label")
            Button("Open all details") { dismiss(); router.open(material) }.buttonStyle(SecondaryButtonStyle())
        }
    }
}

/// Shows the labels and prints or shares them.
struct SpoolLabelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @AppStorage("label.paper") private var paper = LabelService.Paper.small
    let purchases: [MaterialPurchase]
    @State private var file: URL?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            ScreenBackground {
                VStack(spacing: Spacing.m) {
                    Picker("Paper", selection: $paper) { ForEach(LabelService.Paper.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                    Text(paper.detail).font(.footnote).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
                    if let file {
                        PDFPages(url: file).accessibilityIdentifier("label.preview")
                        Button("Print") { printFile(file) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("label.print")
                        ShareLink(item: file) { Text("Share or save the PDF") }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        Spacer()
                    }
                }
                .padding(Spacing.l)
            }
            .navigationTitle(purchases.count == 1 ? "Spool label" : "\(purchases.count) spool labels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .tint(accent.foreground)
        // The spools can arrive just after the sheet opens, so they are part of what is watched.
        .task(id: [paper.rawValue] + purchases.map(\.id.uuidString)) {
            guard !purchases.isEmpty else { return }
            do { file = try LabelService.file(for: purchases.compactMap(SpoolLabel.init), paper: paper) } catch { failure = "The labels could not be made: \(error.localizedDescription)" }
        }
        .failureAlert("No labels", message: $failure)
    }

    private func printFile(_ file: URL) {
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = "Filament IQ labels"
        info.outputType = .general
        printer.printInfo = info
        printer.printingItem = file
        printer.present(animated: true)
    }
}
