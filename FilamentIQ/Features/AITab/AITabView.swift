import SwiftData
import SwiftUI

/// The stock and everything the app can find out about it: scan, ask, search.
struct AITabView: View {
    @Environment(\.business) private var business
    @Query private var materials: [Material]
    @State private var filter = MaterialFilter()
    @State private var isAdding = false
    @State private var isScanning = false

    var body: some View {
        let shown = filter.apply(to: materials)
        ScreenBackground {
            ScrollView {
                LazyVStack(spacing: 0) {
                    actions.padding(.bottom, Spacing.l)
                    if materials.isEmpty {
                        CardView {
                            EmptyStateView(
                                symbol: "shippingbox", title: "No materials yet",
                                message: "Scan your first spool, or add one by hand. Each spool or bottle keeps its own price and amount left.",
                                actionTitle: "Add by hand", action: { isAdding = true }
                            )
                        }
                    } else {
                        stockHeader
                        if shown.isEmpty {
                            Text(filter.search.isEmpty ? "Nothing in this list." : "No materials match \u{201C}\(filter.search)\u{201D}.")
                                .foregroundStyle(Palette.textSecondary).padding(.vertical, Spacing.xxl)
                        }
                        ForEach(shown) { material in
                            NavigationLink(value: material) { MaterialRow(material: material) }.buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(Spacing.l)
            }
            .searchable(text: $filter.search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search your stock")
        }
        .navigationTitle("AI")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add material by hand", systemImage: "plus") { isAdding = true }.accessibilityIdentifier("inventory.add")
            }
        }
        .sheet(isPresented: $isAdding) { MaterialEditor(material: nil) }
        .sheet(isPresented: $isScanning) { ScanView() }
    }

    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.m) { scanButton; askLink.fixedSize(horizontal: true, vertical: false) }
            VStack(spacing: Spacing.m) { scanButton; askLink }
        }
    }

    private var scanButton: some View {
        Button { isScanning = true } label: { Label("Scan a label", systemImage: "barcode.viewfinder").lineLimit(1) }
            .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("inventory.scan")
    }

    private var askLink: some View {
        NavigationLink(value: MoreDestination.assistant) { Text("Ask AI").lineLimit(1) }
            .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("ai.open")
    }

    private var stockHeader: some View {
        let stocked = materials.filter { !$0.isArchived }
        let low = stocked.filter(\.isLowOnStock).count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("My stock").font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(stocked.count) \(stocked.count == 1 ? "material" : "materials")\(low > 0 ? ", \(low) low" : "")")
                    .font(.subheadline).foregroundStyle(low > 0 ? Palette.warning : Palette.textSecondary)
            }
            HStack {
                Menu {
                    Picker("Show", selection: $filter.show) { ForEach(MaterialFilter.Show.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                } label: { MenuLabel(text: "Show: \(filter.show.rawValue)", symbol: "line.3.horizontal.decrease") }
                Spacer()
                Menu {
                    Picker("Sort by", selection: $filter.sort) { ForEach(MaterialFilter.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                } label: { MenuLabel(text: filter.sort.rawValue, symbol: "arrow.up.arrow.down") }
            }
        }
        .padding(.top, Spacing.s)
    }
}
