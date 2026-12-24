import Foundation

/// Knows which database folder is in use.
///
/// Restoring and sample data never write into the current database. They fill a new
/// folder and then switch to it, so the records that were there stay untouched.
struct StoreLibrary {
    struct State: Codable, Equatable {
        /// The folder used since the first version of the app.
        var active = "Database"
        /// What was active before the last restore, kept so it can be undone.
        var previous: String?
        var isDemo = false
    }

    static let demoFolder = "SampleDatabase"
    private static let storeName = "FilamentIQ.store"

    let root: URL

    private var stateFile: URL { root.appending(path: "stores.json") }

    /// A missing file means the app has only ever had its first database.
    /// A damaged one is an error, because guessing could show the wrong records.
    func state() throws -> State {
        guard FileManager.default.fileExists(atPath: stateFile.path) else { return State() }
        return try JSONDecoder().decode(State.self, from: Data(contentsOf: stateFile))
    }

    private func write(_ state: State) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: stateFile, options: .atomic)
    }

    func storeURL(inFolder folder: String) -> URL {
        root.appending(path: folder, directoryHint: .isDirectory).appending(path: Self.storeName)
    }

    func activeStoreURL() throws -> URL {
        let state = try state()
        return storeURL(inFolder: state.isDemo ? Self.demoFolder : state.active)
    }

    // MARK: Restoring

    static func newFolderName() -> String { "Database-\(UUID().uuidString)" }

    /// Switches to a folder that is already filled and checked.
    func activate(_ folder: String) throws {
        var state = try state()
        let old = state.active
        let unneeded = state.previous
        state.active = folder
        state.previous = old
        state.isDemo = false
        try write(state)
        // Only one earlier copy is kept. Failing to tidy up must not fail the restore.
        if let unneeded, unneeded != folder, unneeded != old { removeFolder(unneeded) }
    }

    /// Swaps back to the records from before the last restore. Can be repeated to swap again.
    func swapWithPrevious() throws {
        var state = try state()
        guard let previous = state.previous else { return }
        state.previous = state.active
        state.active = previous
        try write(state)
    }

    // MARK: Sample data

    func setDemo(_ isDemo: Bool) throws {
        var state = try state()
        state.isDemo = isDemo
        try write(state)
        if !isDemo { removeFolder(Self.demoFolder) }
    }

    func removeFolder(_ folder: String) {
        try? FileManager.default.removeItem(at: root.appending(path: folder, directoryHint: .isDirectory))
    }
}
