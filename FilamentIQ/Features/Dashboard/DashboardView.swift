import Charts
import FilamentIQCore
import SwiftData
import SwiftUI

struct DashboardView: View {
    private enum Sheet: Identifiable {
        case fdm, resin, quote, project, material, printer
        var id: Self { self }
    }

    @Environment(AppRouter.self) private var router
    @Environment(AppLaunch.self) private var launch
    @Environment(\.accent) private var accent
    @Environment(\.business) private var business
    @Query private var allSettings: [BusinessSettings]
    @Query private var materials: [Material]
    @Query private var printers: [Printer]
    @Query private var expenses: [Expense]
    @Query private var projects: [Project]
    @Query private var quotes: [Quote]
    @Query private var runs: [PrintRun]
    @Query private var revenue: [RevenueRecord]
    @Query(DashboardView.recentActivity) private var activity: [ActivityEvent]
    @State private var sheet: Sheet?

    private static var recentActivity: FetchDescriptor<ActivityEvent> {
        var request = FetchDescriptor<ActivityEvent>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        request.fetchLimit = 5
        return request
    }

    var body: some View {
        let summary = DashboardSummary(
            materials: materials, printers: printers, expenses: expenses,
            projects: projects, quotes: quotes, runs: runs, revenue: revenue, currencyCode: business.currencyCode
        )
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    noticeCard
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
                    monthCard(summary)
                    workCard(summary)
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
            case .quote: QuoteEditor(quote: nil)
            case .project: ProjectEditor(project: nil)
            case .material: MaterialEditor(material: nil)
            case .printer: PrinterEditor(printer: nil)
            }
        }
    }

    @ViewBuilder
    private var noticeCard: some View {
        if launch.library.isDemo {
            CardView {
                attentionRow("You are looking at sample data", "Tap to go back to your own records", tone: .warning) { router.open(.backup) }
            }
        } else if needsBackup {
            CardView {
                attentionRow(
                    launch.lastBackup == nil ? "Your records are not backed up" : "Your last backup is getting old",
                    "Tap to save a backup file", tone: .warning
                ) { router.open(.backup) }
            }
        }
    }

    /// Only once there is something worth losing.
    private var needsBackup: Bool {
        guard materials.count + projects.count + quotes.count + revenue.count >= 5 else { return false }
        guard let last = launch.lastBackup else { return true }
        return Date.now.timeIntervalSince(last) > 14 * 86_400
    }

    @ViewBuilder
    private func attentionCard(_ summary: DashboardSummary) -> some View {
        let overdue = summary.activeProjects.filter { $0.isOverdue() }
        if !overdue.isEmpty || !summary.lowStock.isEmpty || !summary.maintenanceDue.isEmpty {
            CardView {
                SectionTitle(text: "Needs attention")
                ForEach(overdue) { project in
                    attentionRow(project.name, "Was due \(project.dueDate.map(DisplayFormat.date) ?? "")", tone: .critical) {
                        router.open(project)
                    }
                }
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

    private func monthCard(_ summary: DashboardSummary) -> some View {
        CardView {
            SectionTitle(text: "This month")
            Grid(horizontalSpacing: Spacing.l, verticalSpacing: Spacing.l) {
                GridRow {
                    MetricTile(label: "Revenue", value: money(summary.revenueThisMonthMinor), unit: "payments, before tax")
                    MetricTile(label: "Estimated profit", value: money(summary.profitThisMonthMinor), unit: "after job costs")
                }
                GridRow {
                    MetricTile(label: "Money spent", value: money(summary.spentThisMonthMinor), unit: "stock, upkeep, expenses")
                    MetricTile(label: "Production cost", value: money(summary.productionThisMonthMinor), unit: "prints finished")
                }
            }
            Text("Profit is revenue minus production cost and other expenses. New stock lowers profit when it is printed, not when you buy it.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func workCard(_ summary: DashboardSummary) -> some View {
        CardView {
            SectionTitle(text: "Work")
            HStack(alignment: .top, spacing: Spacing.l) {
                MetricTile(label: "Active projects", value: summary.activeProjects.count.formatted())
                MetricTile(label: "Open print jobs", value: summary.activeJobCount.formatted())
            }
            ForEach(summary.activeProjects.prefix(3)) { project in
                Button { router.open(project) } label: {
                    HStack {
                        Text(project.name).foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Text(project.dueDate.map { "Due \(DisplayFormat.date($0))" } ?? project.status.label)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .font(.subheadline).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if !summary.openQuotes.isEmpty {
                Divider().overlay(Palette.border)
                MetricTile(
                    label: "Quotes waiting for an answer", value: summary.openQuotes.count.formatted(),
                    unit: "worth \(money(summary.openQuotesMinor)) if accepted (projected)"
                )
                ForEach(summary.openQuotes.prefix(3)) { quote in
                    Button { router.open(quote) } label: {
                        HStack {
                            Text([quote.number, quote.customer?.name ?? quote.title].filter { !$0.isEmpty }.joined(separator: " · "))
                                .foregroundStyle(Palette.textPrimary)
                            Spacer()
                            Text(DisplayFormat.money(minor: quote.totals.totalMinor, currencyCode: quote.currencyCode))
                                .monospacedDigit().foregroundStyle(Palette.textSecondary)
                        }
                        .font(.subheadline).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func totalsCard(_ summary: DashboardSummary) -> some View {
        CardView {
            SectionTitle(text: "Stock and printers")
            Grid(horizontalSpacing: Spacing.l, verticalSpacing: Spacing.l) {
                GridRow {
                    MetricTile(label: "Inventory value", value: money(summary.inventoryValueMinor))
                        .accessibilityIdentifier("dashboard.inventoryValue")
                    MetricTile(label: "Printers", value: summary.printerCount.formatted())
                }
                GridRow {
                    MetricTile(label: "Filament", value: DisplayFormat.quantity(micros: summary.filamentMicros, .fdm, business.measurement))
                    MetricTile(label: "Resin", value: DisplayFormat.quantity(micros: summary.resinMicros, .resin, business.measurement))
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
            Button("New quote") { sheet = .quote }
                .buttonStyle(SecondaryButtonStyle())
            Button("Add project") { sheet = .project }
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
