import SwiftData
import SwiftUI

struct DashboardView: View {
    enum Sheet: Identifiable {
        case fdm, resin, quote, project, scan, material, connect, printer, payment, expense
        var id: Self { self }
    }

    @State private var sheet: Sheet?

    var body: some View {
        DashboardContent(sheet: $sheet)
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: MoreDestination.assistant) { Label("AI Studio", systemImage: "sparkles") }
                        .accessibilityIdentifier("dashboard.assistant")
                }
                ToolbarItem(placement: .primaryAction) { addMenu }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .fdm: CalculatorEditor(technology: .fdm)
                case .resin: CalculatorEditor(technology: .resin)
                case .quote: QuoteEditor(quote: nil)
                case .project: ProjectEditor(project: nil)
                case .scan: ScanView()
                case .material: MaterialEditor(material: nil)
                case .connect: ConnectPrinterView(printer: nil)
                case .printer: PrinterEditor(printer: nil)
                case .payment: PaymentEditor(quote: nil, project: nil)
                case .expense: ExpenseEditor(expense: nil)
                }
            }
    }

    private var addMenu: some View {
        Menu("Add", systemImage: "plus") {
            Section {
                Button("Price an FDM job", systemImage: "cube") { sheet = .fdm }
                Button("Price a resin job", systemImage: "drop") { sheet = .resin }
            }
            Section {
                Button("Quote", systemImage: "doc.text") { sheet = .quote }
                Button("Project", systemImage: "square.stack.3d.up") { sheet = .project }
                Button("Payment", systemImage: "banknote") { sheet = .payment }
                Button("Expense", systemImage: "cart") { sheet = .expense }
            }
            Section {
                Button("Scan a spool or box", systemImage: "barcode.viewfinder") { sheet = .scan }
                Button("Material by hand", systemImage: "shippingbox") { sheet = .material }
                Button("Connect a printer", systemImage: "wifi") { sheet = .connect }
                Button("Printer by hand", systemImage: "printer") { sheet = .printer }
            }
        }
        .accessibilityIdentifier("dashboard.add")
    }
}

/// Reads the records and works out the numbers. It is separate from the screen around it, so
/// opening a form does not work everything out again.
private struct DashboardContent: View {
    @Environment(AppLaunch.self) private var launch
    @Environment(\.business) private var business
    @Environment(\.accent) private var accent
    @Query private var allSettings: [BusinessSettings]
    @Query private var materials: [Material]
    @Query private var printers: [Printer]
    @Query private var expenses: [Expense]
    @Query private var projects: [Project]
    @Query private var quotes: [Quote]
    @Query private var runs: [PrintRun]
    @Query private var revenue: [RevenueRecord]
    @Query(DashboardContent.recentActivity) private var activity: [ActivityEvent]
    @AppStorage("dashboard.period") private var period = ReportPeriod.month
    @State private var anchor = Date.now
    @State private var customStart = Calendar.current.date(byAdding: .month, value: -3, to: .now) ?? .now
    @State private var customEnd = Date.now
    @Binding var sheet: DashboardView.Sheet?
    @State private var reportFile: URL?
    @State private var failure: String?

    private static var recentActivity: FetchDescriptor<ActivityEvent> {
        var request = FetchDescriptor<ActivityEvent>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        request.fetchLimit = 5
        return request
    }

