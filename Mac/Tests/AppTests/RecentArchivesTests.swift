// RecentArchivesTests.swift -- File > Open Recent (RecentArchives.swift): entering an archive
// notes it, newest first and without duplicates (by canonical path: symlinks and case); missing
// archives stay stored but are not shown and do not take one of the ten places; volumes come from
// the mount table, not from looking (automount points and FUSE are never looked at, a /Volumes
// symlink stands for its target); the submenu ends with Clear Menu, which
// AppDelegate.validateMenuItem enables while anything is stored; temporary copies are not listed.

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
        XCTAssertEqual(first.title, (archive as NSString).lastPathComponent)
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

    /// Real files, outside the temporary folder (whose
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
        XCTAssertEqual(RecentArchives.paths.count, 12, "all kept (storedLimit)")
        XCTAssertEqual(RecentArchives.existing.count, RecentArchives.limit, "ten shown")
        XCTAssertEqual(RecentArchives.paths.first, files[5])
        XCTAssertEqual(RecentArchives.paths.filter { $0 == files[5] }.count, 1)
        RecentArchives.note(NSTemporaryDirectory() + "7zO1234/inner.zip")
        XCTAssertEqual(RecentArchives.paths.first, files[5], "a temporary copy is not listed")
        for i in 0..<RecentArchives.storedLimit { RecentArchives.note("/Volumes/zipwerk-gone-\(i)/a.zip") }
        XCTAssertEqual(RecentArchives.paths.count, RecentArchives.storedLimit)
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
    }

    /// A missing archive (an ejected disk, a deleted file) stays stored and comes back when it
    /// is there again; it only does not take one of the ten places in the menu meanwhile. Clear
    /// Menu stays enabled while anything is stored.
    func testMissingArchivesStayStoredButAreNotShown() throws {
        let files = try archives(RecentArchives.limit + 2)
        for file in files { RecentArchives.note(file) }
        let moved = files[RecentArchives.limit + 1] + ".away"
        try FileManager.default.moveItem(atPath: files[RecentArchives.limit + 1], toPath: moved)
        RecentArchives.note(files[0])
        XCTAssertTrue(RecentArchives.paths.contains(files[RecentArchives.limit + 1]), "kept while missing")
        XCTAssertFalse(RecentArchives.existing.contains(files[RecentArchives.limit + 1]))
        XCTAssertEqual(RecentArchives.existing.count, RecentArchives.limit)
        try FileManager.default.moveItem(atPath: moved, toPath: files[RecentArchives.limit + 1])
        XCTAssertTrue(RecentArchives.existing.contains(files[RecentArchives.limit + 1]), "back again")

        // Only missing entries stored: nothing shown, Clear Menu still enabled and clears them.
        Settings.setStringArray(["/Volumes/zipwerk-not-mounted/a.zip", files[0] + ".nope"], RecentArchives.key)
        XCTAssertEqual(RecentArchives.existing, [])
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        let menu = NSMenu()
        RecentArchivesMenuDelegate.shared.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items.count, 1)
        XCTAssertTrue(delegate.validateMenuItem(menu.items[0]))
    }

    /// Which volume an entry is on comes from the mount table alone: under /Volumes/<name> with
    /// nothing mounted it is hidden without a look, on a network volume it is shown unlooked.
    func testVolumesFromTheMountTable() {
        let table = MountTable(mounts: [("/", "apfs", true), ("/System/Volumes/Data", "apfs", true),
                                        ("/Volumes/USB", "msdos", true), ("/Volumes/share", "smbfs", false)],
                               symlinkTarget: { _ in nil })
        XCTAssertEqual(table.volume(of: "/Users/x/a.zip"), .local)
        XCTAssertEqual(table.volume(of: "/Volumes/USB/a.zip"), .local)
        XCTAssertEqual(table.volume(of: "/Volumes/share/d/a.zip"), .network)
        XCTAssertEqual(table.volume(of: "/Volumes/Gone/a.zip"), .notMounted)
        XCTAssertEqual(table.volume(of: "/Volumes/USBX/a.zip"), .notMounted)
        Settings.setStringArray(["/Volumes/share/d/a.zip", "/Volumes/Gone/a.zip"], RecentArchives.key)
        XCTAssertEqual(RecentArchives.available(in: table), ["/Volumes/share/d/a.zip"])
        XCTAssertFalse(MountTable.current().mounts.isEmpty)
        XCTAssertEqual(MountTable.current().volume(of: "/"), .local)
    }

    /// Automount points (autofs, also through the root volume's firmlinks: /home is
    /// /System/Volumes/Data/home) and file systems macOS does not provide itself (FUSE, even with
    /// MNT_LOCAL) are never looked at: shown without a look.
    func testAutomountAndFuseAreNotLookedAt() {
        let table = MountTable(mounts: [("/", "apfs", true), ("/System/Volumes/Data", "apfs", true),
                                        ("/net", "autofs", true), ("/System/Volumes/Data/home", "autofs", true),
                                        ("/Volumes/fuse", "macfuse", true), ("/Volumes/t", "fuse-t", true),
                                        ("/Volumes/user", "lifs", true)],
                               symlinkTarget: { _ in nil })
        XCTAssertEqual(table.volume(of: "/net/host/a.zip"), .network)
        XCTAssertEqual(table.volume(of: "/home/x/a.zip"), .network)
        XCTAssertEqual(table.volume(of: "/System/Volumes/Data/home/x/a.zip"), .network)
        XCTAssertEqual(table.volume(of: "/Volumes/fuse/a.zip"), .network)
        XCTAssertEqual(table.volume(of: "/Volumes/t/a.zip"), .network)
        XCTAssertEqual(table.volume(of: "/Volumes/user/a.zip"), .network, "a user-space (FSKit) volume")
        XCTAssertEqual(table.volume(of: "/Users/x/a.zip"), .local)
    }

    /// An old entry stored through /Volumes/<boot volume> (a symlink to /) is found on the boot
    /// volume, shown by its target and listed once; nothing is looked up for a mounted volume.
    func testVolumesSymlinkStandsForItsTarget() throws {
        let file = try archives(1)[0]
        var asked: [String] = []
        let table = MountTable(mounts: [("/", "apfs", true), ("/System/Volumes/Data", "apfs", true),
                                        ("/Volumes/USB", "msdos", true)],
                               symlinkTarget: { asked.append($0); return $0 == "/Volumes/Macintosh HD" ? "/" : nil })
        XCTAssertEqual(table.locate("/Volumes/Macintosh HD" + file).path, file)
        // Resolved as text: a relative or `..` target is joined by hand.
        let relative = MountTable(mounts: [("/", "apfs", true)], symlinkTarget: { $0 == "/Volumes/Data" ? "../x/./" : nil })
        XCTAssertEqual(relative.locate("/Volumes/Data/a//b.zip").path, "/x/a/b.zip")
        XCTAssertEqual(MountTable.normalized("/private/tmp/../x/./a.zip/"), "/private/x/a.zip")
        // A path realpath cannot resolve is normalised as text too.
        XCTAssertEqual(RecentArchives.canonicalPath("/zipwerk-no-such/./a/../b.zip"), "/zipwerk-no-such/b.zip")
        XCTAssertEqual(table.volume(of: "/Volumes/Macintosh HD" + file), .local)
        XCTAssertEqual(table.volume(of: "/Volumes/Gone/a.zip"), .notMounted)
        _ = table.volume(of: "/Volumes/USB/a.zip")
        XCTAssertEqual(asked, ["/Volumes/Macintosh HD", "/Volumes/Macintosh HD", "/Volumes/Gone"])
        Settings.setStringArray(["/Volumes/Macintosh HD" + file, file], RecentArchives.key)
        XCTAssertEqual(RecentArchives.available(in: table), [file])
        // The real one: whatever /Volumes holds for the boot volume is a symlink to /.
        XCTAssertEqual(MountTable.readSymlink("/Volumes/zipwerk-no-such-volume"), nil)
    }

    func testSameNamesShowTheirFolder() {
        XCTAssertEqual(RecentArchives.titles(for: ["/a/Downloads/data.zip", "/b/Mail/data.zip", "/c/x.7z"]),
                       ["data.zip — Downloads", "data.zip — Mail", "x.7z"])
    }
}
