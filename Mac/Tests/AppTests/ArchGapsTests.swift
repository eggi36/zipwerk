// ArchGapsTests.swift -- the archive-engine gaps of `ai/history/parity.md` "Unfinished" items 7 and
// 13, asserted in the app's own process (`SevenZipAppTests`, see AppHostTestCase):
//
//   * raw properties (IArchiveGetRawProps) are panel columns and Properties lines (01 §3.2, §3.11);
//   * leaving a modified nested archive writes it back into its parent -- going up, binding another
//     path -- with the 3009 question, and a refused, failed or read-only write-back never touches
//     the parent and keeps the modified copy (01 §3.8, CloseOneLevel / OpenParentArchiveFolder).
//
// The questions are app-modal NSAlerts; `AlertAnswerer` clicks the scripted button from a timer
// in the modal run-loop mode, so no synthesized input is needed.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

/// Answers the app-modal alerts that come up while it runs, and records their texts.
private final class AlertAnswerer {
    private(set) var seen: [String] = []
    private let answer: (String) -> String
    private var timer: Timer?
    /// The windows themselves, not their addresses: a freed box's address can be the next one's.
    private var handled: [NSWindow] = []

    init(answer: @escaping (String) -> String) { self.answer = answer }

    func start() {
        let t = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.tick() }
        for mode: RunLoop.Mode in [.modalPanel, .default, .eventTracking] { RunLoop.main.add(t, forMode: mode) }
        timer = t
    }

    func stop() { timer?.invalidate(); timer = nil }

    private func tick() {
        guard let window = NSApp.modalWindow, window.isVisible,
              !handled.contains(where: { $0 === window }) else { return }
        let texts = Self.views(of: NSTextField.self, in: window.contentView).map(\.stringValue)
        let buttons = Self.views(of: NSButton.self, in: window.contentView)
        let text = texts.joined(separator: "\n")
        let title = answer(text)
        guard let button = buttons.first(where: { $0.title == title }) else { return }
        handled.append(window)
        seen.append(text)
        button.performClick(nil)
    }

    private static func views<T: NSView>(of type: T.Type, in root: NSView?) -> [T] {
        guard let root else { return [] }
        var found: [T] = []
        if let match = root as? T { found.append(match) }
        for sub in root.subviews { found += views(of: type, in: sub) }
        return found
    }
}

/// A drag with what the source panel writes for its rows on the pasteboard; the in-process drag
/// session names the source.
private final class PanelDraggingInfo: NSObject, NSDraggingInfo {
    private let pasteboard = NSPasteboard(name: NSPasteboard.Name("archgaps-\(UUID().uuidString)"))
    init(_ writers: [NSPasteboardWriting]) {
        pasteboard.clearContents()
        pasteboard.writeObjects(writers)
        super.init()
    }
    deinit { pasteboard.releaseGlobally() }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { [.copy] }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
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

final class ArchGapsTests: AppHostTestCase {

    override var screenshotPrefix: String { "archgaps" }

    private var controllers: [MainWindowController] = []
    private var scratch = ""
    private var savedNumPanels = 1
    private var savedPanelPaths: [String?] = []
    private var answerer: AlertAnswerer?

    override func setUpWithError() throws {
        try super.setUpWithError()
        savedNumPanels = Settings.numPanels
        savedPanelPaths = [Settings.panelPath(0), Settings.panelPath(1)]
        scratch = (TestPaths.artifacts as NSString).appendingPathComponent("archgaps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: scratch, withIntermediateDirectories: true)
        for name in ["nested.zip", "test.wim", "test.xar"] {
            try FileManager.default.copyItem(atPath: TestPaths.fixtures + "/" + name, toPath: scratch + "/" + name)
        }
    }

    override func tearDown() {
        for controller in controllers {
            controller.window?.toolbar = nil      // see PanelWindowlessErrorTests.tearDown
            controller.window?.close()
        }
        controllers = []
        answerer?.stop()
        answerer = nil
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: scratch + "/nested.zip")
        try? FileManager.default.removeItem(atPath: scratch)
        // panel.md test hygiene: a closing window saved the scratch folder as PanelPath<N>.
        for (i, path) in savedPanelPaths.enumerated() { Settings.setPanelPath(path, i) }
        Settings.numPanels = savedNumPanels
        super.tearDown()
    }

    // MARK: - helpers

    private func makePanel() -> PanelViewController { makeWindow(panels: 1).focusedPanel }

