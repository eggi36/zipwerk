// ArchivePreviewModelTests.swift -- the Quick Look preview's listing / summary model
// (Mac/QuickLook/ArchivePreviewModel.swift, quicklook scope) over the checked-in fixtures
// (Mac/scripts/make-fixtures.sh: one 4-file tree, 2024-01-02 14:30:00 UTC):
//
//   readme.txt (12)  notes.md (21)  sub/big.txt (3000)  sub/deep/inner.txt (10)
//
// The tree (folders first, then CompareFileNames_ForFolderList, 01 §3.3), the summary (01 §3.11),
// the caps (time, entries), the encrypted-header case (no password asked), corrupt and
// non-archive files, and the first volume of a multi-volume set read on its own, which is what
// the sandboxed extension sees.

import XCTest
import SevenZipKit

final class ArchivePreviewModelTests: XCTestCase {

    private var fixtures: String {
        guard let url = Bundle(for: ArchivePreviewModelTests.self).resourceURL else { fatalError("no resources") }
        return url.appendingPathComponent("Fixtures").path
    }

    private func fixture(_ name: String) -> String { (fixtures as NSString).appendingPathComponent(name) }

    private func names(_ node: ArchivePreviewNode) -> [String] { node.children.map(\.name) }

    private func child(_ node: ArchivePreviewNode, _ name: String) throws -> ArchivePreviewNode {
        try XCTUnwrap(node.children.first { $0.name == name }, "\(name) in \(names(node))")
    }

    /// The fixture tree, whatever the format.
    private func checkTree(_ preview: ArchivePreview, exactTime: Bool = true,
                           file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(names(preview.root), ["sub", "notes.md", "readme.txt"], "folders first, then by name",
                       file: file, line: line)
        let sub = try child(preview.root, "sub")
        XCTAssertTrue(sub.isDirectory)
        XCTAssertEqual(names(sub), ["deep", "big.txt"], file: file, line: line)
        let deep = try child(sub, "deep")
        XCTAssertEqual(names(deep), ["inner.txt"], file: file, line: line)
        XCTAssertEqual(try child(preview.root, "readme.txt").size, 12, file: file, line: line)
        XCTAssertEqual(try child(sub, "big.txt").size, 3000, file: file, line: line)
        XCTAssertEqual(sub.size, 3010, "a folder's size is the sum of its contents", file: file, line: line)
        XCTAssertEqual(preview.summary.folders, 2, file: file, line: line)
        XCTAssertEqual(preview.summary.files, 4, file: file, line: line)
        XCTAssertEqual(preview.summary.size, 3043, file: file, line: line)
        XCTAssertEqual(preview.listedEntries, 6, file: file, line: line)
        XCTAssertEqual(preview.totalEntries, 6, file: file, line: line)
        let readme = try child(preview.root, "readme.txt")
        if exactTime {
            XCTAssertEqual(readme.modified, Date(timeIntervalSince1970: 1_704_205_800), "2024-01-02 14:30:00 UTC",
                           file: file, line: line)
        } else {
            // zip's DOS time is wall-clock in the fixture maker's zone (make-fixtures.sh).
            XCTAssertEqual(readme.modified?.timeIntervalSince1970 ?? 0, 1_704_205_800, accuracy: 15 * 3600,
                           file: file, line: line)
        }
        XCTAssertTrue(readme.modifiedText.hasPrefix("2024-01-0"), readme.modifiedText, file: file, line: line)
    }

    // MARK: - formats

