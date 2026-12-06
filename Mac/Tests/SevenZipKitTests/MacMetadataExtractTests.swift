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
}
