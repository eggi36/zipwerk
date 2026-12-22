// ProgressClockTests.swift -- a pause does not count as running time (ProgressClock.swift).

import XCTest

final class ProgressClockTests: XCTestCase {

    func testAPauseIsNotRunningTime() {
        var time: TimeInterval = 1000
        var clock = ProgressClock(now: { time })
        time += 60
        XCTAssertEqual(clock.elapsed, 60)
        clock.setPaused(true)
        time += 600
        XCTAssertEqual(clock.elapsed, 60)
        clock.setPaused(true)                  // Cancel's question pauses a paused operation again
        time += 5
        clock.setPaused(false)
        clock.setPaused(false)
        time += 30
        XCTAssertEqual(clock.elapsed, 90)
    }

    func testRestart() {
        var time: TimeInterval = 0
        var clock = ProgressClock(now: { time })
        time = 10
        clock.restart()
        XCTAssertEqual(clock.elapsed, 0)
        clock.setPaused(true)
        time = 20
        clock.restart()
        time = 30
        XCTAssertEqual(clock.elapsed, 0, "still paused")
        clock.setPaused(false)
        time = 34
        XCTAssertEqual(clock.elapsed, 4)
    }
}
