// OffMain.swift -- the bridge blocks, so the unit tests call it off the main thread, as documented.

import XCTest

/// An `offMain` body that did not end in time. Thrown, so that the one test fails and the rest of
/// the run goes on.
struct OffMainTimeout: Error, CustomStringConvertible {
    let seconds: TimeInterval
    var description: String { "the operation did not end within \(Int(seconds)) s" }
}

private final class OffMainResult<T> { var value: T? }

extension XCTestCase {

    /// Runs `body` on a worker thread and returns what it returned. After a timeout the body is still
    /// running: its late result goes into a box of its own that nobody reads.
    func offMain<T>(timeout: TimeInterval = 120, _ body: @escaping () -> T) throws -> T {
        let box = OffMainResult<T>()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            box.value = body()
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success, let value = box.value else {
            throw OffMainTimeout(seconds: timeout)
        }
        return value
    }
}
