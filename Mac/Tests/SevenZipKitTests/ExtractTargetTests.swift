// ExtractTargetTests.swift -- "*" in the output path of an extract command: part of a name, or the
// place of the archive's name (Extract.cpp, NExtractOutDirMode).

import XCTest
import SevenZipKit

final class ExtractTargetTests: XCTestCase {

    private func resolve(_ path: String, _ archives: [String], existing: Set<String> = []) -> ExtractTarget? {
        ExtractTarget.resolve(path, archives: archives) { existing.contains($0) }
    }

    func testModesMatchTheEngine() {
        XCTAssertEqual(ExtractTarget.Mode.direct.rawValue, SZExtractOutDirMode.direct.rawValue)
        XCTAssertEqual(ExtractTarget.Mode.addArchiveName.rawValue, SZExtractOutDirMode.addArchiveName.rawValue)
        XCTAssertEqual(ExtractTarget.Mode.replaceAsterisk.rawValue, SZExtractOutDirMode.replaceAsterisk.rawValue)
    }

    func testAsteriskStandsForTheArchive() {
        XCTAssertEqual(resolve("/d/*/", ["/d/a.zip", "/d/b.zip"]), .init(directory: "/d/*/", mode: .replaceAsterisk))
        XCTAssertEqual(resolve("/out/x-*", ["/d/a.zip"]), .init(directory: "/out/x-*/", mode: .replaceAsterisk))
        // A folder named "*" does not take the archives of a batch.
        XCTAssertEqual(resolve("/d/*/", ["/d/a.zip", "/d/b.zip"], existing: ["/d/*"])?.mode, .replaceAsterisk)
        XCTAssertEqual(resolve("/d/", ["/d/a.zip"]), .init(directory: "/d/", mode: .direct))
    }

    func testAsteriskInAName() {
        XCTAssertEqual(resolve("/A*B/", ["/A*B/x.zip"]), .init(directory: "/A*B/", mode: .direct))
        XCTAssertEqual(resolve("/A*B/x/", ["/A*B/x.zip"]), .init(directory: "/A*B/x/", mode: .direct))
        XCTAssertEqual(resolve("/A*B/*/", ["/A*B/x.zip", "/A*B/y.zip"]), .init(directory: "/A*B/", mode: .addArchiveName))
        XCTAssertEqual(resolve("/*/", ["/*/x.zip"]), .init(directory: "/*/", mode: .direct))
        // the archive itself has one
        XCTAssertEqual(resolve("/d/a*b/", ["/d/a*b.zip"]), .init(directory: "/d/a*b/", mode: .direct))
        // another folder, that exists
        XCTAssertEqual(resolve("/o*t/new/", ["/d/x.zip"], existing: ["/o*t"]), .init(directory: "/o*t/new/", mode: .direct))
        XCTAssertNil(resolve("/A*B/x-*/", ["/A*B/x.zip"]))
    }

    /// The whole way: the files land in the folder that has the "*", and no other one appears.
    func testExtractionStaysInTheFolder() throws {
        try SZCodecs.loadCodecs()
        let fm = FileManager.default
        let root = NSTemporaryDirectory() + "sz-target-\(UUID().uuidString)/"
        let folder = root + "A*B/"
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures").path + "/"
        for name in ["one.7z", "t*o.7z"] { try fm.copyItem(atPath: fixtures + "test.7z", toPath: folder + name) }

        func extract(_ archives: [String], to path: String) throws {
            let target = try XCTUnwrap(ExtractTarget.resolve(path, archives: archives))
            let options = SZExtractOptions()
            options.outputDirectory = target.directory
            options.outDirMode = try XCTUnwrap(SZExtractOutDirMode(rawValue: target.mode.rawValue))
            options.overwriteMode = .overwrite
            XCTAssertTrue(try SZArchiveExtractor.extractArchives(at: archives, options: options, progress: nil).isOK)
        }
        try extract([folder + "one.7z"], to: folder)
        XCTAssertTrue(fm.fileExists(atPath: folder + "readme.txt"))
        try extract([folder + "one.7z", folder + "t*o.7z"], to: folder + "*/")
        XCTAssertTrue(fm.fileExists(atPath: folder + "one/readme.txt"))
        XCTAssertTrue(fm.fileExists(atPath: folder + "t*o/readme.txt"))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root), ["A*B"])
    }
}
