import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case dashboard, calculator, ai, projects, more
}

enum MoreDestination: Hashable {
    case quotes, customers, money, printers, assistant, backup, settings, sideload
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .dashboard
    var aiPath = NavigationPath()
    /// A spool whose printed label was scanned with the iPhone's own camera.
    var scannedSpool: MaterialPurchase?
    var projectsPath = NavigationPath()
    var morePath = NavigationPath()

    func open(_ destination: MoreDestination) {
        morePath = NavigationPath([destination])
        selectedTab = .more
    }

    func open(_ material: Material) {
        aiPath = NavigationPath([material])
        selectedTab = .ai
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
    @Environment(\.modelContext) private var context
    @State private var problem: String?
    @Query private var allSettings: [BusinessSettings]
    @Query(filter: #Predicate<Printer> { !$0.isArchived }) private var printers: [Printer]
    @State private var monitor = PrinterMonitor()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let accent = (allSettings.first?.accent ?? .violet).colors
        TabView(selection: $router.selectedTab) {
            Tab("Dashboard", systemImage: "square.grid.2x2", value: AppTab.dashboard) {
                NavigationStack { DashboardView().recordDestinations() }
            }
            Tab("Calculator", systemImage: "function", value: AppTab.calculator) {
                NavigationStack { CalculatorView() }
            }
            Tab("AI", systemImage: "sparkles", value: AppTab.ai) {
                NavigationStack(path: $router.aiPath) { AITabView().recordDestinations() }
            }
            Tab("Projects", systemImage: "square.stack.3d.up", value: AppTab.projects) {
                NavigationStack(path: $router.projectsPath) { ProjectsView().recordDestinations() }
            }
            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                NavigationStack(path: $router.morePath) { MoreView().recordDestinations() }
            }
        }
        .tint(accent.foreground)
        .sheet(item: $router.scannedSpool) { SpoolSheet(purchase: $0) }
        .onOpenURL { url in
            guard let id = SpoolLink.id(in: url.absoluteString) else { return }
            let found = try? ScanService.spool(id, context)
            router.scannedSpool = found
            if found == nil { problem = "This label belongs to a spool that is not in your stock." }
        }
        .failureAlert("Spool not found", message: $problem)
        .environment(\.accent, accent)
        .environment(\.business, BusinessContext(allSettings.first))
        .environment(router)
        .environment(conversation)
        .environment(monitor)
        .onChange(of: phase, initial: true) { listen() }
        .onChange(of: printers.map(\.id)) { listen() }
        .onDisappear { monitor.pause() }
    }
}

extension RootView {
    /// Printers are asked only while the app is open.
    private func listen() {
        switch phase {
        case .active: monitor.start(printers.map { ($0.id, $0.name) })
        case .background: monitor.pause()
        default: break
        }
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
