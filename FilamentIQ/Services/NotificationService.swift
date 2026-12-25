import Foundation
import SwiftData
import UserNotifications

struct Reminder: Equatable {
    let id: String
    let title: String
    let body: String
    let date: Date
}

/// Decides which reminders should exist. It has no side effects, so it can be tested.
@MainActor
enum ReminderPlanner {
    /// A warning about the current state, such as low stock. The key names exactly what is
    /// wrong, so the same situation is mentioned once and not every morning.
    struct Notice: Codable, Equatable {
        var key: String
        var date: Date
    }

    static let hour = 9

    static func plan(
        settings: BusinessSettings, materials: [Material], printers: [Printer], quotes: [Quote],
        lastNotices: [String: Notice], sideloadEnds: Date? = nil, now: Date = .now, calendar: Calendar = .current
    ) -> (reminders: [Reminder], notices: [String: Notice]) {
        var reminders: [Reminder] = []
        var notices: [String: Notice] = [:]
        func morning(of date: Date) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? date
        }
        let nextMorning = morning(of: now) > now
            ? morning(of: now) : morning(of: calendar.date(byAdding: .day, value: 1, to: now) ?? now)

        func addNotice(_ kind: String, key: String, title: String, body: String) {
            guard !key.isEmpty else { return }
            let known = lastNotices[kind].flatMap { $0.key == key ? $0 : nil }
            let date = known?.date ?? nextMorning
            notices[kind] = Notice(key: key, date: date)
            if date > now { reminders.append(Reminder(id: "notice.\(kind)", title: title, body: body, date: date)) }
        }

        if let end = sideloadEnds {
            for (id, before, text) in [("day", 24.0, "tomorrow"), ("hours", 3.0, "in 3 hours")] {
                let date = end.addingTimeInterval(-before * 3_600)
                guard date > now else { continue }
                reminders.append(Reminder(
                    id: "sideload.\(id)", title: "Sideload Filament IQ again",
                    body: "The app stops opening \(text). Refresh it, but do not delete it, so you keep your records.", date: date
                ))
            }
        }
        if settings.notifyLowStock {
            let low = materials.filter { !$0.isArchived && $0.isLowOnStock }.sorted { $0.displayName < $1.displayName }
            addNotice(
                "stock", key: low.map(\.id.uuidString).sorted().joined(separator: ","), title: "Low on material",
                body: low.count == 1 ? "\(low[0].displayName), \(low[0].colorName) is running low."
                    : "\(low.count) materials are running low, including \(low.first?.displayName ?? "")."
            )
        }
        if settings.notifyMaintenance {
            var byHours: [(printer: Printer, title: String, id: UUID)] = []
            for printer in printers where !printer.isArchived {
                for item in printer.upcomingMaintenance(now: now) {
                    if let due = item.record.nextDueDate, morning(of: due) > now {
                        reminders.append(Reminder(
                            id: "maintenance.\(item.record.id)", title: "Maintenance due today",
                            body: "\(printer.name): \(item.record.title)", date: morning(of: due)
                        ))
                    }
                    if let hours = item.record.nextDueHoursMicros, hours <= printer.totalHoursMicros {
                        byHours.append((printer, item.record.title, item.record.id))
                    }
                }
            }
            addNotice(
                "hours", key: byHours.map(\.id.uuidString).sorted().joined(separator: ","), title: "Maintenance due",
                body: byHours.first.map { "\($0.printer.name): \($0.title)" + (byHours.count > 1 ? ", and \(byHours.count - 1) more." : "") } ?? ""
            )
        }
        if settings.notifyQuoteExpiry {
            for quote in quotes where quote.displayStatus(now: now) == .sent {
                guard let end = quote.expirationDate else { continue }
                let date = morning(of: end)
                guard date > now else { continue }
                let who = quote.customer.map { " for \($0.name)" } ?? ""
                reminders.append(Reminder(
                    id: "quote.\(quote.id)", title: "Quote ends today",
                    body: "Quote \(quote.number)\(who) has not been answered.", date: date
                ))
            }
        }
        // iOS keeps at most 64 waiting reminders for an app, so keep the soonest.
        return (Array(reminders.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(60)), notices)
    }
}

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    private static let noticesKey = "reminders.notices"
    private var center: UNUserNotificationCenter { .current() }

    func start() { center.delegate = self }

    /// Asks once. Later calls return the user's earlier answer.
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces every waiting reminder with what the records say now.
    /// Sample printers and quotes must not send reminders, but the sideload date is always real.
    func sync(_ context: ModelContext, isDemo: Bool = false) async {
        do {
            let settings = try SettingsService(context: context).current()
            let saved = UserDefaults.standard.data(forKey: Self.noticesKey)
                .flatMap { try? JSONDecoder().decode([String: ReminderPlanner.Notice].self, from: $0) } ?? [:]
            let plan = ReminderPlanner.plan(
                settings: settings, materials: isDemo ? [] : try context.fetch(FetchDescriptor<Material>()),
                printers: isDemo ? [] : try context.fetch(FetchDescriptor<Printer>()),
                quotes: isDemo ? [] : try context.fetch(FetchDescriptor<Quote>()),
                lastNotices: saved, sideloadEnds: Self.sideloadEnds
            )
            // Reminders about running prints are planned elsewhere and stay.
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { !$0.hasPrefix("print.") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            if !isDemo { UserDefaults.standard.set(try JSONEncoder().encode(plan.notices), forKey: Self.noticesKey) }
            for reminder in plan.reminders {
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
            }
        } catch {
            // Reminders are a convenience. They are planned again the next time the app opens.
        }
    }

    /// Says when a print should be done. The time is planned on the iPhone, so it also works while the app is closed.
    func schedulePrint(_ id: UUID, printer: String, title: String, end: Date) async {
        guard end.timeIntervalSinceNow > 5, await requestPermission() else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(printer) should be done"
        content.body = title
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "print.\(id.uuidString)", content: content, trigger: trigger))
    }

    func cancelPrint(_ id: UUID) { center.removePendingNotificationRequests(withIdentifiers: ["print.\(id.uuidString)"]) }

    private static var sideloadEnds: Date? {
        UserDefaults.standard.bool(forKey: SideloadClock.reminderKey) ? SideloadClock.current()?.ends : nil
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
