// QuarantineExtractTests.swift -- the macOS Zone.Identifier: `com.apple.quarantine` propagated from
// the archive to the files an ordinary extraction writes (01-fm-feature-inventory.md 9 #23,
// `-snz`, Options "Propagate Zone.Id stream", 01b 4.19). Scope `opsgaps`.
//
// The engine's own CArchiveExtractCallback does the work (ReadZoneFile_Of_BaseFile /
// WriteZoneFile_To_BaseFile, enabled for __APPLE__ in Mac/docs/upstream-patches.md), so the kOffice
// extension list is upstream's.

import XCTest
import SevenZipKit
import Darwin

final class QuarantineExtractTests: UpdaterTestCase {

    private static let attribute = "com.apple.quarantine"
    private static let value = "0083;66f00000;Safari;9A1B2C3D-0000-4000-8000-000000000001"

    private func quarantine(of path: String) -> String? {
        let size = getxattr(path, Self.attribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard getxattr(path, Self.attribute, &buf, size, 0, XATTR_NOFOLLOW) == size else { return nil }
        return String(decoding: buf, as: UTF8.self)
    }

    private func setQuarantine(_ path: String) {
        let bytes = Array(Self.value.utf8)
        XCTAssertEqual(setxattr(path, Self.attribute, bytes, bytes.count, 0, 0), 0, String(cString: strerror(errno)))
    }

    /// A 7z with readme.txt, report.docx (an Office extension) and sub/inner.txt.
    private func makeArchive(quarantined: Bool) throws -> String {
        let src = try tempDir("qsrc")
        let fm = FileManager.default
        try "hello\n".write(toFile: (src as NSString).appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        try "not really word\n".write(toFile: (src as NSString).appendingPathComponent("report.docx"), atomically: true, encoding: .utf8)
        let sub = (src as NSString).appendingPathComponent("sub")
        try fm.createDirectory(atPath: sub, withIntermediateDirectories: true)
        try "inner\n".write(toFile: (sub as NSString).appendingPathComponent("inner.txt"), atomically: true, encoding: .utf8)
        let out = try tempDir("qarc")
        let archive = (out as NSString).appendingPathComponent("downloaded.7z")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "7z"
        try update(options, ["readme.txt", "report.docx", "sub"].map { (src as NSString).appendingPathComponent($0) })
        if quarantined { setQuarantine(archive) }
        return archive
    }

    private func extract(_ archive: String, mode: SZZoneIDMode) throws -> String {
        let out = try tempDir("qout")
        let options = SZExtractOptions()
        options.outputDirectory = out + "/"
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.zoneIDMode = mode
        let outcome: Result<SZExtractResult, Error> = try offMain {
            do { return .success(try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil)) }
            catch { return .failure(error) }
        }
        XCTAssertTrue(try outcome.get().isOK)
        return out
    }

    private func path(_ dir: String, _ name: String) -> String { (dir as NSString).appendingPathComponent(name) }

    func testAllCopiesTheArchiveQuarantineToEveryFile() throws {
        let archive = try makeArchive(quarantined: true)
        let out = try extract(archive, mode: .all)
        for name in ["readme.txt", "report.docx", "sub/inner.txt"] {
            XCTAssertEqual(quarantine(of: path(out, name)), Self.value, name)
        }
    }

    func testOfficeOnlyMarksOfficeDocuments() throws {
        let archive = try makeArchive(quarantined: true)
        let out = try extract(archive, mode: .office)
        XCTAssertEqual(quarantine(of: path(out, "report.docx")), Self.value)
        XCTAssertNil(quarantine(of: path(out, "readme.txt")))
        XCTAssertNil(quarantine(of: path(out, "sub/inner.txt")))
    }

    func testNoneLeavesFilesUnmarked() throws {
        let archive = try makeArchive(quarantined: true)
        let out = try extract(archive, mode: .none)
        for name in ["readme.txt", "report.docx", "sub/inner.txt"] {
            XCTAssertNil(quarantine(of: path(out, name)), name)
        }
    }

    func testNothingIsInventedForAnUnquarantinedArchive() throws {
        let archive = try makeArchive(quarantined: false)
        let out = try extract(archive, mode: .all)
        for name in ["readme.txt", "report.docx", "sub/inner.txt"] {
            XCTAssertNil(quarantine(of: path(out, name)), name)
        }
    }

    /// The panel's F5 path: IFolderOperations::CopyTo on the archive folder (CPanel::CopyTo).
    func testPanelCopyOutHonoursTheZoneMode() throws {
        let archive = try makeArchive(quarantined: true)
        let root = try XCTUnwrap(SZFolder.folder(forPath: archive, passwordDelegate: nil))
        let indices = (0..<root.itemCount).map { NSNumber(value: $0) }

        let marked = try tempDir("qcopy-all")
        try offMain { try? root.copyItems(at: indices, toPath: marked, zoneMode: .all, zoneSourcePath: nil, progress: nil) }
        XCTAssertEqual(quarantine(of: path(marked, "readme.txt")), Self.value)
        XCTAssertEqual(quarantine(of: path(marked, "sub/inner.txt")), Self.value)

        // The next call's policy replaces the previous one (PanelCopy.cpp sets it every time).
        let plain = try tempDir("qcopy-none")
        try offMain { try? root.copyItems(at: indices, toPath: plain, zoneMode: .none, zoneSourcePath: nil, progress: nil) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: path(plain, "readme.txt")))
        XCTAssertNil(quarantine(of: path(plain, "readme.txt")))
    }

