// SymlinkExtractTests.swift -- symbolic links that go through other links (every macOS framework:
// Headers -> Versions/Current/Headers, Versions/Current -> A) are extracted as links, so an .app
// from a zip keeps a valid signature. A link that leaves the output folder through a link that
// was already there stays refused. The upstream patch is `Apple_CheckLinkPath_in_FS` in
// CPP/7zip/UI/Common/ArchiveExtractCallback.cpp (Mac/docs/upstream-patches.md).

import XCTest
import SevenZipKit

final class SymlinkExtractTests: XCTestCase {

    private let fm = FileManager.default

    private func tempDir(_ name: String) throws -> String {
        let path = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("sz-links-\(name)-\(UUID().uuidString)")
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

    /// Zips `items` (stored links kept as links) into `archive`.
    private func zip(_ items: [String], to archive: String) throws {
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        options.storeSymLinks = NSNumber(value: true)
        let outcome: Result<SZUpdateResult, Error> = offMain {
            do { return .success(try SZUpdater.update(with: options, sourcePaths: items, progress: nil)) }
            catch { return .failure(error) }
        }
        _ = try outcome.get()
    }

    private func extract(_ archive: String, to destination: String) throws -> SZExtractResult {
        let options = SZExtractOptions()
        options.outputDirectory = destination
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.pathMode = .fullPaths
        let outcome: Result<SZExtractResult?, Error> = offMain {
            do { return .success(try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil)) }
            catch { return .failure(error) }
        }
        return try XCTUnwrap(try outcome.get())
    }

    private func linkTarget(_ path: String) -> String? {
        try? fm.destinationOfSymbolicLink(atPath: path)
    }

    /// The layout of a framework bundle: every top-level entry is a link through `Versions/Current`.
    func testAFrameworksLinksThroughLinksAreExtractedAsLinks() throws {
        let src = try tempDir("src")
        let framework = (src as NSString).appendingPathComponent("Kit.framework")
        let versionA = (framework as NSString).appendingPathComponent("Versions/A")
        try fm.createDirectory(atPath: (versionA as NSString).appendingPathComponent("Headers"),
                               withIntermediateDirectories: true)
        try "binary\n".write(toFile: (versionA as NSString).appendingPathComponent("Kit"), atomically: true, encoding: .utf8)
        try "header\n".write(toFile: (versionA as NSString).appendingPathComponent("Headers/Kit.h"),
                             atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: (framework as NSString).appendingPathComponent("Versions/Current"),
                                  withDestinationPath: "A")
        try fm.createSymbolicLink(atPath: (framework as NSString).appendingPathComponent("Kit"),
                                  withDestinationPath: "Versions/Current/Kit")
        try fm.createSymbolicLink(atPath: (framework as NSString).appendingPathComponent("Headers"),
                                  withDestinationPath: "Versions/Current/Headers")
        // Sorted after Versions/: the engine meets it once Versions/Current already is a link,
        // which is when the upstream rule refused it (Sparkle.framework/XPCServices).
        try fm.createDirectory(atPath: (versionA as NSString).appendingPathComponent("XPCServices"),
                               withIntermediateDirectories: true)
        try "xpc\n".write(toFile: (versionA as NSString).appendingPathComponent("XPCServices/Svc"),
                          atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: (framework as NSString).appendingPathComponent("XPCServices"),
                                  withDestinationPath: "Versions/Current/XPCServices")

        let archive = (try tempDir("arc") as NSString).appendingPathComponent("kit.zip")
        try zip([framework], to: archive)
        let out = try tempDir("out")
        let result = try extract(archive, to: out)

        XCTAssertTrue(result.isOK, "\(result.messages)")
        let extracted = (out as NSString).appendingPathComponent("Kit.framework")
        XCTAssertEqual(linkTarget((extracted as NSString).appendingPathComponent("Versions/Current")), "A")
        XCTAssertEqual(linkTarget((extracted as NSString).appendingPathComponent("Kit")), "Versions/Current/Kit")
        XCTAssertEqual(linkTarget((extracted as NSString).appendingPathComponent("Headers")), "Versions/Current/Headers")
        XCTAssertEqual(linkTarget((extracted as NSString).appendingPathComponent("XPCServices")),
                       "Versions/Current/XPCServices")
        XCTAssertEqual(try String(contentsOfFile: (extracted as NSString).appendingPathComponent("Headers/Kit.h"),
                                  encoding: .utf8), "header\n")
    }

