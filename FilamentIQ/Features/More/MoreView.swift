import SwiftData
import SwiftUI

/// Everything that has no tab of its own, in three groups. Each row says how things stand now.
struct MoreView: View {
    @Environment(\.business) private var business
    @Environment(\.accent) private var accent
    @Environment(AppLaunch.self) private var launch
    @Query private var allSettings: [BusinessSettings]
    @Query private var quotes: [Quote]
    @Query(filter: #Predicate<Customer> { !$0.isArchived }) private var customers: [Customer]
    @Query(filter: #Predicate<Printer> { !$0.isArchived }) private var printers: [Printer]
    @Query private var revenue: [RevenueRecord]

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.xl) {
                    profile
                    SideloadCard()
                    group("Sales") {
                        row("Quotes and invoices", quotesStatus, "doc.text", ChartColor.revenue, .quotes, "more.quotes")
                        line
                        row("Customers", customers.isEmpty ? "None yet" : "\(customers.count) in your list", "person.2", ChartColor.revenue, .customers, "more.customers")
                        line
                        row("Payments and expenses", paidStatus, "banknote", ChartColor.revenue, .money, "more.money")
                    }
                    group("Workshop") {
                        row("Printers", printerStatus, "printer", ChartColor.profit, .printers, "more.printers")
                        line
                        row("AI Studio", "Ask about your business", "sparkles", ChartColor.profit, .assistant, "more.assistant")
                    }
                    group("App") {
                        row("Settings", "Rates, tax, reminders and units", "gearshape", ChartColor.costs, .settings, "more.settings")
                        line
                        row("Backup and data", backupStatus, "externaldrive", ChartColor.costs, .backup, "more.backup")
                    }
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("More")
    }

    private var profile: some View {
        NavigationLink(value: SettingsPage.business) {
            CardView {
                HStack(spacing: Spacing.m) {
                    logo
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name.isEmpty ? "Set up your business" : name)
                            .font(.title3.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                        Text(name.isEmpty ? "Name, logo and currency" : "Edit business details")
                            .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Spacing.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("more.business")
    }

    @ViewBuilder
    private var logo: some View {
        if let data = allSettings.first?.logo, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit().padding(6)
                .frame(width: 52, height: 52).background(.white, in: .rect(cornerRadius: Radius.control)).accessibilityHidden(true)
        } else {
            Image(systemName: "building.2.fill")
                .font(.title2).foregroundStyle(accent.onFill)
                .frame(width: 52, height: 52).background(accent.fill, in: .rect(cornerRadius: Radius.control)).accessibilityHidden(true)
        }
    }

    private var name: String { allSettings.first?.businessName ?? "" }

    private var quotesStatus: String {
        let waiting = quotes.filter { $0.displayStatus() == .sent }.count
        let unpaid = quotes.filter { $0.status == .accepted && $0.balanceMinor > 0 }.count
        let parts = [waiting > 0 ? "\(waiting) waiting for an answer" : "", unpaid > 0 ? "\(unpaid) to be paid" : ""].filter { !$0.isEmpty }
        return parts.isEmpty ? (quotes.isEmpty ? "None yet" : "Nothing waiting") : parts.joined(separator: ", ")
    }

    private var paidStatus: String {
        let month = revenue.filter { Calendar.current.isDate($0.receivedAt, equalTo: .now, toGranularity: .month) && $0.currencyCode == business.currencyCode }
        return "\(DisplayFormat.money(minor: month.reduce(0) { $0 + $1.amountBeforeTaxMinor }, currencyCode: business.currencyCode)) received this month"
    }

    private var printerStatus: String {
        let due = printers.filter { $0.upcomingMaintenance().contains { $0.status != .scheduled } }.count
        if printers.isEmpty { return "None yet" }
        return due > 0 ? "\(due) \(due == 1 ? "needs" : "need") maintenance soon" : "\(printers.count) ready"
    }

    private var backupStatus: String {
        launch.library.isDemo ? "Showing sample data" : launch.lastBackup.map { "Last backup \(DisplayFormat.date($0))" } ?? "Not backed up yet"
    }

    private var line: some View { Divider().overlay(Palette.border).padding(.leading, 48) }

    private func group<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textSecondary)
                .padding(.leading, Spacing.xs).accessibilityAddTraits(.isHeader)
            VStack(spacing: Spacing.xs, content: rows)
                .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
                .cardBackground()
        }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ color: Color, _ destination: MoreDestination, _ identifier: String) -> some View {
        NavigationLink(value: destination) {
            RowLabel(title: title, detail: detail) { IconTile(symbol: symbol, color: color) }.frame(minHeight: 56)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(identifier)
    }
}