    func test7zListsTheTreeAndTheSummary() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("test.7z"))
        XCTAssertEqual(preview.status, .complete)
        try checkTree(preview)
        let s = preview.summary
        XCTAssertEqual(s.fileName, "test.7z")
        XCTAssertEqual(s.types, ["7z"])
        XCTAssertTrue(s.method?.contains("LZMA2") ?? false, "\(String(describing: s.method))")
        XCTAssertEqual(s.solid, true, "make-fixtures writes a solid 7z")
        XCTAssertFalse(s.encrypted)
        XCTAssertFalse(s.multiVolume)
        XCTAssertEqual(s.physicalSize, 296)
        XCTAssertNotNil(s.ratioPercent)
        XCTAssertNil(s.warning)
    }

    func testZipListsTheTreeWithPackedSizes() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("test.zip"))
        XCTAssertEqual(preview.status, .complete)
        try checkTree(preview, exactTime: false)
        XCTAssertEqual(preview.summary.types, ["zip"])
        let big = try child(try child(preview.root, "sub"), "big.txt")
        XCTAssertNotNil(big.packedSize)
        XCTAssertLessThan(big.packedSize ?? .max, 3000, "Deflate shrinks 3000 A's")
        XCTAssertNotNil(preview.summary.packedSize)
        XCTAssertEqual(preview.summary.ratioPercent,
                       Int((Double(preview.summary.packedSize!) * 100 / 3043).rounded()))
    }

    /// A .tar.gz opens both levels (CArchiveLink), as 7zFM does: the tree is tar's.
    func testTarGzListsTheTarLevel() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("test.tar.gz"))
        XCTAssertEqual(preview.status, .complete)
        try checkTree(preview)
        XCTAssertEqual(preview.summary.types, ["gzip", "tar"])
        XCTAssertEqual(preview.summary.typeText, "gzip \u{2192} tar")
        XCTAssertEqual(preview.summary.physicalSize, 260, "the outer level's physical size")
    }

    func testTarXzListsTheTarLevel() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("test.tar.xz"))
        XCTAssertEqual(preview.status, .complete)
        try checkTree(preview)
        XCTAssertEqual(preview.summary.types, ["xz", "tar"])
    }

    func testEncryptedFilesListWithoutAPassword() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("secret.zip"))
        XCTAssertEqual(preview.status, .complete)
        try checkTree(preview, exactTime: false)
        XCTAssertTrue(preview.summary.encrypted)
        XCTAssertFalse(preview.summary.headersEncrypted)
        XCTAssertTrue(try child(preview.root, "readme.txt").isEncrypted)
    }

    /// Nested archives are files in the tree; nothing is opened (or extracted) inside them.
    func testNestedArchivesAreFiles() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("nested.zip"))
        XCTAssertEqual(preview.status, .complete)
        XCTAssertEqual(names(preview.root), ["test.7z", "test.tar.gz"])
        XCTAssertFalse(try child(preview.root, "test.7z").isDirectory)
    }

    // MARK: - encrypted headers, corrupt, not an archive

    /// secret.7z has -mhe=on: the open needs the password; the preview asks for none and says so.
    func testEncryptedHeadersAskForNoPassword() {
        let preview = ArchivePreviewBuilder.build(path: fixture("secret.7z"))
        XCTAssertEqual(preview.status, .encrypted)
        XCTAssertTrue(preview.summary.headersEncrypted)
        XCTAssertTrue(preview.summary.encrypted)
        XCTAssertEqual(preview.summary.types, ["7z"], "the type by name")
        XCTAssertTrue(preview.root.children.isEmpty)
        XCTAssertEqual(preview.summary.physicalSize, 382)
    }

    func testCorruptArchiveFailsCleanly() {
        let preview = ArchivePreviewBuilder.build(path: fixture("corrupt.7z"))
        guard case .failed = preview.status else { return XCTFail("\(preview.status)") }
        XCTAssertTrue(preview.root.children.isEmpty)
        XCTAssertFalse(preview.summary.multiVolume)
    }

    func testNotAnArchiveFailsCleanly() {
        let preview = ArchivePreviewBuilder.build(path: fixture("notarchive.zip"))
        guard case .failed = preview.status else { return XCTFail("\(preview.status)") }
        XCTAssertTrue(preview.root.children.isEmpty)
    }

    func testMissingFileFailsCleanly() {
        let preview = ArchivePreviewBuilder.build(path: fixture("no-such-file.7z"))
        guard case .failed = preview.status else { return XCTFail("\(preview.status)") }
    }

    // MARK: - multi-volume

    /// With every volume readable (outside the sandbox) the set lists whole and is marked as one.
    func testFirstVolumeOfAReadableSet() throws {
        let preview = ArchivePreviewBuilder.build(path: fixture("multi.7z.001"))
        XCTAssertEqual(preview.status, .complete)
        XCTAssertEqual(preview.summary.types.last, "7z")
        XCTAssertTrue(preview.summary.multiVolume)
        XCTAssertEqual(names(preview.root), ["random.bin", "vol.txt"])
    }

    /// The sandboxed extension can read only the file it previews: the first volume alone must
    /// give what it can, marked multi-volume, and never claim to be the whole archive.
    func testFirstVolumeAlone() throws {
        let dir = (NSTemporaryDirectory() as NSString).appendingPathComponent("ql-multivol-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let only = (dir as NSString).appendingPathComponent("multi.7z.001")
        try FileManager.default.copyItem(atPath: fixture("multi.7z.001"), toPath: only)
        let preview = ArchivePreviewBuilder.build(path: only)
        XCTAssertTrue(preview.summary.multiVolume, "\(preview.status)")
        XCTAssertNotEqual(names(preview.root), ["random.bin", "vol.txt"], "one volume of three is not the archive")
        if case .failed = preview.status {
            XCTAssertEqual(PreviewNoticeProbe.isVolumeFailure(preview), true)
        }
    }

    func testVolumeNames() {
        for name in ["a.7z.001", "a.zip.002", "a.part1.rar", "a.part12.rar", "a.z01", "a.r00"] {
            XCTAssertTrue(ArchivePreviewBuilder.isVolumeName(name), name)
        }
        for name in ["a.7z", "a.rar", "a.zip", "partial.rar", "a.tar.gz", "a.mp3", "a.part.rar"] {
            XCTAssertFalse(ArchivePreviewBuilder.isVolumeName(name), name)
        }
    }

    // MARK: - caps

    func testEntryCapTruncatesTheTreeButCountsEverything() throws {
        var limits = ArchivePreviewLimits()
        limits.maxListedEntries = 3
        let preview = ArchivePreviewBuilder.build(path: fixture("test.7z"), limits: limits)
        XCTAssertEqual(preview.listedEntries, 3)
        XCTAssertEqual(preview.totalEntries, 6)
        XCTAssertEqual(preview.status, .truncated(notShown: 3))
        XCTAssertEqual(preview.summary.files, 4, "the summary counts every entry")
        XCTAssertEqual(preview.summary.folders, 2)
        XCTAssertEqual(preview.summary.size, 3043)
        // "sub" holds more than the part in the tree: its size is not known, so none is shown.
        let sub = try child(preview.root, "sub")
        XCTAssertNil(sub.size)
        XCTAssertNil(sub.packedSize)
    }

    /// No time left: the open (or, for a tiny archive that opens before the first check, the
    /// listing) stops; nothing hangs and the result says so.
    func testTimeCapStops() {
        var limits = ArchivePreviewLimits()
        limits.timeLimit = 0
        limits.fallbackTimeLimit = 0
        for name in ["test.tar.gz", "test.7z", "test.zip"] {
            let preview = ArchivePreviewBuilder.build(path: fixture(name), limits: limits)
            guard case .stopped = preview.status else { XCTFail("\(name): \(preview.status)"); continue }
            XCTAssertLessThanOrEqual(preview.listedEntries, preview.totalEntries, name)
        }
    }

    /// A stopped open of a stream compressor falls back to its outer level, so the preview can
    /// still say what the file is.
    func testStoppedOpenFallsBackToTheOuterLevel() {
        var preview = ArchivePreview()
        preview.status = .stopped(openStopped: true, tooManyEntries: false)
        ArchivePreviewBuilder.openOuterLevel(path: fixture("test.tar.gz"), into: &preview,
                                             limits: ArchivePreviewLimits(), timestampLevel: .min,
                                             isCancelled: { false })
        XCTAssertEqual(preview.status, .stopped(openStopped: true, tooManyEntries: false), "the status stays")
        XCTAssertEqual(preview.summary.types, ["gzip"])
        XCTAssertEqual(names(preview.root), ["test.tar"])
        XCTAssertEqual(preview.root.children.first?.isDirectory, false)
    }

    /// A zip of `count` empty files.
    private func zipOfEmptyFiles(_ count: Int) -> Data {
        func le(_ value: Int, _ bytes: Int) -> [UInt8] { (0..<bytes).map { UInt8((value >> (8 * $0)) & 0xff) } }
        var files = Data(), directory = Data()
        for i in 0..<count {
            let name = Array("\(i)".utf8)
            // Version 1.0, no flags, stored, 1980-01-01, CRC and sizes 0.
            let common = le(10, 2) + le(0, 6) + le(0x21, 2) + le(0, 12) + le(name.count, 2) + le(0, 2)
            directory += [0x50, 0x4B, 1, 2] + le(10, 2) + common + le(0, 10) + le(files.count, 4) + name
            files += [0x50, 0x4B, 3, 4] + common + name
        }
        let end = [0x50, 0x4B, 5, 6] + le(0, 4) + le(count, 2) + le(count, 2) + le(directory.count, 4)
            + le(files.count, 4) + le(0, 2)
        return files + directory + end
    }

    /// The entry cap of the open itself (memory): an archive reporting more items is stopped. zip
    /// reports its end record's count at once and is asked whether to go on every 4096 items.
    func testOpenEntryCapStops() throws {
        let path = (NSTemporaryDirectory() as NSString).appendingPathComponent("ql-cap-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(atPath: path) }
        try zipOfEmptyFiles(5000).write(to: URL(fileURLWithPath: path))
        var limits = ArchivePreviewLimits()
        limits.timeLimit = 60
        limits.maxOpenedEntries = 5000
        let whole = ArchivePreviewBuilder.build(path: path, limits: limits)
        XCTAssertEqual(whole.status, .complete)
        XCTAssertEqual(whole.summary.files, 5000)
        limits.maxOpenedEntries = 4999
        XCTAssertEqual(ArchivePreviewBuilder.build(path: path, limits: limits).status,
                       .stopped(openStopped: true, tooManyEntries: true))
    }

    /// tar has no such record and reports what it has read so far, every 65 536 items (TarIn.cpp,
    /// `CArchive::Progress`): too many for a fixture, so the watchdog is asked directly.
    func testOpenEntryCapCountsTheItemsReadSoFar() {
        let watchdog = OpenWatchdog(deadline: .distantFuture, maxEntries: 100, isCancelled: { false })
        watchdog.progressSetNumFilesProcessed(100)
        XCTAssertFalse(watchdog.progressCheckBreak())
        watchdog.progressSetNumFilesProcessed(101)
        XCTAssertTrue(watchdog.progressCheckBreak())
        XCTAssertEqual(watchdog.stopReason, .tooManyEntries)
    }

    func testCancelledBeforeTheOpen() {
        let preview = ArchivePreviewBuilder.build(path: fixture("test.7z"), isCancelled: { true })
        XCTAssertEqual(preview.status, .cancelled)
    }

    // MARK: - pieces

    func testRatio() {
        var s = ArchivePreviewSummary()
        s.size = 1000
        s.packedSize = 250
        XCTAssertEqual(s.ratioPercent, 25)
        s.packedSize = nil
        s.physicalSize = 500
        XCTAssertEqual(s.ratioPercent, 50, "the physical size when no item has a packed size")
        s.size = 0
        XCTAssertNil(s.ratioPercent)
    }

    func testSortIsFoldersFirstThenNaturalName() {
        let root = ArchivePreviewNode(name: "", isDirectory: true)
        for name in ["file10.txt", "File2.txt", "b"] { root.add(ArchivePreviewNode(name: name, isDirectory: false)) }
        _ = root.folder(named: "zdir")
        _ = root.folder(named: "Adir")
        root.sortTree()
        XCTAssertEqual(root.children.map(\.name), ["Adir", "zdir", "b", "File2.txt", "file10.txt"])
    }

    func testImplicitFoldersAreMadeOnce() {
        let root = ArchivePreviewNode(name: "", isDirectory: true)
        let a = root.folder(named: "a")
        XCTAssertTrue(root.folder(named: "a") === a)
        a.add(ArchivePreviewNode(name: "x", isDirectory: false))
        XCTAssertEqual(root.descendantCount, 2)
    }

    // MARK: - the display settings the app pushes (QuickLookPreferences)

    func testPreferencesRoundTripThroughTheContainer() throws {
        let home = (NSTemporaryDirectory() as NSString).appendingPathComponent("ql-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(atPath: home) }
        let prefs = QuickLookPreferences(language: "de", theme: "dark", timestampLevel: 0, timestampShowUTC: true)
        XCTAssertFalse(prefs.write(home: home), "no container yet: nothing is written")
        try FileManager.default.createDirectory(at: QuickLookPreferences.containerURL(home: home),
                                                withIntermediateDirectories: true)
        XCTAssertTrue(prefs.write(home: home))
        XCTAssertEqual(QuickLookPreferences.load(from: QuickLookPreferences.snapshotURL(home: home)), prefs)
        XCTAssertTrue(QuickLookPreferences.snapshotURL(home: home).path
            .hasSuffix("Library/Containers/io.github.eggi36.zipwerk.QuickLook/Data/Library/Preferences/io.github.eggi36.zipwerk.quicklook.plist"))
        XCTAssertEqual(QuickLookPreferences.realHomeDirectory("/Users/me/Library/Containers/x/Data"), "/Users/me")
        XCTAssertEqual(QuickLookPreferences.realHomeDirectory("/Users/me"), "/Users/me")
        XCTAssertEqual(Set(prefs.dictionary.keys), ["Lang", "FM.Theme", "FM.TimestampLevel", "FM.TimestampShowUTC"],
                       "the four display settings and nothing else (no URL secret)")
    }
}

/// The view's notice rule lives in the AppKit file; the unit tests only need the volume case.
private enum PreviewNoticeProbe {
    static func isVolumeFailure(_ preview: ArchivePreview) -> Bool {
        if case .failed = preview.status { return preview.summary.multiVolume }
        return false
    }
}

// MARK: - streamed tar (SZStreamTar): bigger sets made here with the system's bsdtar

final class ArchivePreviewStreamedTarTests: XCTestCase {

    private var work = ""

    override func setUpWithError() throws {
        work = (NSTemporaryDirectory() as NSString).appendingPathComponent("ql-stream-\(UUID().uuidString)")
        let src = (work as NSString).appendingPathComponent("src/dir")
        try FileManager.default.createDirectory(atPath: src, withIntermediateDirectories: true)
        for i in 0..<40 {
            try Data(repeating: UInt8(i), count: 100 + i).write(to: URL(fileURLWithPath: "\(src)/f\(i).bin"))
        }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: work)
    }

    /// `/usr/bin/tar --no-mac-metadata -c<flag>f <name> -C src dir`. Without the option (and
    /// COPYFILE_DISABLE) bsdtar adds a `._name` AppleDouble entry for every file that carries an
    /// extended attribute (macOS gives new files some), which doubled the entry counts.
    private func makeTar(_ name: String, _ flag: String) throws -> String {
        let out = (work as NSString).appendingPathComponent(name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["--no-mac-metadata", "-c\(flag)f", out, "-C", (work as NSString).appendingPathComponent("src"), "dir"]
        process.environment = ProcessInfo.processInfo.environment.merging(["COPYFILE_DISABLE": "1"]) { _, new in new }
        try process.run()
        process.waitUntilExit()
        try XCTSkipUnless(process.terminationStatus == 0, "bsdtar could not write \(name)")
        return out
    }

    func testTarGzListsEveryEntry() throws {
        let path = try makeTar("set.tar.gz", "z")
        let preview = ArchivePreviewBuilder.build(path: path)
        XCTAssertEqual(preview.status, .complete)
        XCTAssertEqual(preview.summary.types, ["gzip", "tar"])
        XCTAssertEqual(preview.summary.files, 40)
        XCTAssertEqual(preview.summary.folders, 1)
        XCTAssertEqual(preview.root.children.map(\.name), ["dir"])
        XCTAssertEqual(preview.root.children.first?.children.count, 40)
        XCTAssertEqual(preview.root.children.first?.children.first?.name, "f0.bin", "natural order: f0 < f1 < f2 < f10")
        XCTAssertEqual(preview.root.children.first?.children[2].name, "f2.bin")
        XCTAssertEqual(preview.summary.size, (0..<40).reduce(UInt64(0)) { $0 + UInt64(100 + $1) })
    }

    func testTarBz2AndTgzName() throws {
        let bz2 = ArchivePreviewBuilder.build(path: try makeTar("set.tar.bz2", "j"))
        XCTAssertEqual(bz2.summary.types, ["bzip2", "tar"])
        XCTAssertEqual(bz2.summary.files, 40)
        let tgz = ArchivePreviewBuilder.build(path: try makeTar("set.tgz", "z"))
        XCTAssertEqual(tgz.summary.types, ["gzip", "tar"])
        XCTAssertEqual(tgz.summary.files, 40)
    }

    func testStreamedEntryCap() throws {
        var limits = ArchivePreviewLimits()
        limits.maxListedEntries = 10
        let preview = ArchivePreviewBuilder.build(path: try makeTar("set.tar.gz", "z"), limits: limits)
        XCTAssertEqual(preview.listedEntries, 10)
        XCTAssertEqual(preview.totalEntries, 41)
        XCTAssertEqual(preview.status, .truncated(notShown: 31))
        XCTAssertEqual(preview.summary.files, 40, "counted to the end")
    }

    /// Out of time while streaming: stopped, never hanging, the outer level kept.
    func testStreamedTimeCap() throws {
        let path = try makeTar("set.tar.gz", "z")
        var preview = ArchivePreviewBuilder.build(path: path)
        preview.status = .complete
        let start = Date()
        _ = ArchivePreviewBuilder.listStreamedTar(path: path, outerFormat: "gzip", into: &preview,
                                                  limits: ArchivePreviewLimits(), deadline: Date.distantPast,
                                                  timestampLevel: .min, isCancelled: { false })
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        guard case .stopped = preview.status else { return XCTFail("\(preview.status)") }
    }

    private func gzip(_ content: Data, as name: String) throws -> String {
        let plain = (work as NSString).appendingPathComponent(name)
        try content.write(to: URL(fileURLWithPath: plain))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        process.arguments = [plain]
        try process.run()
        process.waitUntilExit()
        return plain + ".gz"
    }

    /// What was read is shown, and the notice says that it is not everything.
    func testADamagedTarGzIsNotShownAsComplete() throws {
        // Bytes that do not compress, so that a cut falls between the entries.
        var generator = SystemRandomNumberGenerator()
        let src = (work as NSString).appendingPathComponent("src/dir")
        for i in 0..<40 {
            let bytes = (0..<20_000).map { _ in UInt8.random(in: 0...255, using: &generator) }
            try Data(bytes).write(to: URL(fileURLWithPath: "\(src)/f\(i).bin"))
        }
        let path = try makeTar("set.tar.gz", "z")
        let whole = try Data(contentsOf: URL(fileURLWithPath: path))
        XCTAssertNil(ArchivePreviewBuilder.build(path: path).summary.warning)

        // A half-downloaded file.
        try whole.prefix(whole.count / 2).write(to: URL(fileURLWithPath: path))
        let half = ArchivePreviewBuilder.build(path: path)
        XCTAssertEqual(half.summary.types, ["gzip", "tar"])
        XCTAssertGreaterThan(half.summary.files, 5)
        XCTAssertLessThan(half.summary.files, 40)
        XCTAssertEqual(half.summary.warning, "Unexpected end of data")
        XCTAssertNil(half.root.children.first?.size, "the sum of a part is not the folder's size")

        // Every entry can be read, but the checksum behind them is wrong.
        var bad = whole
        bad[bad.count - 8] ^= 1
        try bad.write(to: URL(fileURLWithPath: path))
        let damaged = ArchivePreviewBuilder.build(path: path)
        XCTAssertEqual(damaged.summary.files, 40)
        XCTAssertEqual(damaged.summary.warning, "CRC failed")
        XCTAssertEqual(damaged.root.children.first?.size, 40 * 20_000, "nothing is missing from the sum")

        // A sound gzip of a tar that was cut.
        let tar = try Data(contentsOf: URL(fileURLWithPath: try makeTar("plain.tar", "")))
        let cut = ArchivePreviewBuilder.build(path: try gzip(tar.prefix(tar.count / 2), as: "cut.tar"))
        XCTAssertGreaterThan(cut.summary.files, 5)
        XCTAssertEqual(cut.summary.warning, "Unexpected end of data")
        XCTAssertNil(cut.root.children.first?.size)

        // The same tar on its own (the Agent's listing), and cut exactly between two entries: 1 header
        // for the folder, then a header and 20 000 bytes in 40 records for each file.
        let plain = (work as NSString).appendingPathComponent("plain-cut.tar")
        for length in [tar.count / 2, 512 * (1 + 10 * 41)] {
            try tar.prefix(length).write(to: URL(fileURLWithPath: plain))
            let part = ArchivePreviewBuilder.build(path: plain)
            XCTAssertGreaterThan(part.summary.files, 5)
            XCTAssertLessThan(part.summary.files, 40)
            XCTAssertNil(part.root.children.first?.size, "cut at \(length)")
            let zipped = ArchivePreviewBuilder.build(path: try gzip(tar.prefix(length), as: "cut-\(length).tar"))
            XCTAssertNil(zipped.root.children.first?.size, "cut at \(length)")
        }
    }

    /// SZStreamTar's promise: a stream that is no tar is `notArchive`, and is not read to its end
    /// (the damaged checksum behind this one would be reported otherwise).
    func testAStreamThatIsNoTarIsNotReadOn() throws {
        var generator = SystemRandomNumberGenerator()
        let noise = Data((0..<4_000_000).map { _ in UInt8.random(in: 1...255, using: &generator) })
        let long = try gzip(noise, as: "noise.tar")
        var bytes = try Data(contentsOf: URL(fileURLWithPath: long))
        bytes[bytes.count - 8] ^= 1
        try bytes.write(to: URL(fileURLWithPath: long))
        for path in [long, try gzip(Data("not a tar\n".utf8), as: "short.tar")] {
            XCTAssertThrowsError(try SZStreamTar.listTarInsideFile(atPath: path, outerFormat: "gzip", timestampLevel: .min,
                                                                   checkBreak: { false }, entry: { _ in true })) { error in
                XCTAssertEqual((error as NSError).code, SZError.Code.notArchive.rawValue, "\(path): \(error)")
            }
        }
    }

    /// A tar whose first header is damaged is a tar: the preview of the outer level says so.
    func testADamagedFirstTarHeaderIsReported() throws {
        var tar = try Data(contentsOf: URL(fileURLWithPath: try makeTar("plain.tar", "")))
        XCTAssertEqual(tar.subdata(in: 257..<262), Data("ustar".utf8))
        tar[0] ^= 1
        let preview = ArchivePreviewBuilder.build(path: try gzip(tar, as: "bad.tar"))
        XCTAssertEqual(preview.summary.types, ["gzip"])
        XCTAssertEqual(preview.summary.warning, "Headers Error")
    }

    /// The tree is walked recursively on a worker thread's small stack: its depth is bounded.
    func testAVeryDeepPathDoesNotOverflowTheStack() throws {
        func header(_ name: String, size: Int, type: String) -> Data {
            var h = Data(count: 512)
            func put(_ s: String, at offset: Int) { h.replaceSubrange(offset..<offset + s.utf8.count, with: Data(s.utf8)) }
            put(name, at: 0)
            put("0000644\0", at: 100)
            put("0000000\0", at: 108)
            put("0000000\0", at: 116)
            put(String(format: "%011o\0", size), at: 124)
            put("00000000000\0", at: 136)
            put("        ", at: 148)
            put(type, at: 156)
            put("ustar  \0", at: 257)
            put(String(format: "%06o\0 ", h.reduce(0) { $0 + Int($1) }), at: 148)
            return h
        }
        let name = Data((String(repeating: "a/", count: 8000) + "f\0").utf8)
        var tar = header("././@LongLink", size: name.count, type: "L") + name
        tar.append(Data(count: (512 - tar.count % 512) % 512))
        tar.append(header("a", size: 0, type: "0"))
        tar.append(Data(count: 1024))
        let path = try gzip(tar, as: "deep.tar")

        let done = expectation(description: "built")
        nonisolated(unsafe) var preview: ArchivePreview?
        DispatchQueue.global(qos: .userInitiated).async {
            preview = ArchivePreviewBuilder.build(path: path)
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(preview?.summary.files, 1)
        var node = try XCTUnwrap(preview?.root), levels = 0
        while let next = node.children.first { node = next; levels += 1; if next.name == "[LONG_PATH]" { break } }
        XCTAssertEqual(levels, 1025)
        XCTAssertEqual(node.children.map(\.name), ["f"])
    }

    /// A zip can claim any packed size.
    func testARatioThatFitsNoIntIsLeftOut() {
        var summary = ArchivePreviewSummary()
        summary.size = 1
        summary.packedSize = 1 << 61
        XCTAssertNil(summary.ratioPercent)
        summary.packedSize = 2
        XCTAssertEqual(summary.ratioPercent, 200)
    }

    /// A gzip that holds no tar keeps the gzip listing.
    func testGzipOfAPlainFile() throws {
        let plain = (work as NSString).appendingPathComponent("notes.txt")
        try Data("not a tar\n".utf8).write(to: URL(fileURLWithPath: plain))
        let gz = (work as NSString).appendingPathComponent("notes.tar.gz")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        process.arguments = ["-k", plain]
        try process.run()
        process.waitUntilExit()
        try FileManager.default.moveItem(atPath: plain + ".gz", toPath: gz)
        let preview = ArchivePreviewBuilder.build(path: gz)
        XCTAssertEqual(preview.status, .complete)
        XCTAssertEqual(preview.summary.types, ["gzip"])
        XCTAssertEqual(preview.root.children.count, 1)
    }
}

// MARK: - folder sizes of a volume set (minimal volumes built here: macOS has no tool for them)

final class ArchivePreviewVolumeTests: XCTestCase {

    private var work = ""

    override func setUpWithError() throws {
        work = (NSTemporaryDirectory() as NSString).appendingPathComponent("ql-volumes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: work)
    }

    private func file(_ name: String) -> String { (work as NSString).appendingPathComponent(name) }

    private func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)] }
    private func le32(_ v: Int) -> [UInt8] { le16(v & 0xFFFF) + le16(v >> 16 & 0xFFFF) }

    private func crc32(_ bytes: [UInt8]) -> Int {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? crc >> 1 ^ 0xEDB8_8320 : crc >> 1 }
        }
        return Int(~crc)
    }

    /// A RAR5 volume holding d/<name> with `size` stored bytes (every number below 128: one-byte vints).
    private func rar5(volume: UInt8, name: String, size: Int, more: Bool) -> Data {
        func block(_ body: [UInt8]) -> [UInt8] {
            let sized = [UInt8(body.count)] + body
            return le32(crc32(sized)) + sized
        }
        let path = Array("d/\(name)".utf8)
        var out: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]
        out += block([1, 0, 3, volume])                                     // main: volume, with a number
        out += block([2, 2, UInt8(size), 0, UInt8(size), 0, 0, 1, UInt8(path.count)] + path)
        out += [UInt8](repeating: 0, count: size)
        out += block([5, 0, more ? 1 : 0])                                  // end: more volumes follow
        return Data(out)
    }

    /// The same as a RAR4 volume.
    private func rar4(volume: Int, name: String, size: Int, more: Bool) -> Data {
        func block(_ type: UInt8, _ flags: Int, _ body: [UInt8]) -> [UInt8] {
            let header = [type] + le16(flags) + le16(7 + body.count) + body
            return le16(crc32(header) & 0xFFFF) + header
        }
        let path = Array("d\\\(name)".utf8)
        var out: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00]
        out += block(0x73, 0x11 | (volume == 0 ? 0x100 : 0), [UInt8](repeating: 0, count: 6))
        out += block(0x74, 0x8000, le32(size) + le32(size) + [2] + le32(0) + le32(0x5A21_0000)
            + [20, 0x30] + le16(path.count) + le32(0x20) + path)
        out += [UInt8](repeating: 0, count: size)
        out += block(0x7B, 0x4008 | (more ? 1 : 0), le16(volume))
        return Data(out)
    }

    /// A cabinet of a set, holding d\<name> in a stored folder of its own.
    private func cab(number: Int, name: String, size: Int, previous: String?, next: String?) -> Data {
        var links: [UInt8] = []
        for link in [previous, next].compactMap({ $0 }) { links += Array(link.utf8) + [0, 0] }
        let entry = le32(size) + le32(0) + le16(0) + le16(0x5A21) + le16(0) + le16(0x20)
            + Array("d\\\(name)".utf8) + [0]
        let files = 36 + links.count + 8
        let data = files + entry.count
        let flags = (previous == nil ? 0 : 1) | (next == nil ? 0 : 2)
        var out = Array("MSCF".utf8) + le32(0) + le32(data + 8 + size) + le32(0) + le32(files) + le32(0)
        out += [3, 1] + le16(1) + le16(1) + le16(flags) + le16(7) + le16(number) + links
        out += le32(data) + le16(1) + le16(0) + entry
        out += le32(0) + le16(size) + le16(size) + [UInt8](repeating: 0, count: size)
        return Data(out)
    }

    /// The whole set has its folder's size; a volume without the others has none, first or last.
    private func check(_ type: String, _ volumes: [(name: String, data: Data)], line: UInt = #line) throws {
        for volume in volumes { try volume.data.write(to: URL(fileURLWithPath: file(volume.name))) }
        let whole = ArchivePreviewBuilder.build(path: file(volumes[0].name))
        XCTAssertEqual(whole.summary.types, [type], line: line)
        XCTAssertEqual(whole.status, .complete, line: line)
        XCTAssertEqual(whole.summary.files, 2, line: line)
        XCTAssertNil(whole.summary.warning, line: line)
        XCTAssertEqual(whole.root.children.first?.size, 150, line: line)

        for volume in volumes {
            for other in volumes where other.name != volume.name {
                try FileManager.default.removeItem(atPath: file(other.name))
            }
            let alone = ArchivePreviewBuilder.build(path: file(volume.name))
            XCTAssertEqual(alone.summary.types, [type], volume.name, line: line)
            XCTAssertEqual(alone.summary.files, 1, volume.name, line: line)
            XCTAssertEqual(alone.root.children.first?.name, "d", volume.name, line: line)
            XCTAssertNil(alone.root.children.first?.size, volume.name, line: line)
            for other in volumes { try other.data.write(to: URL(fileURLWithPath: file(other.name))) }
        }
    }

    func testRar5VolumeAloneHasNoFolderSizes() throws {
        try check("Rar5", [("set.part1.rar", rar5(volume: 0, name: "a.bin", size: 100, more: true)),
                           ("set.part2.rar", rar5(volume: 1, name: "b.bin", size: 50, more: false))])
    }

    func testRar4VolumeAloneHasNoFolderSizes() throws {
        try check("Rar", [("set.part1.rar", rar4(volume: 0, name: "a.bin", size: 100, more: true)),
                          ("set.part2.rar", rar4(volume: 1, name: "b.bin", size: 50, more: false))])
    }

    func testCabinetAloneHasNoFolderSizes() throws {
        try check("Cab", [("set1.cab", cab(number: 0, name: "a.bin", size: 100, previous: nil, next: "set2.cab")),
                          ("set2.cab", cab(number: 1, name: "b.bin", size: 50, previous: "set1.cab", next: nil))])
    }

    /// A zip's last volume lists the whole set, so its sums are right without the others.
    func testLastVolumeOfAZipKeepsFolderSizes() throws {
        try FileManager.default.createDirectory(atPath: file("d"), withIntermediateDirectories: true)
        var generator = SystemRandomNumberGenerator()
        for i in 0..<5 {
            let bytes = (0..<20_000).map { _ in UInt8.random(in: 0...255, using: &generator) }
            try Data(bytes).write(to: URL(fileURLWithPath: file("d/f\(i).bin")))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-r", "-s", "64k", "set.zip", "d"]
        process.currentDirectoryURL = URL(fileURLWithPath: work)
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let first = file("set.z01"), firstAlone = file("alone.z01")
        try FileManager.default.moveItem(atPath: first, toPath: firstAlone)
        let last = ArchivePreviewBuilder.build(path: file("set.zip"))
        XCTAssertEqual(last.summary.files, 5)
        XCTAssertNotNil(last.summary.warning, "the missing volume is still named")
        XCTAssertEqual(last.root.children.first?.size, 100_000)

        // The first volume has no central directory: only what its local headers say.
        let part = ArchivePreviewBuilder.build(path: firstAlone)
        XCTAssertLessThan(part.summary.files, 5)
        XCTAssertNil(part.root.children.first?.size)
    }
}
