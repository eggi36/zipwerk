// IsoNamesTests.swift -- which names of an ISO image are listed. An image can hold them up to three
// times: short (ISO 9660), Rock Ridge and Joliet. 7-Zip 26.07 prefers Rock Ridge over Joliet;
// Mac/docs/upstream-patches.md (IsoIn.cpp) says when an image counts as Rock Ridge here.

import XCTest
@testable import SevenZipKit

final class IsoNamesTests: UpdaterTestCase {

    /// macOS's own images: SUSP records without Rock Ridge names, the full names in Joliet.
    func testAnImageMadeByMacOSListsItsFullNames() throws {
        let dir = try tempDir("iso-mac")
        let names = ["A long file name with ümlaut.text", "hello.txt"]
        try FileManager.default.createDirectory(atPath: dir + "/src", withIntermediateDirectories: true)
        for name in names { try Data("x\n".utf8).write(to: URL(fileURLWithPath: dir + "/src/" + name)) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["makehybrid", "-iso", "-joliet", "-quiet", "-o", dir + "/mac.iso", dir + "/src"]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(try archiveEntryNames(dir + "/mac.iso").map(\.precomposedStringWithCanonicalMapping).sorted(),
                       names)
    }

    /// The other case, as mkisofs writes it: Rock Ridge names (NM) are taken, not the Joliet ones.
    func testRockRidgeNamesWinOverJoliet() throws {
        let dir = try tempDir("iso-rock")
        try image(rockRidgeName: "from-rock-ridge.txt").write(to: URL(fileURLWithPath: dir + "/rock.iso"))
        try image(rockRidgeName: nil).write(to: URL(fileURLWithPath: dir + "/joliet.iso"))
        XCTAssertEqual(try archiveEntryNames(dir + "/rock.iso"), ["from-rock-ridge.txt"])
        XCTAssertEqual(try archiveEntryNames(dir + "/joliet.iso"), ["joliet.txt"])
        // A primary folder without any file says nothing about its names.
        try image(rockRidgeName: nil, emptyPrimary: true).write(to: URL(fileURLWithPath: dir + "/empty.iso"))
        XCTAssertEqual(try archiveEntryNames(dir + "/empty.iso"), ["joliet.txt"])
    }

    // MARK: - a small image

    private static let sector = 2048

    /// Sector 16 the primary volume, 17 the Joliet one, 18 the end mark, 19 and 20 their root
    /// folders, 21 the one file. The primary root always starts with a SUSP record ("SP").
    private func image(rockRidgeName: String?, emptyPrimary: Bool = false) -> Data {
        let sp: [UInt8] = [0x53, 0x50, 7, 1, 0xBE, 0xEF, 0]
        let nm = rockRidgeName.map { [0x4E, 0x4D, UInt8(5 + $0.utf8.count), 1, 0] + Array($0.utf8) }
        let joliet = "joliet.txt".utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
        var out = Data(count: 16 * Self.sector)
        out += volume(type: 1, root: 19, escape: [])
        out += volume(type: 2, root: 20, escape: [0x25, 0x2F, 0x45])
        out += padded([255] + Array("CD001".utf8) + [1])
        out += padded(record([0], 19, 2048, folder: true, sp) + record([1], 19, 2048, folder: true)
                      + (emptyPrimary ? [] : record(Array("SHORT.TXT".utf8), 21, 2, folder: false, nm ?? [])))
        out += padded(record([0], 20, 2048, folder: true) + record([1], 20, 2048, folder: true)
                      + record(joliet, 21, 2, folder: false))
        out += padded(Array("x\n".utf8))
        return out
    }

    private func padded(_ bytes: [UInt8]) -> Data { Data(bytes) + Data(count: Self.sector - bytes.count) }

    /// A number in both byte orders, as ISO 9660 stores it.
    private func both32(_ v: UInt32) -> [UInt8] {
        let little = (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * UInt32($0))) }
        return little + little.reversed()
    }
    private func both16(_ v: UInt8) -> [UInt8] { [v, 0, 0, v] }

    private func record(_ id: [UInt8], _ sector: UInt32, _ size: UInt32, folder: Bool,
                        _ systemUse: [UInt8] = []) -> [UInt8] {
        var r: [UInt8] = [0] + both32(sector) + both32(size)
        r += [126, 12, 30, 12, 0, 0, 0]                                  // 2026-12-30 12:00
        r += [folder ? 2 : 0, 0, 0] + both16(1) + [UInt8(id.count)] + id
        if id.count % 2 == 0 { r.append(0) }
        r += systemUse
        r.insert(0, at: 1)                                               // extended attributes: none
        if r.count % 2 != 0 { r.append(0) }
        r[0] = UInt8(r.count)
        return r
    }

    private func volume(type: UInt8, root: UInt32, escape: [UInt8]) -> Data {
        var v = [UInt8](repeating: 0, count: Self.sector)
        func put(_ bytes: [UInt8], _ offset: Int) { v.replaceSubrange(offset..<offset + bytes.count, with: bytes) }
        put([type] + Array("CD001".utf8) + [1], 0)
        put(both32(22), 80)                                              // sectors of the volume
        put(escape, 88)
        put(both16(1) + both16(1) + [0, 8, 8, 0], 120)                   // set size, number, 2048
        put(record([0], root, 2048, folder: true), 156)
        put(Array(repeating: 0x30, count: 16) + [0], 813)                // no times
        put(Array(repeating: 0x30, count: 16) + [0], 830)
        put(Array(repeating: 0x30, count: 16) + [0], 847)
        put(Array(repeating: 0x30, count: 16) + [0], 864)
        put([1], 881)
        return Data(v)
    }
}
