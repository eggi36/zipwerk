// PanelReloadTests.swift -- what the list shows and what an operation works on stay the same items
// when the folder is loaded again in between: a repeated delete, an in-place rename, the selection
// of the flat view, and a move between two archives (01 §3.4, §3.10, §3.11).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class PanelReloadTests: AppHostTestCase {

    private let fm = FileManager.default
    private var controllers: [MainWindowController] = []
    private var scratchDirectories: [String] = []
    private var savedNumPanels = 1
    private var savedPanelPaths: [String?] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        try SZCodecs.loadCodecs()
        savedNumPanels = Settings.numPanels
        savedPanelPaths = [Settings.panelPath(0), Settings.panelPath(1)]
    }

    override func tearDown() {
        for controller in controllers {
            controller.window?.toolbar = nil
            controller.window?.close()
        }
        controllers = []
        for path in scratchDirectories { try? fm.removeItem(atPath: path) }
        scratchDirectories = []
        for (i, path) in savedPanelPaths.enumerated() { Settings.setPanelPath(path, i) }
        Settings.numPanels = savedNumPanels
        super.tearDown()
    }

    // MARK: - fixtures

    private func scratch(_ files: [String]) throws -> String {
        let path = (TestPaths.artifacts as NSString).appendingPathComponent("reload-\(UUID().uuidString)")
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        scratchDirectories.append(path)
        for file in files {
            let full = (path as NSString).appendingPathComponent(file)
            try fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try "contents of \(file)".write(toFile: full, atomically: true, encoding: .utf8)
        }
        return path
    }

    /// A stored zip of `files`, so a byte of the data can be found and changed.
    private func zip(_ files: [String]) throws -> String {
        let source = try scratch(files) as NSString
        let archive = (try scratch([]) as NSString).appendingPathComponent("test.zip")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        options.properties = [SZUpdateProperty(name: "x", value: "0")]
        let top = Set(files.map { ($0 as NSString).pathComponents[0] }).sorted()
        _ = try SZUpdater.update(with: options, sourcePaths: top.map(source.appendingPathComponent), progress: nil)
        return archive
    }

    private func panel(at path: String) -> PanelViewController {
        Settings.numPanels = 1
        let controller = MainWindowController()
        controllers.append(controller)
        controller.showWindow(nil)
        ActiveContext.register(controller)
        let panel = controller.focusedPanel
        var done = false
        panel.navigate(to: path) { _ in done = true }
        XCTAssertTrue(wait(for: "panel bound to \(path)") { done && panel.snapshot != nil })
        return panel
    }

    private func row(_ path: String, _ panel: PanelViewController) throws -> Int {
        try XCTUnwrap(panel.rows.firstIndex { $0.relativePath == path }, "\(path) in \(panel.rows.map(\.relativePath))")
    }

    private func settle(_ panel: PanelViewController) {
        var idle = false
        panel.runOnQueue { DispatchQueue.main.async { idle = true } }
        XCTAssertTrue(wait(for: "the panel queue") { idle })
    }

    // MARK: - tests

    func testASecondDeleteBeforeTheListIsRedrawnDeletesNothingElse() throws {
        let dir = try scratch(["a.txt", "b.txt", "c.txt"])
        let panel = panel(at: dir)
        let index = try row("a.txt", panel)
        panel.deleteItems(rowIndices: [index], toTrash: false, confirm: false)
        panel.deleteItems(rowIndices: [index], toTrash: false, confirm: false)
        settle(panel)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir).sorted(), ["b.txt", "c.txt"])
    }

    func testAReloadEndsARenameInsteadOfApplyingItToAnotherFile() throws {
        let dir = try scratch(["b.txt", "c.txt"])
        let panel = panel(at: dir)
        panel.setFocus(try row("b.txt", panel))
        panel.renameFocusedItem()
        XCTAssertNotNil(panel.renamingRow)
        try "new".write(toFile: dir + "/a.txt", atomically: true, encoding: .utf8)

        // The timer leaves the list alone.
        panel.refreshIfChanged()
        settle(panel)
        XCTAssertNotNil(panel.renamingRow)
        XCTAssertEqual(panel.rows.filter { !$0.isParentRow }.map(\.name), ["b.txt", "c.txt"])

        // Any other reload ends the edit.
        (panel.view.window?.firstResponder as? NSText)?.string = "renamed.txt"
        panel.reload()
        settle(panel)
        XCTAssertTrue(wait(for: "the new list") { panel.rows.contains { $0.name == "a.txt" } })
        XCTAssertNil(panel.renamingRow)
        settle(panel)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir).sorted(), ["a.txt", "b.txt", "c.txt"])
    }

    /// AppKit ends the edit on Esc without controlTextDidEndEditing.
    func testEscapeEndsTheRenameAndTheListFollowsTheFolderAgain() throws {
        let dir = try scratch(["b.txt"])
        let panel = panel(at: dir)
        panel.setFocus(try row("b.txt", panel))
        panel.renameFocusedItem()
        let editor = try XCTUnwrap(panel.view.window?.firstResponder as? NSTextView)
        editor.string = "renamed.txt"
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertNil(panel.renamingRow)
        settle(panel)
        try "new".write(toFile: dir + "/a.txt", atomically: true, encoding: .utf8)
        XCTAssertTrue(wait(for: "the new file") {
            panel.refreshIfChanged()
            return panel.rows.contains { $0.name == "a.txt" }
        })
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir).sorted(), ["a.txt", "b.txt"])
    }

    /// Two panels on one archive file: deleting through the older view would undo the adding.
    func testAMoveWithinOneArchiveFileIsRefused() throws {
        let archive = try zip(["a.txt", "sub/x.txt"])
        let before = try Data(contentsOf: URL(fileURLWithPath: archive))
        let source = panel(at: archive), target = panel(at: archive + "/sub/")
        let clicker = Timer(timeInterval: 0.05, repeats: true) { _ in Self.confirmWhateverIsUp() }
        for mode in [RunLoop.Mode.modalPanel, .default] { RunLoop.main.add(clicker, forMode: mode) }
        addTeardownBlock { clicker.invalidate() }
        XCTAssertFalse(source.transferItems(source.pick([try row("a.txt", source)]), to: target, move: true))
        settle(source)
        XCTAssertTrue(source.rows.contains { $0.name == "a.txt" })
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: archive)), before, "nothing was added either")
    }

    func testSortingTheFlatViewKeepsOnlyTheSelectedItemSelected() throws {
        for path in [try scratch(["a/index.html", "b/index.html"]), try zip(["a/index.html", "b/index.html"])] {
            let panel = panel(at: path)
            panel.setFlatMode(true)
            defer { panel.setFlatMode(false); settle(panel) }
            XCTAssertTrue(wait(for: "the flat view") { panel.rows.contains { $0.relativePath == "b/index.html" } })
            panel.setFocus(try row("b/index.html", panel))
            panel.sort(by: .size)
            settle(panel)
            XCTAssertEqual(panel.selectedNames(), ["b/index.html"], path)
            XCTAssertEqual(panel.focusedRow()?.relativePath, "b/index.html", path)
            panel.reload()
            settle(panel)
            XCTAssertEqual(panel.selectedNames(), ["b/index.html"], path)
        }
    }

    func testAMoveBetweenArchivesDeletesOnlyWhatArrived() throws {
        let archive = try zip(["bad.txt", "good.txt"])
        // One byte of bad.txt's stored data changes: its CRC is wrong.
        var data = try Data(contentsOf: URL(fileURLWithPath: archive))
        let range = try XCTUnwrap(data.range(of: Data("contents of bad.txt".utf8)))
        data[range.lowerBound] ^= 1
        try data.write(to: URL(fileURLWithPath: archive))

        let source = panel(at: archive)
        let target = panel(at: try zip(["other.txt"]))
        func move(_ name: String) throws -> Bool {
            let index = try row(name, source)
            let clicker = Timer(timeInterval: 0.05, repeats: true) { _ in Self.confirmWhateverIsUp() }
            for mode in [RunLoop.Mode.modalPanel, .default] { RunLoop.main.add(clicker, forMode: mode) }
            defer { clicker.invalidate() }
            addTeardownBlock { clicker.invalidate() }          // `defer` is passed over by a failure
            return source.transferItems(source.pick([index]), to: target, move: true)
        }
        XCTAssertFalse(try move("bad.txt"))
        settle(source)
        XCTAssertTrue(source.rows.contains { $0.name == "bad.txt" }, "nothing is deleted")
        settle(target)
        XCTAssertFalse(target.rows.contains { $0.name == "bad.txt" }, "nor is the damaged copy added")

        XCTAssertTrue(try move("good.txt"))
        settle(source)
        settle(target)
        XCTAssertFalse(source.rows.contains { $0.name == "good.txt" })
        XCTAssertTrue(target.rows.contains { $0.name == "good.txt" })
    }

    /// Quick Look, Open Outside, View and Edit take the item that was picked, not the one that has its
    /// index by the time they extract it.
    func testAnItemPickedBeforeTheArchiveChangedIsTheOneExtracted() throws {
        let panel = panel(at: try zip(["a.txt", "b.txt", "c.txt"]))
        let context = try XCTUnwrap(panel.operationContext(rowIndices: [try row("b.txt", panel)]))
        panel.deleteItems(rowIndices: [try row("a.txt", panel)], toTrash: false, confirm: false)
        settle(panel)
        let file = try XCTUnwrap(ItemOpenCommands.extractForPreview(context: context))
        defer { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        XCTAssertEqual(try String(contentsOfFile: file.filePath, encoding: .utf8), "contents of b.txt")
        // Test and Extract look their items up through this one.
        let folder = context.folder
        XCTAssertEqual(try PanelViewController.engineIndices(of: context, in: folder).map { folder.nameOfItem(at: $0) },
                       ["b.txt"])

        // Picked again, b.txt has the index that c.txt takes over.
        let second = try XCTUnwrap(panel.operationContext(rowIndices: [try row("b.txt", panel)]))
        panel.deleteItems(rowIndices: [try row("b.txt", panel)], toTrash: false, confirm: false)
        settle(panel)
        XCTAssertThrowsError(try PanelViewController.engineIndices(of: second, in: second.folder))
        let clicker = Timer(timeInterval: 0.05, repeats: true) { _ in Self.confirmWhateverIsUp() }
        for mode in [RunLoop.Mode.modalPanel, .default] { RunLoop.main.add(clicker, forMode: mode) }
        addTeardownBlock { clicker.invalidate() }
        XCTAssertNil(ItemOpenCommands.extractForPreview(context: second), "c.txt is not taken for it")
    }

    /// FileManager's listing of the temp folder in between leaves such a name out.
    func testAnItemNamedLikeACompanionGoesFromArchiveToArchive() throws {
        let source = panel(at: try zip(["._a.txt", "a.txt", "b.txt"]))
        let target = panel(at: try zip(["other.txt"]))
        let picked = source.pick([try row("._a.txt", source), try row("a.txt", source)])
        XCTAssertTrue(source.transferItems(picked, to: target, move: false))
        settle(target)
        XCTAssertEqual(target.rows.filter { !$0.isParentRow }.map(\.name).sorted(), ["._a.txt", "a.txt", "other.txt"])
    }

    /// Presses Close / OK of the progress window or message that is up.
    private static func confirmWhateverIsUp() {
        func buttons(_ view: NSView) -> [NSButton] { [view as? NSButton].compactMap { $0 } + view.subviews.flatMap(buttons) }
        for window in NSApp.windows where window.isVisible && !(window.windowController is MainWindowController) {
            guard let content = window.contentView else { continue }
            buttons(content).first { ["OK", "Close"].contains($0.title) && $0.isEnabled && !$0.isHidden }?.performClick(nil)
        }
    }
}
