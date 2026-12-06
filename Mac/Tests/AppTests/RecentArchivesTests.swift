// RecentArchivesTests.swift -- File > Open Recent (RecentArchives.swift): entering an archive
// notes it, newest first and without duplicates; the submenu lists what still exists and ends
// with Clear Menu; temporary copies are not listed.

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
        XCTAssertEqual(RecentArchives.paths.first, archive)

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
        XCTAssertEqual(first.representedObject as? String, archive)
        XCTAssertEqual(first.action, #selector(AppDelegate.fileOpenRecent(_:)))
        XCTAssertEqual(menu.items.last?.title, MacTerm.clearMenu.title)
        XCTAssertTrue(menu.items.last?.isEnabled ?? false)

        RecentArchives.clear()
        RecentArchivesMenuDelegate.shared.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items.count, 1, "only Clear Menu")
        XCTAssertFalse(menu.items[0].isEnabled)
    }

    func testNewestFirstNoDuplicatesLimitAndNoTemporaryCopies() {
        for i in 0..<12 { RecentArchives.note("/Users/x/a\(i).zip") }
        RecentArchives.note("/Users/x/a5.zip")
        XCTAssertEqual(RecentArchives.paths.count, RecentArchives.limit)
        XCTAssertEqual(RecentArchives.paths.first, "/Users/x/a5.zip")
        XCTAssertEqual(RecentArchives.paths.filter { $0 == "/Users/x/a5.zip" }.count, 1)
        RecentArchives.note(NSTemporaryDirectory() + "7zO1234/inner.zip")
        XCTAssertEqual(RecentArchives.paths.first, "/Users/x/a5.zip", "a temporary copy is not listed")
    }

    func testSameNamesShowTheirFolder() {
        XCTAssertEqual(RecentArchives.titles(for: ["/a/Downloads/data.zip", "/b/Mail/data.zip", "/c/x.7z"]),
                       ["data.zip — Downloads", "data.zip — Mail", "x.7z"])
    }
}
