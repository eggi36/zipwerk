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

    /// The updater's own add (the panel at an archive root): `SZUpdater.addPathSpecs` with
    /// `excludeMacMetadata`.
    func testAddPathSpecsWithTheExcludes() throws {
        let src = try sourceWithMacFiles()
        let archive = try archiveWithSubfolder()
        let options = SZUpdateOptions(archivePath: archive)
        options.excludeMacMetadata = true
        _ = try onWorker {
            try SZUpdater.addPathSpecs([SZPathSpec.literal(src + "/Foo")], toArchiveAt: archive,
                                       options: options, progress: nil)
        }
        let out = try contents(of: archive)
        XCTAssertTrue(fm.fileExists(atPath: out + "/Foo/a.txt"))
        XCTAssertEqual(macFilesThere(out), [])
    }

    /// Every item path stored in the archive.
    private func storedPaths(_ archive: String) throws -> [String] {
        try onWorker {
            var names: [String] = []
            let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            func walk(_ f: SZFolder, _ prefix: String) throws {
                try f.loadItems()
                for i in 0..<f.itemCount {
                    let full = prefix.isEmpty ? f.nameOfItem(at: i) : prefix + "/" + f.nameOfItem(at: i)
                    names.append(full)
                    if f.isDirectory(at: i) { try walk(f.bindToFolder(at: i), full) }
                }
            }
            try walk(folder, "")
            return names.sorted()
        }
    }

    /// A new 7z archive of `specs` with "Leave out Mac files when compressing" on.
    private func compress(_ specs: [SZPathSpec], pathMode: SZCompressPathMode = .relative) throws -> [String] {
        let archive = (try tempDir("new") as NSString).appendingPathComponent("new.7z")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "7z"
        options.pathMode = pathMode
        options.excludeMacMetadata = true
        _ = try onWorker { try SZUpdater.update(with: options, pathSpecs: specs, progress: nil) }
        return try storedPaths(archive)
    }

    /// The paths in `stored` that lie below a component `name`, relative to it.
    private func below(_ name: String, in stored: [String]) -> [String] {
        stored.compactMap { path in
            let parts = path.split(separator: "/").map(String.init)
            guard let i = parts.lastIndex(of: name), i < parts.count - 1 else { return nil }
            return parts[(i + 1)...].joined(separator: "/")
        }.sorted()
    }

    /// The rule holds in every path mode (where a pick lands in the censor depends on it): the
    /// Mac files inside the picked Foo are left out at any depth, the rest is stored.
    func testEveryPathModeLeavesOutTheMacFilesInsideAPick() throws {
        let src = try sourceWithMacFiles()
        try fm.createDirectory(atPath: src + "/Foo/sub", withIntermediateDirectories: true)
        try "b".write(toFile: src + "/Foo/sub/b.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: src + "/Foo/sub/.DS_Store", atomically: true, encoding: .utf8)
        for mode in [SZCompressPathMode.relative, .full, .absolute] {
            let stored = try compress([SZPathSpec.literal(src + "/Foo")], pathMode: mode)
            XCTAssertEqual(below("Foo", in: stored), ["a.txt", "sub", "sub/b.txt"], "path mode \(mode.rawValue): \(stored)")
        }
    }

    /// Runs `body` with `directory` as the process's current directory and puts the old one back
    /// whatever happens. The tests of this class run one after the other (no parallel testing
    /// is configured), so nothing else sees the change.
    private func inDirectory<T>(_ directory: String, _ body: () throws -> T) throws -> T {
        let saved = fm.currentDirectoryPath
        defer { XCTAssertTrue(fm.changeCurrentDirectoryPath(saved)) }
        XCTAssertTrue(fm.changeCurrentDirectoryPath(directory))
        return try body()
    }

    /// A relative pick of more than one part (`7zG a arc.7z docs/Foo`), relative to the current
    /// directory.
    func testARelativePickOfTwoParts() throws {
        let src = try sourceWithMacFiles()
        let docs = (src as NSString).lastPathComponent
        let stored = try inDirectory((src as NSString).deletingLastPathComponent) {
            try compress([SZPathSpec.literal(docs + "/Foo"), SZPathSpec.literal("./" + docs + "/Foo/")])
        }
        // Stored as `<docs>/Foo` and, through the `./` prefix, as `Foo`: both without Mac files.
        XCTAssertEqual(below("Foo", in: stored), ["a.txt", "a.txt"], "\(stored)")
    }

    private func wildcard(_ path: String, _ recursed: SZRecursedType = .wildcardOnlyRecursed) -> SZPathSpec {
        SZPathSpec.spec(path: path, include: true, recursedType: recursed, wildcardMatching: true,
                        markMode: .fileOrDir)
    }

    /// A wildcard entry is judged below its literal folder: `7zG a arc.7z __MACOSX/*.txt` stores
    /// the text files in `__MACOSX`, and `7zG a -spf arc.7z /x/._old/*.txt` stores those in
    /// `._old` in Full mode as in Relative mode.
    func testAWildcardIsJudgedBelowItsFolder() throws {
        let src = try sourceWithMacFiles()
        try "n".write(toFile: src + "/Foo/__MACOSX/n.txt", atomically: true, encoding: .utf8)
        let inMac = try inDirectory(src + "/Foo") { try compress([wildcard("__MACOSX/*.txt")]) }
        // Inside `__MACOSX` nothing is left out: `._a.txt` matches `*.txt` too.
        XCTAssertEqual(inMac, ["__MACOSX", "__MACOSX/Foo", "__MACOSX/Foo/._a.txt", "__MACOSX/n.txt"])

        try fm.createDirectory(atPath: src + "/._old", withIntermediateDirectories: true)
        try "o".write(toFile: src + "/._old/o.txt", atomically: true, encoding: .utf8)
        for mode in [SZCompressPathMode.relative, .full, .absolute] {
            let stored = try compress([wildcard(src + "/._old/*.txt")], pathMode: mode)
            XCTAssertTrue(stored.contains { $0.hasSuffix("o.txt") }, "path mode \(mode.rawValue): \(stored)")
        }
    }

    /// With -r a name without a wildcard matches at any depth, and each match is a pick:
    /// `7zG a -r arc.7z ._notes` stores `./._notes` and `sub/._notes`.
    func testARecursiveNameMatchIsAPick() throws {
        let src = try sourceWithMacFiles()
        try fm.createDirectory(atPath: src + "/sub", withIntermediateDirectories: true)
        try "n".write(toFile: src + "/._notes", atomically: true, encoding: .utf8)
        try "n".write(toFile: src + "/sub/._notes", atomically: true, encoding: .utf8)
        let stored = try inDirectory(src) { try compress([wildcard("._notes", .recursed)]) }
        XCTAssertTrue(stored.contains("._notes"), "\(stored)")
        XCTAssertTrue(stored.contains("sub/._notes"), "\(stored)")
    }

    /// With -r, a folder of the picked name inside Mac content is part of that content, not a
    /// pick: `7zG a -r arc.7z Foo` leaves out `Foo/__MACOSX/Foo/._a.txt` and its folders.
    func testARecursiveMatchInsideMacContentIsNoPick() throws {
        let src = try sourceWithMacFiles()
        let stored = try inDirectory(src) { try compress([SZPathSpec.spec(path: "Foo", include: true,
            recursedType: .recursed, wildcardMatching: true, markMode: .fileOrDir)]) }
        XCTAssertEqual(stored, ["Foo", "Foo/a.txt"])
    }

    /// With no entry at all the updater adds everything in the current directory (`*`), judged
    /// below it like any other entry: from inside `__MACOSX` nothing is left out.
    func testNoEntriesIsTheCurrentDirectory() throws {
        let src = try sourceWithMacFiles()
        let inFoo = try inDirectory(src + "/Foo") { try compress([]) }
        XCTAssertEqual(inFoo, ["a.txt"])
        let inMac = try inDirectory(src + "/Foo/__MACOSX") { try compress([]) }
        XCTAssertEqual(inMac, ["Foo", "Foo/._a.txt"])
    }

    /// Whether a pick is or lies in a Mac item is read from its path with `.` and `..` resolved
    /// and the current directory in front: `Foo/__MACOSX/..` is Foo (its Mac files left out),
    /// `.` inside `__MACOSX` is in `__MACOSX` (nothing left out).
    func testAPickIsJudgedByItsResolvedPath() throws {
        let src = try sourceWithMacFiles()
        let up = try inDirectory(src) { try compress([SZPathSpec.literal("Foo/__MACOSX/..")]) }
        XCTAssertTrue(up.contains("a.txt"), "\(up)")
        XCTAssertFalse(up.contains("._a.txt"), "\(up)")
        XCTAssertFalse(up.contains(".DS_Store"), "\(up)")
        let here = try inDirectory(src + "/Foo/__MACOSX") { try compress([SZPathSpec.literal(".")]) }
        XCTAssertTrue(here.contains("Foo/._a.txt"), "\(here)")
    }

    /// A move (delete after compressing) removes the source folders it empties, a lone
    /// `.DS_Store` included (recorded with the other deletions). A `._X` is never deleted -- it
    /// holds X's resource fork and extended attributes, which were not archived -- so a folder
    /// with one, with `__MACOSX` or with anything else stays as it is; so does a symlinked
    /// folder's target.
    func testAMoveRemovesTheFoldersItEmpties() throws {
        let src = try tempDir("move")
        func file(_ path: String) throws {
            try fm.createDirectory(atPath: ((src + "/" + path) as NSString).deletingLastPathComponent,
                                   withIntermediateDirectories: true)
            try "x".write(toFile: src + "/" + path, atomically: true, encoding: .utf8)
        }
        for path in ["A/a.txt", "A/.DS_Store", "A/sub/b.txt", "A/sub/.DS_Store",
                     "B/b.txt", "B/.DS_Store", "B/._b.txt",
                     "C/c.txt", "C/__MACOSX/C/._c.txt",
                     "D/._Sub/d.txt", "D/.DS_Store",
                     "Target/t.txt", "Target/.DS_Store"] {
            try file(path)
        }
        try fm.createSymbolicLink(atPath: src + "/E", withDestinationPath: src + "/Target")
        let archive = (try tempDir("moved") as NSString).appendingPathComponent("moved.7z")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "7z"
        options.excludeMacMetadata = true
        options.deleteAfterCompressing = true
        let result = try onWorker {
            try SZUpdater.update(with: options, pathSpecs: ["A", "B", "C", "D", "E/"].map { SZPathSpec.literal(src + "/" + $0) },
                                 progress: nil)
        }
        XCTAssertEqual(try storedPaths(archive).filter { !$0.hasPrefix("E") && !$0.hasPrefix("t") },
                       ["A", "A/a.txt", "A/sub", "A/sub/b.txt", "B", "B/b.txt", "C", "C/c.txt", "D"])
        // (Checked one by one: FileManager's enumerator does not list a `._X` without its `X`.)
        func there(_ path: String) -> Bool { fm.fileExists(atPath: src + "/" + path) }
        XCTAssertFalse(there("A"), "emptied: gone with its lone .DS_Store")
        XCTAssertTrue(result.deletedPaths.contains(src + "/A/.DS_Store"), "\(result.deletedPaths)")
        XCTAssertTrue(result.deletedPaths.contains(src + "/A/sub/.DS_Store"))
        XCTAssertTrue(there("B/._b.txt") && there("B/.DS_Store"), "a ._X is never deleted, nor its folder")
        XCTAssertFalse(there("B/b.txt"))
        XCTAssertTrue(there("C/__MACOSX/C/._c.txt"), "a __MACOSX folder stays")
        XCTAssertTrue(there("D/._Sub/d.txt") && there("D/.DS_Store"), "a ._ folder keeps D")
        // E was moved through the link: its file is gone. The engine's folder step skips a
        // symlinked folder itself (DoesDirExist uses lstat), so E is not offered for removal and
        // the cleanup's own lstat check is a second guard; the target's .DS_Store stays.
        XCTAssertFalse(there("Target/t.txt"), "moved through the symlinked folder")
        XCTAssertTrue(result.deletedPaths.contains(src + "/E/t.txt"), "\(result.deletedPaths)")
        XCTAssertFalse(result.deletedPaths.contains { $0 == src + "/E" || $0 == src + "/E/" },
                       "a symlinked folder is not removed: \(result.deletedPaths)")
        XCTAssertTrue(there("Target/.DS_Store"), "a symlinked folder's target is not cleaned")
    }

    /// The `.DS_Store` cleanup only takes one the filter left out: a `.DS_Store` that was
    /// archived (in a picked `__MACOSX`) and changed during the move is kept by the engine, and
    /// stays. Nor is one removed from a folder that could not be removed after it (a locked
    /// parent).
    func testAMoveKeepsADSStoreItDidNotLeaveOut() throws {
        let src = try tempDir("move2")
        try fm.createDirectory(atPath: src + "/M/__MACOSX", withIntermediateDirectories: true)
        try "ds".write(toFile: src + "/M/__MACOSX/.DS_Store", atomically: true, encoding: .utf8)
        try fm.createDirectory(atPath: src + "/P/L", withIntermediateDirectories: true)
        try "l".write(toFile: src + "/P/L/l.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: src + "/P/L/.DS_Store", atomically: true, encoding: .utf8)
        XCTAssertEqual(chflags(src + "/P", UInt32(UF_IMMUTABLE)), 0)
        addTeardownBlock { _ = chflags(src + "/P", 0) }

        let archive = (try tempDir("moved2") as NSString).appendingPathComponent("moved.7z")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "7z"
        options.excludeMacMetadata = true
        options.deleteAfterCompressing = true
        let changer = ChangeFileWhenArchiving(path: src + "/M/__MACOSX/.DS_Store")
        _ = try onWorker {
            try SZUpdater.update(with: options, pathSpecs: [SZPathSpec.literal(src + "/M/__MACOSX"),
                                                            SZPathSpec.literal(src + "/P/L")],
                                 progress: changer)
        }
        XCTAssertTrue(changer.changed)
        XCTAssertTrue(try storedPaths(archive).contains("__MACOSX/.DS_Store"))
        XCTAssertTrue(fm.fileExists(atPath: src + "/M/__MACOSX/.DS_Store"), "archived, changed, kept")
        XCTAssertFalse(fm.fileExists(atPath: src + "/P/L/l.txt"), "moved")
        XCTAssertTrue(fm.fileExists(atPath: src + "/P/L/.DS_Store"), "L cannot be removed from a locked P")
    }

    /// The parent is judged by what it points to: under a symlinked parent whose target is
    /// append-only (writable, but nothing can be removed from it) the folder cannot be
    /// removed, so its `.DS_Store` stays. (The link itself carries no flags.)
    func testAMoveJudgesASymlinkedParentByItsTarget() throws {
        let src = try tempDir("move3")
        try fm.createDirectory(atPath: src + "/Locked/L", withIntermediateDirectories: true)
        try "l".write(toFile: src + "/Locked/L/l.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: src + "/Locked/L/.DS_Store", atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: src + "/Link", withDestinationPath: src + "/Locked")
        XCTAssertEqual(chflags(src + "/Locked", UInt32(UF_APPEND)), 0)
        addTeardownBlock { _ = chflags(src + "/Locked", 0) }
        let result = try move([SZPathSpec.literal(src + "/Link/L")])
        XCTAssertTrue(result.deletedPaths.contains(src + "/Link/L/l.txt"), "\(result.deletedPaths)")
        XCTAssertTrue(fm.fileExists(atPath: src + "/Locked/L/.DS_Store"), "L cannot go: its .DS_Store stays")
    }

    /// A `.DS_Store` that is in the list twice -- inside the picked folder `A` and picked itself --
    /// is archived, so the cleanup does not count it as left out: changed during the move, it
    /// is kept by the engine and stays.
    func testAMoveKeepsADSStoreAlsoPickedItself() throws {
        let src = try tempDir("move4")
        try fm.createDirectory(atPath: src + "/A", withIntermediateDirectories: true)
        try "a".write(toFile: src + "/A/a.txt", atomically: true, encoding: .utf8)
        try "ds".write(toFile: src + "/A/.DS_Store", atomically: true, encoding: .utf8)
        let changer = ChangeFileWhenArchiving(path: src + "/A/.DS_Store")
        let archive = try tempDir("moved4") + "/moved.7z"
        _ = try move([SZPathSpec.literal(src + "/A"), SZPathSpec.literal(src + "/A/.DS_Store")],
                     to: archive, progress: changer)
        XCTAssertTrue(changer.changed)
        // The list holds the file twice (in A, and picked); by its path both copies are the pick,
        // so both are archived and neither counts as left out.
        XCTAssertEqual(try storedPaths(archive), [".DS_Store", "A", "A/.DS_Store", "A/a.txt"])
        XCTAssertFalse(fm.fileExists(atPath: src + "/A/a.txt"), "moved")
        XCTAssertTrue(fm.fileExists(atPath: src + "/A/.DS_Store"), "archived, changed, kept")
    }

    /// The same file picked under another spelling -- another case on a case-insensitive volume,
    /// or through a symlinked ancestor -- is the same file: archived, so not left out, and kept
    /// when it changes during the move.
    func testAMoveKeepsADSStorePickedUnderAnotherSpelling() throws {
        let src = try tempDir("move5")
        let caseInsensitive = (try? URL(fileURLWithPath: src)
            .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames) == false
        var spellings = ["Link/.DS_Store"]
        if caseInsensitive { spellings.append("A/.ds_store") }
        for spelling in spellings {
            try? fm.removeItem(atPath: src + "/A")
            try? fm.removeItem(atPath: src + "/Link")
            try fm.createDirectory(atPath: src + "/A", withIntermediateDirectories: true)
            try "a".write(toFile: src + "/A/a.txt", atomically: true, encoding: .utf8)
            try "ds".write(toFile: src + "/A/.DS_Store", atomically: true, encoding: .utf8)
            try fm.createSymbolicLink(atPath: src + "/Link", withDestinationPath: src + "/A")
            let changer = ChangeFileWhenArchiving(path: src + "/A/.DS_Store")
            let archive = try tempDir("moved5") + "/moved.7z"
            _ = try move([SZPathSpec.literal(src + "/A"), SZPathSpec.literal(src + "/" + spelling)],
                         to: archive, progress: changer)
            XCTAssertTrue(changer.changed, spelling)
            XCTAssertFalse(fm.fileExists(atPath: src + "/A/a.txt"), "moved (\(spelling))")
            XCTAssertTrue(fm.fileExists(atPath: src + "/A/.DS_Store"), "archived, changed, kept (\(spelling))")
        }
    }

    /// A move (delete after compressing) of `specs` into a new 7z archive, Mac files left out.
    private func move(_ specs: [SZPathSpec], to archive: String? = nil,
                      progress: SZProgressDelegate? = nil) throws -> SZUpdateResult {
        let path = try archive ?? (tempDir("moved") + "/moved.7z")
        let options = SZUpdateOptions(archivePath: path)
        options.formatName = "7z"
        options.excludeMacMetadata = true
        options.deleteAfterCompressing = true
        return try onWorker { try SZUpdater.update(with: options, pathSpecs: specs, progress: progress) }
    }

    /// With -r a name matched inside Mac content is part of it: `7zG a -r arc.7z ._notes` leaves
    /// out `__MACOSX/sub/._notes` and keeps `./._notes`.
    func testARecursiveMacNameInsideMacContentIsLeftOut() throws {
        let src = try tempDir("notes")
        try fm.createDirectory(atPath: src + "/__MACOSX/sub", withIntermediateDirectories: true)
        try "n".write(toFile: src + "/._notes", atomically: true, encoding: .utf8)
        try "n".write(toFile: src + "/__MACOSX/sub/._notes", atomically: true, encoding: .utf8)
        let stored = try inDirectory(src) { try compress([wildcard("._notes", .recursed)]) }
        XCTAssertTrue(stored.contains("._notes"), "\(stored)")
        XCTAssertFalse(stored.contains("__MACOSX/sub/._notes"), "\(stored)")
    }

    /// A wildcard item does not take a pick away: `7zG a arc.7z *.txt ._notes` stores the picked
    /// `._notes`, and what the wildcard finds loses its Mac files.
    func testAWildcardDoesNotTakeAPickAway() throws {
        let src = try sourceWithMacFiles()
        try "n".write(toFile: src + "/._notes", atomically: true, encoding: .utf8)
        try "t".write(toFile: src + "/t.txt", atomically: true, encoding: .utf8)
        let wildcard = SZPathSpec.spec(path: src + "/*.txt", include: true, recursedType: .recursed,
                                       wildcardMatching: true, markMode: .fileOrDir)
        let stored = try compress([wildcard, SZPathSpec.literal(src + "/._notes")])
        XCTAssertTrue(stored.contains("._notes"), "\(stored)")
        XCTAssertTrue(stored.contains("t.txt"))
        XCTAssertTrue(stored.contains("Foo/a.txt"))
        XCTAssertFalse(stored.contains("Foo/._a.txt"), "found by the wildcard, not picked")
    }

    /// Picks with the same name are told apart by their path: a `Foo` picked inside `__MACOSX`
    /// keeps everything while another `Foo` loses its Mac files.
    func testPicksWithTheSameNameStayApart() throws {
        let a = try sourceWithMacFiles()
        let b = try sourceWithMacFiles()
        let stored = try compress([SZPathSpec.literal(a + "/Foo/__MACOSX/Foo"), SZPathSpec.literal(b + "/Foo")],
                                  pathMode: .absolute)
        let inMacFolder = stored.filter { $0.contains("__MACOSX/Foo/") }
        XCTAssertEqual(inMacFolder.map { ($0 as NSString).lastPathComponent }, ["._a.txt"], "\(stored)")
        let bFoo = (b as NSString).lastPathComponent + "/Foo"
        XCTAssertEqual(below("Foo", in: stored.filter { $0.contains(bFoo + "/") && !$0.contains("__MACOSX") }),
                       ["a.txt"], "\(stored)")
        XCTAssertFalse(stored.contains { $0.contains(bFoo + "/") && $0.contains("__MACOSX") || $0.hasSuffix(bFoo + "/._a.txt") })
    }

    /// Items the user picked themselves (a lone `._a.txt` or `__MACOSX` dropped or added) are
    /// always added, whole, by the updater and through CopyFrom; only what is inside a picked
    /// item that is not a Mac item itself is left out.
    func testPickedMacItemsAreAlwaysAdded() throws {
        let src = try sourceWithMacFiles()
        let foo = src + "/Foo"
        let bar = try sourceWithMacFiles() + "/Foo"
        let stored = try compress([SZPathSpec.literal(foo + "/._a.txt"), SZPathSpec.literal(foo + "/.DS_Store"),
                                   SZPathSpec.literal(foo + "/__MACOSX"), SZPathSpec.literal(bar)])
        XCTAssertTrue(stored.contains("._a.txt"))
        XCTAssertTrue(stored.contains(".DS_Store"))
        XCTAssertTrue(stored.contains("__MACOSX/Foo/._a.txt"), "a picked Mac folder is added whole")
        XCTAssertTrue(stored.contains("Foo/a.txt"))
        XCTAssertEqual(below("Foo", in: stored.filter { $0.hasPrefix("Foo") }), ["a.txt"], "inside the picked Foo")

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
            let out = try contents(of: archive)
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

/// Changes a file once the update has scanned (StartArchive), so the engine keeps it after
/// archiving it (Update.cpp compares size and time before deleting).
private final class ChangeFileWhenArchiving: NSObject, SZProgressDelegate {
    private let path: String
    private(set) var changed = false
    init(path: String) { self.path = path }

    func progressSetTitleFileName(_ name: String) {
        guard !changed, let handle = FileHandle(forWritingAtPath: path) else { return }
        handle.seekToEndOfFile()
        handle.write(Data("changed".utf8))
        handle.closeFile()
        changed = true
    }
    func progressSetTotal(_ total: UInt64) {}
    func progressSetCompleted(_ completed: UInt64) {}
    func progressSetRatioInfo(inSize: UInt64, outSize: UInt64) {}
    func progressSetCurrentFile(_ path: String, isDirectory: Bool) {}
    func progressSetNumFilesProcessed(_ numFiles: UInt64) {}
    func progressShowMessage(_ message: String) {}
    func progressSetOperationResult(_ result: SZOperationResult, path: String, isEncrypted: Bool) {}
    func progressAskOverwriteExisting(_ existName: String, existTime: Date?, existSize: NSNumber?,
                                     newName: String, newTime: Date?, newSize: NSNumber?,
                                     suggestedName: AutoreleasingUnsafeMutablePointer<NSString?>?) -> SZOverwriteAnswer {
        .yesToAll
    }
    func progressAskPassword(forPath path: String) -> String? { nil }
    func progressCheckBreak() -> Bool { false }
}