    /// A link that the output folder's own (pre-existing) link would take outside stays refused.
    func testALinkThatLeavesTheFolderThroughAnExistingLinkIsStillRefused() throws {
        let src = try tempDir("evil-src")
        let link = (src as NSString).appendingPathComponent("escape")
        try fm.createSymbolicLink(atPath: link, withDestinationPath: "door/secret")
        let archive = (try tempDir("evil-arc") as NSString).appendingPathComponent("evil.zip")
        try zip([link], to: archive)

        let outside = try tempDir("outside")
        let out = try tempDir("evil-out")
        // "door" is already in the destination and points out of it.
        try fm.createSymbolicLink(atPath: (out as NSString).appendingPathComponent("door"), withDestinationPath: outside)

        let result = try extract(archive, to: out)
        XCTAssertFalse(result.isOK)
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was ignored") },
                      "\(result.messages)")
        XCTAssertNil(linkTarget((out as NSString).appendingPathComponent("escape")), "no link may be created")
    }

    /// The same through a pre-existing link that points nowhere yet: `realpath` cannot resolve
    /// it, so it must not be taken as a folder still to be created (upstream-patches.md).
    func testALinkThroughADanglingExistingLinkIsRefused() throws {
        let src = try tempDir("dangling-src")
        let link = (src as NSString).appendingPathComponent("escape")
        try fm.createSymbolicLink(atPath: link, withDestinationPath: "door/secret")
        let archive = (try tempDir("dangling-arc") as NSString).appendingPathComponent("evil.zip")
        try zip([link], to: archive)

        let outside = (try tempDir("dangling-outside") as NSString).appendingPathComponent("not-yet")
        let out = try tempDir("dangling-out")
        try fm.createSymbolicLink(atPath: (out as NSString).appendingPathComponent("door"), withDestinationPath: outside)

        let result = try extract(archive, to: out)
        XCTAssertFalse(result.isOK)
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was ignored") },
                      "\(result.messages)")
        XCTAssertNil(linkTarget((out as NSString).appendingPathComponent("escape")), "no link may be created")
    }

    /// A link checked while a later link was still a placeholder (`a -> z/ext/secret` before
    /// `z -> sub`) leads out through a link already in the folder (`sub/ext`) once `z` is set:
    /// the final check removes it again (upstream-patches.md).
    func testALinkThatLeavesThroughALaterLinkIsRemovedAgain() throws {
        let src = try tempDir("order-src")
        let first = (src as NSString).appendingPathComponent("a")
        let second = (src as NSString).appendingPathComponent("z")
        try fm.createSymbolicLink(atPath: first, withDestinationPath: "z/ext/secret")
        try fm.createSymbolicLink(atPath: second, withDestinationPath: "sub")
        let archive = (try tempDir("order-arc") as NSString).appendingPathComponent("order.zip")
        try zip([first, second], to: archive)

        let outside = try tempDir("order-outside")
        let out = try tempDir("order-out")
        try fm.createDirectory(atPath: (out as NSString).appendingPathComponent("sub"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: (out as NSString).appendingPathComponent("sub/ext"), withDestinationPath: outside)

        let result = try extract(archive, to: out)
        XCTAssertFalse(result.isOK)
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was removed") },
                      "\(result.messages)")
        XCTAssertNil(linkTarget((out as NSString).appendingPathComponent("a")), "the escaping link must be gone")
        XCTAssertEqual(linkTarget((out as NSString).appendingPathComponent("z")), "sub", "the harmless link stays")
    }
}
