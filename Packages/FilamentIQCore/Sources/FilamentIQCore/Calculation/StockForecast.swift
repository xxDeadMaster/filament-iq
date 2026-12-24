/// Works out how long stock lasts at the pace it has really been used.
public enum StockForecast {
    public struct Use: Equatable, Sendable {
        public let daysAgo: Int
        public let micros: Int

        public init(daysAgo: Int, micros: Int) {
            self.daysAgo = daysAgo
            self.micros = micros
        }
    }

    /// How far back to look. Older habits say little about next week.
    public static let windowDays = 60

    /// Whole days until the stock is gone, or nil when there is too little history to tell.
    /// It needs use on two different days, spread over at least a week.
    public static func daysLeft(remainingMicros: Int, uses: [Use]) -> Int? {
        let recent = uses.filter { (0...windowDays).contains($0.daysAgo) && $0.micros > 0 }
        guard remainingMicros > 0, let first = recent.map(\.daysAgo).max(), first >= 7,
              Set(recent.map(\.daysAgo)).count >= 2 else { return nil }
        let used = recent.reduce(0) { $0 + $1.micros }
        // Multiplied first so that small daily amounts are not rounded away.
        let (scaled, overflow) = remainingMicros.multipliedReportingOverflow(by: first)
        guard !overflow, used > 0 else { return nil }
        return scaled / used
    }

    /// What a job still needs for the pieces it has not made yet, rounded up.
    public static func stillNeeded(plannedMicros: Int, plannedPieces: Int, donePieces: Int) -> Int {
        guard plannedPieces > 0, plannedMicros > 0 else { return max(plannedMicros, 0) }
        let left = max(plannedPieces - max(donePieces, 0), 0)
        let (scaled, overflow) = plannedMicros.multipliedReportingOverflow(by: left)
        guard !overflow else { return plannedMicros }
        return (scaled + plannedPieces - 1) / plannedPieces
    }
}
