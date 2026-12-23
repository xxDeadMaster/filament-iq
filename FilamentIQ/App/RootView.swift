import SwiftData
import SwiftUI

/// The tabs that exist today. Calculator, Inventory and Projects join this list
/// in the phase that builds them, so no tab ever leads to an unfinished screen.
enum AppTab: Hashable {
    case dashboard
    case more
}

enum MoreDestination: Hashable {
    case settings
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .dashboard
    var morePath: [MoreDestination] = []

    func openSettings() {
        morePath = [.settings]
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
            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                NavigationStack(path: $router.morePath) { MoreView() }
            }
        }
        .tint(accent.foreground)
        .environment(\.accent, accent)
        .environment(router)
    }
}

struct MoreView: View {
    @Environment(\.accent) private var accent

    var body: some View {
        ScreenBackground {
            ScrollView {
                CardView {
                    NavigationLink(value: MoreDestination.settings) {
                        HStack(spacing: Spacing.m) {
                            Image(systemName: "gearshape")
                                .font(.title3)
                                .foregroundStyle(accent.foreground)
                                .frame(width: 32)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text("Settings")
                                    .font(.headline)
                                    .foregroundStyle(Palette.textPrimary)
                                Text("Business details, currency and default rates")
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
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("more.settings")
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("More")
        .navigationDestination(for: MoreDestination.self) { destination in
            switch destination {
            case .settings: SettingsView()
            }
        }
    }
}