    /// Get_ZoneId_Stream_from_ParentFolders: an explicit source (the outermost archive) wins.
    func testPanelCopyTakesTheZoneOfAnExplicitSource() throws {
        let archive = try makeArchive(quarantined: false)
        let outer = try makeArchive(quarantined: true)
        let root = try XCTUnwrap(SZFolder.folder(forPath: archive, passwordDelegate: nil))
        let indices = (0..<root.itemCount).map { NSNumber(value: $0) }
        let out = try tempDir("qcopy-outer")
        try offMain { try? root.copyItems(at: indices, toPath: out, zoneMode: .office, zoneSourcePath: outer, progress: nil) }
        XCTAssertEqual(quarantine(of: path(out, "report.docx")), Self.value)
        XCTAssertNil(quarantine(of: path(out, "readme.txt")))
    }

    /// setxattr needs write permission, which a file stored as 0444 or 0555 does not give.
    func testFilesWithoutWritePermissionAreMarkedToo() throws {
        let src = try tempDir("qro") as NSString
        let modes = ["tool": 0o555, "note.txt": 0o444]
        for (name, mode) in modes {
            try "x".write(toFile: src.appendingPathComponent(name), atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: src.appendingPathComponent(name))
        }
        let archive = (try tempDir("qroarc") as NSString).appendingPathComponent("downloaded.7z")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "7z"
        _ = try update(options, modes.keys.sorted().map(src.appendingPathComponent))
        setQuarantine(archive)

        func check(_ file: String, _ mode: Int) throws {
            XCTAssertEqual(quarantine(of: file), Self.value, file)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int, mode, file)
        }
        let out = try extract(archive, mode: .all)
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        for (name, mode) in modes {
            try check(path(out, name), mode)
            let index = try XCTUnwrap((0..<root.itemCount).first { root.nameOfItem(at: $0) == name })
            let temp = try SZTempOpen.extractItem(at: index, of: root, archiveFilePath: archive,
                                                  archiveLevelCount: 1, zoneMode: .all, progress: nil)
            addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: temp.directoryPath) }
            XCTAssertEqual(quarantine(of: temp.filePath), Self.value, "opened from the archive: \(name)")
        }
    }

    /// Finder opens an app bundle by its folder, so the folders a run makes are marked like the files.
    func testFoldersTheRunMakesAreMarked() throws {
        let archive = try makeArchive(quarantined: true)
        let out = try extract(archive, mode: .all)
        XCTAssertEqual(quarantine(of: path(out, "sub")), Self.value)
        XCTAssertNil(quarantine(of: out), "the output folder was there before")
        XCTAssertNil(quarantine(of: path(try extract(archive, mode: .office), "sub")))
        XCTAssertNil(quarantine(of: path(try extract(archive, mode: .none), "sub")))
    }

    /// A folder that was there before the run is the user's own.
    func testAFolderThatExistedIsNotMarked() throws {
        let archive = try makeArchive(quarantined: true)
        let out = try tempDir("qexisting")
        try FileManager.default.createDirectory(atPath: path(out, "sub"), withIntermediateDirectories: true)
        let options = SZExtractOptions()
        options.outputDirectory = out + "/"
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.zoneIDMode = .all
        XCTAssertTrue(try offMain { Result { try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil) } }.get().isOK)
        XCTAssertNil(quarantine(of: path(out, "sub")))
        XCTAssertEqual(quarantine(of: path(out, "sub/inner.txt")), Self.value)
    }

    /// "Foo.app.zip" holding "Foo.app/...", extracted to "Foo.app/" with the duplicate root left out:
    /// the output folder is the bundle.
    func testTheOutputFolderThatStandsForTheRootIsMarked() throws {
        let src = try tempDir("qbundle") as NSString
        let bundle = src.appendingPathComponent("Foo.app")
        try FileManager.default.createDirectory(atPath: bundle + "/Contents", withIntermediateDirectories: true)
        try "x".write(toFile: bundle + "/Contents/Info.plist", atomically: true, encoding: .utf8)
        let archive = (try tempDir("qbundlearc") as NSString).appendingPathComponent("Foo.app.7z")
        let create = SZUpdateOptions(archivePath: archive)
        create.formatName = "7z"
        try update(create, [bundle])
        setQuarantine(archive)

        func run(into out: String) throws {
            let options = SZExtractOptions()
            options.outputDirectory = out + "/"
            options.outDirMode = .direct
            options.overwriteMode = .overwrite
            options.zoneIDMode = .all
            options.eliminateDuplicateRoot = true
            XCTAssertTrue(try offMain { Result { try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil) } }.get().isOK)
            XCTAssertTrue(FileManager.default.fileExists(atPath: path(out, "Contents/Info.plist")), "the root was left out")
        }
        let fresh = path(try tempDir("qbundleout"), "Foo.app")
        try run(into: fresh)
        XCTAssertEqual(quarantine(of: fresh), Self.value)
        XCTAssertEqual(quarantine(of: path(fresh, "Contents")), Self.value)

        let used = path(try tempDir("qbundleout2"), "Foo.app")
        try FileManager.default.createDirectory(atPath: used, withIntermediateDirectories: true)
        try "mine".write(toFile: path(used, "mine.txt"), atomically: true, encoding: .utf8)
        try run(into: used)
        XCTAssertNil(quarantine(of: used), "a folder with the user's own files")
    }

    /// A zip that holds "Contents/..." itself, extracted to "Foo.app/" (created by the caller, as the
    /// app does) or to a folder that is not there yet.
    func testAnOutputFolderThatBecomesTheBundleIsMarked() throws {
        let contents = (try tempDir("qcontents") as NSString).appendingPathComponent("Contents")
        try FileManager.default.createDirectory(atPath: contents, withIntermediateDirectories: true)
        try "x".write(toFile: contents + "/Info.plist", atomically: true, encoding: .utf8)
        let archive = (try tempDir("qcontentsarc") as NSString).appendingPathComponent("Foo.app.7z")
        let create = SZUpdateOptions(archivePath: archive)
        create.formatName = "7z"
        try update(create, [contents])
        setQuarantine(archive)

        for eliminate in [false, true] {
            for (name, exists, marked) in [("Foo.app", true, true), ("Foo.app", false, true), ("Foo", false, true)] {
                let out = path(try tempDir("qcontentsout"), name)
                if exists { try SZArchiveExtractor.createOutputDirectory(out) }
                let options = SZExtractOptions()
                options.outputDirectory = out + "/"
                options.outDirMode = .direct
                options.overwriteMode = .overwrite
                options.zoneIDMode = .all
                options.eliminateDuplicateRoot = NSNumber(value: eliminate)
                XCTAssertTrue(try offMain { Result { try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil) } }.get().isOK)
                XCTAssertEqual(quarantine(of: out) == Self.value, marked, "\(name) exists: \(exists), -spe: \(eliminate)")
            }
        }
        // An app that is there already is the user's own.
        let used = path(try tempDir("qcontentsused"), "Foo.app")
        try FileManager.default.createDirectory(atPath: used + "/Mine", withIntermediateDirectories: true)
        let options = SZExtractOptions()
        options.outputDirectory = used + "/"
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.zoneIDMode = .all
        XCTAssertTrue(try offMain { Result { try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil) } }.get().isOK)
        XCTAssertNil(quarantine(of: used))
    }

    /// Opening a folder from the panel puts it into a temp folder: everything in it is marked.
    func testAFolderOpenedFromTheArchiveIsMarkedThroughout() throws {
        let archive = try makeArchive(quarantined: true)
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let index = try XCTUnwrap((0..<root.itemCount).first { root.nameOfItem(at: $0) == "sub" })
        let temp = try SZTempOpen.extractItem(at: index, of: root, archiveFilePath: archive,
                                              archiveLevelCount: 1, zoneMode: .all, progress: nil)
        addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: temp.directoryPath) }
        XCTAssertEqual(quarantine(of: temp.filePath), Self.value)
        XCTAssertEqual(quarantine(of: path(temp.filePath, "inner.txt")), Self.value)
    }
}
