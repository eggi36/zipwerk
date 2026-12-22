// SharedArchiveTests.swift -- several SZFolder objects of one open archive (the panel's, and the one
// an editor's temp file was opened from) stay valid when one of them updates it, and an edited item
// goes back into the item it came from (OnOpenItemChanged, PanelItemOpen.cpp:1068-1087; 01 §3.9).

import XCTest
import SevenZipKit

final class SharedArchiveTests: UpdaterTestCase {

    /// a.txt, b.txt, c.txt and sub/a.txt, sub/x.txt.
    private func makeArchive(_ format: String = "zip") throws -> String {
        let source = try tempDir("shared-src") as NSString
        try FileManager.default.createDirectory(atPath: source.appendingPathComponent("sub"),
                                                withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt", "c.txt", "sub/a.txt", "sub/x.txt"] {
            try "old \(name)".write(toFile: source.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let archive = (try tempDir("shared") as NSString).appendingPathComponent("shared." + format)
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = format
        _ = try update(options, ["a.txt", "b.txt", "c.txt", "sub"].map(source.appendingPathComponent))
        return archive
    }

    private func names(_ folder: SZFolder) -> [String] {
        (0..<folder.itemCount).map { folder.nameOfItem(at: $0) }.sorted()
    }

    private func index(_ name: String, _ folder: SZFolder) throws -> Int {
        try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == name }, "no \(name)")
    }

    private func open(_ name: String, in folder: SZFolder) throws -> SZTempFile {
        let file = try SZTempOpen.extractItem(at: try index(name, folder), of: folder, archiveFilePath: nil,
                                              archiveLevelCount: 1, zoneMode: .none, progress: nil)
        addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        return file
    }

    private func edit(_ file: SZTempFile, _ text: String) throws {
        try text.write(toFile: file.filePath, atomically: true, encoding: .utf8)
    }

    /// Path in the archive -> contents, read from the file on disk.
    private func contents(_ archive: String) throws -> [String: String] {
        var found: [String: String] = [:]
        func read(_ folder: SZFolder, _ prefix: String) throws {
            for i in 0..<folder.itemCount {
                let name = folder.nameOfItem(at: i)
                if folder.isDirectory(at: i) {
                    try read(try folder.bindToFolder(at: i), prefix + name + "/")
                } else {
                    found[prefix + name] = try String(contentsOfFile: try open(name, in: folder).filePath, encoding: .utf8)
                }
            }
        }
        try read(try SZFolder.folder(forPath: archive, passwordDelegate: nil), "")
        return found
    }

    func testAnUpdateThroughOneFolderKeepsTheOthersValid() throws {
        for format in ["zip", "7z"] {
            let archive = try makeArchive(format)
            let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            let sub = try root.bindToFolder(named: "sub")
            let again = try root.bindToFolder(named: "sub")
            let flat = try XCTUnwrap(root.archive).rootFolder()
            flat.flatMode = true
            try flat.loadItems()
            XCTAssertEqual(flat.itemCount, 6)

            try sub.deleteItems(at: [NSNumber(value: try index("x.txt", sub))], progress: nil)

            XCTAssertEqual(names(root), ["a.txt", "b.txt", "c.txt", "sub"], format)
            XCTAssertEqual(names(sub), ["a.txt"], format)
            XCTAssertEqual(names(again), ["a.txt"], format)
            XCTAssertEqual(again.path, "sub/", format)
            XCTAssertEqual(names(flat), ["a.txt", "a.txt", "b.txt", "c.txt", "sub"], format)
            for folder in [root, sub, again, flat] { try folder.loadItems() }

            // and the other way round
            try root.deleteItems(at: [NSNumber(value: try index("b.txt", root))], progress: nil)
            XCTAssertEqual(names(sub), ["a.txt"], format)
            XCTAssertEqual(names(root), ["a.txt", "c.txt", "sub"], format)
        }
    }

    func testAFolderThatIsGoneLeavesTheOneAboveIt() throws {
        let archive = try makeArchive()
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let sub = try root.bindToFolder(named: "sub")
        let edited = try open("a.txt", in: sub)
        try edit(edited, "edited")
        try root.deleteItems(at: [NSNumber(value: try index("sub", root))], progress: nil)
        XCTAssertEqual(names(sub), ["a.txt", "b.txt", "c.txt"])
        // The other a.txt is not the one that was opened.
        XCTAssertThrowsError(try SZTempOpen.updateItem(of: edited, in: sub, progress: nil))
        XCTAssertEqual(try contents(archive)["a.txt"], "old a.txt")
    }

