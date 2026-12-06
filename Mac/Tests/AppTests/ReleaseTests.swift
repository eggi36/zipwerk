// ReleaseTests.swift -- the backlog `mac/release` closed, asserted in the app's own process
// (`SevenZipAppTests`, see AppHostTestCase):
//
//   * IDS_SET_FOLDER 6007 has no built-in English string on Windows; the port's one fallback and
//     a language file's override (01b §4.5, PROGRESS 9.3);
//   * the launch-time temp sweep's selection rule (01 §1.1, §9 #11 -- an improvement, not parity);
//   * the codecs are loaded off the main thread after the window exists (FM.cpp:738-743);
//   * ShowRealFileIcons governs file-system icons (PanelItems.cpp:587).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class ReleaseTests: AppHostTestCase {

    override var screenshotPrefix: String { "release" }

    func testSetFolderFallbackAndLanguageOverride() {
        defer { useLanguage("-") }
        // The built-in English is the reference template's line (Lang/en.ttt: "Select destination
        // folder."), which the port also uses as the fallback at all four call sites.
        useLanguage("-")
        XCTAssertEqual(Lang.text(6007, "Select destination folder."), "Select destination folder.")
        useLanguage("de")
        XCTAssertEqual(Lang.text(6007, "Select destination folder."), "Zielordner auswählen")
        useLanguage("fr")
        XCTAssertEqual(Lang.text(6007, "Select destination folder."), "Sélectionner le dossier de destination.")
    }

    func testTempSweepTakesOnlyOldOwnFolders() {
        let now = Date()
        let old = now.addingTimeInterval(-2 * 60 * 60)
        let veryOld = now.addingTimeInterval(-2 * 24 * 60 * 60)
        let ages: [String: Date] = [
            "/t/7zO1A2B3C4D": old,          // stale open/edit folder: swept
            "/t/7zE00000001": old,          // stale drag folder: swept
            "/t/7zO99999999": now,          // fresh: kept
            "/t/7zE-1234-uuid": old,        // e-mail folder younger than a day: kept
            "/t/7zE-5678-uuid": veryOld,    // e-mail folder older than a day: swept
            "/t/other": veryOld,            // not ours: kept
        ]
        let swept = TempOpenJanitor.staleDirectories(Array(ages.keys), now: now) { ages[$0] }
        XCTAssertEqual(Set(swept), ["/t/7zO1A2B3C4D", "/t/7zE00000001", "/t/7zE-5678-uuid"])
        // A folder whose date cannot be read is never taken.
        XCTAssertTrue(TempOpenJanitor.staleDirectories(["/t/7zOFFFFFFFF"], now: now) { _ in nil }.isEmpty)
        // In Recovered Edits only old partial copies go, never a kept edit -- not even one whose
        // name starts like a partial copy's.
        let oldPartial = "/r/.partial-" + UUID().uuidString
        let newPartial = "/r/.partial-" + UUID().uuidString
        let recovered: [String: Date] = [
            oldPartial: old, newPartial: now, "/r/readme.txt": veryOld, "/r/.partial-notes.txt": veryOld,
        ]
        XCTAssertEqual(Set(TempOpenJanitor.stalePartialCopies(Array(recovered.keys), now: now) { recovered[$0] }),
                       [oldPartial])
        // A folder holding an edit the user was told about (EditRecovery.markKept) stays.
        XCTAssertEqual(TempOpenJanitor.staleDirectories(["/t/7zO1A2B3C4D", "/t/7zE00000001"], now: now,
                                                        modificationDate: { ages[$0] },
                                                        isKept: { $0 == "/t/7zO1A2B3C4D" }),
                       ["/t/7zE00000001"])
    }

    /// A partial copy of an old file is aged by its folder, which is as new as the copy: the
    /// sweep leaves a copy that is still being made alone (copyItem keeps the original's dates).
    func testAFreshPartialCopyOfAnOldFileIsNotStale() throws {
        let fm = FileManager.default
        let root = (NSTemporaryDirectory() as NSString).appendingPathComponent("partial-\(UUID().uuidString)")
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        let original = root + "/old.txt"
        try Data("old\n".utf8).write(to: URL(fileURLWithPath: original))
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3 * 24 * 60 * 60)], ofItemAtPath: original)
        let partialFolder = root + "/" + EditRecovery.partialPrefix + UUID().uuidString
        try fm.createDirectory(atPath: partialFolder, withIntermediateDirectories: false)
        try fm.copyItem(atPath: original, toPath: partialFolder + "/old.txt")
        let date: (String) -> Date? = { (try? fm.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }
        XCTAssertEqual(TempOpenJanitor.stalePartialCopies([partialFolder], now: Date(), modificationDate: date), [])
        XCTAssertEqual(TempOpenJanitor.stalePartialCopies([partialFolder], now: Date().addingTimeInterval(7200),
                                                          modificationDate: date), [partialFolder])
    }

    /// EditRecovery.keep when the rename fails (the temp folder takes no change): the item is
    /// copied in its hidden partial folder, checked, synced and renamed under its own name; the
    /// partial folder is gone and the original untouched. A kept folder with a symlink to a FIFO
    /// and one to a folder is synced without blocking or following them; a FIFO inside a folder
    /// cannot be copied, so nothing is kept and nothing is left behind.
    func testKeepCopiesWhenTheMoveFails() throws {
        let fm = FileManager.default
        let root = (NSTemporaryDirectory() as NSString).appendingPathComponent("keep-\(UUID().uuidString)")
        let recovered = root + "/Recovered Edits"
        let temp = root + "/7zOTEST"
        defer {                                  // before anything that can throw
            EditRecovery.directoryOverride = nil
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp)
            try? fm.removeItem(atPath: root)
        }
        try fm.createDirectory(atPath: temp + "/notes", withIntermediateDirectories: true)
        try Data("edit\n".utf8).write(to: URL(fileURLWithPath: temp + "/readme.txt"))
        try Data("a\n".utf8).write(to: URL(fileURLWithPath: temp + "/notes/a.txt"))
        XCTAssertEqual(mkfifo(root + "/outside.fifo", 0o644), 0)
        try fm.createSymbolicLink(atPath: temp + "/notes/pipe-link", withDestinationPath: root + "/outside.fifo")
        try fm.createSymbolicLink(atPath: temp + "/notes/folder-link", withDestinationPath: root)
        try fm.createDirectory(atPath: temp + "/with-pipe", withIntermediateDirectories: false)
        try Data("b\n".utf8).write(to: URL(fileURLWithPath: temp + "/with-pipe/b.txt"))
        XCTAssertEqual(mkfifo(temp + "/with-pipe/pipe", 0o644), 0)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: temp)   // no rename out of it
        EditRecovery.directoryOverride = recovered

        XCTAssertEqual(EditRecovery.keep(temp + "/readme.txt"), recovered + "/readme.txt")
        XCTAssertEqual(fm.contents(atPath: recovered + "/readme.txt"), Data("edit\n".utf8))
        XCTAssertEqual(fm.contents(atPath: temp + "/readme.txt"), Data("edit\n".utf8), "original untouched")

        XCTAssertEqual(EditRecovery.keep(temp + "/notes"), recovered + "/notes")
        XCTAssertEqual(fm.contents(atPath: recovered + "/notes/a.txt"), Data("a\n".utf8))
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: recovered + "/notes/pipe-link"), root + "/outside.fifo")
        XCTAssertTrue(fm.fileExists(atPath: temp + "/notes/a.txt"), "original untouched")

        XCTAssertNil(EditRecovery.keep(temp + "/with-pipe"), "a FIFO cannot be copied")
        XCTAssertTrue(fm.fileExists(atPath: temp + "/with-pipe/b.txt"), "original untouched")
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: recovered)), ["readme.txt", "notes"],
                       "no partial folder is left")
    }

    func testCodecsAreLoadedAfterLaunch() {
        // The window is created first and the table is built on a worker; by the time a test runs
        // it is there, and every reader sees the same full table.
        let deadline = Date().addingTimeInterval(10)
        while !SZCodecs.isLoaded, Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(SZCodecs.isLoaded)
        XCTAssertGreaterThan(SZCodecs.formats.count, 50)
    }

    func testShowRealFileIconsGovernsFileSystemIcons() {
        let saved = Settings.showRealFileIcons
        defer { Settings.showRealFileIcons = saved }
        Settings.showRealFileIcons = false                  // the Windows default
        XCTAssertFalse(PanelIcons.showsRealIcons(isFileSystem: true, isVolumesFolder: false, isRoot: false))
        XCTAssertTrue(PanelIcons.showsRealIcons(isFileSystem: true, isVolumesFolder: true, isRoot: false))
        XCTAssertTrue(PanelIcons.showsRealIcons(isFileSystem: false, isVolumesFolder: false, isRoot: true))
        XCTAssertTrue(PanelIcons.showsRealIcons(isFileSystem: false, isVolumesFolder: false, isRoot: false))
        Settings.showRealFileIcons = true
        XCTAssertTrue(PanelIcons.showsRealIcons(isFileSystem: true, isVolumesFolder: false, isRoot: false))

        // Outside a file-system folder (no snapshot here) the real icon is used even with it off.
        Settings.showRealFileIcons = false
        let row = PanelRow(engineIndex: 0, name: "Calculator.app", displayName: "Calculator.app",
                           isDirectory: true, size: 0, isPackage: true,
                           fullPath: "/System/Applications/Calculator.app")
        var cache: [String: NSImage] = [:]
        _ = PanelIcons.icon(for: row, snapshot: nil, cache: &cache, large: false)
        XCTAssertFalse(cache.isEmpty, "no snapshot = not a file-system folder: the real icon is cached")
    }

}
