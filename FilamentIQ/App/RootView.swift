import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case dashboard, calculator, inventory, projects, more
}

enum MoreDestination: Hashable {
    case quotes, customers, money, analytics, printers, assistant, backup, settings
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .dashboard
    var inventoryPath = NavigationPath()
    var projectsPath = NavigationPath()
    var morePath = NavigationPath()

    func open(_ destination: MoreDestination) {
        morePath = NavigationPath([destination])
        selectedTab = .more
    }

    func open(_ material: Material) {
        inventoryPath = NavigationPath([material])
        selectedTab = .inventory
    }

    func open(_ project: Project) {
        projectsPath = NavigationPath([project])
        selectedTab = .projects
    }

    func open(_ quote: Quote) {
        var path = NavigationPath([MoreDestination.quotes])
        path.append(quote)
        morePath = path
        selectedTab = .more
    }

    func open(_ printer: Printer) {
        var path = NavigationPath([MoreDestination.printers])
        path.append(printer)
        morePath = path
        selectedTab = .more
    }
}

struct RootView: View {
    @State private var router = AppRouter()
    @Query private var allSettings: [BusinessSettings]

    var body: some View {
        let accent = (allSettings.first?.accent ?? .violet).colors
        TabView(selection: $router.selectedTab) {
            Tab("Dashboard", systemImage: "square.grid.2x2", value: AppTab.dashboard) {
                NavigationStack { DashboardView() }
            }
            Tab("Calculator", systemImage: "function", value: AppTab.calculator) {
                NavigationStack { CalculatorView() }
            }
            Tab("Inventory", systemImage: "shippingbox", value: AppTab.inventory) {
                NavigationStack(path: $router.inventoryPath) { InventoryView().recordDestinations() }
            }
            Tab("Projects", systemImage: "square.stack.3d.up", value: AppTab.projects) {
                NavigationStack(path: $router.projectsPath) { ProjectsView().recordDestinations() }
            }
            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                NavigationStack(path: $router.morePath) { MoreView().recordDestinations() }
            }
        }
        .tint(accent.foreground)
        .environment(\.accent, accent)
        .environment(\.business, BusinessContext(allSettings.first))
        .environment(router)
    }
}

extension View {
    /// Lets every tab open every kind of record, so links work the same everywhere.
    func recordDestinations() -> some View {
        navigationDestination(for: Material.self) { MaterialDetailView(material: $0) }
            .navigationDestination(for: Printer.self) { PrinterDetailView(printer: $0) }
            .navigationDestination(for: Customer.self) { CustomerDetailView(customer: $0) }
            .navigationDestination(for: Project.self) { ProjectDetailView(project: $0) }
            .navigationDestination(for: PrintJob.self) { JobDetailView(job: $0) }
            .navigationDestination(for: Quote.self) { QuoteDetailView(quote: $0) }
            .navigationDestination(for: Expense.self) { ExpenseDetailView(expense: $0) }
    }
}

struct MoreView: View {
    @Environment(\.accent) private var accent

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    row("Quotes", "Prices for customers, as PDFs", "doc.text", .quotes)
                        .accessibilityIdentifier("more.quotes")
                    row("Customers", "Contact details and history", "person.2", .customers)
                        .accessibilityIdentifier("more.customers")
                    row("Payments and expenses", "Money in and money out", "banknote", .money)
                        .accessibilityIdentifier("more.money")
                    row("Analytics", "Revenue, costs and profit over time", "chart.bar", .analytics)
                        .accessibilityIdentifier("more.analytics")
                    row("Printers", "Hours, running cost and maintenance", "printer", .printers)
                        .accessibilityIdentifier("more.printers")
                    row("AI Studio", "Ask about your business", "sparkles", .assistant)
                        .accessibilityIdentifier("more.assistant")
                    row("Backup and data", "Back up, restore and export", "externaldrive", .backup)
                        .accessibilityIdentifier("more.backup")
                    row("Settings", "Business details, currency and default rates", "gearshape", .settings)
                        .accessibilityIdentifier("more.settings")
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("More")
        .navigationDestination(for: MoreDestination.self) { destination in
            switch destination {
            case .quotes: QuotesView()
            case .customers: CustomersView()
            case .money: MoneyView()
            case .analytics: AnalyticsView()
            case .assistant: AIStudioView()
            case .backup: BackupView()
            case .printers: PrintersView()
            case .settings: SettingsView()
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ destination: MoreDestination) -> some View {
        NavigationLink(value: destination) {
            CardView {
                HStack(spacing: Spacing.m) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(accent.foreground)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text(title).font(.headline).foregroundStyle(Palette.textPrimary)
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Palette.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: Spacing.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
