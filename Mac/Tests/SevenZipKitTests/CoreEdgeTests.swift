// CoreEdgeTests.swift -- rare cases of the bridge: special files and volumes without an exclusive
// rename, hostile item names, legacy names with a broken byte, checksum files, archives whose name
// tells no format, and links in absolute paths or loops.

import XCTest
import SevenZipKit

final class CoreEdgeTests: XCTestCase {

    private let fm = FileManager.default
    private var work = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        try SZCodecs.loadCodecs()
        // /private/...: absolute archive paths must not go through a link of their own
        let temp = try XCTUnwrap(realpath(NSTemporaryDirectory(), nil))
        defer { free(temp) }
        work = (String(cString: temp) as NSString).appendingPathComponent("sz-edge-\(UUID().uuidString.prefix(8))")
        try fm.createDirectory(atPath: work, withIntermediateDirectories: true)
        addTeardownBlock { [work] in try? FileManager.default.removeItem(atPath: work) }
    }

    private func path(_ name: String) -> String { (work as NSString).appendingPathComponent(name) }

    private func write(_ text: String, _ name: String) throws {
        try fm.createDirectory(atPath: (path(name) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path(name)))
    }

    private func read(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }

    /// Runs `body` on another thread; a hang fails the test.
    private func offMain<T>(_ body: @escaping () throws -> T) throws -> T {
        var result: Result<T, Error>?
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            result = Result { try body() }
            done.signal()
        }
        guard done.wait(timeout: .now() + 60) == .success else {
            XCTFail("the operation hangs")
            throw CocoaError(.userCancelled)
        }
        return try result!.get()
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    private func index(of name: String, in folder: SZFolder) throws -> Int {
        try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == name }, name)
    }

    // MARK: - file-system folder

    func testAPipeIsReportedAndTheRestIsCopied() throws {
        try write("text", "src/tree/file.txt")
        XCTAssertEqual(mkfifo(path("src/tree/a-pipe"), 0o600), 0)
        try fm.createDirectory(atPath: path("dest"), withIntermediateDirectories: true)
        let folder = try SZFileSystemFolder.folder(withPath: path("src"))
        let progress = FSProgressStub()
        let i = NSNumber(value: try index(of: "tree", in: folder))
        try offMain { try folder.copyItems(at: [i], toPath: self.path("dest") + "/", move: false, delegate: progress) }
        XCTAssertEqual(read("dest/tree/file.txt"), "text")
        XCTAssertFalse(fm.fileExists(atPath: path("dest/tree/a-pipe")))
        XCTAssertEqual(progress.messages.filter { $0.contains("a-pipe") }.count, 1, "\(progress.messages)")
    }

    /// exFAT has no RENAME_EXCL and ignores case: the new name finds the item itself.
    func testRenameThatChangesOnlyTheCaseOnExFAT() throws {
        let image = path("ex.dmg"), mount = path("mount")
        try fm.createDirectory(atPath: mount, withIntermediateDirectories: true)
        guard try run("/usr/bin/hdiutil", ["create", "-quiet", "-size", "8m", "-fs", "ExFAT", "-volname", "SZEDGE", image]) == 0,
              try run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-mountpoint", mount, image]) == 0
        else { throw XCTSkip("no exFAT image") }
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount]) }
        try write("a", "mount/readme.txt")
        try write("b", "mount/other.txt")
        let folder = try SZFileSystemFolder.folder(withPath: mount)
        XCTAssertThrowsError(try folder.renameItem(at: index(of: "readme.txt", in: folder), to: "OTHER.txt"))
        XCTAssertEqual(read("mount/other.txt"), "b", "another file is not replaced")
        try folder.renameItem(at: index(of: "readme.txt", in: folder), to: "README.txt")
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: mount).contains("README.txt"))
        XCTAssertEqual(read("mount/README.txt"), "a")
    }

    /// The name a delegate suggests for "Auto Rename" is used when it is free.
    func testASuggestedNameIsUsedAsGiven() throws {
        try write("new", "src/f.txt")
        let folder = try SZFileSystemFolder.folder(withPath: path("src"))
        let i = NSNumber(value: try index(of: "f.txt", in: folder))
        for (n, suggestion, taken, expected) in [(0, "free.txt", false, "free.txt"), (1, "taken.txt", true, "taken_1.txt")] {
            for whole in [false, true] {
                let dest = "dest\(n)\(whole)"
                try write("old", dest + "/f.txt")
                if taken { try write("other", dest + "/" + suggestion) }
                let progress = FSProgressStub()
                progress.overwriteAnswer = .autoRename
                progress.suggestedName = whole ? path(dest + "/" + suggestion) : suggestion
                try folder.copyItems(at: [i], toPath: path(dest) + "/", move: false, delegate: progress)
                XCTAssertEqual(read(dest + "/" + expected), "new")
                XCTAssertEqual(read(dest + "/f.txt"), "old")
                if taken { XCTAssertEqual(read(dest + "/" + suggestion), "other") }
            }
        }
    }

    // MARK: - opening an item from an archive

    /// A stored zip with one file whose name is given as it is.
    private func zip(name: String, _ text: String, to file: String) throws {
        func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8((v >> (8 * $0)) & 0xFF) }) }
        let body = Data(text.utf8), n = Data(name.utf8)
        let crc = ~body.reduce(~UInt32(0)) { c, b in
            (0..<8).reduce(c ^ UInt32(b)) { c, _ in (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
        }
        let common = le(0, 2) + le(0, 2) + le(0, 4) + le(Int(crc), 4) + le(body.count, 4) + le(body.count, 4) + le(n.count, 2) + le(0, 2)
        let local = le(0x04034b50, 4) + le(20, 2) + common + n + body
        let central = le(0x02014b50, 4) + le(20, 2) + le(20, 2) + common + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(0, 4) + n
        let end = le(0x06054b50, 4) + le(0, 4) + le(1, 2) + le(1, 2) + le(central.count, 4) + le(local.count, 4) + le(0, 2)
        try (local + central + end).write(to: URL(fileURLWithPath: path(file)))
    }

    /// An item called ".." is written as "_", and that file is the one opened, not the temp folder.
    func testAnItemNamedLikeTheParentFolder() throws {
        try zip(name: "..", "hostile", to: "a.zip")
        let folder = try XCTUnwrap(SZFolder.folder(forPath: path("a.zip"), passwordDelegate: nil))
        XCTAssertEqual(folder.nameOfItem(at: 0), "..")
        let file = try SZTempOpen.extractItem(at: 0, of: folder, archiveFilePath: path("a.zip"),
                                              archiveLevelCount: 1, zoneMode: .none, progress: nil)
        defer { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        XCTAssertEqual(try String(contentsOfFile: file.filePath, encoding: .utf8), "hostile")
        XCTAssertEqual((file.filePath as NSString).deletingLastPathComponent, file.directoryPath)
    }

    func testAnArchiveBehindALinkPassesItsQuarantineOn() throws {
        try zip(name: "a.txt", "text", to: "a.zip")
        let value = "0081;00000000;7-Zip;"
        guard setxattr(path("a.zip"), "com.apple.quarantine", value, value.utf8.count, 0, 0) == 0 else {
            throw XCTSkip("the volume does not support extended attributes")
        }
        try fm.createSymbolicLink(atPath: path("link.zip"), withDestinationPath: "a.zip")
        let folder = try XCTUnwrap(SZFolder.folder(forPath: path("link.zip"), passwordDelegate: nil))
        let file = try SZTempOpen.extractItem(at: 0, of: folder, archiveFilePath: path("link.zip"),
                                              archiveLevelCount: 1, zoneMode: .all, progress: nil)
        defer { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        XCTAssertGreaterThan(getxattr(file.filePath, "com.apple.quarantine", nil, 0, 0, 0), 0)
    }

    // MARK: - legacy names

    func testAByteTheCodePageLacksCostsOnlyItself() {
        func name(_ bytes: [UInt8], _ codePage: UInt32) -> String {
            SZSettings.archiveName(fromBytes: Data(bytes), codePage: codePage)
        }
        XCTAssertEqual(name([0x83, 0x5C, 0xFF, 0x83, 0x74, 0x2E, 0x74], 932), "ソ\u{FFFD}フ.t")
        XCTAssertEqual(name([0x66, 0x81, 0x20, 0x72], 936), "f\u{FFFD} r")
        XCTAssertEqual(name([0xC4, 0xE3, 0x81], 936), "你\u{FFFD}", "cut in the middle of a character")
    }

    /// Windows' OEM code page of the English regions.
    func testEnglishRegions() {
        for (tag, cp) in [("en", 437), ("en-US", 437), ("en-IN", 437), ("en-ZA", 437), ("en-Latn-US", 437),
                          ("en-GB", 850), ("en-AU", 850), ("en-CA", 850), ("en-IE", 850), ("en-NZ", 850), ("en-DE", 850),
                          ("en-150", 850)] as [(String, UInt32)] {
            XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: tag), cp, tag)
        }
    }

    // MARK: - checksums

    func testChecksumFileKeepsUnusualNames() throws {
        let names = [" a.txt", "*a.txt", "  b.txt", " *c.txt", "a\\new.txt", "plain.txt"]
        for name in names { try write(name, "sums/" + name) }
        let file = path("sums/list.sha256")
        try offMain {
            _ = try SZHasher.writeChecksumFile(at: file, forPaths: names.map { self.path("sums/" + $0) },
                                               relativeTo: self.path("sums"), method: "SHA256", recursive: true, progress: nil)
        }
        let v = try offMain { try SZHasher.verifyChecksumFile(at: file, progress: nil) }
        XCTAssertEqual(v.numOK, UInt(names.count), v.messages.joined(separator: "\n"))
        XCTAssertTrue(v.succeeded)
    }

    func testTagLineWithTheMethodInAnotherCase() throws {
        try write("hello\n", "a.txt")
        try write("sha256 (a.txt) = 5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03\n", "tags.txt")
        let v = try offMain { try SZHasher.verifyChecksumFile(at: self.path("tags.txt"), progress: nil) }
        XCTAssertEqual(v.numOK, 1, v.messages.joined(separator: "\n"))
        XCTAssertEqual(v.methodNames, ["SHA256"])
    }

    /// A flat view hands over single files of sub-folders: their names count from the folder shown, as
    /// they do when the folder itself is walked.
    func testNamesOfAFlatViewCountFromTheFolderShown() throws {
        try write("one", "tree/sub/deep/inner.txt")
        try write("two", "tree/top.txt")
        try write("three", "outside.txt")
        func hash(_ paths: [String], base: String) throws -> SZHashResults {
            try offMain {
                try SZHasher.hash(paths: paths.map(self.path), relativeTo: self.path(base), methods: ["SHA256"],
                                  recursive: false, progress: nil)
            }
        }
        let flat = try hash(["tree/sub/deep/inner.txt", "tree/top.txt", "outside.txt"], base: "tree/")
        XCTAssertEqual(Set(flat.fileResults.map(\.path)), ["sub/deep/inner.txt", "top.txt", "outside.txt"])
        // the same file under another name gives another sum of data and names
        let bare = try hash(["tree/sub/deep/inner.txt", "tree/top.txt", "outside.txt"], base: "tree/sub/deep")
        XCTAssertEqual(flat.dataDigests, bare.dataDigests)
        XCTAssertNotEqual(flat.dataAndNamesDigests, bare.dataAndNamesDigests)
    }

    func testAnIncompleteChecksumFileTellsItsErrors() throws {
        try write("a", "sums/a.txt")
        try write("b", "sums/locked.txt")
        XCTAssertEqual(chmod(path("sums/locked.txt"), 0), 0)
        let results = try offMain {
            try SZHasher.writeChecksumFile(at: self.path("list.sha256"), forPaths: [self.path("sums")],
                                           relativeTo: self.work, method: "SHA256", recursive: true, progress: nil)
        }
        XCTAssertEqual(results.numErrors, 1)
        XCTAssertEqual(read("list.sha256")?.hasSuffix("  sums/a.txt\n"), true)
    }

    // MARK: - updating archives

    private func names(_ archive: String) throws -> [String] {
        let folder = try XCTUnwrap(SZFolder.folder(forPath: path(archive), passwordDelegate: nil))
        return (0..<folder.itemCount).map { folder.nameOfItem(at: $0) }.sorted()
    }

    private func makeArchive(_ archive: String, format: String) throws {
        for name in ["a.txt", "b.txt"] { try write(name, name) }
        let options = SZUpdateOptions(archivePath: path(archive))
        options.formatName = format
        options.nameMode = .exact
        try offMain {
            _ = try SZUpdater.update(with: options, sourcePaths: [self.path("a.txt"), self.path("b.txt")], progress: nil)
        }
    }

    func testDeletingNoItemsIsAnError() throws {
        try makeArchive("two.7z", format: "7z")
        XCTAssertThrowsError(try offMain {
            try SZUpdater.deleteItems(named: [], fromArchiveAt: self.path("two.7z"), options: nil, progress: nil)
        })
        XCTAssertEqual(try names("two.7z"), ["a.txt", "b.txt"])
    }

    /// The format of an archive called "backup.dat" comes from the archive itself.
    func testChangingAnArchiveWhoseNameTellsNoFormat() throws {
        try write("c", "c.txt")
        for format in ["7z", "zip"] {
            let file = path("backup.dat")
            try? fm.removeItem(atPath: file)
            try makeArchive("backup.dat", format: format)
            let pair = SZRenamePair.pair(oldName: "a.txt", newName: "z.txt", wildcardParsing: false)
            let renamed = try offMain {
                try SZUpdater.renameItems(pairs: [pair], inArchiveAt: file, itemSpecs: [], options: nil, progress: nil)
            }
            XCTAssertEqual(renamed.archivePath, file)
            XCTAssertEqual(try names("backup.dat"), ["b.txt", "z.txt"])
            _ = try offMain { try SZUpdater.deleteItems(named: ["b.txt"], fromArchiveAt: file, options: nil, progress: nil) }
            _ = try offMain { try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: file, options: nil, progress: nil) }
            XCTAssertEqual(try names("backup.dat"), ["c.txt", "z.txt"])
            XCTAssertEqual(try SZFolder.folder(forPath: file, formatHint: format, passwordDelegate: nil).itemCount, 2, format)
        }
        // no archive, and one that cannot be changed
        try write("text", "note.dat")
        XCTAssertThrowsError(try offMain {
            try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: self.path("note.dat"), options: nil, progress: nil)
        })
        XCTAssertEqual(read("note.dat"), "text")
        XCTAssertThrowsError(try offMain {
            try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: self.path("none.dat"), options: nil, progress: nil)
        })
        XCTAssertFalse(fm.fileExists(atPath: path("none.dat")))
    }

    /// A folder that keeps a file is not among the deleted paths.
    func testDeletedPathsAreGone() throws {
        try write("a", "move/kept/a.txt")
        try write("b", "move/kept/locked.txt")
        try write("c", "move/gone/c.txt")
        XCTAssertEqual(chmod(path("move/kept/locked.txt"), 0), 0)
        let options = SZUpdateOptions(archivePath: path("moved.zip"))
        options.formatName = "zip"
        options.deleteAfterCompressing = true
        let result = try offMain {
            try SZUpdater.update(with: options, sourcePaths: [self.path("move/kept"), self.path("move/gone")], progress: nil)
        }
        XCTAssertTrue(fm.fileExists(atPath: path("move/kept/locked.txt")))
        XCTAssertFalse(result.deletedPaths.isEmpty)
        for deleted in result.deletedPaths { XCTAssertFalse(fm.fileExists(atPath: deleted), deleted) }
        XCTAssertTrue(result.deletedPaths.contains(path("move/kept/a.txt")), "\(result.deletedPaths)")
    }

    // MARK: - links

    private func extract(_ archive: String, _ pathMode: SZExtractPathMode) throws -> SZExtractResult {
        let options = SZExtractOptions()
        options.outputDirectory = path("out")
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.pathMode = pathMode
        return try offMain {
            try XCTUnwrap(SZArchiveExtractor.extractArchives(at: [self.path(archive)], options: options, progress: nil))
        }
    }

    func testALinkToItselfIsKept() throws {
        try fm.createSymbolicLink(atPath: path("loop"), withDestinationPath: "loop")
        XCTAssertEqual(try run("/usr/bin/tar", ["--no-mac-metadata", "--format", "gnutar", "-b", "20", "-cf", path("loop.tar"), "-C", work, "loop"]), 0)
        let result = try extract("loop.tar", .fullPaths)
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("out/loop")), "loop")
    }

    /// "Absolute pathnames": the check looks at the place the link is written to.
    func testAHardLinkWithAnAbsolutePathBehindALinkIsRefused() throws {
        try write("text", "abs/file.txt")
        try fm.createDirectory(atPath: path("abs/dir"), withIntermediateDirectories: true)
        try fm.linkItem(atPath: path("abs/file.txt"), toPath: path("abs/dir/hard"))
        XCTAssertEqual(try run("/usr/bin/tar", ["--no-mac-metadata", "--format", "gnutar", "-b", "20", "-cPf", path("abs.tar"), path("abs/file.txt"), path("abs/dir/hard")]), 0)
        try fm.removeItem(atPath: path("abs/dir"))
        try fm.createDirectory(atPath: path("elsewhere"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: path("abs/dir"), withDestinationPath: path("elsewhere"))
        // the engine looks for the target of a hard link in the output folder
        try write("text", "out" + path("abs/file.txt"))
        let result = try extract("abs.tar", .absPaths)
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was ignored") }, "\(result.messages)")
        XCTAssertNotEqual(read("elsewhere/hard"), "text", "no link (the engine's empty placeholder may stay)")
    }
}
