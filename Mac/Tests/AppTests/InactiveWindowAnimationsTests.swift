// InactiveWindowAnimationsTests.swift -- the app's windows run no threaded window animation
// while the app is not active (InactiveWindowAnimations.swift), with AppKit's real default for
// automatic window animations. The host app is never the active app, which is the case measured.

import AppKit
import XCTest
@testable import SevenZipAppHost

final class InactiveWindowAnimationsTests: AppHostTestCase {

    /// AppKit's own default (animations on) for the duration of `body`, over the test host's
    /// registered "off" (`AppHostTestCase.windowAnimationsOff`).
    private func withRealAnimationDefault(_ body: () throws -> Void) rethrows {
        let saved = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["NSAutomaticWindowAnimationsEnabled"] = true
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        try body()
    }

    private func settle(_ seconds: Double = 0.02) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    /// A dialog made while the app is not active has no animation; it gets it back when the app
    /// becomes active and loses it again when the app resigns.
    func testAWindowGetsItsAnimationBackWhenTheAppBecomesActive() throws {
        try XCTSkipIf(NSApp.isActive, "the host is the active app; the inactive case cannot be checked")
        let window = DialogKit.window(title: "probe", resizable: false)
        XCTAssertEqual(window.animationBehavior, .none)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        XCTAssertEqual(window.animationBehavior, .default)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        XCTAssertEqual(window.animationBehavior, .none)
    }

    /// A behaviour set while the window was switched off is kept when the app becomes active.
    func testABehaviourSetWhileOffIsKept() throws {
        try XCTSkipIf(NSApp.isActive, "the host is the active app; the inactive case cannot be checked")
        let window = DialogKit.window(title: "probe", resizable: false)
        XCTAssertEqual(window.animationBehavior, .none)
        window.animationBehavior = .utilityWindow
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        XCTAssertEqual(window.animationBehavior, .utilityWindow)
        NotificationCenter.default.post(name: NSApplication.willResignActiveNotification, object: NSApp)
        XCTAssertEqual(window.animationBehavior, .none, "off from the will-resign on")
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        XCTAssertEqual(window.animationBehavior, .utilityWindow)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
    }

    /// Showing and hiding the app's windows while it is not active leaves no GCD worker parked in
    /// a window animation (measured before the fix: 13 to 21 of 20 windows' workers stayed).
    func testShowingAndHidingWindowsWhileInactiveLeavesNoThreadBehind() throws {
        try XCTSkipIf(NSApp.isActive, "the host is the active app; the inactive case cannot be checked")
        withRealAnimationDefault {
            assertNoThreadLeft {
                for _ in 0..<15 {
                    let dialog = DialogKit.window(title: "probe", resizable: false)   // a progress window
                    dialog.makeKeyAndOrderFront(nil)
                    settle()
                    dialog.orderOut(nil)
                    settle()
                    let controller = MainWindowController()
                    controller.showWindow(nil)
                    settle()
                    controller.window?.toolbar = nil
                    controller.closeDiscardingState()               // no settings written
                    settle()
                }
            }
        }
    }
}
