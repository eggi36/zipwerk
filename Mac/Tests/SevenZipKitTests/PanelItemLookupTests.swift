// PanelItemLookupTests.swift -- an operation works on the items the list showed, also when the
// folder was loaded again between the click and the operation (PanelItemLookup).

import XCTest
import SevenZipKit

final class PanelItemLookupTests: UpdaterTestCase {

    private func rows(_ folder: SZFolder) -> [PanelRow] {
        let files = folder as? SZFileSystemFolder
        return (0..<folder.itemCount).map {
            PanelRow(engineIndex: $0, name: folder.nameOfItem(at: $0), displayName: "", isDirectory: folder.isDirectory(at: $0),
                     size: 0, prefix: folder.flatMode ? folder.prefixOfItem(at: $0) : "",
                     fullPath: files?.fullPathOfItem(at: $0) ?? "")
        }
    }

    private func row(_ path: String, _ rows: [PanelRow]) throws -> PanelRow {
        try XCTUnwrap(rows.first { $0.relativePath == path }, path)
    }

    private func path(_ index: Int, _ folder: SZFolder) -> String {
        folder.prefixOfItem(at: index) + folder.nameOfItem(at: index)
    }

    func testIndexesFollowTheItemsOfAReloadedDirectory() throws {
        let dir = try tempDir("lookup") as NSString
        for name in ["b", "c", "d"] { try name.write(toFile: dir.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        let folder = try SZFileSystemFolder.folder(withPath: dir as String)
        let shown = rows(folder)
        XCTAssertEqual(PanelItemLookup.engineIndices(of: shown, in: folder), shown.map(\.engineIndex))

        try FileManager.default.removeItem(atPath: dir.appendingPathComponent("b"))
        try "a".write(toFile: dir.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try "e".write(toFile: dir.appendingPathComponent("e"), atomically: true, encoding: .utf8)
        try folder.loadItems()
        for name in ["c", "d"] {
            let found = PanelItemLookup.engineIndices(of: [try row(name, shown)], in: folder)
            XCTAssertEqual(found.map { folder.nameOfItem(at: $0) }, [name])
        }
        XCTAssertEqual(PanelItemLookup.engineIndices(of: [try row("b", shown)], in: folder), [])
        XCTAssertEqual(PanelItemLookup.engineIndices(of: shown, in: folder).count, 2)
        XCTAssertEqual(PanelItemLookup.engineIndices(of: [.parent], in: folder), [])
    }

    func testAnotherDirectoryWithTheSameNamesIsNotTheOneShown() throws {
        let one = try tempDir("lookup-1"), two = try tempDir("lookup-2")
        for dir in [one, two] { try "x".write(toFile: dir + "/same.txt", atomically: true, encoding: .utf8) }
        let shown = rows(try SZFileSystemFolder.folder(withPath: one))
        XCTAssertEqual(PanelItemLookup.engineIndices(of: shown, in: try SZFileSystemFolder.folder(withPath: two)), [])
    }

    func testTheFlatViewTellsEqualNamesApart() throws {
        let source = try tempDir("lookup-src") as NSString
        for sub in ["a", "b"] {
            try FileManager.default.createDirectory(atPath: source.appendingPathComponent(sub), withIntermediateDirectories: true)
            try sub.write(toFile: source.appendingPathComponent(sub + "/x.txt"), atomically: true, encoding: .utf8)
        }
        let archive = (try tempDir("lookup-arc") as NSString).appendingPathComponent("flat.zip")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        _ = try update(options, ["a", "b"].map(source.appendingPathComponent))

        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        folder.flatMode = true
        try folder.loadItems()
        let shown = rows(folder)
        let second = try row("b/x.txt", shown)
        try folder.deleteItems(at: [NSNumber(value: try row("a/x.txt", shown).engineIndex)], progress: nil)
        try folder.loadItems()
        XCTAssertEqual(PanelItemLookup.engineIndices(of: [second], in: folder).map { path($0, folder) }, ["b/x.txt"])
        XCTAssertEqual(PanelItemLookup.engineIndices(of: [try row("a/x.txt", shown)], in: folder), [])
    }
}
