import SwiftData
import SwiftUI

/// The tabs that exist today. Projects joins this list in the phase
/// that builds it, so no tab ever leads to an unfinished screen.
enum AppTab: Hashable {
    case dashboard, calculator, inventory, more
}

enum MoreDestination: Hashable {
    case printers, settings
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .dashboard
    var inventoryPath = NavigationPath()
    var morePath = NavigationPath()

    func open(_ destination: MoreDestination) {
        morePath = NavigationPath([destination])
        selectedTab = .more
    }

    func open(_ material: Material) {
        inventoryPath = NavigationPath([material])
        selectedTab = .inventory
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
                NavigationStack(path: $router.inventoryPath) { InventoryView() }
            }
            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                NavigationStack(path: $router.morePath) { MoreView() }
            }
        }
        .tint(accent.foreground)
        .environment(\.accent, accent)
        .environment(\.business, BusinessContext(allSettings.first))
        .environment(router)
    }
}

struct MoreView: View {
    @Environment(\.accent) private var accent

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    row("Printers", "Hours, running cost and maintenance", "printer", .printers)
                        .accessibilityIdentifier("more.printers")
                    row("Settings", "Business details, currency and default rates", "gearshape", .settings)
                        .accessibilityIdentifier("more.settings")
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("More")
        .navigationDestination(for: MoreDestination.self) { destination in
            switch destination {
            case .printers: PrintersView()
            case .settings: SettingsView()
            }
        }
        .navigationDestination(for: Printer.self) { PrinterDetailView(printer: $0) }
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