    private func makeWindow(panels: Int) -> MainWindowController {
        Settings.numPanels = panels
        let controller = MainWindowController()
        controllers.append(controller)
        controller.window?.setContentSize(NSSize(width: 1200, height: 800))
        controller.showWindow(nil)
        controller.window?.layoutIfNeeded()
        ActiveContext.register(controller)
        return controller
    }

    private func navigate(_ panel: PanelViewController, to path: String) {
        var done = false
        panel.navigate(to: path) { _ in done = true }
        XCTAssertTrue(wait(for: "panel bound to \(path)") { done })
    }

    private func answer(_ rule: @escaping (String) -> String) {
        let a = AlertAnswerer(answer: rule)
        a.start()
        answerer = a
    }

    private func row(_ panel: PanelViewController, _ name: String) throws -> PanelRow {
        try XCTUnwrap(panel.rows.first { $0.name == name }, "no row \(name) in \(panel.rows.map(\.name))")
    }

    /// Enters nested.zip/test.7z (a temp copy: a zip member has no seekable stream).
    private func enterNested(_ panel: PanelViewController) throws {
        navigate(panel, to: scratch + "/nested.zip")
        panel.openRow(try row(panel, "test.7z"), insideOnly: true, formatHint: nil)
        XCTAssertTrue(wait(for: "inside test.7z") { panel.snapshot?.fullPath.contains("test.7z") ?? false })
    }

