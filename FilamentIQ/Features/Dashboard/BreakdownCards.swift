import SwiftUI

/// Who and what the money came from, one question at a time.
struct BreakdownCard: View {
    private enum Group: String, CaseIterable {
        case projects = "Projects", customers = "Customers", materials = "Materials", printers = "Printers"
    }

    @Environment(\.business) private var business
    @AppStorage("dashboard.breakdown") private var group = Group.projects
    let report: AnalyticsReport
    let records: ReportRecords

    var body: some View {
        CardView {
            SectionTitle(text: "Breakdown")
            Picker("Breakdown", selection: $group) { ForEach(Group.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("dashboard.breakdown")
            switch group {
            case .projects:
                note("Profit so far, over each project's whole life.")
                let top = largest(report.projectProfit.map { abs($0.amountMinor) })
                rows(report.projectProfit, empty: "No projects had prints or payments in this period.") { item in
                    link(records.projects.first { $0.id == item.id }) { leads in
                        ShareRow(
                            title: item.name, value: money(item.amountMinor), share: Double(abs(item.amountMinor)) / top,
                            color: item.amountMinor < 0 ? Palette.critical : ChartColor.profit, leads: leads
                        )
                    }
                }
            case .customers:
                note("Payments before tax.")
                let top = largest(report.customerSpending.map(\.amountMinor))
                rows(report.customerSpending, empty: "No customer paid in this period.") { item in
                    link(records.revenue.lazy.compactMap(\.customer).first { $0.id == item.id }) { leads in
                        ShareRow(title: item.name, value: money(item.amountMinor), share: Double(item.amountMinor) / top, color: ChartColor.revenue, leads: leads)
                    }
                }
            case .materials:
                note("Material used, and what it cost.")
                let top = largest(report.materialUse.map(\.costMinor))
                rows(report.materialUse, empty: "No material was used in this period.") { item in
                    ShareRow(
                        title: item.name, value: money(item.costMinor),
                        detail: DisplayFormat.quantity(micros: item.amountMicros, item.technology, business.measurement), share: Double(item.costMinor) / top
                    )
                }
            case .printers:
                note("Print time, and what those prints cost.")
                let top = largest(report.printerUse.map(\.hoursMicros))
                rows(report.printerUse, empty: "No printer was used in this period.") { item in
                    link(records.printers.first { $0.id == item.id }) { leads in
                        ShareRow(
                            title: item.name, value: DisplayFormat.hours(micros: item.hoursMicros),
                            detail: "\(item.prints) \(item.prints == 1 ? "print" : "prints"), \(item.failed) failed · \(money(item.printCostMinor)) prints · \(money(item.maintenanceMinor)) upkeep",
                            share: Double(item.hoursMicros) / top, leads: leads
                        )
                    }
                }
            }
        }
    }

    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Palette.textSecondary) }

    private func largest(_ values: [Int]) -> Double { Double(max(values.max() ?? 1, 1)) }

    @ViewBuilder
    private func rows<Item: Identifiable, Row: View>(_ items: [Item], empty: String, @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        if items.isEmpty { Text(empty).font(.subheadline).foregroundStyle(Palette.textSecondary) }
        ForEach(items.prefix(6)) { row($0) }
        if items.count > 6 { note("Showing the top 6 of \(items.count).") }
    }

    @ViewBuilder
    private func link<Record: Hashable, Row: View>(_ record: Record?, @ViewBuilder row: (Bool) -> Row) -> some View {
        if let record {
            NavigationLink(value: record) { row(true) }.buttonStyle(PressableStyle())
        } else {
            row(false)
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }
}

struct CostsCard: View {
    @Environment(\.business) private var business
    let report: AnalyticsReport

    var body: some View {
        let good = report.productionCostMinor - report.failedCostMinor
        let top = Double(max(good, report.failedCostMinor, report.otherExpensesMinor, 1))
        CardView {
            SectionTitle(text: "Where money went")
            ShareRow(title: "Good prints", value: money(good), share: Double(good) / top)
            ShareRow(
                title: "Failed prints", value: money(report.failedCostMinor), detail: "\(report.failedCount) of \(report.runCount) prints",
                share: Double(report.failedCostMinor) / top, color: Palette.critical
            )
            ShareRow(title: "Other expenses", value: money(report.otherExpensesMinor), share: Double(report.otherExpensesMinor) / top)
            Divider().overlay(Palette.border)
            DetailRow(label: "Paid out in total", value: money(report.paidOutMinor))
            DetailRow(label: "Of which new material", value: money(report.materialSpendingMinor))
            DetailRow(label: "Sales tax collected", value: money(report.taxCollectedMinor))
            Text("Paid out is money that left your account: stock, upkeep and every expense.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: business.currencyCode) }
}
