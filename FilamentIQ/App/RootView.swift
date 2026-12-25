import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case dashboard, calculator, inventory, projects, more
}

enum MoreDestination: Hashable {
    case quotes, customers, money, printers, assistant, backup, settings, sideload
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
    // Kept here, so a conversation is still there after visiting another tab.
    @State private var conversation = AIConversation()
    @Query private var allSettings: [BusinessSettings]

    var body: some View {
        let accent = (allSettings.first?.accent ?? .violet).colors
        TabView(selection: $router.selectedTab) {
            Tab("Dashboard", systemImage: "square.grid.2x2", value: AppTab.dashboard) {
                NavigationStack { DashboardView().recordDestinations() }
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
        .environment(conversation)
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
            .navigationDestination(for: SettingsPage.self) { SettingsPageView(page: $0) }
            .navigationDestination(for: MoreDestination.self) { destination in
                switch destination {
                case .quotes: QuotesView()
                case .customers: CustomersView()
                case .money: MoneyView()
                case .assistant: AIStudioView()
                case .backup: BackupView()
                case .printers: PrintersView()
                case .settings: SettingsView()
                case .sideload: SideloadView()
                }
            }
    }
}
