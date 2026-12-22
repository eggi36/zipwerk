// DiscImageEdgeTests.swift -- disc images that are unusual or damaged in one place: an unsupported cue
// track, a descriptor that breaks off, padded LZ4 blocks, and the checksums CHD and ECM carry. The
// ordinary images are in DiscImageTests.

import Compression
import Foundation
import XCTest
@testable import SevenZipKit

final class DiscImageEdgeTests: XCTestCase {

    private var work = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        try SZCodecs.loadCodecs()
        work = (NSTemporaryDirectory() as NSString).appendingPathComponent("sz-disc-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
        addTeardownBlock { [work] in try? FileManager.default.removeItem(atPath: work) }
    }

    private func path(_ name: String) -> String { (work as NSString).appendingPathComponent(name) }
    private func write(_ data: Data, _ name: String) throws { try data.write(to: URL(fileURLWithPath: path(name))) }

    private func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(truncatingIfNeeded: v).littleEndian) { Data($0) } }
    private func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).littleEndian) { Data($0) } }
    private func le64(_ v: Int) -> Data { withUnsafeBytes(of: UInt64(v).littleEndian) { Data($0) } }
    private func be16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(truncatingIfNeeded: v).bigEndian) { Data($0) } }
    private func be32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).bigEndian) { Data($0) } }
    private func be64(_ v: Int) -> Data { withUnsafeBytes(of: UInt64(v).bigEndian) { Data($0) } }

    /// `count` bytes that differ from place to place.
    private func pattern(_ count: Int, _ seed: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: ($0 &* 7) ^ ($0 >> 8) &+ seed) })
    }

    /// Raw Mode 1 sectors around `cooked`.
    private func rawMode1(_ cooked: Data) -> Data {
        var out = Data()
        for i in 0..<(cooked.count / 2048) {
            out += Data([0] + [UInt8](repeating: 0xFF, count: 10) + [0, 0, 2, UInt8(i % 75), 1])
            out += cooked.subdata(in: (i * 2048)..<((i + 1) * 2048)) + Data(count: 288)
        }
        return out
    }

    private func names(_ archive: String, format: String? = nil) throws -> [String: UInt64] {
        let folder = try SZFolder.folder(forPath: path(archive), formatHint: format, passwordDelegate: nil)
        try folder.loadItems()
        return Dictionary(uniqueKeysWithValues: (0..<folder.itemCount).map {
            (folder.nameOfItem(at: $0), folder.sizeOfItem(at: $0))
        })
    }

    private func extract(_ archive: String, format: String? = nil) throws -> (result: SZExtractResult, dir: String) {
        let dest = path("out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        let o = SZExtractOptions()
        o.outputDirectory = dest
        o.outDirMode = .direct
        o.overwriteMode = .overwrite
        o.formatHint = format
        return (try SZArchiveExtractor.extractArchives(at: [path(archive)], options: o, progress: nil), dest)
    }

    private func data(_ dir: String, _ name: String) -> Data {
        (try? Data(contentsOf: URL(fileURLWithPath: (dir as NSString).appendingPathComponent(name)))) ?? Data()
    }

    // MARK: - descriptors

    /// A track of an unsupported type is left out; its INDEX lines only end the track before it.
    func testAnUnsupportedCueTrackLeavesItsNeighboursAlone() throws {
        let cooked = pattern(20 * 2048, 1), audio = pattern(10 * 2352, 3)
        try write(rawMode1(cooked) + pattern(5 * 2324, 2) + audio, "game.bin")
        try write(Data("""
            FILE "game.bin" BINARY
              TRACK 01 MODE1/2352
                INDEX 01 00:00:00
              TRACK 02 MODE2/2324
                INDEX 01 00:00:20
              TRACK 03 AUDIO
                INDEX 01 00:00:25
            """.utf8), "game.cue")
        XCTAssertEqual(try names("game.cue"), ["game.iso": UInt64(cooked.count), "Track03.wav": UInt64(audio.count + 44)])
        let (result, dir) = try extract("game.cue")
        XCTAssertFalse(result.isOK, "the disc is not complete")
        XCTAssertEqual(data(dir, "game.iso"), cooked)
        XCTAssertEqual(data(dir, "Track03.wav").dropFirst(44), audio)
    }

    /// An unsupported track does not hide that the sheet is broken further on (an INDEX running backwards).
    func testABrokenCueSheetWithAnUnsupportedTrackReportsBoth() throws {
        try write(rawMode1(pattern(20 * 2048, 1)) + Data(count: 5 * 2324) + Data(count: 20 * 2352), "game.bin")
        try write(Data("""
            FILE "game.bin" BINARY
              TRACK 01 MODE1/2352
                INDEX 01 00:00:00
              TRACK 02 MODE2/2324
                INDEX 01 00:00:20
              TRACK 03 AUDIO
                INDEX 01 00:00:25
              TRACK 04 AUDIO
                INDEX 01 00:00:10
            """.utf8), "game.cue")
        let messages = try extract("game.cue").result.messages
        XCTAssertTrue(messages.contains { $0.contains("Unsupported compression method") }, "\(messages)")
        XCTAssertTrue(messages.contains { $0.contains("Headers Error") }, "\(messages)")
    }

    /// An unsupported track counts on the disc like a supported one: first in a session, or alone in it.
    func testUnsupportedCueTracksKeepTheDiscAddresses() throws {
        func lastSession(_ type: String, _ stride: Int, count: Int, alone: Bool) throws -> UInt64? {
            let frames = String(format: "00:%02d:%02d", (20 + count) / 75, (20 + count) % 75)
            try write(rawMode1(pattern(20 * 2048, 1)) + Data(count: count * stride) + rawMode1(pattern(10 * 2048, 2)), "game.bin")
            try write(Data("""
                REM SESSION 01
                FILE "game.bin" BINARY
                  TRACK 01 MODE1/2352
                    INDEX 01 00:00:00
                REM SESSION 02
                  TRACK 02 \(type)
                    INDEX 01 00:00:20
                \(alone ? "REM SESSION 03" : "")
                  TRACK 03 MODE1/2352
                    INDEX 01 \(frames)
                """.utf8), "game.cue")
            return try names("game.cue").filter { $0.key.contains(alone ? "ession3" : "ession2") || $0.key.contains(alone ? "ession03" : "ession02") }.values.first
        }
        for count in [100, 200] {
            for alone in [false, true] {
                let expected = try XCTUnwrap(try lastSession("MODE2/2336", 2336, count: count, alone: alone))
                XCTAssertEqual(try lastSession("MODE2/2324", 2324, count: count, alone: alone), expected, "\(count) \(alone)")
            }
        }
    }

    /// A CDI whose second track lies behind the data: the first one opens, with an error.
    func testADescriptorThatBreaksOffIsReported() throws {
        let first = rawMode1(pattern(4 * 2048, 1))
        let mark = Data([0, 0, 1, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF])
        func track(_ sectors: Int, mode: Int, lba: Int, sectorType: Int = 2) -> Data {
            var t = le32(0) + mark + mark + Data(count: 4) + Data([4]) + Data("t.wv".utf8)
            t += Data(count: 19) + le32(0) + Data(count: 2) + le32(0) + le32(sectors) + Data(count: 6)
            t += le32(mode) + Data(count: 12) + le32(lba) + le32(sectors) + Data(count: 16) + le32(sectorType)
            return t + Data(count: 34) + le32(0)
        }
        for (second, whole) in [(2, true), (3, false)] {
            let body = first + pattern(2 * 2352, 5)
            let desc = le16(1) + le16(2) + track(4, mode: 1, lba: 0) + track(second, mode: 0, lba: 4) + Data(count: 13)
            try write(body + desc + le32(0x8000_0006) + le32(desc.count + 8), "disc.cdi")
            XCTAssertEqual(try names("disc.cdi").count, whole ? 2 : 1)
            let result = try extract("disc.cdi").result
            XCTAssertEqual(result.isOK, whole, "second track of \(second) sectors")
            XCTAssertEqual(result.messages.contains { $0.contains("Headers Error") }, !whole, "\(result.messages)")
        }
        // an intact descriptor with a sector type that is not supported (4)
        let desc = le16(1) + le16(2) + track(4, mode: 1, lba: 0) + track(2, mode: 2, lba: 4, sectorType: 4) + Data(count: 13)
        try write(first + pattern(2 * 2352, 5) + desc + le32(0x8000_0006) + le32(desc.count + 8), "disc.cdi")
        let messages = try extract("disc.cdi").result.messages
        XCTAssertTrue(messages.contains { $0.contains("Unsupported compression method") }, "\(messages)")
        XCTAssertFalse(messages.contains { $0.contains("Headers Error") }, "\(messages)")
    }

    // MARK: - compressed images

    /// A CISO has the size of its disc: GameCube (the magic at 0x1C) or Wii, with one or two layers.
    func testCisoHasTheSizeOfItsDisc() throws {
        let blockSize = 1 << 21
        for (magic, last, size) in [(0xC233_9F3D, 0, 1_459_978_240), (0xC233_9F3D, 696, 1_459_978_240), (0, 0, 4_699_979_776),
                                    (0, 2241, 4_699_979_776), (0, 3000, 8_511_160_320), (0, 4058, 8_511_160_320)] {
            var map = Data(count: 0x8000 - 8), block = Data(count: blockSize)
            map[0] = 1
            map[last] = 1
            block.replaceSubrange(0x1C..<0x20, with: be32(magic))
            try write(Data("CISO".utf8) + le32(blockSize) + map + block + (last > 0 ? Data(count: blockSize) : Data()), "disc.ciso")
            XCTAssertEqual(Array(try names("disc.ciso", format: "CSO").values), [UInt64(size)])
        }
    }

    /// An index shift pads every block with zeros, which are no LZ4 sequence; the last block is short.
    func testPaddedLz4Blocks() throws {
        let blockSize = 1 << 14, align = 4
        let image = Data(repeating: 0x41, count: blockSize) + pattern(500, 1) + Data(repeating: 0x42, count: 500)
        for (magic, format, version) in [("ZISO", "ZSO", 1), ("CISO", "CSO", 2)] {
            var body = Data(), index = Data()
            let start = 0x18 + 3 * 4 + 12      // the index, and its padding
            for part in [image.prefix(blockSize), image.dropFirst(blockSize)] {
                index += le32((start + body.count) >> align | (version == 2 ? 0x8000_0000 : 0))
                body += lz4(Data(part))
                body += Data(count: (1 << align) - body.count % (1 << align))
            }
            index += le32((start + body.count) >> align)
            let header = Data(magic.utf8) + le32(0x18) + le64(image.count) + le32(blockSize)
            try write(header + Data([UInt8(version), UInt8(align), 0, 0]) + index + Data(count: 12) + body, "padded.img")
            let (result, dir) = try extract("padded.img", format: format)
            XCTAssertTrue(result.isOK, "\(format): \(result.messages)")
            let name = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: dir).first)
            XCTAssertEqual(data(dir, name), image, format)
        }
    }

    private func lz4(_ data: Data) -> Data {
        var out = Data(count: data.count + 1024)
        let capacity = out.count
        let n = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_encode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_LZ4_RAW)
            }
        }
        return out.prefix(n)
    }

    // MARK: - checksums

    private func crc(_ data: Data, _ polynomial: UInt32, start: UInt32) -> UInt32 {
        data.reduce(start) { crc, byte in
            (0..<8).reduce(crc ^ UInt32(byte)) { c, _ in (c & 1) != 0 ? (c >> 1) ^ polynomial : c >> 1 }
        }
    }

    /// The map of a CHD holds each hunk's CRC-32, unless its flag says there is none.
    func testAChdHunkIsCheckedAgainstItsChecksum() throws {
        let hunkBytes = 4096
        let disk = pattern(2 * hunkBytes, 1)
        for (damaged, noCRC) in [(false, false), (true, false), (true, true)] {
            let start = 108 + 2 * 16
            var map = Data(), body = Data()
            for i in 0..<2 {
                let hunk = disk.subdata(in: (i * hunkBytes)..<((i + 1) * hunkBytes))
                map += be64(start + i * hunkBytes) + be32(Int(~crc(hunk, 0xEDB8_8320, start: ~0)))
                map += be16(hunkBytes) + Data([0, noCRC ? 0x12 : 2])
                body += hunk
            }
            if damaged { body[hunkBytes + 100] ^= 1 }
            let head = Data("MComprHD".utf8) + be32(108) + be32(4) + be32(0) + be32(1) + be32(2) + be64(disk.count)
                + be64(0) + be32(hunkBytes) + Data(count: 60)
            try write(head + map + body, "disk.chd")
            XCTAssertEqual(try extract("disk.chd").result.firstFailure, damaged && !noCRC ? .dataError : .OK)
        }
    }

    /// An ECM ends with the EDC of the whole image.
    func testAnEcmIsCheckedAgainstItsChecksum() throws {
        let image = pattern(20, 1)
        for damaged in [false, true] {
            var stored = image
            if damaged { stored[7] ^= 1 }
            try write(Data("ECM\0".utf8) + Data([UInt8((image.count - 1) << 2)]) + stored
                + Data([0xFC, 0xFF, 0xFF, 0xFF, 0x3F]) + le32(Int(crc(image, 0xD801_8001, start: 0))), "a.bin.ecm")
            let (result, dir) = try extract("a.bin.ecm", format: "ECM")
            XCTAssertEqual(result.firstFailure, damaged ? .dataError : .OK)
            XCTAssertEqual(data(dir, "a.bin"), stored)
        }
    }
}
