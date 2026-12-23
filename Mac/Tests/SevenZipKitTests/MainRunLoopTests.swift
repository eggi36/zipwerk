// MainRunLoopTests.swift -- a dialog opened through `MainRunLoop` leaves the main queue working
// (docs/architecture.md, Threading). The dialog is stood in for by a nested run loop.

import XCTest

final class MainRunLoopTests: XCTestCase {

    /// Spins the main run loop, as a modal session does, until `condition` holds.
    private func spin(timeout: TimeInterval = 10, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return false }
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return true
    }

    /// While the body waits, both a block sent to the main queue and a worker waiting for one get through.
    func testTheMainQueueIsServedWhileTheBodyWaits() {
        var served = false, finished = false
        let answered = DispatchSemaphore(value: 0)
        MainRunLoop.perform {
            DispatchQueue.main.async { served = true }
            DispatchQueue.global().async {
                DispatchQueue.main.sync {}
                answered.signal()
            }
            XCTAssertTrue(self.spin { served && answered.wait(timeout: .now()) == .success })
            finished = true
        }
        XCTAssertFalse(finished, "perform returns before the body runs")
        XCTAssertTrue(spin(timeout: 20) { finished })
    }

    func testPerformAndWaitGivesTheAnswerToAWorker() {
        var answer: Int?
        let done = expectation(description: "worker")
        DispatchQueue.global().async {
            let value = MainRunLoop.performAndWait { Thread.isMainThread ? 7 : 0 }
            DispatchQueue.main.async { answer = value; done.fulfill() }
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(answer, 7)
    }

    func testPerformAndWaitRunsDirectlyOnTheMainThread() {
        XCTAssertEqual(MainRunLoop.performAndWait { 3 }, 3)
    }

    /// A nil answer (a cancelled dialog) is an answer, not a missing one.
    func testPerformAndWaitPassesNilThrough() {
        let done = expectation(description: "worker")
        var wasNil = false
        DispatchQueue.global().async {
            let value: String? = MainRunLoop.performAndWait { nil }
            DispatchQueue.main.async { wasNil = value == nil; done.fulfill() }
        }
        wait(for: [done], timeout: 10)
        XCTAssertTrue(wasNil)
    }
}
