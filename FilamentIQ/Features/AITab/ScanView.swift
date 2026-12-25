import AVFoundation
import FilamentIQCore
import PhotosUI
import SwiftData
import SwiftUI

/// Scan, look up, add. One screen from the camera to the finished stock entry.
struct ScanView: View {
    private enum Step {
        case start, reading
        case product(ScannedProduct, others: [CatalogItem])
        case choose(ScannedProduct, [CatalogItem])
        case added(ScannedProduct, [MaterialPurchase])
        case message(String)
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @Environment(\.business) private var business
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @State private var step = Step.start
    @State private var showsCamera = false
    @State private var selection: PhotosPickerItem?
    @State private var photo: Data?
    @State private var count = "1"
    @State private var price = ""
    @State private var search = ""
    @State private var results: [CatalogItem] = []
    /// The sheets take their content from here. A separate switch could open them before the content arrives.
    private struct Editing: Identifiable { let id = UUID(); let product: ScannedProduct }
    private struct Labels: Identifiable { let id = UUID(); let purchases: [MaterialPurchase] }

    @State private var editing: Editing?
    @State private var spool: MaterialPurchase?
    @State private var labels: Labels?
    @State private var failure: String?
    @State private var addedCount = 0

    var body: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    VStack(spacing: Spacing.l) { content }.padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Scan and add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .keyboardDoneButton()
        }
        .tint(accent.foreground)
        .fullScreenCover(isPresented: $showsCamera) { camera }
        .sheet(item: $editing) { MaterialEditor(material: nil, scanned: $0.product, photo: photo) }
        .sheet(item: $spool) { SpoolSheet(purchase: $0) }
        .sheet(item: $labels) { SpoolLabelSheet(purchases: $0.purchases) }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                defer { selection = nil }
                if let data = try? await item.loadTransferable(type: Data.self), let picture = UIImage(data: data) {
                    read(picture)
                } else {
                    failure = LabelScanner.ScanError.unreadable.localizedDescription
                }
            }
        }
        .task(id: search) {
            // Waits for a short pause in typing.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            guard search.trimmed.count >= 2, let catalog = try? await CatalogStore.load() else { results = []; return }
            let words = search
            let found = await Task.detached { catalog.search(words, limit: 12) }.value
            if !Task.isCancelled { results = found }
        }
        // Something was opened in full, so this screen makes way for it.
        .onChange(of: router.aiPath) { dismiss() }
        .sensoryFeedback(.success, trigger: addedCount)
        .failureAlert("That did not work", message: $failure)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .start:
            startCard
            searchCard
        case .reading:
            CardView { HStack(spacing: Spacing.m) { ProgressView(); Text("Reading and looking it up").foregroundStyle(Palette.textSecondary) } }
        case .product(let product, let others):
            productCard(product)
            if !others.isEmpty { choices("Not this one?", others) }
            startOver
        case .choose(let label, let items):
            if !items.isEmpty { choices("Which one is it?", items) }
            labelCard(label)
            searchCard
            startOver
        case .added(let product, let spools):
            addedCard(product, spools)
        case .message(let text):
            CardView {
                SectionTitle(text: "Not found")
                Text(text).foregroundStyle(Palette.textSecondary)
            }
            startCard
            searchCard
        }
    }

    // MARK: - Starting

    private var startCard: some View {
        CardView {
            HStack(spacing: Spacing.m) {
                IconTile(symbol: "barcode.viewfinder", color: accent.foreground)
                VStack(alignment: .leading, spacing: 2) {
                    SectionTitle(text: "Scan a spool, box or bottle")
                    Text("The app reads it, looks it up and fills everything in.").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            if LiveScanner.isAvailable || UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Open the camera", action: openCamera).buttonStyle(PrimaryButtonStyle())
            }
            PhotosPicker(selection: $selection, matching: .images) { Text("Choose a picture") }
                .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("scanner.choose")
            Text("Works without internet. The list has over 16,000 filament colors from 170 brands. For resin, the app uses what is printed on the label.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private var searchCard: some View {
        CardView {
            InputField(label: "Or look it up by name", text: $search, capitalization: .words, identifier: "scan.search")
            if results.isEmpty && search.trimmed.count >= 2 {
                Text("Nothing in the list matches yet. Try the brand, the material and the color.").font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            ForEach(results) { itemRow($0) }
        }
    }

    private var startOver: some View {
        Button("Scan something else", action: reset).buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("scan.again")
    }

    private func reset() {
        step = .start
        photo = nil
        count = "1"
        price = ""
        search = ""
        results = []
    }

    // MARK: - Results

    private func choices(_ title: String, _ items: [CatalogItem]) -> some View {
        CardView {
            SectionTitle(text: title)
            ForEach(items) { itemRow($0) }
        }
    }

    private func itemRow(_ item: CatalogItem) -> some View {
        Button {
            hideKeyboard()
            step = .product(ScannedProduct(item, size: item.sizes.first { $0.grams == 1000 && $0.diameter == 1.75 } ?? item.sizes.first, source: .chosen), others: [])
        } label: {
            RowLabel(title: "\(item.color)", detail: "\(item.brand) \(item.product)") { ColorSwatch(hex: item.hex, size: 32) }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("scan.item")
    }

    private func productCard(_ product: ScannedProduct) -> some View {
        let known = (try? ScanService.existing(product, context)) ?? nil
        return CardView {
            HStack(spacing: Spacing.m) {
                ColorSwatch(hex: product.colorHex, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(product.brand) \(product.productName.isEmpty ? product.typeName : product.productName)")
                        .font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                    Text(product.colorName).foregroundStyle(Palette.textSecondary)
                }
            }
            StatusBadge(text: badge(product.source), tone: product.source == .labelOnly ? .warning : .good)
            details(product)
            if let known {
                Text("You already have this. It will be added to your \(DisplayFormat.quantity(micros: known.remainingMicros, known.technology, business.measurement)).")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            }
            if product.isComplete {
                InputField(label: "How many", text: $count, identifier: "scan.count")
                InputField(label: "Price for each (optional)", text: $price, unit: business.currencyCode, identifier: "scan.price")
                Button("Add to my stock") { add(product) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("scan.add")
                Text("Without a price, prints that use it cost nothing in your numbers. You can add it later.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            } else {
                Text("Some details are missing, so check the form first.").font(.footnote).foregroundStyle(Palette.warning)
            }
            Button("Edit details first") { edit(product) }.buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("scan.edit")
        }
    }

    private func badge(_ source: ScannedProduct.Source) -> String {
        switch source {
        case .barcode: "Matched by barcode"
        case .label: "Matched by its label"
        case .chosen: "From the filament list"
        case .labelOnly: "Only from the label"
        }
    }

    @ViewBuilder
    private func details(_ product: ScannedProduct) -> some View {
        let unit = product.technology == .fdm ? "g" : "ml"
        DetailRow(label: "Material", value: product.typeName)
        DetailRow(label: product.technology == .fdm ? "Weight" : "Volume", value: product.amount.map { "\($0.formatted()) \(unit)" } ?? "")
        DetailRow(label: "Diameter", value: product.diameter.map { "\($0.formatted()) mm" } ?? "")
        DetailRow(label: "Density", value: product.density.map { "\($0.formatted()) g/cm³" } ?? "")
        DetailRow(label: "Print temperature", value: product.printTemperatures.map(ScannedProduct.degrees) ?? "")
        DetailRow(label: "Bed temperature", value: product.bedTemperatures.map(ScannedProduct.degrees) ?? "")
        DetailRow(label: "Barcode", value: product.barcode ?? "")
        DetailRow(label: "Shop link", value: product.shopLink == nil ? "" : "Saved for reordering")
    }

    private func labelCard(_ label: ScannedProduct) -> some View {
        CardView {
            SectionTitle(text: "Read from the label")
            DetailRow(label: "Brand", value: label.brand.isEmpty ? "Not found" : label.brand)
            DetailRow(label: "Material", value: label.typeName.isEmpty ? "Not found" : label.typeName)
            DetailRow(label: "Color", value: label.colorName.isEmpty ? "Not found" : label.colorName)
            Button("Fill in the form with this") { edit(label) }.buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("scan.useLabel")
        }
    }

    private func addedCard(_ product: ScannedProduct, _ spools: [MaterialPurchase]) -> some View {
        CardView {
            VStack(spacing: Spacing.m) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(Palette.good).accessibilityHidden(true)
                Text("Added \(spools.count == 1 ? "" : "\(spools.count) × ")\(product.brand) \(product.colorName)")
                    .font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.center)
                Text("Print a label for it. When the spool is empty, scan the label to see exactly what to buy again.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            Button(spools.count == 1 ? "Print its label" : "Print the labels") { labels = Labels(purchases: spools) }
                .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("scan.label")
            Button("Scan another", action: reset).buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("scan.again")
        }
    }

    // MARK: - Actions

    @ViewBuilder
    private var camera: some View {
        if LiveScanner.isAvailable {
            LiveScanner(
                onCode: { code in showsCamera = false; identify(ScanService.Reading(barcodes: [code])) },
                onPicture: { picture in showsCamera = false; read(picture) },
                onCancel: { showsCamera = false }
            )
        } else {
            CameraPicker { picture in
                showsCamera = false
                if let picture { read(picture) }
            }
            .ignoresSafeArea()
        }
    }

    private func openCamera() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) {
                showsCamera = true
            } else {
                failure = "Filament IQ is not allowed to use the camera. Turn it on in the Settings app under Filament IQ, or choose a picture instead."
            }
        }
    }

    private func read(_ picture: UIImage) {
        step = .reading
        Task {
            do {
                photo = picture.jpegData(compressionQuality: 0.9).flatMap { PhotoField.prepare($0, keepsTransparency: false) }
                identify(try await LabelScanner.read(picture))
            } catch {
                step = .start
                failure = error.localizedDescription
            }
        }
    }

    private func identify(_ reading: ScanService.Reading) {
        step = .reading
        Task {
            do {
                let catalog = try await CatalogStore.load()
                var outcome = try ScanService.identify(reading, catalog: catalog, context: context)
                if case .found = outcome {} else if !reading.lines.isEmpty {
                    let hints = await LabelAssistant.hints(for: reading.lines, catalog: catalog)
                    if !hints.isEmpty {
                        var better = reading
                        better.lines += hints
                        outcome = try ScanService.identify(better, catalog: catalog, context: context)
                    }
                }
                show(outcome)
            } catch {
                step = .start
                failure = error.localizedDescription
            }
        }
    }

    private func show(_ outcome: ScanService.Outcome) {
        switch outcome {
        case .spool(let found):
            step = .start
            spool = found
        case .found(let product, let others): step = .product(product, others: others)
        case .unsure(let label, let items): step = .choose(label, items)
        case .unknownBarcode(let code):
            step = .message("Barcode \(code) is not in the list. Take a picture of the printed label, or look it up by name. After you add it, this barcode is remembered.")
        case .nothing: step = .message("No brand or material could be read. Try a closer, sharper picture with more light.")
        }
    }

    private func add(_ product: ScannedProduct) {
        hideKeyboard()
        do {
            guard let amount = Int(count.trimmed), (1...100).contains(amount) else { throw ScanService.AddError.incomplete("Enter how many, from 1 to 100.") }
            let spools = try ScanService.add(product, count: amount, price: price, photo: photo, currencyCode: business.currencyCode, context: context)
            step = .added(product, spools)
            addedCount += 1
        } catch {
            failure = error.localizedDescription
        }
    }

    private func edit(_ product: ScannedProduct) {
        editing = Editing(product: product)
    }
}
