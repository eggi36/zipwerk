// WindowModalProgressTests.swift -- an operation's progress dialog blocks only the file-manager
// window it was started in (01b §4.17: 7zFM runs one process per window, so a second window stays
// usable while the first one extracts). OperationRunner + DialogKit.runModal(for:session:...).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class WindowModalProgressTests: AppHostTestCase {

    override var screenshotPrefix: String { "windowmodal" }

    private var controllers: [MainWindowController] = []
    private var savedPanelPaths: [String?] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        savedPanelPaths = [Settings.panelPath(0), Settings.panelPath(1)]
    }

    override func tearDown() {
        for controller in controllers {
            controller.window?.toolbar = nil
            controller.window?.close()
        }
        controllers = []
        for (i, path) in savedPanelPaths.enumerated() { Settings.setPanelPath(path, i) }
        super.tearDown()
    }

    private func makeWindow() -> MainWindowController {
        let controller = MainWindowController()
        controllers.append(controller)
        controller.showWindow(nil)
        controller.window?.layoutIfNeeded()
        return controller
    }

    private func click(in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 20, y: 20), modifierFlags: [],
                           timestamp: 0, windowNumber: window.windowNumber, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// While A runs an operation: A is blocked (input, menus, close), B is not, and there is no
    /// app-wide modal session. Afterwards A is free again.
    func testAnOperationBlocksOnlyItsOwnWindow() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let windowB = try XCTUnwrap(b.window)
        ActiveContext.register(a)

        var checked = false
        var appModal = true
        var aBlocked = false, bBlocked = true
        var clickA: NSWindow?, clickB: NSWindow?
        var aCloses = true, bMenuEnabled = false, aMenuEnabled = true
        let probe = Timer(timeInterval: 0.1, repeats: true) { timer in
            guard ProgressDockTile.shared.displayed != nil, !checked else { return }
            checked = true
            timer.invalidate()
            appModal = NSApp.modalWindow != nil
            aBlocked = OperationRunner.isBlocked(windowA)
            bBlocked = OperationRunner.isBlocked(windowB)
            let isBlocked: (NSWindow) -> Bool = { OperationRunner.isBlocked($0) }
            clickA = DialogKit.blockedWindow(of: self.click(in: windowA), isBlocked: isBlocked)
            clickB = DialogKit.blockedWindow(of: self.click(in: windowB), isBlocked: isBlocked)
            aCloses = a.windowShouldClose(windowA)
            let item = NSMenuItem(title: "Copy To", action: #selector(MenuActions.fileCopyTo(_:)),
                                  keyEquivalent: "")
            aMenuEnabled = a.validateMenuItem(item)
            bMenuEnabled = b.validateMenuItem(item)
            OperationRunner.cancelActiveOperations()
        }
        RunLoop.main.add(probe, forMode: .common)
        defer { probe.invalidate() }

        var options = OperationRunner.Options(title: "Extracting")
        options.waitMode = false
        options.parentWindow = windowA
        let result = OperationRunner.run(options) { runner -> Int in
            for _ in 0..<500 {
                if runner.progressCheckBreak() {
                    throw NSError(domain: SZErrorDomain, code: SZError.Code.cancelled.rawValue)
                }
                Thread.sleep(forTimeInterval: 0.01)
            }
            return 0
        }

        XCTAssertTrue(checked, "the probe never saw the operation running")
        if case .success = result { XCTFail("the operation should have been cancelled") }
        XCTAssertFalse(appModal, "the progress dialog must not run an app-wide modal session")
        XCTAssertTrue(aBlocked)
        XCTAssertFalse(bBlocked)
        XCTAssertTrue(clickA === windowA, "a click in the operation's window is dropped")
        XCTAssertNil(clickB, "a click in another window goes through")
        XCTAssertFalse(aCloses, "the operation's window does not close")
        XCTAssertFalse(aMenuEnabled, "the operation's window takes no commands")
        XCTAssertTrue(bMenuEnabled, "the other window keeps its commands")
        XCTAssertFalse(OperationRunner.isBlocked(windowA), "the window is free once the operation ended")
        XCTAssertFalse(OperationRunner.blocksAnyWindow)
        XCTAssertTrue(a.windowShouldClose(windowA))
    }

    /// The caller's follow-up (`ActiveContext.refresh()`) is about the window that started the
    /// operation, even when another window became the active one meanwhile.
    func testTheFollowUpReadsTheWindowThatStartedTheOperation() throws {
        let a = makeWindow()
        let b = makeWindow()
        ActiveContext.register(a)

        var options = OperationRunner.Options(title: "Extracting")
        options.waitMode = false
        options.parentWindow = a.window
        OperationRunner.run(options) { _ -> Int in
            DispatchQueue.main.sync { ActiveContext.register(b) }   // the user clicked into B
            return 0
        }
        XCTAssertTrue(ActiveContext.current()?.window === a.window, "right after run: the starting window")
        let unpinned = expectation(description: "unpinned")
        DispatchQueue.main.async { unpinned.fulfill() }
        wait(for: [unpinned], timeout: 2)
        XCTAssertTrue(ActiveContext.current()?.window === b.window, "afterwards: the active window again")
    }
}
