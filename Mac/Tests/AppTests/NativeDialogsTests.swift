// NativeDialogsTests.swift -- no dialog keeps the Windows look (the user's request, 2026-12-06):
// no "..." browse button, no group box, the Options pages laid out with Auto Layout, and every
// control a page had before still on it.

import XCTest
import AppKit
@testable import SevenZipAppHost

final class NativeDialogsTests: AppHostTestCase {

    private func all(_ view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(all)
    }

    func testOptionsPagesHaveNoWindowsPieces() {
        let controller = OptionsWindowController.shared
        guard let window = controller.window else { return XCTFail("no Options window") }
        _ = ModalProbe.present({ OptionsWindowController.showOptions() }) { _ in }
        defer { ModalProbe.close(window) }
        for index in 0..<controller.pageCount {
            controller.selectPage(index)
            window.contentView?.layoutSubtreeIfNeeded()
            guard let content = window.contentView else { return XCTFail("no content") }
            let views = all(content)
            let buttons = views.compactMap { $0 as? NSButton }
            XCTAssertFalse(buttons.contains { $0.title == "..." }, "page \(index) has a \"...\" button")
            XCTAssertFalse(views.contains { $0 is WinGroupBox && !$0.isHidden }, "page \(index) has a group box")
            // Every visible control lies inside the window.
            // The page's content needs no more height than the page has (the 7-Zip page was
            // squeezed until its rows overlapped).
            if let tab = views.compactMap({ $0 as? NSTabView }).first, let page = tab.selectedTabViewItem?.view,
               let form = page.subviews.first {
                XCTAssertLessThanOrEqual(form.fittingSize.height + 12, page.bounds.height + 0.5,
                                         "page \(index): its content is taller than the page")
            }
            for view in views where !view.isHiddenOrHasHiddenAncestor && (view is NSControl || view is NSScrollView)
                && view.enclosingScrollView == nil {
                let frame = view.convert(view.bounds, to: nil)
                XCTAssertTrue(content.bounds.insetBy(dx: -1, dy: -1).contains(frame),
                              "page \(index): \(type(of: view)) \(frame) outside \(content.bounds)")
            }
        }
    }

    func testFoldersPageOffersChoose() {
        let controller = OptionsWindowController.shared
        guard let window = controller.window else { return XCTFail("no Options window") }
        _ = ModalProbe.present({ OptionsWindowController.showOptions() }) { _ in }
        defer { ModalProbe.close(window) }
        controller.selectPage(2)                                  // IDD_FOLDERS
        let titles = all(window.contentView!).compactMap { ($0 as? NSButton)?.title }
        XCTAssertTrue(titles.contains(MacForm.chooseTitle()), "\(titles)")
        controller.selectPage(3)                                  // IDD_EDIT: three "Choose…"
        let editor = all(window.contentView!).compactMap { ($0 as? NSButton)?.title }
        XCTAssertEqual(editor.filter { $0 == MacForm.chooseTitle() }.count, 3)
    }

    /// A long archive path does not widen the password dialog (it was as wide as the path, empty
    /// on the right): the path is shortened in the middle.
    func testPasswordDialogStaysNarrowForALongPath() {
        var options = PasswordDialog.Options()
        options.subject = "/Users/someone/" + String(repeating: "a-very-long-folder-name/", count: 12) + "archive.7z"
        var width: CGFloat = 0
        XCTAssertTrue(ModalProbe.present({ _ = PasswordDialog.run(options, parent: nil) }) { window in
            width = window.frame.width
        })
        XCTAssertGreaterThan(width, 0)
        options.subject = "a.7z"
        var short: CGFloat = 0
        XCTAssertTrue(ModalProbe.present({ _ = PasswordDialog.run(options, parent: nil) }) { window in
            short = window.frame.width
        })
        // The path line is capped at 360 pt, so a long path adds at most a little over a short one.
        XCTAssertLessThanOrEqual(width, short + 20, "the dialog grew with the path")
        XCTAssertLessThanOrEqual(short, 520, "sized for one password field, not two side by side")
    }

    private let longPath = "/Users/someone/" + String(repeating: "a-very-long-folder-name/", count: 12)
        + String(repeating: "long-file-name-", count: 10) + ".7z"

    private func width(_ present: () -> Void) -> CGFloat {
        var width: CGFloat = 0
        XCTAssertTrue(ModalProbe.present(present) { width = $0.frame.width })
        return width
    }

    /// No heading, path or name widens a dialog beyond a normal Mac dialog.
    func testLongNamesDoNotWidenDialogs() {
        let old = OverwriteDialog.FileInfo(path: longPath, size: 838, time: Date(), isFileSystemFile: false)
        let new = OverwriteDialog.FileInfo(path: longPath, size: 1024, time: Date(), isFileSystemFile: false)
        XCTAssertLessThanOrEqual(width { _ = OverwriteDialog.run(oldFile: old, newFile: new, showExtraButtons: true, parent: nil) },
                                 620, "Overwrite")
        XCTAssertLessThanOrEqual(width { _ = SplitDialog.run(filePath: longPath, path: "/tmp/", parent: nil) }, 640, "Split")
        XCTAssertLessThanOrEqual(width { _ = CopyMoveDialog.run(move: false, value: "/tmp/", history: [],
                                                                info: longPath, parent: nil) }, 640, "Copy")
    }

