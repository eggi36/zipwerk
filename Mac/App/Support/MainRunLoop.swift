// MainRunLoop.swift -- the way to the main thread for everything that opens a dialog.
//
// A modal session must not start inside a block of the main dispatch queue (docs/architecture.md,
// Threading). The main queue is serial: while such a block waits for the user, nothing else sent to
// the queue runs, so a dialog's own look-ups never answer, and a worker's `DispatchQueue.main.sync`
// waits for ever. A run-loop block leaves the main queue free inside the modal loop.

import Foundation

enum MainRunLoop {

    /// Runs `body` on the main thread from the main run loop and returns at once. In the common
    /// modes, so it also comes through while a dialog or a menu is up: a body can run inside the
    /// dialog of an earlier one. Only bodies the loop took up together with the one that opened the
    /// dialog wait until it has closed.
    static func perform(_ body: @escaping () -> Void) {
        let mainLoop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(mainLoop, CFRunLoopMode.commonModes.rawValue, body)
        CFRunLoopWakeUp(mainLoop)
    }

    /// Runs `body` on the main thread and waits for it; directly when already there.
    static func performAndWait<T>(_ body: @escaping () -> T) -> T {
        if Thread.isMainThread { return body() }
        var value: T?
        let done = DispatchSemaphore(value: 0)
        perform {
            value = body()
            done.signal()
        }
        done.wait()
        return value!
    }
}
