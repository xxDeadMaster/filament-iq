import SwiftData
import SwiftUI

@main
struct FilamentIQApp: App {
    @State private var launch = AppLaunch()

    var body: some Scene {
        WindowGroup {
            Group {
                switch launch.state {
                case .ready(let container):
                    RootView()
                        .modelContainer(container)
                case .failed(let message):
                    DatabaseErrorView(message: message) { launch.open() }
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

/// Opens the database. A failure is shown to the user and never deletes data.
@MainActor
@Observable
final class AppLaunch {
    enum State {
        case ready(ModelContainer)
        case failed(String)
    }

    private(set) var state: State

    init() {
        state = Self.load()
    }

    func open() {
        state = Self.load()
    }

    private static func load() -> State {
        do {
            let container = try AppDatabase.makeContainer(at: .file(try storeURL()))
            // Changes are saved by services, all together or not at all.
            container.mainContext.autosaveEnabled = false
            _ = try SettingsService(context: container.mainContext).current()
            try MaterialProfileService(context: container.mainContext).addBuiltInTypes()
            return .ready(container)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Interface tests use a separate folder, so they can never touch real records.
    private static func storeURL() throws -> URL {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-uiTesting") {
            let url = AppDatabase.storeURL(folder: "UITestDatabase")
            let folder = url.deletingLastPathComponent()
            if arguments.contains("-resetTestStore"), FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder)
            }
            return url
        }
        #endif
        return AppDatabase.storeURL()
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
