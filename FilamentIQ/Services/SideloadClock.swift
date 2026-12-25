import Foundation

/// When this copy of the app stops opening. A sideloaded app carries a signing file with an end
/// date: 7 days with a free Apple ID, a year with a paid one.
struct SideloadClock: Equatable {
    let signedAt: Date
    let signedUntil: Date
    /// When the user last said they refreshed it. AltStore and SideStore can refresh without
    /// changing the file inside the app, so the app cannot notice that by itself.
    var refreshedAt: Date?

    private var length: TimeInterval { signedUntil.timeIntervalSince(signedAt) }

    var ends: Date {
        guard let refreshedAt, refreshedAt > signedAt else { return signedUntil }
        return max(signedUntil, refreshedAt.addingTimeInterval(length))
    }

    /// The app still opens, so it must have been refreshed since.
    func isOutdated(now: Date = .now) -> Bool { ends <= now }

    func isEndingSoon(now: Date = .now) -> Bool { !isOutdated(now: now) && ends.timeIntervalSince(now) <= 2 * 86_400 }

    /// From 1, just signed, down to 0.
    func share(now: Date = .now) -> Double {
        let start = max(signedAt, refreshedAt ?? signedAt)
        let whole = ends.timeIntervalSince(start)
        return whole > 0 ? min(max(ends.timeIntervalSince(now) / whole, 0), 1) : 0
    }

    func parts(now: Date = .now) -> (days: Int, hours: Int, minutes: Int) {
        let minutes = max(0, Int(ends.timeIntervalSince(now) / 60))
        return (minutes / 1_440, minutes / 60 % 24, minutes % 60)
    }

    /// The two largest units, such as "6 days 4 hours".
    func timeLeft(now: Date = .now) -> String {
        func unit(_ count: Int, _ name: String) -> String { "\(count) \(name)\(count == 1 ? "" : "s")" }
        let left = parts(now: now)
        if left.days > 0 { return unit(left.days, "day") + (left.hours > 0 ? " " + unit(left.hours, "hour") : "") }
        return left.hours > 0 ? unit(left.hours, "hour") + " " + unit(left.minutes, "minute") : unit(left.minutes, "minute")
    }

    // MARK: - Reading

    static let refreshedKey = "sideload.refreshedAt"
    static let reminderKey = "sideload.reminder"

    /// Nothing when the app was not sideloaded, for example in the simulator.
    /// Screens pass the value they watch, so they change the moment it does.
    static func current(refreshed: Double = UserDefaults.standard.double(forKey: refreshedKey)) -> SideloadClock? {
        let refreshedAt = refreshed > 0 ? Date(timeIntervalSince1970: refreshed) : nil
        #if DEBUG
        // Interface tests have no signing file, so they bring their own.
        if let hours = UserDefaults.standard.string(forKey: "testHoursLeft").flatMap(Double.init) {
            let end = Date.now.addingTimeInterval(hours * 3_600 + 30)
            return SideloadClock(signedAt: end.addingTimeInterval(-7 * 86_400), signedUntil: end, refreshedAt: refreshedAt)
        }
        #endif
        guard let file = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: file) else { return nil }
        return SideloadClock(profile: data, refreshedAt: refreshedAt)
    }

    static func markRefreshed(at date: Date = .now) { UserDefaults.standard.set(date.timeIntervalSince1970, forKey: refreshedKey) }

    init(signedAt: Date, signedUntil: Date, refreshedAt: Date? = nil) {
        self.signedAt = signedAt
        self.signedUntil = signedUntil
        self.refreshedAt = refreshedAt
    }

    /// The signing file is a property list wrapped in a signature.
    init?(profile: Data, refreshedAt: Date? = nil) {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let list = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let signed = list["CreationDate"] as? Date, let until = list["ExpirationDate"] as? Date, until > signed else { return nil }
        self.init(signedAt: signed, signedUntil: until, refreshedAt: refreshedAt)
    }
}