    /// What an Edit round does to the nested copy: readme.txt replaced inside it.
    private func editNested(_ panel: PanelViewController, text: String) throws {
        let file = scratch + "/readme.txt"
        try text.write(toFile: file, atomically: true, encoding: .utf8)
        var failure: Error?
        panel.queue.sync {
            do {
                let folder = try XCTUnwrap(panel.folder)
                let index = try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == "readme.txt" })
                try SZTempOpen.updateItem(at: index, of: folder, fromFilePath: file, progress: nil)
            } catch { failure = error }
        }
        if let failure { throw failure }
        XCTAssertTrue(panel.queue.sync { panel.folder?.archive?.tempFileWasChanged ?? false })
    }

    /// readme.txt of test.7z inside nested.zip as it is on disk now.
    private func readmeOnDisk() throws -> String {
        let inner = try SZFolder.folder(forPath: scratch + "/nested.zip/test.7z", passwordDelegate: nil)
        let index = try XCTUnwrap((0..<inner.itemCount).first { inner.nameOfItem(at: $0) == "readme.txt" })
        let temp = try SZTempOpen.extractItem(at: index, of: inner, archiveFilePath: nil, archiveLevelCount: 2,
                                              zoneMode: .none, progress: nil)
        defer { SZTempOpen.removeTemporaryDirectory(atPath: temp.directoryPath) }
        return try String(contentsOfFile: temp.filePath, encoding: .utf8)
    }

    private static let modifiedQuestion = "was modified"

    // MARK: - raw properties (parity D 7)

    func testRawPropertiesAreColumnsAndPropertiesLines() throws {
        let panel = makePanel()
        navigate(panel, to: scratch + "/test.wim")
        let column = try XCTUnwrap(panel.columnsModel.columns.first { $0.propID == .sha1 }, "SHA-1 column")
        XCTAssertTrue(column.visible)
        XCTAssertFalse(panel.columnsModel.columns.contains { $0.propID == .ntSecure }, "NT security hidden")
        let readme = try row(panel, "readme.txt")
        XCTAssertEqual(readme.cells[.sha1], "6e2988371ac7aef631f90a38c9d022794bd8df14")
        XCTAssertEqual(try row(panel, "sub").cells[.sha1], "")

        // Properties (IDM_PROPERTIES 551): the raw line after the folder's own properties
        let snapshot = try XCTUnwrap(panel.snapshot)
        let lines = panel.queue.sync { () -> PanelPropertyLines in
            PanelProperties.build(folder: panel.folder!, itemIndices: [readme.engineIndex],
                                  snapshot: snapshot, level: .min)
        }
        let sha = try XCTUnwrap(lines.names.firstIndex(of: "SHA-1"), "\(lines.names)")
        XCTAssertEqual(lines.values[sha], "6e2988371ac7aef631f90a38c9d022794bd8df14")
        XCTAssertGreaterThan(sha, try XCTUnwrap(lines.names.firstIndex(of: "Size")))

        // sorting by the raw column goes through the folder's raw comparison (CompareItems2)
        panel.sort(by: .sha1, toggle: true)
        XCTAssertEqual(panel.columnsModel.sortID, .sha1)
        let fileHashes = { panel.rows.filter { !$0.isDirectory }.map { $0.cells[.sha1] ?? "" } }
        XCTAssertTrue(wait(for: "sorted by SHA-1") { fileHashes() == fileHashes().sorted(by: { panel.columnsModel.ascending ? $0 < $1 : $0 > $1 }) },
                      "\(fileHashes())")

        navigate(panel, to: scratch + "/test.xar")
        XCTAssertEqual(try row(panel, "readme.txt").cells[.checksum], "6e2988371ac7aef631f90a38c9d022794bd8df14")
        if let window = panel.view.window { _ = attach(window, "archgaps-01-xar-checksum-column") }
    }

    // MARK: - nested write-back (parity D 13)

    func testGoingUpWritesTheModifiedNestedArchiveBack() throws {
        let panel = makePanel()
        answer { $0.contains(Self.modifiedQuestion) ? Lang.text(406, "Yes") : Lang.text(401, "OK") }
        try enterNested(panel)
        try editNested(panel, text: "edited in the panel\n")
        panel.goUp()
        XCTAssertTrue(wait(for: "back in nested.zip") { panel.snapshot?.fullPath.hasSuffix("nested.zip/") ?? false })
        XCTAssertEqual(answerer?.seen.filter { $0.contains(Self.modifiedQuestion) }.count, 1, "\(answerer?.seen ?? [])")
        XCTAssertTrue(answerer?.seen.first?.contains("test.7z") ?? false)
        XCTAssertEqual(try readmeOnDisk(), "edited in the panel\n")
        XCTAssertNotNil(panel.rows.first { $0.name == "test.7z" }, "the parent was reloaded in place")
    }

    func testBindingAnotherPathWritesBackFirst() throws {
        let panel = makePanel()
        answer { $0.contains(Self.modifiedQuestion) ? Lang.text(406, "Yes") : Lang.text(401, "OK") }
        try enterNested(panel)
        try editNested(panel, text: "written back before the bind\n")
        navigate(panel, to: scratch)
        XCTAssertEqual(answerer?.seen.count, 1)
        XCTAssertEqual(try readmeOnDisk(), "written back before the bind\n")
        // re-entering through the path sees the updated parent
        navigate(panel, to: scratch + "/nested.zip/test.7z")
        XCTAssertNotNil(panel.rows.first { $0.name == "readme.txt" && $0.size == 29 })
    }

    /// Up out of a modified nested archive and the window closed at once: the queue asks its question
    /// through the main run loop, while closing waits for the queue.
    func testClosingTheWindowRightAfterUpStillWritesBack() throws {
        let panel = makePanel()
        answer { $0.contains(Self.modifiedQuestion) ? Lang.text(406, "Yes") : Lang.text(401, "OK") }
        try enterNested(panel)
        try editNested(panel, text: "closed on the way up\n")
        panel.goUp()
        controllers.last?.window?.close()
        XCTAssertEqual(answerer?.seen.filter { $0.contains(Self.modifiedQuestion) }.count, 1, "\(answerer?.seen ?? [])")
        XCTAssertEqual(try readmeOnDisk(), "closed on the way up\n")
    }

    /// Two modified levels, the window closed and a Quit chosen at the first question: the quit
    /// waits for the outer level too, although no operation runs between the two.
    func testAQuitWaitsForEveryLevelOfAClosingWindow() throws {
        // outer.zip/nested.zip/test.7z
        let outer = scratch + "/outer.zip"
        let added = try SZUpdater.update(with: SZUpdateOptions.options(archivePath: outer),
                                         pathSpecs: [.literal(scratch + "/nested.zip")], progress: nil)
        XCTAssertTrue(added.failedPaths.isEmpty)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let savedTerminate = delegate.terminateForPendingQuit
        defer {
            // Never the real one while the timer still runs: it would end the test host.
            delegate.terminateForPendingQuit = {}
            if wait(for: "no quit is pending", timeout: 10, until: { !delegate.isQuitPending }) {
                delegate.terminateForPendingQuit = savedTerminate
            }
        }
        var closing = true
        var quitsWhileClosing = 0, quits = 0
        delegate.terminateForPendingQuit = { quits += 1; if closing { quitsWhileClosing += 1 } }

        let panel = makePanel()
        navigate(panel, to: outer)
        panel.openRow(try row(panel, "nested.zip"), insideOnly: true, formatHint: nil)
        XCTAssertTrue(wait(for: "inside nested.zip") { panel.rows.contains { $0.name == "test.7z" } })
        panel.openRow(try row(panel, "test.7z"), insideOnly: true, formatHint: nil)
        XCTAssertTrue(wait(for: "inside test.7z") { panel.rows.contains { $0.name == "readme.txt" } })
        try editNested(panel, text: "two levels\n")

        var replies: [NSApplication.TerminateReply] = []
        answer { text in
            guard text.contains(Self.modifiedQuestion) else { return Lang.text(401, "OK") }
            if replies.isEmpty { replies.append(delegate.terminateReply(systemQuit: false)) }
            return Lang.text(406, "Yes")
        }
        // Between the levels, where a Quit used to go through: this timer only sees the default mode.
        let between = Timer(timeInterval: 0.001, repeats: true) { _ in
            if !OperationRunner.hasActiveOperation, NSApp.modalWindow == nil {
                replies.append(delegate.terminateReply(systemQuit: true))
            }
        }
        RunLoop.main.add(between, forMode: .default)
        controllers.last?.window?.close()
        between.invalidate()
        closing = false

        XCTAssertFalse(replies.isEmpty)
        XCTAssertTrue(replies.allSatisfy { $0 == .terminateCancel })
        XCTAssertEqual(quitsWhileClosing, 0)
        XCTAssertEqual(answerer?.seen.filter { $0.contains(Self.modifiedQuestion) }.count, 2, "\(answerer?.seen ?? [])")
        XCTAssertTrue(wait(for: "the pending quit", timeout: 3) { quits == 1 })
        let inner = try SZFolder.folder(forPath: outer + "/nested.zip/test.7z", passwordDelegate: nil)
        let index = try XCTUnwrap((0..<inner.itemCount).first { inner.nameOfItem(at: $0) == "readme.txt" })
        XCTAssertEqual(inner.sizeOfItem(at: index), 11)
    }

    /// The archive cannot be read any more when the list is reloaded: the panel stays where it is,
    /// with no items, and keeps its columns.
    func testAFailedReloadKeepsThePlaceAndTheColumns() throws {
        let panel = makePanel()
        navigate(panel, to: scratch)
        navigate(panel, to: scratch + "/test.xar")
        let path = panel.snapshot?.fullPath
        let columns = panel.columnsModel.columns.map { $0.propID }
        let failure = NSError(domain: SZErrorDomain, code: SZError.Code.cancelled.rawValue)
        // The snapshot of a folder that knows nothing any more: here the root folder's.
        let gone = panel.makeSnapshot(SZRootFolder.makeRootFolder())
        panel.apply(panel.listing(gone, after: failure), selectNames: [])
        XCTAssertEqual(panel.snapshot?.fullPath, path)
        XCTAssertEqual(panel.columnsModel.columns.map { $0.propID }, columns)
        XCTAssertEqual(panel.snapshot?.itemCount, 0)
        XCTAssertTrue(panel.rows.allSatisfy { $0.isParentRow })
        XCTAssertTrue(panel.canGoBack)
        panel.reload()
        XCTAssertTrue(wait(for: "the items again") { panel.snapshot?.itemCount ?? 0 > 0 })
        XCTAssertEqual(panel.columnsModel.columns.map { $0.propID }, columns)
    }

    /// View > Refresh opens an archive again that could not be opened after an update, at once: the
    /// list still shows the items.
    func testRefreshOpensALostArchiveAgain() throws {
        let panel = makePanel()
        answer { _ in Lang.text(401, "OK") }                       // the box of a failure
        navigate(panel, to: scratch + "/test.xar")
        let path = panel.snapshot?.fullPath
        let names = panel.rows.map(\.name)
        let count = panel.snapshot?.archiveUpdateCount
        panel.queue.sync { panel.folder?.archive?.close() }
        panel.viewRefresh(nil)
        XCTAssertTrue(wait(for: "the archive read again") { panel.snapshot?.archiveUpdateCount != count })
        XCTAssertEqual(panel.rows.map(\.name), names)
        XCTAssertEqual(panel.snapshot?.fullPath, path)
        XCTAssertEqual(answerer?.seen ?? [], [])
    }

    /// The same for the archive around the one the panel is in.
    func testRefreshOpensALostOuterArchiveAgain() throws {
        let panel = makePanel()
        answer { _ in Lang.text(401, "OK") }
        try enterNested(panel)
        let outer = try XCTUnwrap(panel.queue.sync { panel.folder?.archive?.outerFolder })
        panel.queue.sync { outer.archive?.close() }
        panel.viewRefresh(nil)
        XCTAssertTrue(wait(for: "the outer archive open") { panel.queue.sync { !outer.isGone } })
        panel.goUp()
        XCTAssertTrue(wait(for: "back in nested.zip") { panel.snapshot?.fullPath.hasSuffix("nested.zip/") ?? false })
        XCTAssertTrue(panel.rows.contains { $0.name == "test.7z" })
        XCTAssertEqual(answerer?.seen ?? [], [])
    }

    func testUnchangedNestedArchiveAsksNothing() throws {
        let panel = makePanel()
        answer { _ in Lang.text(406, "Yes") }
        try enterNested(panel)
        panel.goUp()
        XCTAssertTrue(wait(for: "back in nested.zip") { panel.snapshot?.fullPath.hasSuffix("nested.zip/") ?? false })
        XCTAssertEqual(answerer?.seen ?? [], [])
    }

    func testNoLeavesTheParentUntouched() throws {
        let before = try Data(contentsOf: URL(fileURLWithPath: scratch + "/nested.zip"))
        let panel = makePanel()
        answer { $0.contains(Self.modifiedQuestion) ? Lang.text(407, "No") : Lang.text(401, "OK") }
        try enterNested(panel)
        try editNested(panel, text: "discarded\n")
        panel.goUp()
        XCTAssertTrue(wait(for: "back in nested.zip") { panel.snapshot?.fullPath.hasSuffix("nested.zip/") ?? false })
        XCTAssertEqual(answerer?.seen.count, 1)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: scratch + "/nested.zip")), before)
    }

    func testFailedWriteBackKeepsTheCopyAndTheParent() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: scratch + "/nested.zip")
        let before = try Data(contentsOf: URL(fileURLWithPath: scratch + "/nested.zip"))
        let panel = makePanel()
        answer { $0.contains(Self.modifiedQuestion) ? Lang.text(406, "Yes") : Lang.text(401, "OK") }
        try enterNested(panel)
        try editNested(panel, text: "nowhere to go\n")
        let copy = try XCTUnwrap(panel.queue.sync { panel.folder?.archive?.tempFilePath })
        panel.goUp()
        XCTAssertTrue(wait(for: "back in nested.zip") { panel.snapshot?.fullPath.hasSuffix("nested.zip/") ?? false })
        XCTAssertTrue(wait(for: "IDS_CANNOT_UPDATE_FILE") { self.answerer?.seen.contains { $0.contains(copy) } ?? false },
                      "\(answerer?.seen ?? [])")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: scratch + "/nested.zip")), before, "parent untouched")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy), "the modified copy is kept")
        try? FileManager.default.removeItem(atPath: (copy as NSString).deletingLastPathComponent)
    }

    // MARK: - smaller gaps found by the audit

    /// PROGRESS §2.3 (168): CFolderLink::Password is per archive level (`mac/navgaps`). A level
    /// keeps its own password while the panel moves inside it, a nested level starts without one,
    /// and the file system has none.
    func testRememberedPasswordIsPerArchiveLevel() throws {
        let panel = makePanel()
        navigate(panel, to: scratch + "/nested.zip")
        panel.rememberedPassword = "outer"
        navigate(panel, to: scratch + "/nested.zip/test.7z")     // a new chain: closed and reopened
        XCTAssertNil(panel.rememberedPassword, "the nested level has its own (no) password")
        panel.rememberedPassword = "inner"
        panel.goUp()                                              // still inside nested.zip
        XCTAssertTrue(wait(for: "back in nested.zip") { panel.snapshot?.fullPath.hasSuffix("nested.zip/") ?? false })
        XCTAssertEqual(panel.rememberedPassword, "outer", "the re-bound outer level kept its password")
        panel.goUp()                                              // out of every archive
        XCTAssertTrue(wait(for: "in the scratch folder") { panel.snapshot?.isFileSystem ?? false })
        XCTAssertNil(panel.rememberedPassword)
    }

    /// PROGRESS §4.7: archive members dropped on an archive panel are added through a 7zE folder.
    func testDropFromOneArchiveIntoAnother() throws {
        let controller = makeWindow(panels: 2)
        let target = controller.panels[0], source = controller.panels[1]
        answer { _ in Lang.text(406, "Yes") }                     // 6011 "copy files to archive"
        navigate(target, to: scratch + "/nested.zip")
        navigate(source, to: scratch + "/test.xar")
        let index = try XCTUnwrap(source.rows.firstIndex { $0.name == "readme.txt" })
        PanelDragDrop.current = PanelDragDrop.Session(panel: source, items: source.pick([index]),
                                                     isArchiveSource: true, tempDirectory: nil)
        defer { PanelDragDrop.current = nil }
        let info = PanelDraggingInfo([try XCTUnwrap(source.dragPasteboardWriter(forRow: index))])
        XCTAssertEqual(target.validateListDrop(info: info, proposedRow: -1).effect, .copy)
        XCTAssertTrue(target.acceptListDrop(info: info, proposedRow: -1))
        let outer = try SZFolder.folder(forPath: scratch + "/nested.zip", passwordDelegate: nil)
        let names = (0..<outer.itemCount).map { outer.nameOfItem(at: $0) }
        XCTAssertTrue(names.contains("readme.txt"), "\(names)")
        XCTAssertTrue(names.contains("test.7z"))
    }

    /// Items dragged from an archive onto a panel that shows a folder. AppKit asks a view about a
    /// drag only when the pasteboard has a type the view is registered for, and a file promise alone
    /// has none: the drop code worked, but the drag never reached it.
    func testDropFromAnArchiveOntoAFolderPanel() throws {
        let destination = scratch + "/out"
        try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: true)
        let controller = makeWindow(panels: 2)
        let source = controller.panels[0], target = controller.panels[1]
        navigate(source, to: scratch + "/test.xar")
        navigate(target, to: destination)
        let index = try XCTUnwrap(source.rows.firstIndex { $0.name == "readme.txt" })
        let info = PanelDraggingInfo([try XCTUnwrap(source.dragPasteboardWriter(forRow: index))])

        let types = try XCTUnwrap(info.draggingPasteboard.types)
        XCTAssertFalse(target.tableView.registeredDraggedTypes.filter(types.contains).isEmpty,
                       "the list is not registered for any of \(types)")
        target.setListViewMode(0)
        XCTAssertFalse(target.iconView.collectionView.registeredDraggedTypes.filter(types.contains).isEmpty,
                       "the icon view is not registered for any of \(types)")
        target.setListViewMode(3)
        XCTAssertTrue(info.draggingPasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self]),
                      "Finder no longer sees the promise")

        // The same pasteboard from another running copy of the app: nothing here could extract it.
        XCTAssertEqual(target.validateListDrop(info: info, proposedRow: -1).effect, [])

        PanelDragDrop.current = PanelDragDrop.Session(panel: source, items: source.pick([index]),
                                                     isArchiveSource: true, tempDirectory: nil)
        defer { PanelDragDrop.current = nil }
        XCTAssertEqual(target.validateListDrop(info: info, proposedRow: -1).effect, .copy)
        XCTAssertTrue(target.acceptListDrop(info: info, proposedRow: -1))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination + "/readme.txt"))

        // AppKit has not ended the drag yet: the next one is not taken for it.
        XCTAssertNil(PanelDragDrop.inFlight)
        XCTAssertEqual(target.validateListDrop(info: info, proposedRow: -1).effect, [])
    }

    /// A move out of an archive that cannot be changed is refused before anything is added.
    func testMoveFromAReadOnlyArchiveAddsNothing() throws {
        let controller = makeWindow(panels: 2)
        let source = controller.panels[0], target = controller.panels[1]
        answer { _ in Lang.text(401, "OK") }
        navigate(source, to: scratch + "/test.xar")
        navigate(target, to: scratch + "/nested.zip")
        XCTAssertTrue(try XCTUnwrap(source.snapshot).chainIsReadOnly)
        let before = try Data(contentsOf: URL(fileURLWithPath: scratch + "/nested.zip"))
        let index = try XCTUnwrap(source.rows.firstIndex { $0.name == "readme.txt" })
        XCTAssertFalse(source.transferItems(source.pick([index]), to: target, move: true))
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: scratch + "/nested.zip")), before)
    }
}
