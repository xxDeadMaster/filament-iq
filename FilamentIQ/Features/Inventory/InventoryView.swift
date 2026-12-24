import SwiftData
import SwiftUI

struct InventoryView: View {
    @Environment(\.business) private var business
    @Query private var materials: [Material]
    @State private var filter = MaterialFilter()
    @State private var isAdding = false
    @State private var isScanning = false

    var body: some View {
        let shown = filter.apply(to: materials)
        ScreenBackground {
            if materials.isEmpty {
                ScrollView {
                    CardView {
                        EmptyStateView(
                            symbol: "shippingbox", title: "No materials yet",
                            message: "Add the filament and resin you have. Each spool or bottle keeps its own price and amount left.",
                            actionTitle: "Add material", action: { isAdding = true }
                        )
                        Button("Scan a label") { isScanning = true }
                            .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("inventory.scan")
                    }
                    .padding(Spacing.l)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: Spacing.m) {
                        filterBar
                        if shown.isEmpty {
                            Text(filter.search.isEmpty ? "Nothing in this list." : "No materials match \u{201C}\(filter.search)\u{201D}.")
                                .foregroundStyle(Palette.textSecondary)
                                .padding(.vertical, Spacing.xxl)
                        }
                        ForEach(shown) { material in
                            NavigationLink(value: material) { MaterialRow(material: material) }
                                .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(Spacing.l)
                }
                .searchable(text: $filter.search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Brand, type, color or location")
            }
        }
        .navigationTitle("Inventory")
        .toolbar {
            if !materials.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Scan a label", systemImage: "text.viewfinder") { isScanning = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add material", systemImage: "plus") { isAdding = true }
                        .accessibilityIdentifier("inventory.add")
                }
            }
        }
        .sheet(isPresented: $isAdding) { MaterialEditor(material: nil) }
        .sheet(isPresented: $isScanning) { ScannerView() }
    }

    private var filterBar: some View {
        HStack {
            Menu {
                Picker("Show", selection: $filter.show) {
                    ForEach(MaterialFilter.Show.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Label("Show: \(filter.show.rawValue)", systemImage: "line.3.horizontal.decrease")
            }
            Spacer()
            Menu {
                Picker("Sort by", selection: $filter.sort) {
                    ForEach(MaterialFilter.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Label(filter.sort.rawValue, systemImage: "arrow.up.arrow.down")
            }
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 44)
    }
}

struct ColorSwatch: View {
    let hex: String
    var size: CGFloat = 36

    var body: some View {
        Circle()
            .fill(Color(hexString: hex) ?? Palette.field)
            .overlay {
                Circle().strokeBorder(Palette.textSecondary.opacity(0.5), lineWidth: 1)
                if hex.isEmpty {
                    Image(systemName: "drop").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct MaterialRow: View {
    @Environment(\.business) private var business
    let material: Material

    var body: some View {
        CardView {
            HStack(spacing: Spacing.m) {
                ColorSwatch(hex: material.colorHex)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(material.displayName).font(.headline).foregroundStyle(Palette.textPrimary)
                    Text("\(material.typeName) · \(material.colorName)")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    if material.shortfallMicros > 0 {
                        StatusBadge(text: "Short for open jobs", tone: .critical)
                    } else if material.isLowOnStock {
                        StatusBadge(text: "Low stock", tone: .warning)
                    }
                }
                Spacer(minLength: Spacing.s)
                Text(DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Palette.textPrimary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
