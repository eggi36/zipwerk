// ProgressCompactTests.swift -- the progress window laid out the Mac way: status, path, bar,
// "done / total · remaining", Pause / Cancel; the Windows values of IDD_PROGRESS 97 under
// "Details" (01b §4.17).

import AppKit
import XCTest
import SevenZipKit
@testable import SevenZipAppHost

final class ProgressCompactTests: AppHostTestCase {

    private var dialogs: [ProgressDialog] = []

    override func tearDown() {
        for d in dialogs { d.window.orderOut(nil) }
        dialogs.removeAll()
        Settings.setBool(false, ProgressDialog.detailsKey)
        super.tearDown()
    }

    private func make(compression: Bool = true) -> ProgressDialog {
        let progress = ProgressDialog(title: Lang.text(3300, "Extracting"), showCompressionInfo: compression)
        dialogs.append(progress)
        var s = ProgressSnapshot()
        s.totalBytes = 48 << 20
        s.completedBytes = 17 << 20
        s.totalFiles = 120
        s.currentFiles = 41
        s.inSize = 17 << 20
        s.outSize = 9 << 20
        s.status = .extracting
        s.filePath = "Photos/2025/Summer holiday/IMG_4711.heic"
        s.titleFileName = "IMG_4711.heic"
        s.elapsed = 3.2
        progress.update(s)
        progress.window.orderFront(nil)
        progress.window.contentView?.layoutSubtreeIfNeeded()
        return progress
    }

    private func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    private func visibleTexts(_ window: NSWindow) -> [String] {
        views(window.contentView!).compactMap { v -> String? in
            guard let f = v as? NSTextField, !f.isHiddenOrHasHiddenAncestor, !f.stringValue.isEmpty else { return nil }
            // a hidden NSGridRow hides its cells by their own frames, not isHidden
            guard f.frame.height > 0, f.visibleRect.height > 0 else { return nil }
            return f.stringValue
        }
    }

    private func button(_ title: String, _ window: NSWindow) -> NSButton? {
        views(window.contentView!).compactMap { $0 as? NSButton }.first { $0.title == title }
    }

    private func disclosure(_ window: NSWindow) throws -> NSButton {
        try XCTUnwrap(views(window.contentView!).compactMap { $0 as? NSButton }
            .first { $0.accessibilityIdentifier() == "progressDetails" })
    }

    /// Finished with messages, the window has a Close button on Return and no Cancel. Esc closes it
    /// too, also outside a modal session of its own (the window-modal loop of a file-manager window).
    func testEscClosesAFinishedWindowOutsideAModalSession() throws {
        final class Delegate: NSObject, ProgressDialogDelegate {
            var closeRequests = 0
            func progressDialog(_ dialog: ProgressDialog, didSetPaused paused: Bool) {}
            func progressDialog(_ dialog: ProgressDialog, didSetBackground background: Bool) {}
            func progressDialogDidConfirmCancel(_ dialog: ProgressDialog) {}
            func progressDialogDidRequestClose(_ dialog: ProgressDialog) { closeRequests += 1 }
        }
        let progress = make()
        let delegate = Delegate()
        progress.delegate = delegate
        progress.operationDidFinish(hasMessages: true)
        XCTAssertNil(NSApp.modalWindow)
        let esc = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: progress.window.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        progress.window.keyDown(with: esc)
        XCTAssertEqual(delegate.closeRequests, 1)
    }

    func testCompactByDefaultWithTheSummaryLine() throws {
        let progress = make()
        let window = progress.window
        XCTAssertFalse(progress.isShowingDetails)
        let texts = visibleTexts(window)
        XCTAssertTrue(texts.contains("Extracting"), "\(texts)")
        XCTAssertTrue(texts.contains("17408 KB / 49152 KB · Remaining time: 00:00:05"), "\(texts)")
        XCTAssertFalse(texts.contains("Speed:"), "the Windows values are under Details: \(texts)")
        XCTAssertFalse(button("Pause", window)?.isHiddenOrHasHiddenAncestor ?? true)
        XCTAssertFalse(button("Cancel", window)?.isHiddenOrHasHiddenAncestor ?? true)
        XCTAssertTrue(button("Background", window)?.isHiddenOrHasHiddenAncestor ?? false)
        XCTAssertLessThan(window.frame.height, 230, "compact: \(window.frame)")
        try shot(window, "progress-compact")
    }

