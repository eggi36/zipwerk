// EngineNamesTests.swift -- how the engine compares and splits names since 7-Zip 26.07: with case in
// archives (docs/DECISIONS.md, "Names"; upstream's default for macOS is without), and without the
// duplicate separators of a typed path.

import XCTest
@testable import SevenZipKit

final class EngineNamesTests: UpdaterTestCase {

    private func write(_ text: String, _ path: String) throws {
        let parent = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// An archive with `README.txt` and `readme.txt`. The two come from two folders: a Mac volume
    /// does not usually hold both in one.
    private func archiveWithBothCases(in dir: String) throws -> String {
        try write("upper\n", dir + "/one/README.txt")
        try write("lower\n", dir + "/two/readme.txt")
        let archive = dir + "/arc.7z"
        _ = try update(SZUpdateOptions.options(archivePath: archive), [dir + "/one/README.txt"])
        _ = try update(SZUpdateOptions.options(archivePath: archive), [dir + "/two/readme.txt"])
        return archive
    }

    func testAddingANameInAnotherCaseKeepsBothItems() throws {
        let archive = try archiveWithBothCases(in: tempDir("case-add"))
        XCTAssertEqual(try archiveEntryNames(archive).sorted(), ["README.txt", "readme.txt"])
    }

    func testDeletingAnItemLeavesTheOneInAnotherCase() throws {
        let archive = try archiveWithBothCases(in: tempDir("case-delete"))
        let out: Result<SZUpdateResult, Error> = try offMain {
            do {
                return .success(try SZUpdater.deleteItems(named: ["README.txt"], fromArchiveAt: archive,
                                                          options: nil, progress: nil))
            } catch { return .failure(error) }
        }
        _ = try out.get()
        XCTAssertEqual(try archiveEntryNames(archive), ["readme.txt"])
    }

    /// `a arc.7z dir//sub///*.txt` finds what `dir/sub/*.txt` finds.
    func testDuplicateSeparatorsInASpecAreOne() throws {
        let dir = try tempDir("separators")
        _ = try makeSourceTree(in: dir)
        let spec = SZPathSpec.spec(path: dir + "//sub///*.txt", include: true, recursedType: .nonRecursed,
                                   wildcardMatching: true, markMode: .fileOrDir)
        for sorted in [true, false] {
            let out: Result<[String], Error> = try offMain {
                do { return .success(try SZUpdater.expandPathSpecs([spec], sortedArchiveList: sorted)) }
                catch { return .failure(error) }
            }
            XCTAssertEqual(try out.get(), [dir + "/sub/big.txt"], "sorted: \(sorted)")
        }
    }

    /// The same when compressing, with and without "Leave out Mac files": the named folder is stored,
    /// and only what lies inside it is filtered.
    func testDuplicateSeparatorsWhenCompressing() throws {
        let dir = try tempDir("separators-add")
        try write("a\n", dir + "/top/Foo/a.txt")
        try write("x\n", dir + "/top/Foo/.DS_Store")
        for exclude in [false, true] {
            let archive = dir + "/arc-\(exclude).7z"
            let options = SZUpdateOptions.options(archivePath: archive)
            options.excludeMacMetadata = exclude
            _ = try update(options, [dir + "//top///Foo"])
            XCTAssertEqual(try archiveEntryNames(archive).sorted(),
                           exclude ? ["Foo", "Foo/a.txt"] : ["Foo", "Foo/.DS_Store", "Foo/a.txt"])
        }
    }

    /// CMessagePathException carries its message and its path apart since 26.07; both are shown.
    func testAPathErrorNamesItsPathOnASecondLine() throws {
        let dir = try tempDir("path-error")
        try write("a\n", dir + "/a.7z")
        let literal = SZPathSpec.literal(dir + "/a.7z")
        let out: Result<[String], Error> = try offMain {
            do { return .success(try SZUpdater.expandPathSpecs([literal, literal], sortedArchiveList: true)) }
            catch { return .failure(error) }
        }
        XCTAssertThrowsError(try out.get()) { error in
            XCTAssertNotNil((error as NSError).userInfo[SevenZipFailureLadder.pathExceptionUserInfoKey])
            XCTAssertEqual(SevenZipFailureLadder.classify(error).message,
                           "Duplicate archive path:\n" + dir + "/a.7z")
        }
    }
}
