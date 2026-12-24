import Charts
import SwiftUI

enum Measure: String, CaseIterable {
    case profit = "Profit", revenue = "Revenue", costs = "Costs"

    var color: Color {
        switch self {
        case .profit: ChartColor.profit
        case .revenue: ChartColor.revenue
        case .costs: ChartColor.costs
        }
    }

    @MainActor func minor(_ point: AnalyticsReport.Point) -> Int {
        switch self {
        case .profit: point.profitMinor
        case .revenue: point.revenueMinor
        case .costs: point.costMinor
        }
    }

    @MainActor func minor(_ report: AnalyticsReport) -> Int {
        switch self {
        case .profit: report.profitMinor
        case .revenue: report.revenueMinor
        case .costs: report.costMinor
        }
    }

    @MainActor func minor(_ before: PeriodComparison) -> Int {
        switch self {
        case .profit: before.profitMinor
        case .revenue: before.revenueMinor
        case .costs: before.costMinor
        }
    }
}

/// The headline number with its chart. Drag across the chart to read a single day, week or month.
struct PerformanceCard: View {
    @Environment(\.business) private var business
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("dashboard.measure") private var measure = Measure.profit
    // Kept in this view, so that dragging does not work out the whole report again.
    @State private var touched: Date?

    let report: AnalyticsReport
    let before: PeriodComparison
    /// Names the earlier period, such as "November" or "the week before".
    let beforeName: String

    var body: some View {
        let selected = touched.flatMap { date in report.points.lastIndex { $0.start <= date } }
        VStack(alignment: .leading, spacing: Spacing.m) {
            headline(selected)
            if report.hasActivity || before.points.contains(where: { $0.revenueMinor != 0 || $0.costMinor != 0 }) {
                chart(selected)
                legend
            } else {
                Text("Nothing recorded in this period. Prints, payments and expenses appear here as soon as you record them.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary).padding(.vertical, Spacing.m)
            }
            selectors
            Text(footnote).font(.footnote).foregroundStyle(Palette.textSecondary)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: measure)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.selection, trigger: measure)
        // A different period has different steps, so an old selection means nothing.
        .onChange(of: report.interval) { touched = nil }
    }

    private func headline(_ selected: Int?) -> some View {
        HStack(alignment: .top) {
            headlineText(selected)
            Spacer(minLength: Spacing.s)
            if selected != nil {
                Button("Show total") { touched = nil }
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    .accessibilityIdentifier("dashboard.showTotal")
            }
        }
    }

    /// Lifting the finger keeps the bar selected, so its numbers can be read in peace.
    private var selection: Binding<Date?> {
        Binding(get: { touched }, set: { if let date = $0 { touched = date } })
    }

