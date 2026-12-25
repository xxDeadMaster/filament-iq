import ActivityKit
import FilamentIQCore
import Foundation

/// The latest news from one printer, or from a timer the user started for it.
struct LivePrinter: Equatable {
    var status = PrinterStatus()
    /// When the print should be done. Counted from the moment of the last answer.
    var ends: Date?
    var started: Date?
    var updated = Date.now
    var problem: String?
    var isTimer = false

    /// How far along, for a bar. A timer knows only its start and end.
    func progress(now: Date) -> Double? {
        if let known = status.progress { return known }
        guard let started, let ends, ends > started else { return nil }
        return min(max(now.timeIntervalSince(started) / ends.timeIntervalSince(started), 0), 1)
    }
}

/// Listens to the connected printers while the app is open.
@MainActor
@Observable
final class PrinterMonitor {
    struct Timer: Codable, Equatable {
        var title: String
        var start: Date
        var end: Date
    }

    private(set) var live: [UUID: LivePrinter] = [:]
    private(set) var connections: [UUID: PrinterConnection] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var names: [UUID: String] = [:]
    private static let timersKey = "printers.timers"

    // MARK: Listening

    /// Starts with the printers that are in use now, and forgets the others.
    func start(_ printers: [(id: UUID, name: String)]) {
        names = Dictionary(printers.map { ($0.id, $0.name) }) { first, _ in first }
        for id in Array(connections.keys) where names[id] == nil { stop(id) }
        for (id, _) in printers where tasks[id] == nil {
            if let connection = ConnectionStore.load(id) { listen(id, connection) }
        }
        for (id, timer) in timers where names[id] != nil && connections[id] == nil { show(timer, for: id) }
        adoptActivities()
    }