    /// The free-space read is one per mounted volume at a time: the key is the mount point under
    /// /Volumes, else the folder itself (a hung /net mount must not block the startup volume).
    func testFreeSpaceReadsAreKeyedByVolume() {
        XCTAssertEqual(PanelViewController.volumeKey("/Volumes/nas/a/b"), "/Volumes/nas")
        XCTAssertEqual(PanelViewController.volumeKey("/Volumes/nas"), "/Volumes/nas")
        XCTAssertEqual(PanelViewController.volumeKey("/Users/me"), "/Users/me")
        XCTAssertEqual(PanelViewController.volumeKey("/net/server/share/a"), "/net/server")
        XCTAssertEqual(PanelViewController.volumeKey("/Network/Servers/nas/x"), "/Network/Servers/nas")
    }

    /// The benchmark log (IDT_BENCH_LOG 160) appears with the first pass as a scrolling text of
    /// fixed height whose text is laid out (not a 0 pt document view), inside the window.
    func testBenchmarkLogShowsItsLines() {
        let appeared = ModalProbe.present(timeout: 90, { BenchmarkDialog.run(totalMode: false, parent: nil) }) { window in
            guard let log = window.contentView.map(self.all)?.compactMap({ $0 as? NSTextView })
                    .first(where: { $0.accessibilityLabel() == MacTerm.benchmarkLog.title }),
                  let scroll = log.enclosingScrollView else { return XCTFail("no log view") }
            // The smallest dictionary and one thread, so the first pass is quick under load too
            // (a change restarts the run, BenchmarkDialog.comboChanged).
            let popups = self.all(window.contentView!).compactMap { $0 as? NSPopUpButton }
            XCTAssertNotNil(popups.first { $0.accessibilityIdentifier() == "benchDictionary" })
            XCTAssertNotNil(popups.first { $0.accessibilityIdentifier() == "benchThreads" })
            if let dictionary = popups.first(where: { $0.accessibilityIdentifier() == "benchDictionary" }) {
                dictionary.selectItem(at: 0)
                dictionary.sendAction(dictionary.action, to: dictionary.target)
            }
            if let threads = popups.first(where: { $0.accessibilityIdentifier() == "benchThreads" }) {
                threads.selectItem(at: 0)
                threads.sendAction(threads.action, to: threads.target)
            }
            let deadline = Date().addingTimeInterval(60)
            while (scroll.isHidden || log.string.isEmpty) && Date() < deadline {
                RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.2))
            }
            XCTAssertFalse(scroll.isHidden, "the log appears with the first pass")
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(log.frame.height, 10, "the text view grows with its text")
            XCTAssertGreaterThan(scroll.frame.height, 100)
            let inWindow = scroll.convert(scroll.bounds, to: nil)
            XCTAssertTrue(window.contentView.map { $0.bounds.contains(inWindow) } ?? false, "inside the window")
            DlgSnap.write(window, "bench-log")
        }
        XCTAssertTrue(appeared, "Benchmark never came up")
    }

    /// Add to Archive names its confirming button after what it does (01b §4.19): Create for a
    /// new archive, Add when the name is an archive that is there already.
    func testAddToArchiveSaysCreateOrAdd() throws {
        let folder = NSTemporaryDirectory() + "zipwerk-createoradd-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try "x".write(toFile: folder + "/a.txt", atomically: true, encoding: .utf8)
        // The lookup runs off the main thread and the dialog waits only 0.1 s for it, so on a busy
        // machine (the full suite) the answer can come after the dialog is up: wait for it.
        func title(base: String, expected: String) -> String? {
            var input = CompressDialogInput()
            input.directoryPrefix = folder + "/"
            input.archiveBaseName = folder + "/" + base
            input.itemPaths = [folder + "/a.txt"]
            var found: String?
            _ = ModalProbe.present(timeout: 60, { _ = CompressDialogController.run(input) }) { window in
                func read() -> String? {
                    window.contentView.map(self.all)?.compactMap { $0 as? NSButton }
                        .first { $0.accessibilityIdentifier() == "compressOK" }?.title
                }
                // Wait up to 10 s for the expected title, then 1 s more in which it must stay:
                // a late wrong answer ("Add" for a new name) turns up there instead of after the
                // test has read the title.
                let deadline = Date().addingTimeInterval(10)
                found = read()
                while found != expected && Date() < deadline {
                    RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.05))
                    found = read()
                }
                let settle = Date().addingTimeInterval(1)
                while found == expected && Date() < settle {
                    RunLoop.current.run(mode: .modalPanel, before: Date().addingTimeInterval(0.05))
                    found = read()
                }
            }
            return found
        }
        XCTAssertEqual(title(base: "new", expected: "Create"), "Create")
        try "7z".write(toFile: folder + "/old.7z", atomically: true, encoding: .utf8)
        XCTAssertEqual(title(base: "old", expected: "Add"), "Add")
    }
}
