#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import Foundation

/// What the Lock Screen shows about a running print. The app and its widget share this.
public struct PrintActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var title: String
        public var start: Date
        public var end: Date
        public var isPaused: Bool

        public init(title: String, start: Date, end: Date, isPaused: Bool) {
            self.title = title
            self.start = start
            self.end = end
            self.isPaused = isPaused
        }
    }

    public let printer: String

    public init(printer: String) { self.printer = printer }
}
#endif
