// MacMetadataExtractTests.swift -- SZExtractOptions.excludeMacMetadata: extracting a zip that
// Finder (Archive Utility) wrote leaves out its `__MACOSX` folder, the AppleDouble `._*` files and
// `.DS_Store`. An excluded item also no longer decides whether the root folder is a duplicate
// (the `__APPLE__` hunk in CPP/7zip/UI/Common/Extract.cpp, Mac/docs/upstream-patches.md).

import XCTest
import SevenZipKit

final class MacMetadataExtractTests: XCTestCase {

    private let fm = FileManager.default

    private func tempDir(_ name: String) throws -> String {
        let path = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("sz-macmeta-\(name)-\(UUID().uuidString)")
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return path
    }

    private func offMain<T>(_ body: @escaping () -> T) -> T {
        var result: T!
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            result = body()
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 60), .success, "operation timed out")
        return result
    }

    /// `Foo.zip` as Finder writes it (`ditto -c -k --sequesterRsrc --keepParent`): `Foo/` with
    /// its files and a `.DS_Store`, and `__MACOSX/Foo/._a.txt` holding `a.txt`'s extended attribute.
    private func finderZip() throws -> String {
        let src = try tempDir("src")
        let foo = (src as NSString).appendingPathComponent("Foo")
        try fm.createDirectory(atPath: foo, withIntermediateDirectories: true)
        try "a\n".write(toFile: foo + "/a.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: foo + "/.DS_Store", atomically: true, encoding: .utf8)
        let value = Array("tag".utf8)
        XCTAssertEqual(setxattr(foo + "/a.txt", "com.apple.metadata:zipwerk-test", value, value.count, 0, 0), 0)
        let archive = (try tempDir("arc") as NSString).appendingPathComponent("Foo.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", foo, archive]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        return archive
    }

    private func extract(_ archive: String, _ configure: (SZExtractOptions) -> Void) throws -> SZExtractResult {
        let options = SZExtractOptions()
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.pathMode = .fullPaths
        configure(options)
        let outcome: Result<SZExtractResult?, Error> = offMain {
            do { return .success(try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil)) }
            catch { return .failure(error) }
        }
        return try XCTUnwrap(try outcome.get())
    }

    private func tree(_ root: String) -> [String] {
        (fm.enumerator(atPath: root)?.allObjects as? [String] ?? []).sorted()
    }

    func testMacFilesAreExtractedOnlyWhenNotExcluded() throws {
        let archive = try finderZip()

        let all = try tempDir("all")
        XCTAssertTrue(try extract(archive) { $0.outputDirectory = all }.isOK)
        // (FileManager's enumerator does not list AppleDouble `._*` names, so that one is asked for.)
        XCTAssertEqual(tree(all), ["Foo", "Foo/.DS_Store", "Foo/a.txt", "__MACOSX", "__MACOSX/Foo"])
        XCTAssertTrue(fm.fileExists(atPath: all + "/__MACOSX/Foo/._a.txt"))

        let clean = try tempDir("clean")
        let result = try extract(archive) {
            $0.outputDirectory = clean
            $0.excludeMacMetadata = true
        }
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertEqual(tree(clean), ["Foo", "Foo/a.txt"])
        XCTAssertFalse(fm.fileExists(atPath: clean + "/__MACOSX"))
    }

    /// Extract to "Foo/" with "Eliminate duplication of root folder": the excluded `__MACOSX`
    /// no longer makes `Foo/` a second root, so the files land in `Foo/`, not `Foo/Foo/`.
    func testTheExcludedFolderDoesNotStopDuplicateRootElimination() throws {
        let archive = try finderZip()
        let out = try tempDir("elim")
        let result = try extract(archive) {
            $0.outputDirectory = out + "/*"
            $0.outDirMode = .replaceAsterisk
            $0.eliminateDuplicateRoot = NSNumber(value: true)
            $0.excludeMacMetadata = true
        }
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertEqual(tree(out), ["Foo", "Foo/a.txt"])
    }

    /// Without the excludes `__MACOSX` is a second root, so nothing is eliminated (the Extract.cpp
    /// hunk only skips items an exclude entry matches; an item that is merely not included still
    /// counts, as upstream -- checked with the console 7zz and `-i`, which the app never passes).
    func testWithoutTheExcludesTheMacFolderStillCountsAsARoot() throws {
        let archive = try finderZip()
        let out = try tempDir("elim-off")
        let result = try extract(archive) {
            $0.outputDirectory = out + "/*"
            $0.outDirMode = .replaceAsterisk
            $0.eliminateDuplicateRoot = NSNumber(value: true)
            $0.excludeMacMetadata = false
        }
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/Foo/a.txt"))
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/__MACOSX"))
    }

    // MARK: - the archive-folder paths (the Agent's CopyTo / Extract / CopyFrom, guarded hooks)

    /// The Mac files of a folder on disk: `.DS_Store`, an AppleDouble `._a.txt` and a `__MACOSX`
    /// folder next to the user's own `a.txt`.
    private func sourceWithMacFiles() throws -> String {
        let src = try tempDir("addsrc")
        let foo = src + "/Foo"
        try fm.createDirectory(atPath: foo + "/__MACOSX/Foo", withIntermediateDirectories: true)
        try "a\n".write(toFile: foo + "/a.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: foo + "/.DS_Store", atomically: true, encoding: .utf8)
        try "ad".write(toFile: foo + "/._a.txt", atomically: true, encoding: .utf8)
        try "m".write(toFile: foo + "/__MACOSX/Foo/._a.txt", atomically: true, encoding: .utf8)
        return src
    }

    /// Everything in the archive, extracted without any exclusion.
    private func contents(of archive: String) throws -> String {
        let out = try tempDir("contents")
        XCTAssertTrue(try extract(archive) { $0.outputDirectory = out }.isOK)
        return out
    }

    private func macFilesThere(_ root: String) -> [String] {
        ["Foo/.DS_Store", "Foo/._a.txt", "Foo/__MACOSX"].filter { fm.fileExists(atPath: root + "/" + $0) }
    }

    private func onWorker<T>(_ body: @escaping () throws -> T) throws -> T {
        let outcome: Result<T, Error> = offMain {
            do { return .success(try body()) } catch { return .failure(error) }
        }
        return try outcome.get()
    }

    /// An archive with `Sub/keep.txt`, made by the updater.
    private func archiveWithSubfolder() throws -> String {
        let src = try tempDir("subsrc")
        try fm.createDirectory(atPath: src + "/Sub", withIntermediateDirectories: true)
        try "k".write(toFile: src + "/Sub/keep.txt", atomically: true, encoding: .utf8)
        let archive = (try tempDir("dest") as NSString).appendingPathComponent("dest.zip")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        _ = try onWorker { try SZUpdater.update(with: options, sourcePaths: [src + "/Sub"], progress: nil) }
        return archive
    }

    /// CopyFrom into a folder of an open archive (a drop, File > Add, F5 from the other panel)
    /// leaves the Mac files out when asked, at any depth of the added folder, and keeps them
    /// otherwise.
    func testCopyFromIntoAnArchiveFolderLeavesOutMacFiles() throws {
        let src = try sourceWithMacFiles()
        for exclude in [true, false] {
            let archive = try archiveWithSubfolder()
            try onWorker {
                let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
                let sub = try root.bindToFolder(named: "Sub")
                try sub.copyItems(named: ["Foo"], fromFolderPath: src, moveMode: false,
                                  excludeMacMetadata: exclude, progress: nil)
            }
            let out = try contents(of: archive)
            XCTAssertTrue(fm.fileExists(atPath: out + "/Sub/Foo/a.txt"), "exclude \(exclude)")
            XCTAssertTrue(fm.fileExists(atPath: out + "/Sub/keep.txt"))
            XCTAssertEqual(macFilesThere(out + "/Sub"),
                           exclude ? [] : ["Foo/.DS_Store", "Foo/._a.txt", "Foo/__MACOSX"])
        }
    }

    /// The same at the archive root, and a move keeps on disk what it left out of the archive.
    func testCopyFromAtTheRootAndAMoveKeepTheLeftOutFiles() throws {
        let src = try sourceWithMacFiles()
        let archive = try archiveWithSubfolder()
        try onWorker {
            let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            try root.copyItems(named: ["Foo"], fromFolderPath: src, moveMode: true,
                               excludeMacMetadata: true, progress: nil)
        }
        let out = try contents(of: archive)
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
        XCTAssertEqual(macFilesThere(out), [])
        XCTAssertFalse(fm.fileExists(atPath: src + "/Foo/a.txt"), "the stored file was moved")
        XCTAssertTrue(fm.fileExists(atPath: src + "/Foo/.DS_Store"), "a file left out is not deleted")
        XCTAssertTrue(fm.fileExists(atPath: src + "/Foo/._a.txt"))
    }

    /// The updater's own add (the panel at an archive root) takes the same excludes as censor
    /// entries: `SZUpdater.addPathSpecs`.
    func testAddPathSpecsWithTheExcludes() throws {
        let src = try sourceWithMacFiles()
        let archive = try archiveWithSubfolder()
        _ = try onWorker {
            try SZUpdater.addPathSpecs([SZPathSpec.literal(src + "/Foo")] + self.excludes(inside: ["Foo"]),
                                       toArchiveAt: archive, options: nil, progress: nil)
        }
        let out = try contents(of: archive)
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
        XCTAssertEqual(macFilesThere(out), [])
    }

    /// What CompressMacMetadata.excludeSpecs makes for picked items named `names` (none for a
    /// picked Mac item): `-xr!<name>/._*` and so on, which match only inside that item.
    private func excludes(inside names: [String]) -> [SZPathSpec] {
        names.flatMap { name in
            ["._*", ".DS_Store", "__MACOSX"].map {
                SZPathSpec.spec(path: name + "/" + $0, include: false, recursedType: .recursed,
                                wildcardMatching: true, markMode: .fileOrDir)
            }
        }
    }

    /// Items the user picked themselves (a lone `._a.txt` or `__MACOSX` dropped or added) are
    /// always added, whole, with the excludes as censor entries and through CopyFrom; only what
    /// is inside a picked item that is not a Mac item itself is left out.
    func testPickedMacItemsAreAlwaysAdded() throws {
        let src = try sourceWithMacFiles()
        let foo = src + "/Foo"
        let censored = try archiveWithSubfolder()
        let bar = try sourceWithMacFiles() + "/Foo"
        _ = try onWorker {
            try SZUpdater.addPathSpecs([SZPathSpec.literal(foo + "/._a.txt"), SZPathSpec.literal(foo + "/.DS_Store"),
                                        SZPathSpec.literal(foo + "/__MACOSX"), SZPathSpec.literal(bar)]
                                       + self.excludes(inside: ["Foo"]),
                                       toArchiveAt: censored, options: nil, progress: nil)
        }
        var out = try contents(of: censored)
        XCTAssertTrue(fm.fileExists(atPath: out + "/._a.txt"))
        XCTAssertTrue(fm.fileExists(atPath: out + "/.DS_Store"))
        XCTAssertTrue(fm.fileExists(atPath: out + "/__MACOSX/Foo/._a.txt"), "a picked Mac folder is added whole")
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
        XCTAssertEqual(macFilesThere(out), [], "inside the picked Foo next to them")

        // CopyFrom: a lone `._a.txt` or `__MACOSX` (whole), and a folder picked inside `__MACOSX`.
        for (alone, from, expected) in [("._a.txt", foo, "._a.txt"), ("__MACOSX", foo, "__MACOSX/Foo/._a.txt"),
                                        ("Foo", foo + "/__MACOSX", "Foo/._a.txt")] {
            let archive = try archiveWithSubfolder()
            try onWorker {
                let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
                let sub = try root.bindToFolder(named: "Sub")
                try sub.copyItems(named: [alone], fromFolderPath: from, moveMode: false,
                                  excludeMacMetadata: true, progress: nil)
            }
            out = try contents(of: archive)
            XCTAssertTrue(fm.fileExists(atPath: out + "/Sub/" + expected), expected)
        }
    }

    /// Copying (CopyTo) or extracting (IArchiveFolder::Extract) out of an archive folder leaves
    /// the Mac files out only when asked: a temp-open or Quick Look still gets every item.
    func testCopyAndExtractOutOfAnArchiveFolder() throws {
        let archive = try finderZip()
        for exclude in [true, false] {
            let copied = try tempDir("copied")
            let extracted = try tempDir("extracted")
            try onWorker {
                let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
                let all = (0..<root.itemCount).map { NSNumber(value: $0) }
                try root.copyItems(at: all, toPath: copied, zoneMode: .none, zoneSourcePath: nil,
                                   excludeMacMetadata: exclude, progress: nil)
                _ = try root.extractItems(at: all, toPath: extracted, pathMode: .curPaths,
                                          overwriteMode: .overwrite, testMode: false, zoneMode: .none,
                                          zoneSourcePath: nil, excludeMacMetadata: exclude, progress: nil)
            }
            for out in [copied, extracted] {
                XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
                XCTAssertEqual(fm.fileExists(atPath: out + "/Foo/.DS_Store"), !exclude, "exclude \(exclude)")
                XCTAssertEqual(fm.fileExists(atPath: out + "/__MACOSX/Foo/._a.txt"), !exclude, "exclude \(exclude)")
            }
        }
        // The plain call (temp-open, Quick Look) extracts everything.
        let plain = try tempDir("plain")
        try onWorker {
            let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            let all = (0..<root.itemCount).map { NSNumber(value: $0) }
            _ = try root.extractItems(at: all, toPath: plain, pathMode: .curPaths, overwriteMode: .overwrite,
                                      testMode: false, progress: nil)
        }
        XCTAssertTrue(fm.fileExists(atPath: plain + "/__MACOSX/Foo/._a.txt"))
    }
}
