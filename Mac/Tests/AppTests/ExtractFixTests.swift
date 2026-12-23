// ExtractFixTests.swift -- Copy / toolbar Extract out of an open archive (mac/extractfix, taken
// over from yrambler2001/7zip-macos 1.3.0 and fitted to Zipwerk's Mac-look Copy dialog):
//
//   1. the proposed destination is the archive's folder (Reduce_Path_To_RealFileSystemPath with
//      one panel), not the archive's own path;
//   2. a destination that runs through a file (the archive itself, "x.zip/") is refused instead
//      of reaching the engine as "errno=20 : Not a directory";
//   3. the Copy dialog carries the Extract dialog's sub-folder row (checked, named after the
//      archive) when it extracts out of an archive (docs/parity.md).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class ExtractFixTests: AppHostTestCase {

    override var screenshotPrefix: String { "extractfix" }

    private var controllers: [MainWindowController] = []
    private var scratchDirectories: [String] = []
    private var saved: [String: Any] = [:]

    override func setUpWithError() throws {
        try super.setUpWithError()
        saved = Settings.domainContents()
    }

    override func tearDown() {
        while NSApp.modalWindow != nil { NSApp.abortModal() }
        for controller in controllers { controller.window?.close() }
        controllers = []
        for path in scratchDirectories { try? FileManager.default.removeItem(atPath: path) }
        scratchDirectories = []
        Settings.replaceDomainContents(with: saved)
        super.tearDown()
    }

    // MARK: helpers

    private func makeScratch(_ name: String) -> String {
        let path = (TestPaths.artifacts as NSString).appendingPathComponent("extractfix-\(name)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        scratchDirectories.append(path)
        return path
    }

    /// `<dir>/dvr1.zip` holding a.txt and b.txt, opened in a one-panel window, a.txt selected.
    private func openArchive(in dir: String) throws -> (MainWindowController, PanelViewController) {
        let source = dir + "/src"
        try FileManager.default.createDirectory(atPath: source, withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt"] {
            XCTAssertTrue(FileManager.default.createFile(atPath: source + "/" + name, contents: Data(name.utf8)))
        }
        let options = SZUpdateOptions.options(archivePath: dir + "/dvr1.zip")
        options.formatName = "zip"
        _ = try SZUpdater.update(with: options, sourcePaths: [source + "/a.txt", source + "/b.txt"], progress: nil)

        Settings.numPanels = 1
        Settings.setListMode(3, 0)
        let controller = MainWindowController()
        controllers.append(controller)
        controller.window?.setContentSize(NSSize(width: 1000, height: 600))
        controller.showWindow(nil)
        let panel = controller.focusedPanel
        var done = false
        panel.navigate(to: dir) { _ in done = true }
        XCTAssertTrue(wait(for: "panel bound to \(dir)") { done })
        let zip = try XCTUnwrap(panel.rows.first { $0.name == "dvr1.zip" })
        panel.openRow(zip, insideOnly: false, formatHint: nil)
        XCTAssertTrue(wait(for: "inside dvr1.zip") { panel.currentPath.hasSuffix("dvr1.zip/") && !panel.rows.isEmpty })
        let index = try XCTUnwrap(panel.rows.firstIndex { $0.name == "a.txt" })
        panel.tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        return (controller, panel)
    }

    /// `<dir>/a.txt` in a one-panel window, selected.
    private func openFolder(_ dir: String) throws -> MainWindowController {
        XCTAssertTrue(FileManager.default.createFile(atPath: dir + "/a.txt", contents: Data("a".utf8)))
        Settings.numPanels = 1
        Settings.setListMode(3, 0)
        let controller = MainWindowController()
        controllers.append(controller)
        controller.showWindow(nil)
        let panel = controller.focusedPanel
        var done = false
        panel.navigate(to: dir) { _ in done = true }
        XCTAssertTrue(wait(for: "panel bound to \(dir)") { done })
        let index = try XCTUnwrap(panel.rows.firstIndex { $0.name == "a.txt" })
        panel.tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        return controller
    }

    /// An operation that goes wrong keeps a window open, its messages or a question, and `present` would
    /// not return: after 10 s it is closed, so that the test fails and the run goes on.
    private func closingLeftOverWindows() -> Timer {
        let watchdog = Timer(timeInterval: 10, repeats: true) { _ in
            OperationRunner.cancelActiveOperations()
            if NSApp.modalWindow != nil { NSApp.stopModal() }
        }
        RunLoop.main.add(watchdog, forMode: .common)
        return watchdog
    }

    private func views<T: NSView>(_ type: T.Type, in root: NSView?) -> [T] {
        guard let root else { return [] }
        return root.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] } + root.subviews.flatMap { views(type, in: $0) }
    }

    private struct CopyDialogParts {
        let combo: NSComboBox
        let nameField: NSTextField?
        let nameBox: NSButton?
        let ok: NSButton
    }

    private func parts(of window: NSWindow) throws -> CopyDialogParts {
        let content = window.contentView
        let combo = try XCTUnwrap(views(NSComboBox.self, in: content).first)
        let nameField = views(NSTextField.self, in: content).first {
            $0.isEditable && !($0 is NSComboBox) && !($0 is NSSecureTextField)
        }
        let boxTitle = MacTerm.intoNewFolder.title(windows: "")
        let nameBox = views(NSButton.self, in: content).first { $0.title == boxTitle }
        // The confirming button is named after the operation (MacForm.confirmButton).
        let ok = try XCTUnwrap(views(NSButton.self, in: content).first { $0.title == Lang.text(6000, "Copy") })
        return CopyDialogParts(combo: combo, nameField: nameField, nameBox: nameBox, ok: ok)
    }

    // MARK: 1 + 3: the proposal and the sub-folder row

    func testExtractFromArchiveProposesTheArchiveFolderAndASubfolder() throws {
        let dir = makeScratch("proposal")
        let (controller, _) = try openArchive(in: dir)

        var seen: (path: String, name: String?, box: Bool?, nameShown: Bool?)?
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            _ = self.attach(window, "copy-extract-subfolder")
            seen = (parts.combo.stringValue, parts.nameField?.stringValue, parts.nameBox.map { $0.state == .on },
                    parts.nameField.map { !$0.isHidden })
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown, "the Copy dialog came up")
        XCTAssertEqual(seen?.path, dir + "/", "the archive's folder, not \(dir)/dvr1.zip/")
        XCTAssertEqual(seen?.name, "dvr1", "GetSubFolderNameForExtract of the archive")
        XCTAssertEqual(seen?.box, true, "the sub-folder box starts checked")
        XCTAssertEqual(seen?.nameShown, true, "the name edit is shown while the box is checked")

        XCTAssertTrue(wait(for: "a.txt extracted into dvr1/") {
            FileManager.default.fileExists(atPath: dir + "/dvr1/a.txt")
        })
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir + "/dvr1/b.txt"), "only the selection")
        XCTAssertEqual(Settings.copyHistory.first, dir + "/", "the history keeps the folder, not the sub-folder")
    }

    func testUncheckedSubfolderExtractsIntoThePathAsTyped() throws {
        let dir = makeScratch("unchecked")
        let (controller, _) = try openArchive(in: dir)
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window), let box = parts.nameBox else {
                return XCTFail("Copy dialog controls")
            }
            box.performClick(nil)
            XCTAssertEqual(parts.nameField?.isHidden, true, "unchecking hides the name, as in Extract")
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertTrue(wait(for: "a.txt extracted next to the archive") {
            FileManager.default.fileExists(atPath: dir + "/a.txt")
        })
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir + "/dvr1"))
    }

    // MARK: 2: a path through the archive file

    func testDestinationInsideTheArchiveFileIsRefused() throws {
        let dir = makeScratch("errno20")
        let (controller, _) = try openArchive(in: dir)
        let zipData = try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip"))
        recordedBoxes = []
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            parts.nameBox?.performClick(nil)                  // no sub-folder: the path alone
            parts.combo.stringValue = dir + "/dvr1.zip/"      // what the port used to propose
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertTrue(wait(for: "the error box") { !self.recordedBoxes.isEmpty })
        XCTAssertTrue(recordedBoxes.contains { $0.text.contains("Cannot create folder") },
                      "boxes: \(recordedBoxes.map(\.text))")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip")), zipData, "the archive is untouched")
    }

    func testDestinationOverTheOpenArchiveIsRefused() throws {
        let dir = makeScratch("ontoarc")
        let (controller, _) = try openArchive(in: dir)
        let zipData = try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip"))
        recordedBoxes = []
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            parts.nameBox?.performClick(nil)
            parts.combo.stringValue = dir + "/dvr1.zip"       // no separator: "copy a.txt as dvr1.zip"
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertTrue(wait(for: "the error box") { !self.recordedBoxes.isEmpty })
        XCTAssertTrue(recordedBoxes.contains { $0.text.contains("Cannot copy files onto itself") },
                      "boxes: \(recordedBoxes.map(\.text))")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip")), zipData, "the archive is untouched")
    }

    // MARK: Reduce_Path_To_RealFileSystemPath

    func testRealFileSystemFolder() throws {
        let dir = makeScratch("reduce")
        let zip = dir + "/x.zip"
        XCTAssertTrue(FileManager.default.createFile(atPath: zip, contents: Data([0])))
        XCTAssertEqual(MainWindowController.realFileSystemFolder(zip + "/sub/inner.7z/"), dir + "/")
        XCTAssertEqual(MainWindowController.realFileSystemFolder(dir), dir + "/")
        XCTAssertEqual(MainWindowController.realFileSystemFolder(dir + "/"), dir + "/")
        XCTAssertEqual(MainWindowController.realFileSystemFolder("/no/such/path/at/all/"), "/")
        XCTAssertTrue(MainWindowController.runsThroughFile(zip + "/"))
        XCTAssertTrue(MainWindowController.runsThroughFile(zip + "/sub/deeper"))
        XCTAssertFalse(MainWindowController.runsThroughFile(dir + "/new/folder/"))
        XCTAssertFalse(MainWindowController.runsThroughFile(dir))
    }

    // MARK: the plain dialog stays plain

    func testCopyBetweenFileSystemFoldersHasNoSubfolderRow() throws {
        let dir = makeScratch("plain")
        let controller = try openFolder(dir)
        var proposal: String?
        var hasBox = true
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            proposal = parts.combo.stringValue
            hasBox = parts.nameBox != nil
            self.views(NSButton.self, in: window.contentView).first { $0.keyEquivalent == "\u{1b}" }?.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertFalse(hasBox, "no sub-folder row for a copy between folders")
        XCTAssertEqual(proposal, dir + "/", "a file-system folder proposes itself")
    }

    /// A name typed behind the folder is the name of the copy (CApp::OnCopy, 01 §3.10 step 5); it used
    /// to be taken as a folder, which is not there.
    func testANameTypedBehindTheFolderIsTheNameOfTheCopy() throws {
        let dir = makeScratch("newname")
        let controller = try openFolder(dir)
        let watchdog = closingLeftOverWindows()
        defer { watchdog.invalidate() }
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            parts.combo.stringValue = dir + "/b.txt"
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertEqual(try String(contentsOfFile: dir + "/b.txt", encoding: .utf8), "a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir + "/a.txt"), "a copy, not a move")
    }

    /// Without the "/" behind it, the path of an archive is the name of a file to replace: refused while a
    /// panel, here the one of another window, is inside that archive.
    func testAnArchiveInAPanelIsNotReplaced() throws {
        let dir = makeScratch("inapanel")
        _ = try openArchive(in: dir)
        let zipData = try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip"))
        let controller = try openFolder(makeScratch("inapanel-source"))
        let watchdog = closingLeftOverWindows()
        defer { watchdog.invalidate() }
        recordedBoxes = []
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            parts.combo.stringValue = dir + "/dvr1.zip"
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertTrue(wait(for: "the error box") { !self.recordedBoxes.isEmpty })
        XCTAssertEqual(recordedBoxes.map(\.text), [Lang.text(6008, "The operation is not supported.")])
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip")), zipData, "the archive is untouched")
    }

    func testARelativePathWithTheSubfolderIsResolvedAndRemembered() throws {
        let dir = makeScratch("relative")
        let (controller, _) = try openArchive(in: dir)
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            parts.combo.stringValue = "out"                   // relative, no trailing separator
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertTrue(wait(for: "a.txt extracted into out/dvr1/") {
            FileManager.default.fileExists(atPath: dir + "/out/dvr1/a.txt")
        })
        XCTAssertEqual(Settings.copyHistory.first, dir + "/out/", "the resolved folder, as every other entry")
    }

    func testAFolderThroughTheArchiveFileIsRefusedWithTheSubfolderToo() throws {
        let dir = makeScratch("errno20sub")
        let (controller, _) = try openArchive(in: dir)
        let zipData = try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip"))
        recordedBoxes = []
        let shown = ModalProbe.present({ controller.performCopyOrMove(move: false, copyToSame: false) }) { window in
            guard let parts = try? self.parts(of: window) else { return XCTFail("Copy dialog controls") }
            parts.combo.stringValue = dir + "/dvr1.zip/"      // the box stays checked
            parts.ok.performClick(nil)
        }
        XCTAssertTrue(shown)
        XCTAssertTrue(wait(for: "the error box") { !self.recordedBoxes.isEmpty })
        XCTAssertTrue(recordedBoxes.contains { $0.text.contains("Cannot create folder") },
                      "boxes: \(recordedBoxes.map(\.text))")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: dir + "/dvr1.zip")), zipData, "the archive is untouched")
    }
}
