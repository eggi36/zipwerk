// InactiveWindowAnimations.swift -- no automatic window animation while the app is not active.
//
// AppKit animates a window that is ordered in or out (`animationBehavior`) with an
// `_NSWindowTransformAnimation` in `NSAnimationNonblockingThreaded` mode: it runs on a GCD worker
// thread. While the app is not the active app, many of those animations never end, and each one
// keeps its worker for good -- measured in the app's own process: 20 dialog windows shown and
// hidden left 13 to 21 workers parked in `-[NSAnimation _runBlocking]` that had not ended ten
// seconds later. A progress window flashes up and goes for every quick operation, often while
// the user works in another app (Finder's Services, a Quick Action, a drop from Finder), so after
// some sixty of them the 64 workers of the GCD pool are gone and no `DispatchQueue.global()` work
// runs any more.
//
// So the animation is switched off for the app's windows while the app is not active, and put
// back when it becomes active again: a frontmost app looks exactly as before. Not Windows parity;
// AppKit behaviour only.

import AppKit

@MainActor
enum InactiveWindowAnimations {

    /// The behaviour each window had before it was switched off, weakly keyed by the window.
    private static let natural = NSMapTable<NSWindow, NSNumber>.weakToStrongObjects()
    private static var installed = false

    /// Called once at launch, before the first window (`AppDelegate`). Off on *will* resign, so a
    /// window ordered out during the deactivation itself does not animate either.
    static func install() {
        guard !installed else { return }
        installed = true
        let center = NotificationCenter.default
        for name in [NSApplication.willResignActiveNotification, NSApplication.didResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { suppressAll() }
            }
        }
        center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { restoreAll() }
        }
    }

    /// For a window the app has just made: off at once when the app is not active.
    static func adopt(_ window: NSWindow) {
        if !NSApp.isActive { suppress(window) }
    }

    static func suppressAll() {
        for window in NSApp.windows { suppress(window) }
    }

    /// Each window gets its own behaviour back -- unless something changed it while it was off
    /// (it is no longer the `.none` set here): the newer value stays.
    static func restoreAll() {
        for window in NSApp.windows where window.animationBehavior == .none {
            if let behavior = natural.object(forKey: window),
               let value = NSWindow.AnimationBehavior(rawValue: behavior.intValue) {
                window.animationBehavior = value
            }
        }
        natural.removeAllObjects()
    }

    private static func suppress(_ window: NSWindow) {
        guard window.animationBehavior != .none, natural.object(forKey: window) == nil else { return }
        natural.setObject(NSNumber(value: window.animationBehavior.rawValue), forKey: window)
        window.animationBehavior = .none
    }
}