    /// Nothing is sent while the app is in the background.
    func pause() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
    }

    private func stop(_ id: UUID) {
        tasks[id]?.cancel()
        tasks[id] = nil
        connections[id] = nil
        live[id] = nil
    }

    private func listen(_ id: UUID, _ connection: PrinterConnection) {
        connections[id] = connection
        tasks[id]?.cancel()
        tasks[id] = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await PrinterLink(connection: connection).watch { [weak self] in self?.update(id, $0) }
                } catch is CancellationError {
                    return
                } catch {
                    if Task.isCancelled { return }
                    self?.fail(id, error.localizedDescription)
                }
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    func update(_ id: UUID, _ status: PrinterStatus, now: Date = .now) {
        guard connections[id] != nil else { return }
        var next = LivePrinter(status: status, updated: now)
        if status.isActive {
            recorded.remove(id)
            let guess = status.secondsLeft.map { now.addingTimeInterval(TimeInterval($0)) }
            // Small differences between answers would make the clock jump.
            if let old = live[id]?.ends, let guess, abs(old.timeIntervalSince(guess)) < 45, live[id]?.status.state == status.state { next.ends = old } else { next.ends = guess }
            let printed = status.secondsPrinted.map { now.addingTimeInterval(TimeInterval(-$0)) }
            next.started = live[id]?.status.isActive == true ? live[id]?.started ?? printed ?? now : printed ?? now
        } else {
            next.started = live[id]?.started
        }
        live[id] = next
        announce(id)
    }

    private func fail(_ id: UUID, _ problem: String) {
        // The last known print stays visible, because its end time is still a good guess.
        live[id, default: LivePrinter()].problem = problem
    }

    /// Prints that are already in a project, so they are not offered twice.
    private(set) var recorded: Set<UUID> = []

    func markRecorded(_ id: UUID) {
        if live[id]?.isTimer == true { cancelTimer(id) } else { recorded.insert(id) }
    }

    // MARK: Connecting

    /// Checks the connection first, then keeps it.
    func connect(_ connection: PrinterConnection, to id: UUID, name: String, status: PrinterStatus) throws {
        try ConnectionStore.save(connection, for: id)
        cancelTimer(id)
        names[id] = name
        listen(id, connection)
        update(id, status)
    }

    func disconnect(_ id: UUID) {
        stop(id)
        ConnectionStore.remove(id)
        NotificationService.shared.cancelPrint(id)
        endActivity(id)
    }

    // MARK: Timers for printers without a connection

    private var timers: [UUID: Timer] {
        get {
            let saved = UserDefaults.standard.data(forKey: Self.timersKey).flatMap { try? JSONDecoder().decode([String: Timer].self, from: $0) } ?? [:]
            return Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
        }
        set {
            let plain = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.uuidString, $0.value) })
            UserDefaults.standard.set(try? JSONEncoder().encode(plain), forKey: Self.timersKey)
        }
    }

    func startTimer(_ id: UUID, name: String, title: String, seconds: Int, now: Date = .now) {
        names[id] = name
        let timer = Timer(title: title, start: now, end: now.addingTimeInterval(TimeInterval(seconds)))
        timers[id] = timer
        show(timer, for: id)
        announce(id)
    }

    func cancelTimer(_ id: UUID) {
        guard timers[id] != nil else { return }
        timers[id] = nil
        live[id] = nil
        NotificationService.shared.cancelPrint(id)
        endActivity(id)
    }

    private func show(_ timer: Timer, for id: UUID) {
        var status = PrinterStatus(state: timer.end > .now ? .printing : .finished)
        status.fileName = timer.title
        status.secondsPrinted = Int(timer.end.timeIntervalSince(timer.start))
        live[id] = LivePrinter(status: status, ends: timer.end, started: timer.start, isTimer: true)
    }

    // MARK: Notifications and the Lock Screen

    @ObservationIgnored private var announced: [UUID: Date] = [:]
    @ObservationIgnored private var settled: Set<UUID> = []
    /// The system's name for each activity, and what it shows now.
    @ObservationIgnored private var activities: [UUID: (name: String, content: PrintActivityAttributes.ContentState)] = [:]

    private func announce(_ id: UUID) {
        guard let printer = live[id] else { return }
        let title = printer.status.title.isEmpty ? "Print" : printer.status.title
        guard printer.status.isActive, let end = printer.ends, end > .now else {
            // Also once after the app was closed, because the print may have ended early meanwhile.
            if announced.removeValue(forKey: id) != nil || settled.insert(id).inserted { NotificationService.shared.cancelPrint(id) }
            endActivity(id)
            return
        }
        let content = PrintActivityAttributes.ContentState(title: title, start: printer.started ?? .now, end: end, isPaused: printer.status.state == .paused)
        if let running = activities[id] {
            if running.content != content {
                activities[id]?.content = content
                Task { await Self.change(running.name, to: content) }
            }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // Without the widget, for example when a sideloading app removed it, this fails and only the notification stays.
            let started = try? Activity.request(
                attributes: PrintActivityAttributes(printer: names[id] ?? "Printer"), content: ActivityContent(state: content, staleDate: end.addingTimeInterval(600))
            )
            activities[id] = started.map { ($0.id, content) }
        }
        guard announced[id].map({ abs($0.timeIntervalSince(end)) > 60 }) ?? true else { return }
        announced[id] = end
        let name = names[id] ?? "Your printer"
        Task { await NotificationService.shared.schedulePrint(id, printer: name, title: title, end: end) }
    }

    private func endActivity(_ id: UUID) {
        guard let activity = activities.removeValue(forKey: id) else { return }
        Task { await Self.change(activity.name, to: nil) }
    }

    /// Finds the activity again by name, because it may not be handed from one task to another. Nil ends it.
    private nonisolated static func change(_ name: String, to content: PrintActivityAttributes.ContentState?) async {
        for activity in Activity<PrintActivityAttributes>.activities where activity.id == name {
            if let content {
                await activity.update(ActivityContent(state: content, staleDate: content.end.addingTimeInterval(600)))
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Activities outlive the app, so old ones are taken over or removed when it starts.
    private func adoptActivities() {
        guard activities.isEmpty else { return }
        for activity in Activity<PrintActivityAttributes>.activities {
            if let id = names.first(where: { $0.value == activity.attributes.printer })?.key, live[id]?.status.isActive ?? (connections[id] != nil) {
                activities[id] = (activity.id, activity.content.state)
            } else {
                let name = activity.id
                Task { await Self.change(name, to: nil) }
            }
        }
    }
}