    private var interval: DateInterval {
        if let fixed = period.interval(containing: anchor) { return fixed }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: min(customStart, customEnd))
        let lastDay = calendar.startOfDay(for: max(customStart, customEnd))
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay)
    }

    var body: some View {
        let records = ReportRecords(
            materials: materials, printers: printers, projects: projects, quotes: quotes, runs: runs,
            revenue: revenue, expenses: expenses
        )
        let summary = DashboardSummary(
            materials: materials, printers: printers, projects: projects, quotes: quotes, currencyCode: business.currencyCode
        )
        let report = AnalyticsReport(records, interval: interval, currencyCode: business.currencyCode)
        let before = PeriodComparison(records, before: interval, period: period, currencyCode: business.currencyCode)
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    businessHeader
                    DashboardHero(material: heroMaterial, report: report, period: periodStepper)
                    noticeCard
                    SideloadCard(onlyWhenSoon: true)
                    PrintersNowCard(printers: printers)
                    CardView {
                        periodControls
                        PerformanceCard(report: report, before: before, beforeName: beforeName(before))
                        if report.hasActivity {
                            Button("Make a one-page report", systemImage: "doc.richtext") {
                                makeReport(ReportDocument(
                                    report, before: before, beforeName: beforeName(before), records: records, settings: allSettings.first,
                                    period: periodTitle, business: business
                                ))
                            }
                            .buttonStyle(SecondaryButtonStyle()).accessibilityIdentifier("dashboard.report")
                        }
                    }
                    attentionCard(summary)
                    insightsCard(InsightService.insights(report, records: records, currencyCode: business.currencyCode))
                    if report.hasActivity {
                        LeadersCard(report: report, records: records)
                        CostsCard(report: report)
                    }
                    workCard(summary, report)
                    stockCard(summary)
                    if !activity.isEmpty { activityCard }
                    if summary.leavesOutOtherCurrencies || report.leavesOutOtherCurrencies {
                        Text("Records in currencies other than \(business.currencyCode) are not included.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(Spacing.l)
            }
        }
        .sheet(item: $reportFile) { ReportPreview(file: $0) }
        .failureAlert("The report could not be made", message: $failure)
    }

    private func makeReport(_ document: ReportDocument) {
        do { reportFile = try ReportPDF.file(for: document) } catch { failure = error.localizedDescription }
    }

    // MARK: - Top

    @ViewBuilder
    private var noticeCard: some View {
        if launch.library.isDemo {
            linkCard("You are looking at sample data", "Tap to go back to your own records", .warning, .backup)
        } else if needsBackup {
            linkCard(
                launch.lastBackup == nil ? "Your records are not backed up" : "Your last backup is getting old",
                "Tap to save a backup file", .warning, .backup
            )
        }
    }

    private func linkCard(_ title: String, _ detail: String, _ tone: StatusBadge.Tone, _ destination: MoreDestination) -> some View {
        NavigationLink(value: destination) {
            CardView { RowLabel(title: title, detail: detail) { toneIcon(tone) } }
        }
        .buttonStyle(PressableStyle())
    }

    /// Only once there is something worth losing.
    private var needsBackup: Bool {
        guard materials.count + projects.count + quotes.count + revenue.count >= 5 else { return false }
        guard let last = launch.lastBackup else { return true }
        return Date.now.timeIntervalSince(last) > 14 * 86_400
    }

    @ViewBuilder
    private var businessHeader: some View {
        if let settings = allSettings.first, !settings.businessName.isEmpty {
            Text(settings.businessName)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("dashboard.businessName")
        } else {
            CardView {
                VStack(spacing: Spacing.m) {
                    Image(systemName: "building.2").font(.largeTitle).foregroundStyle(accent.foreground).accessibilityHidden(true)
                    Text("Set up your business").font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                    Text("Add your name, currency and rates. Your prices and quotes will start from them.")
                        .foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
                    NavigationLink("Set up business", value: SettingsPage.business)
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("dashboard.setup")
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Period

    @ViewBuilder
    private var periodControls: some View {
        Picker("Period", selection: $period) {
            ForEach(ReportPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: period) { anchor = .now }
        if period == .custom {
            Group {
                DatePicker("From", selection: $customStart, in: ...customEnd, displayedComponents: .date).coloredControls()
                DatePicker("To", selection: $customEnd, in: customStart..., displayedComponents: .date).coloredControls()
            }
            .font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
    }

    private var periodStepper: some View {
        HStack {
            if period != .custom {
                Button("Earlier", systemImage: "chevron.left") { anchor = period.step(anchor, by: -1) }
                    .buttonStyle(IconButtonStyle())
            }
            Spacer()
            Text(periodTitle).font(.headline).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.center)
                .accessibilityIdentifier("analytics.period")
            Spacer()
            if period != .custom {
                Button("Later", systemImage: "chevron.right") { anchor = period.step(anchor, by: 1) }
                    .buttonStyle(IconButtonStyle())
                    .disabled(interval.end > .now)
            }
        }
        .frame(minHeight: 44)
    }

    /// What is being printed with, else what was used last, else the newest spool.
    private var heroMaterial: Material? {
        let printing = projects.lazy.filter(\.isActive).flatMap(\.parts).flatMap(\.jobs).first { $0.status == .printing }
        if let material = printing?.materials.min(by: { $0.sortOrder < $1.sortOrder })?.material { return material }
        if let material = runs.max(by: { $0.finishedAt < $1.finishedAt })?.usages.first?.purchase?.material { return material }
        return materials.filter { !$0.isArchived }.max { $0.createdAt < $1.createdAt }
    }

    private var periodTitle: String {
        switch period {
        case .week, .custom:
            let last = interval.end.addingTimeInterval(-1)
            return "\(interval.start.formatted(.dateTime.month(.abbreviated).day())) to \(DisplayFormat.date(last))"
        case .month: return DisplayFormat.month(interval.start)
        case .year: return interval.start.formatted(.dateTime.year())
        }
    }

    private func beforeName(_ before: PeriodComparison) -> String {
        switch period {
        case .week: "the week before"
        case .month: before.interval.start.formatted(.dateTime.month(.wide))
        case .year: before.interval.start.formatted(.dateTime.year())
        case .custom: "the time before"
        }
    }

    // MARK: - Attention and insights

    @ViewBuilder
    private func attentionCard(_ summary: DashboardSummary) -> some View {
        let overdue = summary.activeProjects.filter { $0.isOverdue() }
        let stockCount = summary.shortForJobs.count + summary.lowStock.count + summary.runningOut.count
        if !overdue.isEmpty || stockCount > 0 || !summary.maintenanceDue.isEmpty {
            CardView {
                SectionTitle(text: "Needs attention")
                ForEach(overdue.prefix(4)) { project in
                    attentionRow(project.name, "Was due \(project.dueDate.map(DisplayFormat.date) ?? "")", .critical, project)
                }
                ForEach(summary.shortForJobs.prefix(4)) { material in
                    attentionRow(name(material), "\(quantity(material.shortfallMicros, material)) short for your open jobs", .critical, material)
                }
                ForEach(summary.lowStock.prefix(4)) { material in
                    attentionRow(name(material), "Low: \(quantity(material.remainingMicros, material)) left", .warning, material)
                }
                ForEach(summary.runningOut.prefix(3), id: \.material.id) { item in
                    attentionRow(name(item.material), "About \(item.days) \(item.days == 1 ? "day" : "days") left at your recent pace", .warning, item.material)
                }
                ForEach(summary.maintenanceDue.prefix(4), id: \.record.id) { item in
                    attentionRow(
                        "\(item.printer.name): \(item.record.title)",
                        item.status == .overdue ? "Maintenance overdue" : "Maintenance due soon",
                        item.status == .overdue ? .critical : .warning, item.printer
                    )
                }
                if stockCount > 11 || overdue.count > 4 || summary.maintenanceDue.count > 4 {
                    Text("The most important ones are shown. The AI tab, Projects and Printers list the rest.")
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
        }
    }

    private func attentionRow<Record: Hashable>(_ title: String, _ detail: String, _ tone: StatusBadge.Tone, _ record: Record) -> some View {
        NavigationLink(value: record) { RowLabel(title: title, detail: detail) { toneIcon(tone) } }
            .buttonStyle(PressableStyle())
    }

    private func toneIcon(_ tone: StatusBadge.Tone) -> some View {
        Image(systemName: tone.symbol).foregroundStyle(tone.color).frame(width: 24).accessibilityHidden(true)
    }

    @ViewBuilder
    private func insightsCard(_ insights: [Insight]) -> some View {
        if !insights.isEmpty {
            CardView {
                SectionTitle(text: "Worth knowing")
                ForEach(insights.prefix(3)) { insight in
                    let label = RowLabel(title: insight.title, detail: insight.detail) {
                        IconTile(symbol: insight.symbol, color: insight.tone == .neutral ? accent.foreground : insight.tone.color)
                    }
                    switch insight.subject {
                    case .payments: NavigationLink(value: MoreDestination.quotes) { label }
                    case .failures: NavigationLink(value: MoreDestination.printers) { label }
                    case .estimates: NavigationLink(value: SettingsPage.rates) { label }
                    case .project(let id): if let project = projects.first(where: { $0.id == id }) { NavigationLink(value: project) { label } }
                    case .customer(let id):
                        if let customer = revenue.lazy.compactMap(\.customer).first(where: { $0.id == id }) { NavigationLink(value: customer) { label } }
                    }
                }
                .buttonStyle(PressableStyle())
            }
            .accessibilityIdentifier("dashboard.insights")
        }
    }

    // MARK: - Work and stock

    private func workCard(_ summary: DashboardSummary, _ report: AnalyticsReport) -> some View {
        CardView {
            SectionTitle(text: "Open work")
            TileGrid {
                MetricTile(label: "Active projects", value: summary.activeProjects.count.formatted())
                MetricTile(label: "Print jobs to do", value: summary.activeJobCount.formatted())
                MetricTile(label: "Waiting for an answer", value: money(summary.openQuotesMinor), unit: summary.openQuotes.count == 1 ? "1 quote" : "\(summary.openQuotes.count) quotes")
                MetricTile(label: "Accepted, not paid", value: money(report.unpaidAcceptedMinor), unit: "before tax")
            }
            ForEach(summary.activeProjects.prefix(3)) { project in
                NavigationLink(value: project) {
                    RowLabel(title: project.name, detail: project.dueDate.map { "Due \(DisplayFormat.date($0))" } ?? project.status.label) {
                        IconTile(symbol: "square.stack.3d.up", color: accent.foreground)
                    }
                }
            }
            .buttonStyle(PressableStyle())
            ForEach(summary.openQuotes.prefix(3)) { quote in
                NavigationLink(value: quote) {
                    RowLabel(
                        title: quote.title.isEmpty ? quote.number : quote.title,
                        detail: [quote.number, quote.customer?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                        value: DisplayFormat.money(minor: quote.totals.totalMinor, currencyCode: quote.currencyCode)
                    ) { IconTile(symbol: "doc.text", color: ChartColor.revenue) }
                }
            }
            .buttonStyle(PressableStyle())
            Text("Quotes are not counted as revenue until you record a payment.").font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func stockCard(_ summary: DashboardSummary) -> some View {
        // Small types are grouped so the list stays short.
        let rest = summary.valueByType.dropFirst(5).reduce(0) { $0 + $1.valueMinor }
        let rows = Array(summary.valueByType.prefix(5)) + (rest > 0 ? [DashboardSummary.TypeValue(name: "All others", valueMinor: rest)] : [])
        let top = Double(max(rows.map(\.valueMinor).max() ?? 1, 1))
        return CardView {
            SectionTitle(text: "Stock and printers")
            TileGrid {
                MetricTile(label: "Inventory value", value: money(summary.inventoryValueMinor))
                    .accessibilityIdentifier("dashboard.inventoryValue")
                MetricTile(label: "Printers", value: summary.printerCount.formatted())
                MetricTile(label: "Filament", value: DisplayFormat.quantity(micros: summary.filamentMicros, .fdm, business.measurement))
                MetricTile(label: "Resin", value: DisplayFormat.quantity(micros: summary.resinMicros, .resin, business.measurement))
            }
            ForEach(rows) { ShareRow(title: $0.name, value: money($0.valueMinor), share: Double($0.valueMinor) / top, color: ChartColor.revenue) }
        }
    }

    private var activityCard: some View {
        CardView {
            SectionTitle(text: "Recent activity")
            ForEach(activity) { event in
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.message).font(.subheadline).foregroundStyle(Palette.textPrimary)
                    Text(event.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.footnote.monospacedDigit()).foregroundStyle(Palette.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func name(_ material: Material) -> String { "\(material.displayName), \(material.colorName)" }

    private func quantity(_ micros: Int, _ material: Material) -> String {
        DisplayFormat.quantity(micros: micros, material.technology, business.measurement)
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }
}
