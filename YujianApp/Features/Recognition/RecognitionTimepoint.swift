import Foundation

/// A wall-clock timestamp paired with a monotonic uptime sample for reliable durations.
struct RecognitionTimepoint: Sendable {
    let wallClock: Date
    let uptimeSeconds: TimeInterval

    static var now: Self {
        Self(
            wallClock: Date(),
            uptimeSeconds: ProcessInfo.processInfo.systemUptime
        )
    }

    func durationMilliseconds(until end: Self) -> Double {
        max(0, (end.uptimeSeconds - uptimeSeconds) * 1_000)
    }
}
