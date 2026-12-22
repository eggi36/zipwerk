// ProgressClock.swift -- the running time of an operation without its pauses.
//
// 7zFM's progress timer returns while the operation is paused, and OnPauseButton books the time so
// far and starts again from there (ProgressDialog2.cpp:936-943, :1131-1141), so the elapsed time,
// the speed and the remaining time leave a pause out.
//
// Foundation only: the unit tests compile it. Not thread-safe; `ProgressSync` holds its lock.

import Foundation

struct ProgressClock {

    /// Seconds from a fixed point. Monotonic, so a change of the system clock moves nothing.
    private let now: () -> TimeInterval
    /// The time of the stretches that ended with a pause.
    private var booked: TimeInterval = 0
    /// When the running stretch began; nil while paused.
    private var startedAt: TimeInterval?

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
        startedAt = now()
    }

    var elapsed: TimeInterval { booked + (startedAt.map { now() - $0 } ?? 0) }

    /// Starts from zero again; a paused clock stays paused.
    mutating func restart() {
        booked = 0
        if startedAt != nil { startedAt = now() }
    }

    mutating func setPaused(_ paused: Bool) {
        if paused {
            booked = elapsed
            startedAt = nil
        } else if startedAt == nil {
            startedAt = now()
        }
    }
}
