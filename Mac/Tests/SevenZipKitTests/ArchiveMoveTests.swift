// ArchiveMoveTests.swift -- an updated archive is written to a temporary file, the old one is deleted
// and the new one moved into its place (Update.cpp:1635-1690, ArchiveFolderOut.cpp:204-241). A cancel
// or a failure at that point must not lose the archive.

import XCTest
import SevenZipKit

/// Does something the moment the new archive is about to be moved.
private final class MoveStub: NSObject, SZProgressDelegate {
    var onMove: (_ temp: String, _ final: String) -> Void = { _, _ in }
    var cancelled = false
    private(set) var temp = ""
    private(set) var messages: [String] = []

    func progressSetTotal(_ total: UInt64) {}
    func progressSetCompleted(_ completed: UInt64) {}
    func progressSetRatioInfo(inSize: UInt64, outSize: UInt64) {}
    func progressSetCurrentFile(_ path: String, isDirectory: Bool) {}
    func progressSetNumFilesProcessed(_ numFiles: UInt64) {}
    func progressSetTotalFiles(_ totalFiles: UInt64) {}
    func progressSetStatus(_ status: SZProgressStatus) {}
    func progressSetTitleFileName(_ name: String) {}
    func progressShowMessage(_ message: String) { messages.append(message) }
    func progressMoveArchive(from sourcePath: String, toPath destinationPath: String, size: UInt64) {
        temp = sourcePath
        onMove(sourcePath, destinationPath)
    }
    func progressSetOperationResult(_ result: SZOperationResult, path: String, isEncrypted: Bool) {}
    func progressAskOverwriteExisting(_ existName: String, existTime: Date?, existSize: NSNumber?,
                                      newName: String, newTime: Date?, newSize: NSNumber?,
                                      suggestedName: AutoreleasingUnsafeMutablePointer<NSString?>?)
        -> SZOverwriteAnswer { .yes }
    func progressAskPassword(forPath path: String) -> String? { nil }
    func progressCheckBreak() -> Bool { cancelled }
}

final class ArchiveMoveTests: UpdaterTestCase {

    /// `<dir>/a.zip` holding readme.txt, and a file to add.
    private func fixture() throws -> (dir: String, archive: String, extra: String) {
        let source = try tempDir("move-src") as NSString
        let readme = source.appendingPathComponent("readme.txt"), extra = source.appendingPathComponent("extra.txt")
        try "one".write(toFile: readme, atomically: true, encoding: .utf8)
        try "two".write(toFile: extra, atomically: true, encoding: .utf8)
        let dir = try tempDir("move-out")
        let archive = (dir as NSString).appendingPathComponent("a.zip")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        _ = try update(options, [readme])
        return (dir, archive, extra)
    }

    private func add(_ path: String, to archive: String, _ stub: MoveStub) throws -> Result<Void, Error> {
        let options = SZUpdateOptions(archivePath: archive)
        options.workingDirectory = try tempDir("move-work") + "/"
        return try offMain {
            do { _ = try SZUpdater.addPaths([path], toArchiveAt: archive, options: options, progress: stub); return .success(()) }
            catch { return .failure(error) }
        }
    }

    private func names(_ archive: String) throws -> [String] {
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        return (0..<root.itemCount).map { root.nameOfItem(at: $0) }.sorted()
    }

    /// Takes the archive's folder away, so that the move has nowhere to go.
    private func hideFolder(_ dir: String, _ stub: MoveStub) {
        stub.onMove = { _, _ in XCTAssertEqual(rename(dir, dir + "-gone"), 0) }
        addTeardownBlock { try? FileManager.default.removeItem(atPath: dir + "-gone") }
    }

    func testACancelDuringTheMoveKeepsTheArchive() throws {
        let (_, archive, extra) = try fixture()
        let stub = MoveStub()
        stub.onMove = { [unowned stub] _, _ in stub.cancelled = true }
        _ = try add(extra, to: archive, stub)
        XCTAssertFalse(stub.temp.isEmpty)
        XCTAssertEqual(try names(archive), ["extra.txt", "readme.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stub.temp))
    }

    func testAFailedMoveNamesTheTemporaryFile() throws {
        let (dir, archive, extra) = try fixture()
        let stub = MoveStub()
        hideFolder(dir, stub)
        guard case .failure(let error) = try add(extra, to: archive, stub) else { return XCTFail("the move succeeded") }
        XCTAssertTrue(error.localizedDescription.contains(stub.temp), error.localizedDescription)
        XCTAssertTrue(error.localizedDescription.contains(archive), error.localizedDescription)
        XCTAssertEqual(try names(stub.temp), ["extra.txt", "readme.txt"])
    }

    func testAFailedMoveInAnOpenArchiveNamesTheTemporaryFile() throws {
        let (dir, archive, extra) = try fixture()
        // The temporary file goes to another folder than the archive (Options > Folders).
        useIsolatedSettings()          // the working folder is a setting: never the user's own
        let work = SZWorkDirSettings()
        work.mode = .specified
        work.path = try tempDir("move-work") + "/"
        work.forRemovableOnly = false
        work.save()

        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let stub = MoveStub()
        hideFolder(dir, stub)
        XCTAssertThrowsError(try root.copyItems(named: ["extra.txt"], fromFolderPath: (extra as NSString).deletingLastPathComponent + "/",
                                               moveMode: false, progress: stub))
        XCTAssertTrue(stub.messages.contains { $0.contains(stub.temp) && $0.contains(archive) }, "\(stub.messages)")
        XCTAssertEqual(try names(stub.temp), ["extra.txt", "readme.txt"])
    }
}