    private func headlineText(_ selected: Int?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(selected.map { "\(measure.rawValue), \(name(of: report.points[$0]))" } ?? measure.rawValue)
                .font(.subheadline).foregroundStyle(Palette.textSecondary)
            Text(money(selected.map { measure.minor(report.points[$0]) } ?? measure.minor(report)))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if let selected {
                Text(before.points.indices.contains(selected)
                    ? "\(money(measure.minor(before.points[selected]))) at the same point in \(beforeName)" : "No matching point in \(beforeName)")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
            } else {
                changeLine
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var changeLine: some View {
        let now = measure.minor(report), then = measure.minor(before)
        let span = before.isPartial ? "at this point in \(beforeName)" : "in \(beforeName)"
        if now == then {
            Text("Same as \(span)").font(.subheadline).foregroundStyle(Palette.textSecondary)
        } else {
            let isUp = now > then
            // Higher costs often just mean more work, so they are not marked as bad.
            let color = measure == .costs ? Palette.textSecondary : isUp ? Palette.good : Palette.critical
            Label("\(money(abs(now - then))) \(isUp ? "more" : "less") than \(span)", systemImage: isUp ? "arrow.up.right" : "arrow.down.right")
                .font(.subheadline.weight(.medium)).foregroundStyle(color)
        }
    }

    private func chart(_ selected: Int?) -> some View {
        Chart {
            ForEach(Array(report.points.enumerated()), id: \.element.id) { index, point in
                if before.points.indices.contains(index) {
                    BarMark(
                        x: .value("Date", point.start, unit: report.bucket), y: .value("Before", amount(measure.minor(before.points[index]))),
                        width: .ratio(0.9), stacking: .unstacked
                    )
                    .foregroundStyle(ChartColor.before)
                    .accessibilityHidden(true)
                }
                BarMark(
                    x: .value("Date", point.start, unit: report.bucket), y: .value(measure.rawValue, amount(measure.minor(point))),
                    width: .ratio(0.5), stacking: .unstacked
                )
                .foregroundStyle(measure.color.opacity(selected == nil || selected == index ? 1 : 0.35))
                .accessibilityLabel(name(of: point))
                .accessibilityValue("\(money(measure.minor(point)))\(before.points.indices.contains(index) ? ", before \(money(measure.minor(before.points[index])))" : "")")
            }
            .cornerRadius(3)
            RuleMark(y: .value("Zero", 0)).foregroundStyle(Palette.border).lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXSelection(value: selection)
        .chartXScale(domain: report.interval.start...report.interval.end)
        .chartXAxis {
            AxisMarks(values: axisDates) { _ in
                AxisValueLabel(format: axisFormat, centered: report.points.count <= 12).foregroundStyle(Palette.textSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Palette.border.opacity(0.6))
                AxisValueLabel(format: Decimal.FormatStyle.Currency(code: business.currencyCode).precision(.fractionLength(0...2)).notation(.compactName))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
        .frame(height: 190)
        // Larger axis text would overlap. The numbers above and below the chart do grow.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityIdentifier("dashboard.chart")
    }

    private var legend: some View {
        HStack(spacing: Spacing.l) {
            legendItem("This period", measure.color)
            legendItem(beforeName.prefix(1).uppercased() + beforeName.dropFirst(), ChartColor.before)
            Spacer(minLength: 0)
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ text: String, _ color: Color) -> some View {
        HStack(spacing: Spacing.xs) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(text).font(.caption).foregroundStyle(Palette.textSecondary)
        }
    }

    /// The other measures stay in view, and tapping one puts it on the chart.
    private var selectors: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        return layout {
            ForEach(Measure.allCases, id: \.self) { item in
                Button { measure = item } label: {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        HStack(spacing: Spacing.xs) {
                            Circle().fill(item.color).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text(item.rawValue).font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        Text(money(item.minor(report)))
                            .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Palette.textPrimary)
                            .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(Spacing.s)
                    .background(Palette.field, in: .rect(cornerRadius: Radius.control))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.control)
                            .strokeBorder(item == measure ? item.color : Palette.border, lineWidth: item == measure ? 2 : 1)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(item == measure ? .isSelected : [])
                .accessibilityIdentifier("analytics.\(item.rawValue.lowercased())")
            }
        }
    }

    private var footnote: String {
        let margin = report.margin.map { "Margin \($0.formatted(.percent.precision(.fractionLength(0...1)))). " } ?? ""
        return margin + "Revenue is payments before tax. Stock you buy counts as a cost when you print it."
    }

    private func name(of point: AnalyticsReport.Point) -> String {
        switch report.bucket {
        case .month: DisplayFormat.month(point.start)
        case .weekOfYear: "week of \(DisplayFormat.date(point.start))"
        default: DisplayFormat.date(point.start)
        }
    }

    /// A month has too many days to name each one.
    private var axisDates: AxisMarkValues {
        report.points.count > 12 && report.bucket == .day
            ? .automatic(desiredCount: 5) : .stride(by: report.bucket)
    }

    private var axisFormat: Date.FormatStyle {
        switch report.bucket {
        case .day: report.points.count > 12 ? .dateTime.month(.abbreviated).day() : .dateTime.weekday(.abbreviated)
        case .month: report.points.count > 6 ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated)
        default: .dateTime.month(.abbreviated).day()
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }

    private func amount(_ minor: Int) -> Decimal { DisplayFormat.amount(minor: minor, currencyCode: business.currencyCode) }
}
