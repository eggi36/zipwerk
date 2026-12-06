// RecentArchivesTests.swift -- File > Open Recent (RecentArchives.swift): entering an archive
// notes it, newest first and without duplicates (by canonical path: symlinks and case); archives
// that are gone are pruned and do not count toward the limit; the submenu lists what still exists
// and ends with Clear Menu, which AppDelegate.validateMenuItem disables when nothing is listed;
// temporary copies are not listed.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class RecentArchivesTests: AppHostTestCase {

    private var saved: [String] = []
    private var controllers: [MainWindowController] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        saved = RecentArchives.paths
        RecentArchives.clear()
    }

    override func tearDown() {
        for controller in controllers { controller.window?.close() }
        controllers = []
        Settings.setStringArray(saved.isEmpty ? nil : saved, RecentArchives.key)
        super.tearDown()
    }

    func testEnteringAnArchiveNotesItAndTheMenuOpensIt() throws {
        try SZCodecs.loadCodecs()
        let archive = TestPaths.fixture("test.7z")
        let controller = MainWindowController()
        controllers.append(controller)
        controller.showWindow(nil)
        let panel = controller.focusedPanel
        var done = false
        panel.navigate(to: archive) { _ in done = true }
        XCTAssertTrue(wait(for: "archive entered") { done && panel.snapshot?.isArchive == true })
        XCTAssertEqual(RecentArchives.paths.first, RecentArchives.canonicalPath(archive))

        // Moving inside the same archive does not note it again; a folder does not count.
        let count = RecentArchives.paths.count
        done = false
        panel.navigate(to: TestPaths.fixtures) { _ in done = true }
        XCTAssertTrue(wait(for: "folder listed") { done && panel.snapshot?.isArchive == false })
        XCTAssertEqual(RecentArchives.paths.count, count)

        let menu = NSMenu()
        RecentArchivesMenuDelegate.shared.menuNeedsUpdate(menu)
        let first = try XCTUnwrap(menu.items.first)
        XCTAssertEqual(first.title, FileManager.default.displayName(atPath: archive))
        XCTAssertEqual(first.representedObject as? String, RecentArchives.canonicalPath(archive))
        XCTAssertEqual(first.action, #selector(AppDelegate.fileOpenRecent(_:)))
        let clear = try XCTUnwrap(menu.items.last)
        XCTAssertEqual(clear.title, MacTerm.clearMenu.title)
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        XCTAssertTrue(delegate.validateMenuItem(clear))

        RecentArchives.clear()
        RecentArchivesMenuDelegate.shared.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items.count, 1, "only Clear Menu")
        // The menu auto-enables its items, so it is validation that disables Clear Menu.
        XCTAssertFalse(delegate.validateMenuItem(menu.items[0]))
    }

    /// Real files (entries that do not exist are pruned), outside the temporary folder (whose
    /// files are never noted), by canonical path.
    private func archives(_ count: Int) throws -> [String] {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/zipwerk-recent-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: base) }
        return try (0..<count).map { i in
            let path = base + "/a\(i).zip"
            try Data("x".utf8).write(to: URL(fileURLWithPath: path))
            return RecentArchives.canonicalPath(path)
        }
    }

    func testNewestFirstNoDuplicatesLimitAndNoTemporaryCopies() throws {
        let files = try archives(12)
        for file in files { RecentArchives.note(file) }
        RecentArchives.note(files[5])
        XCTAssertEqual(RecentArchives.paths.count, RecentArchives.limit)
        XCTAssertEqual(RecentArchives.paths.first, files[5])
        XCTAssertEqual(RecentArchives.paths.filter { $0 == files[5] }.count, 1)
        RecentArchives.note(NSTemporaryDirectory() + "7zO1234/inner.zip")
        XCTAssertEqual(RecentArchives.paths.first, files[5], "a temporary copy is not listed")
    }

    func testOneFileIsListedOnceWhateverItsSpelling() throws {
        let file = try archives(1)[0]
        let dir = (file as NSString).deletingLastPathComponent
        let link = dir + "/link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: dir)
        RecentArchives.note(file)
        RecentArchives.note(link + "/a0.zip")                              // through a symlink
        RecentArchives.note(dir + "/./a0.zip")                             // not standardised
        let caseInsensitive = (try? URL(fileURLWithPath: dir)
            .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames) == false
        if caseInsensitive { RecentArchives.note(dir + "/A0.ZIP") }       // another case
        XCTAssertEqual(RecentArchives.paths, [RecentArchives.canonicalPath(file)])
        // An earlier version stored raw spellings: the menu still shows the file once.
        Settings.setStringArray([file, link + "/a0.zip"], RecentArchives.key)
        XCTAssertEqual(RecentArchives.existing, [RecentArchives.canonicalPath(file)])
    }

    func testArchivesThatAreGoneDoNotTakeAPlace() throws {
        let files = try archives(RecentArchives.limit + 2)
        for file in files.prefix(RecentArchives.limit) { RecentArchives.note(file) }
        // Two of the ten are deleted; the next two notes keep all ten existing ones listed.
        try FileManager.default.removeItem(atPath: files[0])
        try FileManager.default.removeItem(atPath: files[1])
        RecentArchives.note(files[RecentArchives.limit])
        RecentArchives.note(files[RecentArchives.limit + 1])
        XCTAssertEqual(RecentArchives.paths.count, RecentArchives.limit)
        XCTAssertFalse(RecentArchives.paths.contains(files[0]))
        XCTAssertEqual(RecentArchives.existing.count, RecentArchives.limit)
        XCTAssertEqual(RecentArchives.existing.last, files[2])
    }

    func testSameNamesShowTheirFolder() {
        XCTAssertEqual(RecentArchives.titles(for: ["/a/Downloads/data.zip", "/b/Mail/data.zip", "/c/x.7z"]),
                       ["data.zip — Downloads", "data.zip — Mail", "x.7z"])
    }
}
