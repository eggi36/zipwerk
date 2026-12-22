// EncryptedUpdateTests.swift -- what goes into an archive whose password is known is encrypted with
// it: CFolderLink::Password handed to the update callback (PanelCopy.cpp:405-411,
// PanelItemOpen.cpp:1055-1056; 01 §3.9 step 5, §8.5). The archives here encrypt their contents
// only, so they open without a password.

import XCTest
import SevenZipKit

final class EncryptedUpdateTests: UpdaterTestCase {

    private func makeArchive(_ format: String, password: String?) throws -> String {
        let source = try tempDir("encupd-src")
        let archive = (try tempDir("encupd") as NSString).appendingPathComponent("data." + format)
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = format
        options.password = password
        _ = try update(options, try makeSourceTree(in: source))
        return archive
    }

    private func index(_ name: String, _ folder: SZFolder) throws -> Int {
        try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == name }, "no \(name)")
    }

    private func isEncrypted(_ name: String, in archive: String) throws -> Bool {
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let value = folder.propertyOfItem(at: try index(name, folder), propID: .encrypted) as? NSNumber
        return value?.boolValue ?? false
    }

    private func file(_ name: String, _ text: String) throws -> String {
        let path = (try tempDir("encupd-new") as NSString).appendingPathComponent(name)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    func testAnEditedItemStaysEncrypted() throws {
        for format in ["zip", "7z"] {
            let archive = try makeArchive(format, password: "secret")
            XCTAssertTrue(try isEncrypted("readme.txt", in: archive), format)
            let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            folder.archive?.password = "secret"         // as opening the item with F4 leaves it
            try SZTempOpen.updateItem(at: try index("readme.txt", folder), of: folder,
                                      fromFilePath: try file("readme.txt", "edited\n"), progress: nil)
            XCTAssertTrue(try isEncrypted("readme.txt", in: archive), format)
        }
    }

    func testAnAddedFileIsEncryptedWithTheKnownPassword() throws {
        for format in ["zip", "7z"] {
            let archive = try makeArchive(format, password: "secret")
            let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            folder.archive?.password = "secret"
            let added = try file("added.txt", "added\n")
            try folder.copyItems(named: ["added.txt"],
                                 fromFolderPath: (added as NSString).deletingLastPathComponent,
                                 moveMode: false, progress: nil)
            XCTAssertTrue(try isEncrypted("added.txt", in: archive), format)
        }
    }

    func testAPlainArchiveStaysPlain() throws {
        let archive = try makeArchive("zip", password: nil)
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        try SZTempOpen.updateItem(at: try index("readme.txt", folder), of: folder,
                                  fromFilePath: try file("readme.txt", "edited\n"), progress: nil)
        XCTAssertFalse(try isEncrypted("readme.txt", in: archive))
    }
}
