import Charts
import FilamentIQCore
import SwiftData
import SwiftUI

struct DashboardView: View {
    private enum Sheet: Identifiable {
        case fdm, resin, material, printer
        var id: Self { self }
    }

    @Environment(AppRouter.self) private var router
    @Environment(\.accent) private var accent
    @Environment(\.business) private var business
    @Query private var allSettings: [BusinessSettings]
    @Query private var materials: [Material]
    @Query private var printers: [Printer]
    @Query private var expenses: [Expense]
    @Query(DashboardView.recentActivity) private var activity: [ActivityEvent]
    @State private var sheet: Sheet?

    private static var recentActivity: FetchDescriptor<ActivityEvent> {
        var request = FetchDescriptor<ActivityEvent>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        request.fetchLimit = 5
        return request
    }

    var body: some View {
        let summary = DashboardSummary(
            materials: materials, printers: printers, expenses: expenses, currencyCode: business.currencyCode
        )
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if let settings = allSettings.first, !settings.businessName.isEmpty {
                        Text(settings.businessName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("dashboard.businessName")
                    } else {
                        CardView {
                            EmptyStateView(
                                symbol: "building.2", title: "Set up your business",
                                message: "Add your business name, currency and default rates. "
                                    + "Your calculations and quotes will start from them.",
                                actionTitle: "Set up business", action: { router.open(.settings) }
                            )
                        }
                    }
                    attentionCard(summary)
                    totalsCard(summary)
                    if !summary.valueByType.isEmpty { valueChart(summary) }
                    quickActions
                    if !activity.isEmpty { activityCard }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Dashboard")
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .fdm: CalculatorEditor(technology: .fdm)
            case .resin: CalculatorEditor(technology: .resin)
            case .material: MaterialEditor(material: nil)
            case .printer: PrinterEditor(printer: nil)
            }
        }
    }

    @ViewBuilder
    private func attentionCard(_ summary: DashboardSummary) -> some View {
        if !summary.lowStock.isEmpty || !summary.maintenanceDue.isEmpty {
            CardView {
                SectionTitle(text: "Needs attention")
                ForEach(summary.lowStock.prefix(5)) { material in
                    attentionRow(
                        "\(material.displayName), \(material.colorName)",
                        "\(DisplayFormat.quantity(micros: material.remainingMicros, material.technology, business.measurement)) left",
                        tone: .warning
                    ) { router.open(material) }
                }
                if summary.lowStock.count > 5 {
                    Text("\(summary.lowStock.count - 5) more low on stock. See Inventory, Show: Low.")
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                }
                ForEach(summary.maintenanceDue, id: \.record.id) { item in
                    attentionRow(
                        "\(item.printer.name): \(item.record.title)",
                        item.status == .overdue ? "Maintenance overdue" : "Maintenance due soon",
                        tone: item.status == .overdue ? .critical : .warning
                    ) { router.open(item.printer) }
                }
            }
        }
    }

    private func attentionRow(
        _ title: String, _ detail: String, tone: StatusBadge.Tone, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                Image(systemName: tone.symbol).foregroundStyle(tone.color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                    Text(detail).font(.footnote).foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: Spacing.s)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func totalsCard(_ summary: DashboardSummary) -> some View {
        CardView {
            SectionTitle(text: "At a glance")
            Grid(horizontalSpacing: Spacing.l, verticalSpacing: Spacing.l) {
                GridRow {
                    MetricTile(label: "Inventory value", value: money(summary.inventoryValueMinor))
                        .accessibilityIdentifier("dashboard.inventoryValue")
                    MetricTile(label: "Spent this month", value: money(summary.spentThisMonthMinor))
                }
                GridRow {
                    MetricTile(label: "Filament", value: DisplayFormat.quantity(micros: summary.filamentMicros, .fdm, business.measurement))
                    MetricTile(label: "Resin", value: DisplayFormat.quantity(micros: summary.resinMicros, .resin, business.measurement))
                }
                GridRow {
                    MetricTile(label: "Printers", value: summary.printerCount.formatted())
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                }
            }
            if summary.leavesOutOtherCurrencies {
                Text("Records in currencies other than \(business.currencyCode) are not included.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private func valueChart(_ summary: DashboardSummary) -> some View {
        // Small types are grouped so the labels stay readable.
        let top = summary.valueByType.prefix(5)
        let rest = summary.valueByType.dropFirst(5).reduce(0) { $0 + $1.valueMinor }
        let rows = Array(top) + (rest > 0 ? [DashboardSummary.TypeValue(name: "All others", valueMinor: rest)] : [])
        return CardView {
            SectionTitle(text: "Inventory value by material")
            Chart(rows) { row in
                BarMark(x: .value("Value", row.valueMinor), y: .value("Material", row.name), height: .fixed(14))
                    .foregroundStyle(accent.foreground)
                    .cornerRadius(4)
                    .annotation(position: .trailing, spacing: Spacing.s) {
                        Text(money(row.valueMinor))
                            .font(.caption.monospacedDigit()).foregroundStyle(Palette.textPrimary)
                    }
                    .accessibilityLabel(row.name)
                    .accessibilityValue(money(row.valueMinor))
            }
            .chartXAxis(.hidden)
            .chartXScale(domain: 0...Double(rows.map(\.valueMinor).max() ?? 1) * 1.35)
            .chartYScale(domain: rows.map(\.name))
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisValueLabel().foregroundStyle(Palette.textSecondary)
                }
            }
            .frame(height: CGFloat(rows.count) * 34)
        }
    }

    private var quickActions: some View {
        CardView {
            SectionTitle(text: "Quick actions")
            Button("Price an FDM job") { sheet = .fdm }
                .buttonStyle(SecondaryButtonStyle())
            Button("Price a resin job") { sheet = .resin }
                .buttonStyle(SecondaryButtonStyle())
            Button("Add material") { sheet = .material }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("dashboard.addMaterial")
            Button("Add printer") { sheet = .printer }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("dashboard.addPrinter")
        }
    }

    private var activityCard: some View {
        CardView {
            SectionTitle(text: "Recent activity")
            ForEach(activity) { event in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                    Text(event.message).foregroundStyle(Palette.textPrimary)
                    Spacer(minLength: Spacing.s)
                    Text(event.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Palette.textSecondary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func money(_ minor: Int) -> String {
        DisplayFormat.money(minor: minor, currencyCode: business.currencyCode)
    }
}
