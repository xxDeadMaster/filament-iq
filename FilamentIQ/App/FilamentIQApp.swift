import SwiftData
import SwiftUI

@main
struct FilamentIQApp: App {
    @State private var launch = AppLaunch()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                switch launch.state {
                case .ready(let container):
                    RootView()
                        .modelContainer(container)
                        // A restored or sample database starts with fresh screens.
                        .id(ObjectIdentifier(container))
                        .environment(launch)
                        .task(id: phase) {
                            // Reminders follow the records each time the app is opened or left.
                            if phase != .inactive { await launch.updateReminders() }
                        }
                case .switching:
                    ScreenBackground { ProgressView("Opening your records").controlSize(.large).tint(Palette.textSecondary) }
                case .failed(let message):
                    DatabaseErrorView(message: message) { launch.open() }
                }
            }
            .failureAlert("That did not work", message: $launch.problem)
            .preferredColorScheme(.dark)
        }
    }
}

/// Opens the database and switches between the user's records, a restored backup and sample
/// data. A failure is shown to the user and never deletes data.
@MainActor
@Observable
final class AppLaunch {
    enum State {
        case ready(ModelContainer)
        case switching
        case failed(String)
    }

    private(set) var state = State.failed("")
    /// Why the last switch did not happen. The records shown are unchanged.
    var problem: String?
    private(set) var library = StoreLibrary.State()
    private(set) var lastBackup: Date?
    private let stores: StoreLibrary
    private static let lastBackupKey = "backup.last"

    init() {
        stores = StoreLibrary(root: Self.root())
        lastBackup = Self.isUITesting ? nil : UserDefaults.standard.object(forKey: Self.lastBackupKey) as? Date
        NotificationService.shared.start()
        open()
    }

    func open() {
        do {
            library = try stores.state()
            let container = try AppDatabase.makeContainer(at: .file(try stores.activeStoreURL()))
            // Changes are saved by services, all together or not at all.
            container.mainContext.autosaveEnabled = false
            _ = try SettingsService(context: container.mainContext).current()
            try MaterialProfileService(context: container.mainContext).addBuiltInTypes()
            state = .ready(container)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func restore(_ data: Data) async { await change { try BackupService.restore(data, library: stores) } }

    func swapWithPrevious() async { await change { try stores.swapWithPrevious() } }

    func startDemo() async {
        await change {
            // Left over from a start that was interrupted.
            stores.removeFolder(StoreLibrary.demoFolder)
            do {
                let container = try AppDatabase.makeContainer(at: .file(stores.storeURL(inFolder: StoreLibrary.demoFolder)))
                container.mainContext.autosaveEnabled = false
                try DemoData.fill(container.mainContext)
                try stores.setDemo(true)
            } catch {
                stores.removeFolder(StoreLibrary.demoFolder)
                throw error
            }
        }
    }

    func endDemo() async { await change { try stores.setDemo(false) } }

    /// Closes every screen before the database under them changes. A screen that is still open
    /// would read records that no longer exist, which stops the app.
    private func change(_ action: () throws -> Void) async {
        guard case .ready(let old) = state else { return }
        state = .switching
        try? await Task.sleep(for: .milliseconds(500))
        do {
            try action()
            open()
        } catch {
            problem = error.localizedDescription
            state = .ready(old)
        }
        // The old database stays in memory until its last screen has finished closing.
        try? await Task.sleep(for: .milliseconds(500))
        withExtendedLifetime(old) {}
    }

    func markBackedUp() {
        lastBackup = .now
        if !Self.isUITesting { UserDefaults.standard.set(lastBackup, forKey: Self.lastBackupKey) }
    }

    func updateReminders() async {
        guard case .ready(let container) = state else { return }
        // Sample printers and quotes must not send reminders.
        if library.isDemo {
            NotificationService.shared.cancelAll()
        } else {
            await NotificationService.shared.sync(container.mainContext)
        }
    }

    private static var isUITesting: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-uiTesting")
        #else
        false
        #endif
    }

    /// Interface tests use a separate folder, so they can never touch real records.
    private static func root() -> URL {
        guard isUITesting else { return .applicationSupportDirectory }
        let root = URL.applicationSupportDirectory.appending(path: "UITest", directoryHint: .isDirectory)
        if ProcessInfo.processInfo.arguments.contains("-resetTestStore") {
            try? FileManager.default.removeItem(at: root)
        }
        return root
    }
}

struct DatabaseErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ScreenBackground {
            EmptyStateView(
                symbol: "externaldrive.badge.exclamationmark",
                title: "Your records could not be opened",
                message: "Nothing has been deleted. Try again, or restart your iPhone if this continues.\n\n\(message)",
                actionTitle: "Try again",
                action: retry
            )
            .padding(Spacing.l)
        }
    }
}