    func testDetailsShowEveryWindowsValueAndAreRemembered() throws {
        let progress = make()
        let window = progress.window
        let before = window.frame
        try disclosure(window).performClick(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(progress.isShowingDetails)
        XCTAssertGreaterThan(window.frame.height, before.height + 60)
        XCTAssertEqual(window.frame.maxY, before.maxY, accuracy: 1, "the top edge stays")
        let texts = visibleTexts(window)
        for label in ["Elapsed time:", "Remaining time:", "Files:", "Total size:", "Speed:", "Processed:",
                      "Compressed size:", "Compression ratio:", "00:00:03", "00:00:05", "41", " / 120", "52%"] {
            XCTAssertTrue(texts.contains(label), "\(label) in \(texts)")
        }
        XCTAssertFalse(texts.contains("Errors:"), "no Errors row before a message: \(texts)")
        XCTAssertFalse(button("Background", window)?.isHiddenOrHasHiddenAncestor ?? true)
        try shot(window, "progress-details")
        XCTAssertTrue(Settings.bool(ProgressDialog.detailsKey))
        let next = make()
        XCTAssertTrue(next.isShowingDetails, "remembered for the next operation")
    }

    /// The details reach the right edge as the bar does, also in a widened window: the right half's
    /// values end where the bar ends, and Background is as wide as the bar.
    func testDetailsFillTheWidthOfAWideWindow() throws {
        let progress = make()
        let window = progress.window
        try disclosure(window).performClick(nil)
        var frame = window.frame
        frame.size.width += 240
        window.setFrame(frame, display: true)
        window.contentView?.layoutSubtreeIfNeeded()
        let content = try XCTUnwrap(window.contentView)
        func box(_ view: NSView) -> NSRect { view.convert(view.bounds, to: content) }
        let bar = try XCTUnwrap(views(content).first { $0 is WinProgressBar })
        let texts = views(content).compactMap { $0 as? NSTextField }
        let speed = try XCTUnwrap(texts.first { $0.stringValue == "Speed:" })
        let elapsed = try XCTUnwrap(texts.first { $0.stringValue == "Elapsed time:" })
        // the right half's values: the widest of them ends at the bar's right edge
        let rightValues = texts.filter {
            !$0.stringValue.isEmpty && !$0.stringValue.hasSuffix(":") && box($0).minX > box(speed).maxX
        }
        XCTAssertFalse(rightValues.isEmpty)
        let rightEdge = rightValues.map { box($0).maxX }.max() ?? 0
        XCTAssertEqual(rightEdge, box(bar).maxX, accuracy: 4, "right values end with the bar: \(rightEdge) vs \(box(bar))")
        XCTAssertEqual(box(elapsed).minX, box(bar).minX, accuracy: 4, "the left half starts with the bar")
        let leftRowEnd = try XCTUnwrap(texts.filter {
            box($0).maxX < box(speed).minX && abs(box($0).midY - box(elapsed).midY) < 3
        }.map { box($0).maxX }.max(), "the Elapsed row's left half")
        let gap = box(speed).minX - leftRowEnd
        XCTAssertGreaterThanOrEqual(gap, 23, "at least 24 pt between the halves")
        let background = try XCTUnwrap(button("Background", window))
        XCTAssertEqual(box(background).width, box(bar).width, accuracy: 4, "Background is as wide as the bar")
        try shot(window, "progress-details-wide")
    }

    /// Collapsing the details lets the window narrow to the compact floor again.
    func testCollapsedDetailsDoNotHoldTheWindowWide() throws {
        Settings.setBool(true, ProgressDialog.detailsKey)
        let progress = make()
        let window = progress.window
        XCTAssertTrue(progress.isShowingDetails)
        try disclosure(window).performClick(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertFalse(progress.isShowingDetails)
        XCTAssertEqual(window.contentMinSize.width, 460, accuracy: 1,
                       "the floor is the compact window's, not the hidden details'")
    }

    /// A long path shortens in the label; showing the details does not widen the window to it.
    func testALongPathDoesNotWidenTheWindowWhenDetailsOpen() throws {
        let progress = make()
        let window = progress.window
        var s = ProgressSnapshot()
        s.totalBytes = 48 << 20
        s.completedBytes = 20 << 20
        s.status = .extracting
        s.filePath = Array(repeating: "a very long folder name", count: 30).joined(separator: "/") + "/file.bin"
        progress.update(s)
        window.contentView?.layoutSubtreeIfNeeded()
        let before = window.frame.width
        try disclosure(window).performClick(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(progress.isShowingDetails)
        let label = try XCTUnwrap(views(window.contentView!).compactMap { $0 as? NSTextField }
            .first { $0.stringValue.hasSuffix("file.bin") }, "the file-name label")
        let pathFloor = label.intrinsicContentSize.width + 2 * DialogKit.margin
        XCTAssertGreaterThan(pathFloor, before + 20, "the test needs a path wider than the window")
        XCTAssertLessThan(window.contentMinSize.width, pathFloor - 20, "the floor is not the path's width")
        XCTAssertLessThan(window.frame.width, pathFloor - 20, "no jump to the path's width: \(before) -> \(window.frame.width)")
    }

    func testMessagesShowTheListAndTheErrorsRow() throws {
        let progress = make()
        let window = progress.window
        let before = window.frame.height
        var s = ProgressSnapshot()
        s.totalBytes = 100
        s.completedBytes = 100
        s.elapsed = 5
        s.messages = ["Data error : notes.txt", "CRC failed : photo.heic"]
        progress.update(s)
        progress.operationDidFinish(hasMessages: true)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(window.frame.height, before + 40, "room for the messages (the empty status lines go)")
        XCTAssertEqual(button("Close", window)?.isHiddenOrHasHiddenAncestor, false)
        try disclosure(window).performClick(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        let texts = visibleTexts(window)
        XCTAssertTrue(texts.contains("Errors:") && texts.contains("2"), "\(texts)")
        XCTAssertTrue(texts.contains("100 / 100"), "no remaining time once finished: \(texts)")
        try shot(window, "progress-messages")
    }

    private func shot(_ window: NSWindow, _ name: String) throws {
        let frameView = try XCTUnwrap(window.contentView?.superview)
        frameView.layoutSubtreeIfNeeded()
        frameView.displayIfNeeded()
        let rep = try XCTUnwrap(frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds))
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(atPath: TestPaths.screenshots, withIntermediateDirectories: true)
        try png.write(to: URL(fileURLWithPath: TestPaths.screenshots).appendingPathComponent("\(name).png"))
    }
}