    func testAnEditGoesBackIntoItsOwnItemAfterTheIndexesMoved() throws {
        let archive = try makeArchive()
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let edited = try open("b.txt", in: folder)
        try edit(edited, "new b")
        try folder.deleteItems(at: [NSNumber(value: try index("a.txt", folder))], progress: nil)
        try folder.loadItems()
        try SZTempOpen.updateItem(of: edited, in: folder, progress: nil)
        XCTAssertEqual(try contents(archive), ["b.txt": "new b", "c.txt": "old c.txt",
                                               "sub/a.txt": "old sub/a.txt", "sub/x.txt": "old sub/x.txt"])

        // The item itself is deleted: nothing is written.
        try folder.loadItems()
        try folder.deleteItems(at: [NSNumber(value: try index("b.txt", folder))], progress: nil)
        try folder.loadItems()
        XCTAssertThrowsError(try SZTempOpen.updateItem(of: edited, in: folder, progress: nil))
        XCTAssertEqual(try contents(archive)["c.txt"], "old c.txt")
    }

    func testAnEditGoesBackThroughAFolderShownFlatMeanwhile() throws {
        let archive = try makeArchive()
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        root.flatMode = true
        try root.loadItems()
        let i = try XCTUnwrap((0..<root.itemCount).first {
            root.prefixOfItem(at: $0) + root.nameOfItem(at: $0) == "sub/a.txt" })
        let edited = try SZTempOpen.extractItem(at: i, of: root, archiveFilePath: nil, archiveLevelCount: 1,
                                                zoneMode: .none, progress: nil)
        addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: edited.directoryPath) }
        try edit(edited, "new sub/a")
        root.flatMode = false
        try root.loadItems()
        try SZTempOpen.updateItem(of: edited, in: root, progress: nil)
        let now = try contents(archive)
        XCTAssertEqual(now["sub/a.txt"], "new sub/a")
        XCTAssertEqual(now["a.txt"], "old a.txt")
    }

    /// The archive cannot be opened again after a cancelled or failed update: no folder may read the
    /// freed listing, and none is left closed when it is still there.
    func testACancelledUpdateLeavesTheFoldersUsable() throws {
        let archive = try makeArchive()
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let sub = try root.bindToFolder(named: "sub")
        for allowed in 0..<40 {
            let progress = StopLater(after: allowed)
            let file = try open("x.txt", in: sub)
            do { try SZTempOpen.updateItem(of: file, in: sub, progress: progress) } catch {}
            XCTAssertEqual(names(root), ["a.txt", "b.txt", "c.txt", "sub"], "stopped after \(allowed)")
            XCTAssertEqual(names(sub), ["a.txt", "x.txt"], "stopped after \(allowed)")
            try root.loadItems()
        }
    }

    /// Answers "stop" once `after` polls have passed.
    private final class StopLater: NSObject, SZProgressDelegate {
        private var left: Int
        init(after: Int) { left = after }
        func progressSetTotal(_ total: UInt64) {}
        func progressSetCompleted(_ completed: UInt64) {}
        func progressSetRatioInfo(inSize: UInt64, outSize: UInt64) {}
        func progressSetCurrentFile(_ path: String, isDirectory: Bool) {}
        func progressSetNumFilesProcessed(_ numFiles: UInt64) {}
        func progressAskOverwriteExisting(_ existName: String, existTime: Date?, existSize: NSNumber?,
                                          newName: String, newTime: Date?, newSize: NSNumber?,
                                          suggestedName: AutoreleasingUnsafeMutablePointer<NSString?>?) -> SZOverwriteAnswer { .cancel }
        func progressAskPassword(forPath path: String) -> String? { nil }
        func progressShowMessage(_ message: String) {}
        func progressSetOperationResult(_ result: SZOperationResult, path: String, isEncrypted: Bool) {}
        func progressCheckBreak() -> Bool { left -= 1; return left < 0 }
    }
}
