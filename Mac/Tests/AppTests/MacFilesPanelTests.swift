// MacFilesPanelTests.swift -- Options > Settings "Leave out Mac files when compressing /
// extracting" on the panel's own paths (MacMetadataFiles.swift), asserted in the app's process:
//
//   * adding files to an archive open in a panel (a drop or paste: copyItemsIn; File > Add:
//     CompressCommands.addFiles), at the archive root and in a sub-folder, honours "compressing"
//     for what is inside the added items; an item added by name (`._a.txt`, `__MACOSX`) is kept;
//   * copying out of an archive folder (F5, Extract inside an archive, a drop on a folder:
//     copyItemsOut) honours "extracting", except for items picked on their own, a folder inside
//     `__MACOSX`, and an archive-to-archive transfer;
//   * a drag out keeps every row in the drag; only the Finder promise leaves the Mac files out;
//   * the rules of MacMetadataFiles themselves.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class MacFilesPanelTests: AppHostTestCase {

    override var screenshotPrefix: String { "macfiles" }

    private let fm = FileManager.default
    private var controllers: [MainWindowController] = []
    private var scratchDirectories: [String] = []
    private var savedCompress = false
    private var savedExtract = true
    private var savedNumPanels = 1
    private var savedPanelPaths: [String?] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        try SZCodecs.loadCodecs()
        savedCompress = Settings.compressExcludeMacResourceForks
        savedExtract = Settings.extractExcludeMacMetadata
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
        Settings.compressExcludeMacResourceForks = savedCompress
        Settings.extractExcludeMacMetadata = savedExtract
        Settings.numPanels = savedNumPanels
        super.tearDown()
    }

    // MARK: - fixtures

    private func scratch(_ name: String) throws -> String {
        let path = (TestPaths.artifacts as NSString).appendingPathComponent("macfiles-\(name)-\(UUID().uuidString)")
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        scratchDirectories.append(path)
        return path
    }

    /// `<dir>/Foo` with `a.txt` and the Mac files: `.DS_Store`, `._a.txt`, `__MACOSX/Foo/._a.txt`.
    private func folderWithMacFiles(_ name: String = "Foo") throws -> String {
        let dir = try scratch("src")
        let foo = dir + "/" + name
        try fm.createDirectory(atPath: foo + "/__MACOSX/Foo", withIntermediateDirectories: true)
        try "a\n".write(toFile: foo + "/a.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: foo + "/.DS_Store", atomically: true, encoding: .utf8)
        try "ad".write(toFile: foo + "/._a.txt", atomically: true, encoding: .utf8)
        try "m".write(toFile: foo + "/__MACOSX/Foo/._a.txt", atomically: true, encoding: .utf8)
        return foo
    }

    private func offMain<T>(_ body: @escaping () throws -> T) throws -> T {
        var outcome: Result<T, Error>!
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            do { outcome = .success(try body()) } catch { outcome = .failure(error) }
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 60), .success)
        return try outcome.get()
    }

    /// `dest.zip` holding `Sub/keep.txt`.
    private func archiveWithSubfolder() throws -> String {
        let dir = try scratch("dest")
        try fm.createDirectory(atPath: dir + "/Sub", withIntermediateDirectories: true)
        try "k".write(toFile: dir + "/Sub/keep.txt", atomically: true, encoding: .utf8)
        let archive = dir + "/dest.zip"
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        _ = try offMain { try SZUpdater.update(with: options, sourcePaths: [dir + "/Sub"], progress: nil) }
        return archive
    }

    /// `Foo.zip` as Finder writes it: `Foo/a.txt`, `Foo/.DS_Store`, `__MACOSX/Foo/._a.txt`.
    private func finderZip() throws -> String {
        let src = try scratch("finder")
        let foo = src + "/Foo"
        try fm.createDirectory(atPath: foo, withIntermediateDirectories: true)
        try "a\n".write(toFile: foo + "/a.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: foo + "/.DS_Store", atomically: true, encoding: .utf8)
        let value = Array("tag".utf8)
        XCTAssertEqual(setxattr(foo + "/a.txt", "com.apple.metadata:zipwerk-test", value, value.count, 0, 0), 0)
        let archive = try scratch("finderzip") + "/Foo.zip"
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", foo, archive]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        return archive
    }

    /// Everything in the archive, extracted without any exclusion.
    private func contents(of archive: String) throws -> String {
        let out = try scratch("contents")
        let options = SZExtractOptions()
        options.outputDirectory = out
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.pathMode = .fullPaths
        let result = try offMain { try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil) }
        XCTAssertTrue(result.isOK)
        return out
    }

    private func macFiles(in root: String, under folder: String = "Foo") -> [String] {
        [".DS_Store", "._a.txt", "__MACOSX"].filter { fm.fileExists(atPath: "\(root)/\(folder)/\($0)") }
    }

    private func makeWindow() -> MainWindowController {
        Settings.numPanels = 1
        let controller = MainWindowController()
        controllers.append(controller)
        controller.showWindow(nil)
        ActiveContext.register(controller)
        return controller
    }

    private func navigate(_ panel: PanelViewController, to path: String) {
        var done = false
        panel.navigate(to: path) { _ in done = true }
        XCTAssertTrue(wait(for: "panel bound to \(path)") { done && panel.snapshot != nil })
    }

    private func rowIndex(_ panel: PanelViewController, _ name: String) throws -> Int {
        try XCTUnwrap(panel.rows.firstIndex { $0.name == name }, "no row \(name) in \(panel.rows.map(\.name))")
    }

    // MARK: - compressing: adding to an open archive

    func testAddingToAnOpenArchiveLeavesOutMacFilesWhenSet() throws {
        Settings.compressExcludeMacResourceForks = true
        let archive = try archiveWithSubfolder()
        let panel = makeWindow().focusedPanel

        // A drop / paste at the root (CopyFrom).
        navigate(panel, to: archive)
        XCTAssertTrue(panel.snapshot?.isArchive ?? false)
        XCTAssertTrue(panel.copyItemsIn(paths: [try folderWithMacFiles()], move: false))

        // File > Add at the root (the updater with the censor's excludes).
        let context = try XCTUnwrap(panel.operationContext(rowIndices: []))
        CompressCommands.addFiles([try folderWithMacFiles("Bar")], to: context)

        // A drop into a sub-folder of the archive (CopyFrom with a path prefix).
        navigate(panel, to: archive + "/Sub/")
        XCTAssertEqual(panel.snapshot?.isArchive, true)
        XCTAssertNotNil(panel.rows.firstIndex { $0.name == "keep.txt" }, "not inside Sub: \(panel.rows.map(\.name))")
        XCTAssertTrue(panel.copyItemsIn(paths: [try folderWithMacFiles()], move: false))

        let out = try contents(of: archive)
        for folder in ["Foo", "Bar", "Sub/Foo"] {
            XCTAssertTrue(fm.fileExists(atPath: "\(out)/\(folder)/a.txt"), folder)
            XCTAssertEqual(macFiles(in: out, under: folder), [], folder)
        }
        XCTAssertTrue(fm.fileExists(atPath: out + "/Sub/keep.txt"))
    }

    func testAddingToAnOpenArchiveKeepsMacFilesWhenNotSet() throws {
        Settings.compressExcludeMacResourceForks = false
        let archive = try archiveWithSubfolder()
        let panel = makeWindow().focusedPanel
        navigate(panel, to: archive)
        XCTAssertTrue(panel.copyItemsIn(paths: [try folderWithMacFiles()], move: false))
        let context = try XCTUnwrap(panel.operationContext(rowIndices: []))
        CompressCommands.addFiles([try folderWithMacFiles("Bar")], to: context)
        let out = try contents(of: archive)
        XCTAssertEqual(macFiles(in: out), [".DS_Store", "._a.txt", "__MACOSX"])
        XCTAssertEqual(macFiles(in: out, under: "Bar"), [".DS_Store", "._a.txt", "__MACOSX"])
    }

    /// The user's own picks are never left out: a lone `._a.txt` or `__MACOSX` dropped on an
    /// open archive or added with File > Add is stored, and only the Mac files inside a picked
    /// folder are left out.
    func testAddingPickedMacItemsKeepsThem() throws {
        Settings.compressExcludeMacResourceForks = true
        let archive = try archiveWithSubfolder()
        let panel = makeWindow().focusedPanel
        navigate(panel, to: archive)
        let foo = try folderWithMacFiles()
        XCTAssertTrue(panel.copyItemsIn(paths: [foo + "/._a.txt"], move: false))
        let context = try XCTUnwrap(panel.operationContext(rowIndices: []))
        CompressCommands.addFiles([try folderWithMacFiles("Bar") + "/__MACOSX"], to: context)
        navigate(panel, to: archive + "/Sub/")
        XCTAssertTrue(panel.copyItemsIn(paths: [foo + "/__MACOSX"], move: false))

        let out = try contents(of: archive)
        XCTAssertTrue(fm.fileExists(atPath: out + "/._a.txt"))
        XCTAssertTrue(fm.fileExists(atPath: out + "/__MACOSX"))
        XCTAssertTrue(fm.fileExists(atPath: out + "/Sub/__MACOSX"))
    }

    // MARK: - extracting: copying out of an archive folder

    func testCopyingOutOfAnArchiveLeavesOutMacFiles() throws {
        Settings.extractExcludeMacMetadata = true
        let archive = try finderZip()
        let panel = makeWindow().focusedPanel
        navigate(panel, to: archive)
        let all = [try rowIndex(panel, "Foo"), try rowIndex(panel, "__MACOSX")]

        // Cmd+A, F5 / Extract / a drop on a folder: Foo without .DS_Store, no __MACOSX.
        let out = try scratch("out")
        XCTAssertTrue(panel.copyItemsOut(rowIndices: all, to: out + "/", move: false, leavingOutMacFiles: true))
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
        XCTAssertFalse(fm.fileExists(atPath: out + "/Foo/.DS_Store"))
        XCTAssertFalse(fm.fileExists(atPath: out + "/__MACOSX"))

        // __MACOSX picked on its own: the user asked for it.
        let picked = try scratch("picked")
        XCTAssertTrue(panel.copyItemsOut(rowIndices: [try rowIndex(panel, "__MACOSX")], to: picked + "/", move: false,
                                         leavingOutMacFiles: true))
        XCTAssertTrue(fm.fileExists(atPath: picked + "/__MACOSX/Foo/._a.txt"))

        // On the way into another archive (archive -> archive), everything goes across.
        let transfer = try scratch("transfer")
        XCTAssertTrue(panel.copyItemsOut(rowIndices: all, to: transfer + "/", move: false))
        XCTAssertTrue(fm.fileExists(atPath: transfer + "/Foo/.DS_Store"))
        XCTAssertTrue(fm.fileExists(atPath: transfer + "/__MACOSX/Foo/._a.txt"))

        // Inside __MACOSX the user is looking at those files: they are copied.
        navigate(panel, to: archive + "/__MACOSX/Foo/")
        let inside = try scratch("inside")
        XCTAssertTrue(panel.copyItemsOut(rowIndices: [try rowIndex(panel, "._a.txt")], to: inside + "/", move: false,
                                         leavingOutMacFiles: true))
        XCTAssertTrue(fm.fileExists(atPath: inside + "/._a.txt"))
    }

    func testCopyingOutOfAnArchiveKeepsMacFilesWhenNotSet() throws {
        Settings.extractExcludeMacMetadata = false
        let archive = try finderZip()
        let panel = makeWindow().focusedPanel
        navigate(panel, to: archive)
        let all = [try rowIndex(panel, "Foo"), try rowIndex(panel, "__MACOSX")]
        let out = try scratch("out")
        XCTAssertTrue(panel.copyItemsOut(rowIndices: all, to: out + "/", move: false, leavingOutMacFiles: true))
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/.DS_Store"))
        XCTAssertTrue(fm.fileExists(atPath: out + "/__MACOSX/Foo/._a.txt"))
    }

    /// Every row stays in a drag (an archive-to-archive drop takes all of them across); only the
    /// promise written for Finder leaves the Mac files out: `__MACOSX` next to Foo writes nothing,
    /// Foo comes without its .DS_Store, and `__MACOSX` dragged alone is written.
    func testDragOutLeavesMacFilesOutOnlyInThePromise() throws {
        Settings.extractExcludeMacMetadata = true
        let archive = try finderZip()
        let panel = makeWindow().focusedPanel
        navigate(panel, to: archive)
        let foo = try rowIndex(panel, "Foo")
        let macosx = try rowIndex(panel, "__MACOSX")

        panel.setSelectedIndexes(IndexSet([foo, macosx]))
        let macProvider = try XCTUnwrap(panel.dragPasteboardWriter(forRow: macosx) as? NSFilePromiseProvider)
        XCTAssertEqual(Set((macProvider.userInfo as? [String: Any])?["dragNames"] as? [String] ?? []),
                       ["Foo", "__MACOSX"])
        XCTAssertNotNil(panel.dragPasteboardWriter(forRow: foo) as? NSFilePromiseProvider)

        let out = try scratch("promise")
        XCTAssertTrue(panel.extractForPromise(engineIndex: panel.rows[foo].engineIndex, toDirectory: out,
                                              dragNames: ["Foo", "__MACOSX"]))
        XCTAssertTrue(panel.extractForPromise(engineIndex: panel.rows[macosx].engineIndex, toDirectory: out,
                                              dragNames: ["Foo", "__MACOSX"]))
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
        XCTAssertFalse(fm.fileExists(atPath: out + "/Foo/.DS_Store"))
        XCTAssertFalse(fm.fileExists(atPath: out + "/__MACOSX"))

        let alone = try scratch("alone")
        XCTAssertTrue(panel.extractForPromise(engineIndex: panel.rows[macosx].engineIndex, toDirectory: alone,
                                              dragNames: ["__MACOSX"]))
        XCTAssertTrue(fm.fileExists(atPath: alone + "/__MACOSX/Foo/._a.txt"))
    }

    // MARK: - the rules

    func testRules() {
        Settings.extractExcludeMacMetadata = true
        XCTAssertTrue(MacMetadataFiles.isMacFileName("__MACOSX"))
        XCTAssertTrue(MacMetadataFiles.isMacFileName(".DS_Store"))
        XCTAssertTrue(MacMetadataFiles.isMacFileName("._a.txt"))
        XCTAssertFalse(MacMetadataFiles.isMacFileName("a._b"))
        XCTAssertFalse(MacMetadataFiles.isMacFileName(".DS_Store.txt"))

        XCTAssertTrue(MacMetadataFiles.leaveOutWhenExtracting(itemNames: ["Foo", "__MACOSX"], folderPath: ""))
        XCTAssertTrue(MacMetadataFiles.leaveOutWhenExtracting(itemNames: [], folderPath: ""))
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(itemNames: ["__MACOSX"], folderPath: ""))
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(itemNames: ["._x", ".DS_Store"], folderPath: "sub/"))
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(itemNames: ["Foo"], folderPath: "__MACOSX/Foo/"))
        XCTAssertTrue(MacMetadataFiles.leaveOutWhenExtracting(itemNames: ["Foo"], folderPath: "Foo/Sub/"))

        // A single-stream archive names its only item after itself: `._x.gz` holds `._x`.
        XCTAssertTrue(MacMetadataFiles.leaveOutWhenExtracting(archivePaths: ["/d/Foo.zip", "/d/b.tar.gz"]))
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(archivePaths: ["/d/._x.gz"]))
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(archivePaths: ["/d/Foo.zip", "/d/.DS_Store.bz2"]))

        Settings.extractExcludeMacMetadata = false
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(itemNames: ["Foo"], folderPath: ""))
        XCTAssertFalse(MacMetadataFiles.leaveOutWhenExtracting(archivePaths: ["/d/Foo.zip"]))
    }
}
