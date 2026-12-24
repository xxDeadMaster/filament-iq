import Charts
import SwiftData
import SwiftUI

struct AnalyticsView: View {
    @Environment(\.business) private var business
    @Query private var materials: [Material]
    @Query private var printers: [Printer]
    @Query private var projects: [Project]
    @Query private var quotes: [Quote]
    @Query private var runs: [PrintRun]
    @Query private var revenue: [RevenueRecord]
    @Query private var expenses: [Expense]
    @State private var period = ReportPeriod.month
    @State private var anchor = Date.now
    @State private var customStart = Calendar.current.date(byAdding: .month, value: -3, to: .now) ?? .now
    @State private var customEnd = Date.now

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
        let report = AnalyticsReport(records, interval: interval, currencyCode: business.currencyCode)
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    periodCard
                    if report.hasActivity {
                        resultCard(report)
                        chartCard(report)
                        costsCard(report)
                        amountsCard("Material used", report.materialUse.map { use in
                            (use.name, "\(DisplayFormat.quantity(micros: use.amountMicros, use.technology, business.measurement)) · \(money(use.costMinor))")
                        })
                        printersCard(report)
                        amountsCard("Project profit so far", report.projectProfit.map { ($0.name, money($0.amountMinor)) },
                                    note: "Projects with prints or payments in this period, over their whole life.")
                        amountsCard("Customer payments", report.customerSpending.map { ($0.name, money($0.amountMinor)) }, note: "Before tax.")
                    } else {
                        CardView {
                            EmptyStateView(
                                symbol: "chart.bar", title: "Nothing recorded in this period",
                                message: "Reports fill in as you record prints, payments and expenses. Try another period to see earlier records."
                            )
                        }
                    }
                    projectedCard(report)
                    if report.leavesOutOtherCurrencies {
                        Text("Records in currencies other than \(business.currencyCode) are not included.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var periodCard: some View {
        CardView {
            Picker("Period", selection: $period) {
                ForEach(ReportPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if period == .custom {
                DatePicker("From", selection: $customStart, in: ...customEnd, displayedComponents: .date)
                DatePicker("To", selection: $customEnd, in: customStart..., displayedComponents: .date)
            } else {
                HStack {
                    Button("Earlier", systemImage: "chevron.left") { anchor = period.step(anchor, by: -1) }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    Spacer()
                    Text(periodTitle).font(.headline).foregroundStyle(Palette.textPrimary)
                        .accessibilityIdentifier("analytics.period")
                    Spacer()
                    Button("Later", systemImage: "chevron.right") { anchor = period.step(anchor, by: 1) }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                        .disabled(interval.end > .now)
                }
            }
        }
        .font(.subheadline).foregroundStyle(Palette.textSecondary)
        .onChange(of: period) { anchor = .now }
    }

    private var periodTitle: String {
        switch period {
        case .week, .custom:
            let last = interval.end.addingTimeInterval(-1)
            return "\(interval.start.formatted(.dateTime.month(.abbreviated).day())) to \(DisplayFormat.date(last))"
        case .month: return interval.start.formatted(.dateTime.month(.wide).year())
        case .year: return interval.start.formatted(.dateTime.year())
        }
    }

    private func resultCard(_ report: AnalyticsReport) -> some View {
        CardView {
            SectionTitle(text: "Results")
            Grid(horizontalSpacing: Spacing.l, verticalSpacing: Spacing.l) {
                GridRow {
                    MetricTile(label: "Revenue", value: money(report.revenueMinor), unit: "payments, before tax")
                        .accessibilityIdentifier("analytics.revenue")
                    MetricTile(label: "Profit", value: money(report.profitMinor), unit: "after all costs")
                        .accessibilityIdentifier("analytics.profit")
                }
                GridRow {
                    MetricTile(label: "Gross profit", value: money(report.grossProfitMinor), unit: "after production cost")
                    MetricTile(
                        label: "Profit margin",
                        value: report.margin.map { $0.formatted(.percent.precision(.fractionLength(0...1))) } ?? "None yet",
                        unit: "profit ÷ revenue"
                    )
                }
            }
        }
    }

    private func chartCard(_ report: AnalyticsReport) -> some View {
        CardView {
            SectionTitle(text: "Revenue and costs")
            Chart {
                ForEach(report.points) { point in
                    BarMark(x: .value("Date", point.start, unit: report.bucket), y: .value("Amount", amount(point.revenueMinor)))
                        .foregroundStyle(by: .value("Kind", "Revenue"))
                        .position(by: .value("Kind", "Revenue"))
                        .accessibilityLabel("\(DisplayFormat.date(point.start)), revenue")
                        .accessibilityValue(money(point.revenueMinor))
                    BarMark(x: .value("Date", point.start, unit: report.bucket), y: .value("Amount", amount(point.costMinor)))
                        .foregroundStyle(by: .value("Kind", "Costs"))
                        .position(by: .value("Kind", "Costs"))
                        .accessibilityLabel("\(DisplayFormat.date(point.start)), costs")
                        .accessibilityValue(money(point.costMinor))
                }
                .cornerRadius(3)
            }
            .chartForegroundStyleScale(["Revenue": AccentChoice.cyan.colors.foreground, "Costs": AccentChoice.violet.colors.foreground])
            .chartXAxis {
                AxisMarks(values: .stride(by: report.bucket)) { _ in
                    AxisValueLabel(format: axisFormat(report.bucket), centered: true).foregroundStyle(Palette.textSecondary)
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Palette.border)
                    AxisValueLabel(format: Decimal.FormatStyle.Currency(code: business.currencyCode).precision(.fractionLength(0)))
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .chartLegend(position: .top, alignment: .leading)
            .frame(height: 220)
            Text("Costs are prints finished plus expenses not already in job costs. Buying stock is not a cost until you print it.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func costsCard(_ report: AnalyticsReport) -> some View {
        CardView {
            SectionTitle(text: "Where money went")
            DetailRow(label: "Production cost", value: money(report.productionCostMinor))
            DetailRow(label: "Of which failed prints (\(report.failedCount) of \(report.runCount))", value: money(report.failedCostMinor))
            DetailRow(label: "Other expenses", value: money(report.otherExpensesMinor))
            DetailRow(label: "Spent on new material", value: money(report.materialSpendingMinor))
            DetailRow(label: "Sales tax collected", value: money(report.taxCollectedMinor))
        }
    }

    @ViewBuilder
    private func amountsCard(_ title: String, _ rows: [(String, String)], note: String? = nil) -> some View {
        if !rows.isEmpty {
            CardView {
                SectionTitle(text: title)
                if let note { Text(note).font(.footnote).foregroundStyle(Palette.textSecondary) }
                ForEach(Array(rows.prefix(10).enumerated()), id: \.offset) { DetailRow(label: $0.element.0, value: $0.element.1) }
                if rows.count > 10 {
                    Text("Showing the top 10 of \(rows.count).").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private func printersCard(_ report: AnalyticsReport) -> some View {
        if !report.printerUse.isEmpty {
            CardView {
                SectionTitle(text: "Printers")
                ForEach(report.printerUse) { use in
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(use.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                        Text("\(DisplayFormat.hours(micros: use.hoursMicros)) · \(use.prints) \(use.prints == 1 ? "print" : "prints"), \(use.failed) failed")
                        Text("Print costs \(money(use.printCostMinor)) · maintenance \(money(use.maintenanceMinor))")
                    }
                    .font(.footnote.monospacedDigit()).foregroundStyle(Palette.textSecondary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func projectedCard(_ report: AnalyticsReport) -> some View {
        CardView {
            SectionTitle(text: "Today, not revenue yet")
            DetailRow(label: "Quotes waiting for an answer", value: money(report.openQuotesMinor))
            DetailRow(label: "Accepted but not paid", value: money(report.unpaidAcceptedMinor))
            DetailRow(label: "Stock on the shelf", value: money(report.inventoryValueMinor))
        }
    }

    private func axisFormat(_ bucket: Calendar.Component) -> Date.FormatStyle {
        switch bucket {
        case .day: .dateTime.weekday(.abbreviated)
        case .month: .dateTime.month(.narrow)
        default: .dateTime.month(.abbreviated).day()
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }

    private func amount(_ minor: Int) -> Decimal { DisplayFormat.amount(minor: minor, currencyCode: business.currencyCode) }
}
