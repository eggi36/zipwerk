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
    /// Where kept edits go in these tests (`EditRecovery.directoryOverride`).
    private var recoveryFolder = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        savedPanelPaths = [Settings.panelPath(0), Settings.panelPath(1)]
        recoveryFolder = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("recovered-\(UUID().uuidString)")
        EditRecovery.directoryOverride = recoveryFolder
    }

    override func tearDown() {
        for controller in controllers {
            controller.window?.toolbar = nil
            controller.window?.close()
        }
        controllers = []
        for (i, path) in savedPanelPaths.enumerated() { Settings.setPanelPath(path, i) }
        EditRecovery.directoryOverride = nil
        TempOpenSession.willUpdateForTesting = nil
        try? FileManager.default.removeItem(atPath: recoveryFolder)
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
        addTeardownBlock { probe.invalidate() }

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

    /// The pin outlives what the follow-up does: a message box it shows (the unpin used to fire
    /// inside that box's modal session) and a second operation it starts (which used to read the
    /// raw active window, and pinned that one).
    func testTheFollowUpKeepsItsWindowThroughADialogAndASecondRun() throws {
        let a = makeWindow()
        let b = makeWindow()
        ActiveContext.register(a)

        var options = OperationRunner.Options(title: "First")
        options.waitMode = false
        options.parentWindow = a.window
        OperationRunner.run(options) { _ -> Int in
            DispatchQueue.main.sync { ActiveContext.register(b) }   // the user clicked into B
            return 0
        }
        XCTAssertTrue(ActiveContext.current()?.window === a.window)

        // A message box of the follow-up, up for a few turns of its modal session.
        let box = DialogKit.window(title: "Follow-up", resizable: false)
        DialogKit.install(NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 60)), in: box,
                          parent: a.window, minimumWidth: 200)
        let close = Timer(timeInterval: 0.3, repeats: false) { _ in NSApp.stopModal() }
        RunLoop.main.add(close, forMode: .common)
        DialogKit.runModal(for: box)
        box.orderOut(nil)
        XCTAssertTrue(ActiveContext.current()?.window === a.window, "after a dialog of the follow-up")

        // A second operation started by the follow-up belongs to the same window.
        var second = OperationRunner.Options(title: "Second")
        second.waitMode = false
        OperationRunner.run(second) { _ -> Int in
            Thread.sleep(forTimeInterval: 0.2)
            return 0
        }
        XCTAssertTrue(ActiveContext.current()?.window === a.window, "after a second run of the follow-up")

        XCTAssertTrue(wait(for: "unpinned", timeout: 5) { ActiveContext.current()?.window === b.window },
                      "afterwards: the active window again")
    }

    // MARK: - nested operations (review finding 1)

    private func scratchFolder() throws -> String {
        let dir = (NSTemporaryDirectory() as NSString).appendingPathComponent("sz-wm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: URL(fileURLWithPath: dir + "/file.txt"))
        addTeardownBlock { try? FileManager.default.removeItem(atPath: dir) }
        return dir
    }

    private func bind(_ panel: PanelViewController, to path: String) {
        var bound = false
        panel.navigate(to: path) { _ in bound = true }
        XCTAssertTrue(wait(for: "the folder") { bound && panel.snapshot != nil })
    }

    /// Waits on `gate` like a long operation, giving up with E_ABORT on Cancel.
    private static func hold(_ gate: DispatchSemaphore, _ runner: OperationRunner) throws {
        while gate.wait(timeout: .now() + 0.05) == .timedOut {
            if runner.progressCheckBreak() {
                throw NSError(domain: SZErrorDomain, code: SZError.Code.cancelled.rawValue)
            }
        }
    }

    /// Operation A runs in window A; operation B starts in window B (its loop nests inside A's).
    /// A finishes first. A's caller can only resume once B has ended, so window A stays blocked
    /// until then -- no second operation can park behind A, and the window does not close into a
    /// `queue.sync` -- while A's panel queue is free at once. After B both return, and window A
    /// runs a new operation normally. Before the fix window A was given back at once, and an
    /// operation started in it waited for ever behind A's parked queue.
    func testANestedOperationThatEndsFirstKeepsItsWindowUntilItReturns() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let windowB = try XCTUnwrap(b.window)
        let folder = try scratchFolder()
        let panelA = a.focusedPanel
        let panelB = b.focusedPanel
        bind(panelA, to: folder)
        bind(panelB, to: folder)

        let gateA = DispatchSemaphore(value: 0)
        let gateB = DispatchSemaphore(value: 0)
        var started = false, aWorkDone = false, checked = false
        var stillBlocked = false, closes = true, menuEnabled = true, queueFree = false
        var secondRefused = false, bBlocked = false, aOperatingAfterWork = true
        var resultB: Result<Bool, Error>?
        var checkedAt = Date.distantFuture

        // A watchdog so that a regression fails the test instead of hanging it.
        let watchdog = Timer(timeInterval: 30, repeats: false) { _ in
            OperationRunner.cancelActiveOperations()
            gateA.signal(); gateB.signal()
        }
        RunLoop.main.add(watchdog, forMode: .common)
        addTeardownBlock { watchdog.invalidate() }

        let inB = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard started, OperationRunner.isBlocked(windowB) else { return }
            if !aWorkDone {
                aWorkDone = true
                gateA.signal()                                  // A's work ends while B runs
                return
            }
            // Wait until A's worker has handed its queue back (through the main run loop).
            guard !panelA.isOperating, !checked else { return }
            checked = true
            checkedAt = Date()
            timer.invalidate()
            aOperatingAfterWork = panelA.isOperating
            stillBlocked = OperationRunner.isBlocked(windowA)
            bBlocked = OperationRunner.isBlocked(windowB)
            closes = a.windowShouldClose(windowA)
            let item = NSMenuItem(title: "Copy To", action: #selector(MenuActions.fileCopyTo(_:)),
                                  keyEquivalent: "")
            menuEnabled = a.validateMenuItem(item)
            let probe = DispatchSemaphore(value: 0)
            panelA.queue.async { probe.signal() }
            queueFree = probe.wait(timeout: .now() + 2) == .success
            var options = OperationRunner.Options(title: "Second")
            options.waitMode = false
            secondRefused = panelA.runFolderOperation(options) { _, _ in true } == nil
            gateB.signal()                                      // now B ends as well
        }
        let startB = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA), !started else { return }
            started = true
            timer.invalidate()
            RunLoop.main.add(inB, forMode: .common)
            var options = OperationRunner.Options(title: "B")
            options.waitMode = false
            resultB = panelB.runFolderOperation(options) { _, runner -> Bool in
                try Self.hold(gateB, runner)
                return true
            }
        }
        RunLoop.main.add(startB, forMode: .common)
        addTeardownBlock { startB.invalidate(); inB.invalidate() }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        let resultA = panelA.runFolderOperation(options) { _, runner -> Bool in
            try Self.hold(gateA, runner)
            return true
        }

        // B was started from a timer, inside A's `nextEvent` wait, and A's wake-up went to B's
        // loop: without a fresh one A slept on until the next event (here: the watchdog).
        XCTAssertLessThan(Date().timeIntervalSince(checkedAt), 5, "A's loop woke up once B's ended")
        XCTAssertTrue(checked, "the nested state was never reached")
        if case .success = resultA {} else { XCTFail("A: \(String(describing: resultA))") }
        if case .success = resultB {} else { XCTFail("B: \(String(describing: resultB))") }
        XCTAssertTrue(bBlocked)
        XCTAssertTrue(stillBlocked, "A's window stays blocked until A's caller has resumed")
        XCTAssertFalse(closes, "...so it does not close")
        XCTAssertFalse(menuEnabled, "...and takes no commands")
        XCTAssertTrue(secondRefused, "...and no second operation")
        XCTAssertFalse(aOperatingAfterWork, "the panel's timer refresh is back once A's work is done")
        XCTAssertTrue(queueFree, "A's panel queue is free as soon as A's work is done")
        XCTAssertFalse(OperationRunner.isBlocked(windowA))
        XCTAssertFalse(OperationRunner.blocksAnyWindow)

        // Window A works normally again.
        var again = OperationRunner.Options(title: "C")
        again.waitMode = false
        let resultC = panelA.runFolderOperation(again) { _, _ -> Bool in true }
        if case .success = resultC {} else { XCTFail("C: \(String(describing: resultC))") }
        XCTAssertTrue(a.windowShouldClose(windowA))
    }

    // MARK: - drops (review finding 2)

    /// A window an operation blocks takes no drop -- not on its list, not on its background --
    /// while another window still does. A drop would have started a second operation in it.
    func testABlockedWindowTakesNoDrop() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let folder = try scratchFolder()
        let panelA = a.focusedPanel
        let panelB = b.focusedPanel
        bind(panelA, to: folder)
        bind(panelB, to: folder)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("sz-wm-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([NSURL(fileURLWithPath: NSHomeDirectory() + "/sz-not-there.txt")])
        let info = StubDraggingInfo(pasteboard: pasteboard)
        let background = try XCTUnwrap(windowA.contentView as? MainWindowContentView)

        XCTAssertNotEqual(panelA.validateListDrop(info: info, proposedRow: -1).effect, [],
                          "the stub is a valid drop while nothing runs")

        var checked = false
        var listEffect: NSDragOperation = .copy, listAccepted = true
        var backgroundEffect: NSDragOperation = .copy, backgroundAccepted = true
        var otherEffect: NSDragOperation = []
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA), !checked else { return }
            checked = true
            timer.invalidate()
            listEffect = panelA.validateListDrop(info: info, proposedRow: -1).effect
            listAccepted = panelA.acceptListDrop(info: info, proposedRow: -1)
            backgroundEffect = background.draggingEntered(info)
            backgroundAccepted = background.performDragOperation(info)
            otherEffect = panelB.validateListDrop(info: info, proposedRow: -1).effect
            OperationRunner.cancelActiveOperations()
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { probe.invalidate() }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        let gate = DispatchSemaphore(value: 0)
        _ = panelA.runFolderOperation(options) { _, runner -> Bool in
            try Self.hold(gate, runner)
            return true
        }
        XCTAssertTrue(checked)
        XCTAssertEqual(listEffect, [], "the list refuses the drop")
        XCTAssertFalse(listAccepted)
        XCTAssertEqual(backgroundEffect, [], "the background refuses the drop")
        XCTAssertFalse(backgroundAccepted)
        XCTAssertNotEqual(otherEffect, [], "the other window still takes it")
    }

    // MARK: - a dialog of another window (review finding 3)

    private static func button(titled title: String, in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let button = view as? NSButton, button.title == title, !button.isHidden { return button }
        for subview in view.subviews {
            if let found = button(titled: title, in: subview) { return found }
        }
        return nil
    }

    private func postClick(on button: NSButton) {
        guard let window = button.window else { return }
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil,
                                           eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            NSApp.postEvent(event, atStart: false)
        }
    }

    /// A dialog opened in another window runs `NSApp.runModal`; the running operation's progress
    /// window still takes clicks (here: Pause), where before it was frozen until the dialog
    /// closed. The control half shows the click is really dropped without the pass-through.
    func testAnotherWindowsDialogDoesNotFreezeTheProgressWindow() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let pause = Lang.text(446, "Pause")
        let resume = Lang.text(411, "Continue")

        let dialog = DialogKit.window(title: "Other", resizable: false)
        DialogKit.install(NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 60)), in: dialog,
                          parent: b.window, minimumWidth: 200)

        var opened = false, worksWhenModal = false, droppedWithout = false, pausedWith = false
        var phase = 0, phaseStart = Date()
        var progress: DialogWindow?, saved: (() -> Bool)?
        var pauseButton: NSButton?
        let inDialog = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard NSApp.modalWindow === dialog, let progress, let pauseButton else { return }
            switch phase {
            case 0:                                             // control: no pass-through
                worksWhenModal = progress.worksWhenModal
                saved = progress.worksWhenModalIf
                progress.worksWhenModalIf = { false }
                self.postClick(on: pauseButton)
                phase = 1; phaseStart = Date()
            case 1:
                guard Date().timeIntervalSince(phaseStart) > 0.5 else { return }
                droppedWithout = pauseButton.title == pause
                progress.worksWhenModalIf = saved
                self.postClick(on: pauseButton)
                phase = 2; phaseStart = Date()
            default:
                pausedWith = pauseButton.title == resume
                guard pausedWith || Date().timeIntervalSince(phaseStart) > 3 else { return }
                timer.invalidate()
                NSApp.stopModal()
            }
        }
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA), !opened else { return }
            progress = NSApp.windows.compactMap { $0 as? DialogWindow }
                .first { $0.isVisible && Self.button(titled: pause, in: $0.contentView) != nil }
            pauseButton = Self.button(titled: pause, in: progress?.contentView)
            guard progress != nil else { return }
            opened = true
            timer.invalidate()
            RunLoop.main.add(inDialog, forMode: .common)
            DialogKit.runModal(for: dialog)                 // the other window's dialog, app-modal
            dialog.orderOut(nil)
            OperationRunner.cancelActiveOperations()
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { probe.invalidate(); inDialog.invalidate() }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        options.parentWindow = windowA
        let gate = DispatchSemaphore(value: 0)
        OperationRunner.run(options) { runner -> Bool in
            try Self.hold(gate, runner)
            return true
        }
        XCTAssertTrue(opened)
        XCTAssertTrue(worksWhenModal, "the progress window works while another window's dialog is modal")
        XCTAssertTrue(droppedWithout, "control: without the pass-through the click is dropped")
        XCTAssertTrue(pausedWith, "the progress window's Pause takes the click")
    }

    // MARK: - window tabs (review finding 5)

    private static func views(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { views(in: $0) }
    }

    /// With native tabs the tab bar is part of the selected tab's window. A click on the bar -- on
    /// another tab's title -- goes through even when that window is blocked, so the user can
    /// switch to the usable tab; a click in the window's content is still dropped.
    func testTheTabBarOfABlockedWindowStillSwitchesTabs() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let windowB = try XCTUnwrap(b.window)
        // .automatic (the app's) tabs only as the system's "Prefer tabs" setting says: force it.
        windowA.tabbingMode = .preferred
        windowB.tabbingMode = .preferred
        windowA.addTabbedWindow(windowB, ordered: .above)
        defer { windowB.moveTabToNewWindow(nil) }
        windowA.makeKeyAndOrderFront(nil)
        windowA.layoutIfNeeded()
        XCTAssertEqual(windowA.tabbedWindows?.count, 2)

        let frameView = try XCTUnwrap(windowA.contentView?.superview)
        let all = Self.views(in: frameView)
        let bar = all.first { DialogKit.isTabBarView($0) && !$0.isHidden && $0.bounds.width > 100 }
        let tabBar = try XCTUnwrap(bar, "no tab bar among \(Set(all.map { NSStringFromClass(type(of: $0)) }))")
        let barRect = tabBar.convert(tabBar.bounds, to: nil)
        // The tabs share the bar's width; B's is the right half.
        let onB = NSPoint(x: barRect.minX + barRect.width * 0.75, y: barRect.midY)
        let onContent = NSPoint(x: 20, y: 20)
        func event(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                               windowNumber: windowA.windowNumber, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        let isBlocked: (NSWindow) -> Bool = { $0 === windowA }
        XCTAssertTrue(DialogKit.isTabBarMouseEvent(event(.leftMouseDown, at: onB)))
        XCTAssertNil(DialogKit.blockedWindow(of: event(.leftMouseDown, at: onB), isBlocked: isBlocked),
                     "a click on another tab goes through")
        XCTAssertNil(DialogKit.blockedWindow(of: event(.leftMouseUp, at: onB), isBlocked: isBlocked))
        XCTAssertTrue(DialogKit.blockedWindow(of: event(.leftMouseDown, at: onContent),
                                              isBlocked: isBlocked) === windowA,
                      "a click in the blocked window's content is still dropped")
    }

    // MARK: - Quit (review finding 6)

    /// Quit during an operation waits: it is refused for now, and the app quits by itself once the
    /// operation has ended and its caller has finished.
    func testQuitWaitsForTheOperationAndThenQuits() throws {
        let a = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let savedTerminate = delegate.terminateForPendingQuit
        var quits = 0
        delegate.terminateForPendingQuit = { quits += 1 }
        defer { delegate.terminateForPendingQuit = savedTerminate }

        var checked = false
        var reply: NSApplication.TerminateReply = .terminateNow
        var pendingWhileRunning = false
        var quitsWhileRunning = -1
        var ticks = 0
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA) else { return }
            ticks += 1
            if ticks == 1 {
                reply = delegate.applicationShouldTerminate(NSApp)
                pendingWhileRunning = delegate.isQuitPending
            } else if ticks == 6 {                          // a few polls of the pending quit later
                checked = true
                timer.invalidate()
                quitsWhileRunning = quits
                OperationRunner.cancelActiveOperations()
            }
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { probe.invalidate() }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        options.parentWindow = windowA
        let gate = DispatchSemaphore(value: 0)
        OperationRunner.run(options) { runner -> Bool in
            try Self.hold(gate, runner)
            return true
        }
        XCTAssertTrue(checked)
        XCTAssertEqual(reply, .terminateCancel, "not now")
        XCTAssertTrue(pendingWhileRunning, "but once the operation has ended")
        XCTAssertEqual(quitsWhileRunning, 0, "not while it runs")
        XCTAssertEqual(quits, 0, "not before the caller has finished")
        XCTAssertTrue(wait(for: "the pending quit", timeout: 5) { quits == 1 }, "then it quits")
        XCTAssertFalse(delegate.isQuitPending)
        XCTAssertEqual(delegate.applicationShouldTerminate(NSApp), .terminateNow, "idle: at once")
    }

    /// Runs an operation in `window` and calls `during(tick)` every 50 ms while it runs, until
    /// `during` returns true; then cancels it.
    private func runOperation(in window: NSWindow, during: @escaping (Int) -> Bool) {
        var ticks = 0
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(window) else { return }
            ticks += 1
            if during(ticks) {
                timer.invalidate()
                OperationRunner.cancelActiveOperations()
            }
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { probe.invalidate() }
        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        options.parentWindow = window
        let gate = DispatchSemaphore(value: 0)
        OperationRunner.run(options) { runner -> Bool in
            try Self.hold(gate, runner)
            return true
        }
    }

    /// A pending Quit ends when the user starts another operation: they went on working, and the
    /// app must not quit by itself once everything is done (review: the pending quit never
    /// expired).
    func testANewOperationEndsAPendingQuit() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let savedTerminate = delegate.terminateForPendingQuit
        var quits = 0
        delegate.terminateForPendingQuit = { quits += 1 }
        defer { delegate.terminateForPendingQuit = savedTerminate }

        var pending = false, secondRan = false
        runOperation(in: windowA) { tick in
            if tick == 1 {
                _ = delegate.terminateReply(systemQuit: false)
                pending = delegate.isQuitPending
                return false
            }
            guard tick == 4 else { return false }
            var options = OperationRunner.Options(title: "B")     // the user starts another one
            options.waitMode = false
            options.parentWindow = b.window
            OperationRunner.run(options) { _ -> Int in Thread.sleep(forTimeInterval: 0.1); return 0 }
            secondRan = true
            return true
        }
        XCTAssertTrue(pending)
        XCTAssertTrue(secondRan)
        XCTAssertTrue(wait(for: "the pending quit ended", timeout: 3) { !delegate.isQuitPending })
        _ = wait(for: "a quit that must not come", timeout: 0.5) { quits > 0 }
        XCTAssertEqual(quits, 0, "the app stays open")
    }

    /// A logout / shutdown refused because of an operation is not kept pending: the user may
    /// cancel it, and the app must not quit later on its own.
    func testARefusedSystemQuitIsNotKeptPending() throws {
        let a = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let savedTerminate = delegate.terminateForPendingQuit
        var quits = 0
        delegate.terminateForPendingQuit = { quits += 1 }
        defer { delegate.terminateForPendingQuit = savedTerminate }

        var reply: NSApplication.TerminateReply = .terminateNow
        var pending = true
        runOperation(in: windowA) { _ in
            reply = delegate.terminateReply(systemQuit: true)
            pending = delegate.isQuitPending
            return true
        }
        XCTAssertEqual(reply, .terminateCancel, "refused while the operation runs")
        XCTAssertFalse(pending, "and not kept")
        _ = wait(for: "a quit that must not come", timeout: 0.5) { quits > 0 }
        XCTAssertEqual(quits, 0)
    }

    private func dummyDialog(_ title: String, parent: NSWindow?) -> NSWindow {
        let window = DialogKit.window(title: title, resizable: false)
        DialogKit.install(NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 60)), in: window,
                          parent: parent, minimumWidth: 200)
        return window
    }

    /// An operation C running app-modal (here: started from inside a dialog) while a window-modal
    /// operation A runs: A's progress window takes no clicks then, and when C's worker ends while
    /// a box is up on top of C's progress window, C's stop waits for that box instead of ending
    /// its session (it used to, and C's progress window then stayed app-modal for good).
    func testAnAppModalOperationIsNotStoppedThroughAnotherSession() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let pause = Lang.text(446, "Pause")
        let dialog = dummyDialog("Other", parent: b.window)
        let box = dummyDialog("Box", parent: nil)
        let gateC = DispatchSemaphore(value: 0)

        var progressA: DialogWindow?
        var aWorksDuringC = true, cWasAppModal = false, boxStillModal = false, cReturned = false
        var opened = false
        var boxClosedAt = Date.distantFuture, cReturnedAt = Date.distantPast

        let watchdog = Timer(timeInterval: 20, repeats: false) { _ in
            gateC.signal()
            OperationRunner.cancelActiveOperations()
            NSApp.abortModal()
        }
        RunLoop.main.add(watchdog, forMode: .common)
        addTeardownBlock { watchdog.invalidate() }

        var boxStart = Date.distantFuture
        let inBox = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard NSApp.modalWindow === box else { return }
            if boxStart == .distantFuture {
                boxStart = Date()
                gateC.signal()                              // C's work ends under the box
                return
            }
            guard Date().timeIntervalSince(boxStart) > 0.8 else { return }   // a few 200 ms ticks
            timer.invalidate()
            boxStillModal = true
            boxClosedAt = Date()
            NSApp.stopModal()                               // the user closes the box
        }
        var cStarted = false
        let inC = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard cStarted, let modal = NSApp.modalWindow, modal !== dialog, modal !== box,
                  Self.button(titled: pause, in: modal.contentView) != nil else { return }
            timer.invalidate()
            cWasAppModal = true
            aWorksDuringC = progressA?.worksWhenModal ?? true
            RunLoop.main.add(inBox, forMode: .common)
            DialogKit.runModal(for: box)
            box.orderOut(nil)
        }
        let inDialog = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard NSApp.modalWindow === dialog else { return }
            timer.invalidate()
            RunLoop.main.add(inC, forMode: .common)
            cStarted = true
            var options = OperationRunner.Options(title: "C")
            options.waitMode = false
            OperationRunner.run(options) { runner -> Bool in
                try Self.hold(gateC, runner)
                return true
            }
            cReturned = true
            cReturnedAt = Date()
            NSApp.stopModal()                               // closes the dialog
        }
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA), !opened else { return }
            progressA = NSApp.windows.compactMap { $0 as? DialogWindow }
                .first { $0.isVisible && Self.button(titled: pause, in: $0.contentView) != nil }
            guard progressA != nil else { return }
            opened = true
            timer.invalidate()
            RunLoop.main.add(inDialog, forMode: .common)
            DialogKit.runModal(for: dialog)
            dialog.orderOut(nil)
            OperationRunner.cancelActiveOperations()
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { [probe, inDialog, inC, inBox].forEach { $0.invalidate() } }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        options.parentWindow = windowA
        let gateA = DispatchSemaphore(value: 0)
        OperationRunner.run(options) { runner -> Bool in
            try Self.hold(gateA, runner)
            return true
        }
        XCTAssertTrue(opened)
        XCTAssertTrue(cWasAppModal, "C ran app-modal")
        XCTAssertFalse(aWorksDuringC, "A's progress window takes no clicks while C runs app-modal")
        XCTAssertTrue(boxStillModal, "C's end did not stop the box on top of it")
        XCTAssertTrue(cReturned, "C ended once the box was closed")
        XCTAssertLessThan(cReturnedAt.timeIntervalSince(boxClosedAt), 5,
                          "...right then, not when the watchdog aborted its session")
        XCTAssertNil(NSApp.modalWindow)
    }

    /// A run inside a dialog pins its window while that dialog is modal. Once the follow-up has
    /// closed the dialog -- the window object still alive -- the pin goes (it used to wait for that
    /// very window to be modal again, for ever). A dialog the follow-up keeps up keeps the pin.
    func testThePinEndsAfterTheFollowUpClosedItsDialog() throws {
        let a = makeWindow()
        let b = makeWindow()
        ActiveContext.register(a)
        let dialog = dummyDialog("Follow-up", parent: a.window)

        var ran = false
        let inDialog = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard NSApp.modalWindow === dialog else { return }
            timer.invalidate()
            var options = OperationRunner.Options(title: "Inside")
            options.waitMode = false
            options.parentWindow = a.window
            OperationRunner.run(options) { _ -> Int in
                DispatchQueue.main.sync { ActiveContext.register(b) }
                return 0
            }
            ran = true
            NSApp.stopModal()                               // the follow-up closes its dialog
        }
        RunLoop.main.add(inDialog, forMode: .common)
        addTeardownBlock { inDialog.invalidate() }
        DialogKit.runModal(for: dialog)
        dialog.orderOut(nil)
        XCTAssertTrue(ran)
        XCTAssertTrue(wait(for: "unpinned", timeout: 3) { ActiveContext.current()?.window === b.window },
                      "the pin ends once the dialog is gone, though the window object lives on")
        withExtendedLifetime(dialog) {}

        // A dialog the follow-up keeps open for long keeps the pin: no time limit.
        ActiveContext.register(a)
        var options = OperationRunner.Options(title: "Second")
        options.waitMode = false
        options.parentWindow = a.window
        OperationRunner.run(options) { _ -> Int in
            DispatchQueue.main.sync { ActiveContext.register(b) }
            return 0
        }
        let box = dummyDialog("Long", parent: a.window)
        var duringBox: NSWindow?
        let inBox = Timer(timeInterval: 1.5, repeats: false) { _ in
            duringBox = ActiveContext.current()?.window
            NSApp.stopModal()
        }
        RunLoop.main.add(inBox, forMode: .common)
        DialogKit.runModal(for: box)
        box.orderOut(nil)
        XCTAssertTrue(duringBox === a.window, "the pin holds while the follow-up's dialog is up")
        XCTAssertTrue(ActiveContext.current()?.window === a.window, "and for the follow-up after it")
        XCTAssertTrue(wait(for: "unpinned", timeout: 3) { ActiveContext.current()?.window === b.window })
    }

    // MARK: - a window whose panel another window's operation parked (review 2, finding 5)

    /// An operation started in window A parks window B's panel, which shows the same archive.
    /// While A's work runs, window B refuses a second operation on that archive (it used to get
    /// the park after a 2 s timeout and use the archive alongside A's worker), refuses one on its
    /// panel, and does not close (closing waits for the panel queue with `queue.sync`).
    func testAWindowWhosePanelAnotherOperationParkedRefusesAndStaysOpen() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let windowB = try XCTUnwrap(b.window)
        let folder = try scratchFolder()
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: folder + "/test.7z")
        let panelB = b.focusedPanel
        bind(panelB, to: folder + "/test.7z")
        XCTAssertTrue(panelB.snapshot?.isArchive ?? false, "B shows the archive")
        let archiveFolder = try XCTUnwrap(panelB.currentFolderForContext())

        let parking = try XCTUnwrap(PanelViewController.parkPanels(showing: archiveFolder))
        var checked = false
        var bBlocked = true, bOperating = false, secondPark = true, panelRefused = false, bCloses = true
        var refusesBeforeDialog = false, archiveRefusesBeforeDialog = false
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA), !checked else { return }
            checked = true
            timer.invalidate()
            bBlocked = OperationRunner.isBlocked(windowB)
            bOperating = panelB.isOperating
            refusesBeforeDialog = panelB.refusesOperationWhileParked()
            archiveRefusesBeforeDialog = PanelViewController.refusesOperation(showing: archiveFolder)
            let again = PanelViewController.parkPanels(showing: archiveFolder)
            secondPark = again != nil
            again?.release()
            var options = OperationRunner.Options(title: "Second")
            options.waitMode = false
            panelRefused = panelB.runFolderOperation(options) { _, _ in true } == nil
            bCloses = b.windowShouldClose(windowB)
            OperationRunner.cancelActiveOperations()
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { probe.invalidate() }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        options.parentWindow = windowA
        let gate = DispatchSemaphore(value: 0)
        OperationRunner.run(options) { runner -> Bool in
            parking.waitUntilParked()
            defer { parking.release() }
            try Self.hold(gate, runner)
            return true
        }
        parking.release()

        XCTAssertTrue(checked)
        XCTAssertFalse(bBlocked, "B itself is not blocked")
        XCTAssertTrue(bOperating, "but its panel is parked")
        XCTAssertFalse(secondPark, "a second operation on the archive is refused")
        XCTAssertTrue(panelRefused, "and one on the parked panel")
        XCTAssertTrue(refusesBeforeDialog, "Copy, Delete, Rename ... refuse before their dialog")
        XCTAssertTrue(archiveRefusesBeforeDialog, "so does Extract")
        XCTAssertFalse(panelB.refusesOperationWhileParked(), "afterwards nothing is refused")
        XCTAssertFalse(bCloses, "B does not close meanwhile")
        XCTAssertFalse(panelB.isOperating)
        XCTAssertTrue(b.windowShouldClose(windowB), "afterwards it closes")
        let after = PanelViewController.parkPanels(showing: archiveFolder)
        XCTAssertNotNil(after, "and takes operations again")
        after?.release()
    }

    /// A box of a *window-modal* operation C (its Cancel confirmation, say) does not freeze the
    /// progress window of operation A in another window: only an app-modal operation's session
    /// keeps A's progress window out (review 3, finding 6).
    func testAWindowModalOperationsBoxDoesNotFreezeAnotherProgressWindow() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let windowB = try XCTUnwrap(b.window)
        let pause = Lang.text(446, "Pause")
        let gateC = DispatchSemaphore(value: 0)
        var progressA: DialogWindow?
        var aWorks = false, boxShown = false, cWindowModal = false

        func progressWindows() -> [DialogWindow] {
            NSApp.windows.compactMap { $0 as? DialogWindow }
                .filter { $0.isVisible && Self.button(titled: pause, in: $0.contentView) != nil }
        }
        let watchdog = Timer(timeInterval: 20, repeats: false) { _ in
            gateC.signal()
            OperationRunner.cancelActiveOperations()
            NSApp.abortModal()
        }
        RunLoop.main.add(watchdog, forMode: .common)
        addTeardownBlock { watchdog.invalidate() }

        var box: NSWindow?
        let inBox = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard let box, NSApp.modalWindow === box else { return }
            timer.invalidate()
            boxShown = true
            aWorks = progressA?.worksWhenModal ?? false
            NSApp.stopModal()
        }
        let inC = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowB),
                  let progressC = progressWindows().first(where: { $0 !== progressA }) else { return }
            timer.invalidate()
            cWindowModal = NSApp.modalWindow == nil
            let confirm = self.dummyDialog("Are you sure?", parent: progressC)   // C's Cancel box
            box = confirm
            RunLoop.main.add(inBox, forMode: .common)
            DialogKit.runModal(for: confirm)
            confirm.orderOut(nil)
            gateC.signal()
        }
        var started = false
        let probe = Timer(timeInterval: 0.05, repeats: true) { timer in
            guard OperationRunner.isBlocked(windowA), !started else { return }
            progressA = progressWindows().first
            guard progressA != nil else { return }
            started = true
            timer.invalidate()
            RunLoop.main.add(inC, forMode: .common)
            var options = OperationRunner.Options(title: "C")
            options.waitMode = false
            options.parentWindow = windowB
            OperationRunner.run(options) { runner -> Bool in
                try Self.hold(gateC, runner)
                return true
            }
            OperationRunner.cancelActiveOperations()
        }
        RunLoop.main.add(probe, forMode: .common)
        addTeardownBlock { [probe, inC, inBox].forEach { $0.invalidate() } }

        var options = OperationRunner.Options(title: "A")
        options.waitMode = false
        options.parentWindow = windowA
        let gateA = DispatchSemaphore(value: 0)
        OperationRunner.run(options) { runner -> Bool in
            try Self.hold(gateA, runner)
            return true
        }
        XCTAssertTrue(started)
        XCTAssertTrue(cWindowModal, "C runs window-modal")
        XCTAssertTrue(boxShown)
        XCTAssertTrue(aWorks, "A's progress window stays usable behind C's box")
    }

    /// What a pending Quit survives (review 3, findings 2 and 3): an archive being opened (or an
    /// item, or a write-back) is not an operation the user started, and a refused logout does not
    /// clear the Quit the user chose before it. Once the operation ends the app quits.
    func testAPendingQuitSurvivesAnOpenAndARefusedSystemQuit() throws {
        let a = makeWindow()
        let b = makeWindow()
        let windowA = try XCTUnwrap(a.window)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let savedTerminate = delegate.terminateForPendingQuit
        var quits = 0
        delegate.terminateForPendingQuit = { quits += 1 }
        defer { delegate.terminateForPendingQuit = savedTerminate }

        var pendingAfterSystem = false, pendingAfterOpen = false
        runOperation(in: windowA) { tick in
            switch tick {
            case 1:
                _ = delegate.terminateReply(systemQuit: false)       // the user's Quit
                _ = delegate.terminateReply(systemQuit: true)        // then a logout, refused
                pendingAfterSystem = delegate.isQuitPending
                return false
            case 4:
                var options = OperationRunner.Options(title: "Opening")
                options.waitMode = false
                options.parentWindow = b.window
                options.isStartedByUser = false                     // an archive being opened
                OperationRunner.run(options) { _ -> Int in Thread.sleep(forTimeInterval: 0.1); return 0 }
                return false
            case 8:
                pendingAfterOpen = delegate.isQuitPending
                return true
            default:
                return false
            }
        }
        XCTAssertTrue(pendingAfterSystem, "a refused system quit leaves the user's Quit pending")
        XCTAssertTrue(pendingAfterOpen, "an open is not a new operation")
        XCTAssertTrue(wait(for: "the pending quit", timeout: 5) { quits == 1 }, "then it quits")
    }

    // MARK: - an edited item while an operation uses its archive (review 3, finding 1)

    /// An item opened from an archive and edited while another operation is using that archive:
    /// the update cannot go in, and the edited file is never deleted. The question waits until the
    /// archive is free and is asked then; at shutdown the file is kept and its path is shown.
    func testAnEditedItemIsKeptWhileAnOperationUsesItsArchive() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: folder + "/test.7z")
        let panel = b.focusedPanel
        bind(panel, to: folder + "/test.7z")
        let archiveFolder = try XCTUnwrap(panel.currentFolderForContext())

        func editedSession() throws -> TempOpenSession {
            let temp: SZTempFile = try panel.queue.sync {
                let index = try XCTUnwrap((0..<archiveFolder.itemCount).first {
                    archiveFolder.nameOfItem(at: $0) == "readme.txt"
                })
                return try SZTempOpen.extractItem(at: index, of: archiveFolder, archiveFilePath: nil,
                                                  archiveLevelCount: 1, zoneMode: .none, progress: nil)
            }
            addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: temp.directoryPath) }
            Thread.sleep(forTimeInterval: 1.1)                  // a later modification time
            try Data("edited\n".utf8).write(to: URL(fileURLWithPath: temp.filePath))
            XCTAssertTrue(temp.wasModified)
            let session = TempOpenSession(tempFile: temp, folder: archiveFolder, writeBack: .offered,
                                          displayPath: folder + "/test.7z", window: b.window)
            TempOpenManager.shared.track(session)
            addTeardownBlock { session.finish(removingFile: false) }
            return session
        }

        var seen: [String] = []
        let answerer = Timer(timeInterval: 0.05, repeats: true) { _ in
            guard let box = NSApp.modalWindow as? WinMessageBoxWindow, box.isVisible else { return }
            seen.append(box.message)
            box.answer(box.boxButtons.escapeResult ?? .no)      // Cancel / OK
        }
        for mode: RunLoop.Mode in [.modalPanel, .default, .common] { RunLoop.main.add(answerer, forMode: mode) }
        addTeardownBlock { answerer.invalidate() }

        // Both made before the park (extracting goes through the panel queue).
        let waiting = try editedSession()
        let atShutdown = try editedSession()
        let parking = try XCTUnwrap(PanelViewController.parkPanels(showing: archiveFolder))
        defer { parking.release() }

        // The editor quit with the archive in use: nothing is asked, nothing is deleted.
        waiting.offerUpdate(finishAfterwards: true)
        XCTAssertTrue(seen.isEmpty, "no question while the archive is in use: \(seen)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: waiting.tempFile.filePath), "the edit is kept")

        // At shutdown (or when the panel leaves the archive) the file stays and the user is told where.
        atShutdown.finishAtShutdown()
        assertKept(atShutdown, message: seen.last)
        XCTAssertFalse(seen.contains { $0.contains("was modified") }, "no question yet")

        // Once the archive is free the waiting session asks.
        parking.release()
        XCTAssertTrue(wait(for: "the question", timeout: 5) { seen.contains { $0.contains("was modified") } },
                      "asked once the archive is free: \(seen)")
    }

    /// An item of `archive` (shown in `panel`) extracted to a temp folder and edited, with its
    /// session tracked.
    private func editedSession(in panel: PanelViewController, archive: String,
                               writeBack: TempOpenSession.WriteBack = .offered,
                               window: NSWindow?) throws -> TempOpenSession {
        let archiveFolder = try XCTUnwrap(panel.currentFolderForContext())
        let temp: SZTempFile = try panel.queue.sync {
            let index = try XCTUnwrap((0..<archiveFolder.itemCount).first {
                archiveFolder.nameOfItem(at: $0) == "readme.txt"
            })
            return try SZTempOpen.extractItem(at: index, of: archiveFolder, archiveFilePath: nil,
                                              archiveLevelCount: 1, zoneMode: .none, progress: nil)
        }
        addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: temp.directoryPath) }
        Thread.sleep(forTimeInterval: 1.1)                      // a later modification time
        try Data("edited\n".utf8).write(to: URL(fileURLWithPath: temp.filePath))
        XCTAssertTrue(temp.wasModified)
        let session = TempOpenSession(tempFile: temp, folder: archiveFolder, writeBack: writeBack,
                                      displayPath: archive, window: window)
        TempOpenManager.shared.track(session)
        addTeardownBlock { session.finish(removingFile: false) }
        return session
    }

    /// The session ended with its edit kept: the message ends with the path of the kept file,
    /// which is in the recovery folder (nothing sweeps it) and holds the edit; the temp folder,
    /// which the launch sweep would remove an hour later, is gone (review 5, finding 1).
    private func assertKept(_ session: TempOpenSession, message: String?, as name: String? = nil,
                            file: StaticString = #filePath, line: UInt = #line) {
        let path = message?.components(separatedBy: "\n\n").last ?? ""
        XCTAssertTrue(path.hasPrefix(recoveryFolder + "/"), "kept outside the temp folder: \(message ?? "-")",
                      file: file, line: line)
        if let name { XCTAssertEqual((path as NSString).lastPathComponent, name, file: file, line: line) }
        XCTAssertEqual(FileManager.default.contents(atPath: path), Data("edited\n".utf8), "the edit",
                       file: file, line: line)
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.tempFile.directoryPath),
                       "the temp folder goes", file: file, line: line)
    }

    /// Answers every message box: Yes / No to the "was modified" question as `update` says,
    /// OK to the rest. Records the texts.
    private func answerBoxes(update: @escaping () -> Bool) -> (Timer, () -> [String]) {
        var seen: [String] = []
        // A box answered stays up a moment and must not be counted twice. Weak, not an
        // ObjectIdentifier set: a later box can be allocated at a freed box's address.
        weak var lastAnswered: WinMessageBoxWindow?
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
            guard let box = NSApp.modalWindow as? WinMessageBoxWindow, box.isVisible,
                  box !== lastAnswered else { return }
            lastAnswered = box
            seen.append(box.message)
            if box.message.contains("was modified") {
                box.answer(update() ? .yes : .no)
            } else {
                box.answer(box.boxButtons.escapeResult ?? .ok)
            }
        }
        for mode: RunLoop.Mode in [.modalPanel, .default, .common] { RunLoop.main.add(timer, forMode: mode) }
        return (timer, { seen })
    }

    /// Whenever the session ends without the edit having gone in, the edited file stays and its
    /// path is shown: a read-only archive (at shutdown too, where nothing was asked before) and a
    /// failed update (review 4, findings 1 and 2).
    func testAnEditThatCannotGoInIsKeptWithItsPath() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let readOnly = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: false), window: b.window)
        let failing = try editedSession(in: panel, archive: archive, window: b.window)
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }

        readOnly.finishAtShutdown()
        assertKept(readOnly, message: seen().last, as: "readme.txt")

        // The update fails: the archive's folder takes no new file.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        failing.finishAtShutdown()
        XCTAssertTrue(seen().contains { $0.contains("was modified") }, "asked: \(seen())")
        assertKept(failing, message: seen().last, as: "readme 2.txt")   // the name is taken
    }

    /// A save that reaches the session after the archive became free asks once; the retry that
    /// waited for the archive does not ask again after a No (review 4, finding 3).
    func testAWaitingRetryDoesNotAskASecondTime() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)
        let archiveFolder = try XCTUnwrap(panel.currentFolderForContext())
        let (answerer, seen) = answerBoxes(update: { false })
        addTeardownBlock { answerer.invalidate() }

        let parking = try XCTUnwrap(PanelViewController.parkPanels(showing: archiveFolder))
        session.offerUpdate(finishAfterwards: false)            // waits for the archive
        parking.release()
        session.offerUpdate(finishAfterwards: false)            // an editor save, before the retry's tick
        _ = wait(for: "a second question that must not come", timeout: 1.5) {
            seen().filter { $0.contains("was modified") }.count > 1
        }
        XCTAssertEqual(seen().filter { $0.contains("was modified") }.count, 1, "\(seen())")
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.tempFile.filePath), "No keeps the session")
    }

    /// Diff copies take no write-back: a save (a merge tool) asks nothing and says nothing, and
    /// the session ends silently with its folder removed (review 5, finding 2).
    func testADiffCopyIsNeverWrittenBack() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, writeBack: .ignored, window: b.window)
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }

        session.offerUpdate(finishAfterwards: false)
        session.finishAtShutdown()
        XCTAssertEqual(seen(), [], "nothing is shown")
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.tempFile.directoryPath), "the folder goes")
    }

    /// In a read-only archive 3010 is shown once per session -- at the open, or at the first save
    /// when the open did not show it -- and once more with the path at the end (review 5, finding 4).
    func testAReadOnlyArchiveSaysSoOncePerSession() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let opened = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: false),
                                       window: b.window)
        let edited = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: true),
                                       window: b.window)
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }
        let cannot = { seen().filter { $0.contains("Cannot update") } }

        opened.offerUpdate(finishAfterwards: false)
        opened.offerUpdate(finishAfterwards: false)
        XCTAssertEqual(cannot().count, 1, "the first save says it, the second does not: \(seen())")
        edited.offerUpdate(finishAfterwards: false)
        XCTAssertEqual(cannot().count, 1, "the open already said it: \(seen())")
        edited.finishAtShutdown()
        XCTAssertEqual(cannot().count, 2, "the end says where the edit is: \(seen())")
        assertKept(edited, message: cannot().last)
    }

    /// The editor quits while the save's question is up: no second question opens on top of the
    /// first; the end of the session waits for the answer and asks then (review 5, finding 3).
    func testAnEditorQuitDuringTheQuestionWaitsForIt() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)

        var questions = 0
        var mostBoxesAtOnce = 0
        var quitSent = false
        var quitDone = false
        weak var lastAnswered: WinMessageBoxWindow?
        let answerer = Timer(timeInterval: 0.05, repeats: true) { _ in
            let boxes = NSApp.windows.filter { $0 is WinMessageBoxWindow && $0.isVisible }
            mostBoxesAtOnce = max(mostBoxesAtOnce, boxes.count)
            guard let box = NSApp.modalWindow as? WinMessageBoxWindow, box.isVisible,
                  box !== lastAnswered else { return }
            if !quitSent {
                // The editor quits now, from another run-loop source, while the question is up.
                quitSent = true
                let quit = Timer(timeInterval: 0.05, repeats: false) { _ in
                    session.offerUpdate(finishAfterwards: true)  // what the quit observer does
                    quitDone = true
                }
                for mode: RunLoop.Mode in [.modalPanel, .default] { RunLoop.main.add(quit, forMode: mode) }
                return
            }
            guard quitDone else { return }
            lastAnswered = box
            if box.message.contains("was modified") { questions += 1 }
            box.answer(box.boxButtons.escapeResult ?? .ok)      // Cancel: not Yes
        }
        for mode: RunLoop.Mode in [.modalPanel, .default, .common] { RunLoop.main.add(answerer, forMode: mode) }
        addTeardownBlock { answerer.invalidate() }

        session.offerUpdate(finishAfterwards: false)            // a save: the question
        XCTAssertEqual(mostBoxesAtOnce, 1, "never a box on top of the question")
        XCTAssertEqual(questions, 2, "the save's question, then the quit's")
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.tempFile.directoryPath),
                       "a non-Yes answer to the quit's question ends the session, as in 7zFM")
    }

    /// When the edit cannot be moved out of the temp folder it stays there, its path is shown,
    /// and the folder is marked so the launch sweep never takes it (review 5, finding 1).
    func testAKeptEditThatCannotMoveIsLeftForTheSweepToSkip() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: true),
                                        window: b.window)
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }
        EditRecovery.directoryOverride = "/dev/null/recovered"      // cannot be created

        session.finishAtShutdown()
        XCTAssertTrue(seen().last?.contains("\n\n" + session.tempFile.filePath + "\n\n") ?? false, "\(seen())")
        XCTAssertTrue(seen().last?.hasSuffix(MacTerm.keptInTemporaryFolder.title) ?? false,
                      "says the place is temporary: \(seen())")
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.tempFile.filePath), "the edit stays")
        XCTAssertTrue(EditRecovery.isKept(session.tempFile.directoryPath))
        let directory = session.tempFile.directoryPath
        let inAWeek = Date().addingTimeInterval(7 * 24 * 60 * 60)
        XCTAssertEqual(TempOpenJanitor.staleDirectories([directory], now: inAWeek,
                                                        modificationDate: { _ in Date() },
                                                        isKept: EditRecovery.isKept), [],
                       "the sweep skips it")
    }

    /// The editor quit while the archive was in use: the retry waits with the session's end
    /// pending. A save after the archive is free asks once, and No ends the session and removes
    /// its folder -- No at the editor's exit, as in 7zFM (review 5, finding 6).
    func testARetryThatEndsTheSessionEndsItAfterTheSavesQuestion() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)
        let archiveFolder = try XCTUnwrap(panel.currentFolderForContext())
        let (answerer, seen) = answerBoxes(update: { false })
        addTeardownBlock { answerer.invalidate() }

        let parking = try XCTUnwrap(PanelViewController.parkPanels(showing: archiveFolder))
        session.offerUpdate(finishAfterwards: true)             // the editor quit: waits
        XCTAssertEqual(seen(), [], "nothing asked while the archive is in use")
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.tempFile.filePath))
        parking.release()
        session.offerUpdate(finishAfterwards: false)            // a save, before the retry's tick
        XCTAssertEqual(seen().filter { $0.contains("was modified") }.count, 1, "\(seen())")
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.tempFile.directoryPath),
                       "the session ended with the answer")
        _ = wait(for: "a second question that must not come", timeout: 1.5) {
            seen().filter { $0.contains("was modified") }.count > 1
        }
        XCTAssertEqual(seen().filter { $0.contains("was modified") }.count, 1, "\(seen())")
    }

    /// When the file cannot be moved (its folder takes no change) it is copied, the copy checked,
    /// and the message names the copy (review 6, finding 4).
    func testAKeptEditThatCannotMoveIsCopied() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: true),
                                        window: b.window)
        let directory = session.tempFile.directoryPath
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory)
        }
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }

        session.finishAtShutdown()
        let path = seen().last?.components(separatedBy: "\n\n").last ?? ""
        XCTAssertTrue(path.hasPrefix(recoveryFolder + "/"), "the copy is named: \(seen())")
        XCTAssertEqual(FileManager.default.contents(atPath: path), Data("edited\n".utf8))
        XCTAssertFalse(seen().last?.contains(MacTerm.keptInTemporaryFolder.title) ?? true)
        XCTAssertFalse(seen().last?.contains(MacTerm.keptInTemporaryFolderMoveNow.title) ?? true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: recoveryFolder),
                       [(path as NSString).lastPathComponent], "no partial copy is left")
    }

    /// A save while the update's progress window is up is not taken for the one the update read:
    /// the session is not ended, the newer save is offered after it (review 6, finding 1).
    func testASaveDuringTheUpdateIsOfferedAfterIt() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)
        var savedDuringUpdate = false
        TempOpenSession.willUpdateForTesting = { session in
            guard !savedDuringUpdate else { return }
            savedDuringUpdate = true
            try? Data("edited twice\n".utf8).write(to: URL(fileURLWithPath: session.tempFile.filePath))
        }
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }

        session.offerUpdate(finishAfterwards: true)             // the editor quit: Yes
        XCTAssertTrue(savedDuringUpdate)
        XCTAssertEqual(seen().filter { $0.contains("was modified") }.count, 2,
                       "the newer save is offered: \(seen())")
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.tempFile.directoryPath),
                       "ends once the newer save went in")
    }

    /// A quit while an edited item's question is up is held; if the app ends anyway, the edit is
    /// kept, not lost to the next launch's sweep (review 6, finding 2).
    func testAQuitDuringAnEditedItemsQuestionKeepsTheEdit() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        var reply: NSApplication.TerminateReply?
        let (answerer, seen) = answerBoxes(update: {
            reply = delegate.terminateReply(systemQuit: true)   // a logout, under the question
            session.finishAtTermination()                       // the app ends anyway
            return true
        })
        addTeardownBlock { answerer.invalidate() }

        session.offerUpdate(finishAfterwards: false)
        XCTAssertEqual(reply, .terminateCancel, "the quit is held while the question is up")
        XCTAssertEqual(seen().count, 1, "nothing more is asked: \(seen())")
        let kept = try FileManager.default.contentsOfDirectory(atPath: recoveryFolder)
        XCTAssertEqual(kept, ["readme.txt"])
        XCTAssertEqual(FileManager.default.contents(atPath: recoveryFolder + "/readme.txt"), Data("edited\n".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.tempFile.directoryPath))
        XCTAssertEqual(delegate.terminateReply(systemQuit: true), .terminateNow, "free once it is answered")
    }

    /// The panel leaves the item's (nested) archive while its question is up: Yes cannot go into
    /// a copy that is gone, so the edit is kept and its path shown (review 6, finding 3).
    func testLeavingTheArchiveDuringTheQuestionKeepsTheEdit() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)
        let archiveObject = try XCTUnwrap(panel.currentFolderForContext()?.archive)
        let before = try Data(contentsOf: URL(fileURLWithPath: archive))
        let (answerer, seen) = answerBoxes(update: {
            TempOpenManager.shared.finishSessions(inside: archiveObject)
            return true
        })
        addTeardownBlock { answerer.invalidate() }

        session.offerUpdate(finishAfterwards: false)
        XCTAssertEqual(seen().filter { $0.contains("was modified") }.count, 1, "\(seen())")
        assertKept(session, message: seen().last)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: archive)), before, "no update went in")
    }

    /// Nothing can be placed in Recovered Edits and the temp folder takes no marker either: the
    /// message says to move the file now, since the launch sweep may take it (review 7, finding 5).
    func testAKeptEditThatCannotBeMarkedSaysToMoveItNow() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: true),
                                        window: b.window)
        let directory = session.tempFile.directoryPath
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory)
        }
        EditRecovery.directoryOverride = "/dev/null/recovered"      // cannot be created
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }

        session.finishAtShutdown()
        XCTAssertTrue(seen().last?.contains(session.tempFile.filePath) ?? false, "\(seen())")
        XCTAssertTrue(seen().last?.hasSuffix(MacTerm.keptInTemporaryFolderMoveNow.title) ?? false, "\(seen())")
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.tempFile.filePath), "the edit stays")
    }

    /// The panel leaves the archive while a question is up and the user says No. At the editor's
    /// exit the No ends the session quietly, as in 7zFM (review 7, finding 3); at a save while the
    /// editor still runs the file is kept and its path shown, since later saves can go nowhere
    /// (review 8, finding 1).
    func testNoAfterTheArchiveClosed() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let atExit = try editedSession(in: panel, archive: archive, window: b.window)
        let atSave = try editedSession(in: panel, archive: archive, window: b.window)
        // What finishSessions(inside:) does to the session whose question is up (calling it
        // would also end the other session here, opening its question inside the answerer).
        var asking = atExit
        let (answerer, seen) = answerBoxes(update: {
            asking.archiveWillClose()
            return false
        })
        addTeardownBlock { answerer.invalidate() }

        atExit.offerUpdate(finishAfterwards: true)              // the editor quit
        _ = wait(for: "a box that must not come", timeout: 1) { seen().count > 1 }
        XCTAssertEqual(seen().count, 1, "only the question: \(seen())")
        XCTAssertFalse(FileManager.default.fileExists(atPath: atExit.tempFile.directoryPath), "ended")
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: recoveryFolder)) ?? [], [],
                       "nothing kept")

        asking = atSave
        atSave.offerUpdate(finishAfterwards: false)             // a save, the editor still open
        XCTAssertEqual(seen().count, 3, "the question, then 3010: \(seen())")
        assertKept(atSave, message: seen().last)
    }

    /// The kept file never replaces anything in Recovered Edits: not a file that took its name,
    /// not a dangling symlink (review 8, finding 2). The temp folder is not left marked once the
    /// file is in place (finding 4).
    func testAKeptEditTakesTheNextFreeName() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, writeBack: .readOnly(warned: true),
                                        window: b.window)
        try FileManager.default.createDirectory(atPath: recoveryFolder, withIntermediateDirectories: true)
        try Data("older\n".utf8).write(to: URL(fileURLWithPath: recoveryFolder + "/readme.txt"))
        try FileManager.default.createSymbolicLink(atPath: recoveryFolder + "/readme 2.txt",
                                                   withDestinationPath: recoveryFolder + "/nowhere")
        let (answerer, seen) = answerBoxes(update: { true })
        addTeardownBlock { answerer.invalidate() }

        session.finishAtShutdown()
        assertKept(session, message: seen().last, as: "readme 3.txt")
        XCTAssertEqual(FileManager.default.contents(atPath: recoveryFolder + "/readme.txt"), Data("older\n".utf8))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: recoveryFolder + "/readme 2.txt"),
                       recoveryFolder + "/nowhere")
        XCTAssertFalse(EditRecovery.isKept(session.tempFile.directoryPath))
    }

    /// A quit held by an edited item's question brings that question forward, with its window
    /// (review 7, finding 2).
    func testAHeldQuitBringsTheQuestionForward() throws {
        let b = makeWindow()
        let folder = try scratchFolder()
        let archive = folder + "/test.7z"
        try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/test.7z", toPath: archive)
        let panel = b.focusedPanel
        bind(panel, to: archive)
        let session = try editedSession(in: panel, archive: archive, window: b.window)
        let other = makeWindow()
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        var reply: NSApplication.TerminateReply?
        var frontAfterQuit: NSWindow?
        let (answerer, _) = answerBoxes(update: {
            other.window?.orderFront(nil)                       // the user went to another window
            b.window?.orderBack(nil)
            reply = delegate.terminateReply(systemQuit: true)
            let mine = Set([ObjectIdentifier(b.window!), ObjectIdentifier(other.window!)])
            frontAfterQuit = NSApp.orderedWindows.first { mine.contains(ObjectIdentifier($0)) }
            return false
        })
        addTeardownBlock { answerer.invalidate() }

        session.offerUpdate(finishAfterwards: false)
        XCTAssertEqual(reply, .terminateCancel)
        XCTAssertTrue(frontAfterQuit === b.window, "the question's window comes forward")
    }
}

/// Just enough of a drag for the drop handlers: a pasteboard, nothing else.
private final class StubDraggingInfo: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    init(pasteboard: NSPasteboard) { draggingPasteboard = pasteboard }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .every }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
                                classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
