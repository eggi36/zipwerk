// DiscImageTests.swift -- the disc-image formats after Iso7z (Mac/Core/Handlers): each test
// builds an image around a real ISO 9660 file system (made with hdiutil) and an audio track,
// opens it as 7-Zip does, and checks the tracks it shows and the bytes they extract to.

import Compression
import Foundation
import XCTest
@testable import SevenZipKit

final class DiscImageTests: XCTestCase {

    // MARK: - fixtures

    private var work: String = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        try SZCodecs.loadCodecs()
        work = (NSTemporaryDirectory() as NSString).appendingPathComponent("sz-disc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
        addTeardownBlock { [work] in try? FileManager.default.removeItem(atPath: work) }
    }

    private func path(_ name: String) -> String { (work as NSString).appendingPathComponent(name) }

    /// A small ISO 9660 image holding hello.txt ("hello disc\n").
    private lazy var iso: Data = {
        let src = path("isosrc")
        try? FileManager.default.createDirectory(atPath: src, withIntermediateDirectories: true)
        try? Data("hello disc\n".utf8).write(to: URL(fileURLWithPath: src + "/hello.txt"))
        let out = path("plain.iso")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = ["makehybrid", "-iso", "-joliet", "-quiet", "-o", out, src]
        try? p.run()
        p.waitUntilExit()
        return (try? Data(contentsOf: URL(fileURLWithPath: out))) ?? Data()
    }()

    /// Some "audio": 10 frames of a pattern.
    private let audio: Data = Data((0..<(2352 * 10)).map { UInt8(truncatingIfNeeded: $0 &* 7) })

    /// The ISO as raw Mode 1 sectors: sync, header (MSF + mode 1), data, zero EDC/ECC.
    private func rawMode1(_ cooked: Data, startLBA: Int = 0) -> Data {
        var out = Data()
        let sectors = cooked.count / 2048
        for i in 0..<sectors {
            var s = Data([0x00] + [UInt8](repeating: 0xFF, count: 10) + [0x00])
            let lba = startLBA + i + 150
            func bcd(_ v: Int) -> UInt8 { UInt8((v / 10) << 4 | (v % 10)) }
            s.append(contentsOf: [bcd(lba / 4500), bcd((lba / 75) % 60), bcd(lba % 75), 0x01])
            s.append(cooked.subdata(in: (i * 2048)..<((i + 1) * 2048)))
            s.append(Data(count: 288))
            out.append(s)
        }
        return out
    }

    private func write(_ data: Data, _ name: String) throws {
        try data.write(to: URL(fileURLWithPath: path(name)))
    }

    private func msf(_ frames: Int) -> String {
        String(format: "%02d:%02d:%02d", frames / 4500, (frames / 75) % 60, frames % 75)
    }

    // MARK: - opening and extracting

    private struct Listed { let name: String; let size: UInt64 }

    private func list(_ archive: String) throws -> [Listed] {
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        try folder.loadItems()
        return (0..<folder.itemCount).map { Listed(name: folder.nameOfItem(at: $0), size: folder.sizeOfItem(at: $0)) }
    }

    /// Extracts the whole image into a fresh directory and returns it.
    private func extract(_ archive: String) throws -> String {
        let dest = path("out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        let o = SZExtractOptions()
        o.outputDirectory = dest
        o.outDirMode = .direct
        o.overwriteMode = .overwrite
        let result = try XCTUnwrap(SZArchiveExtractor.extractArchives(at: [archive], options: o, progress: nil))
        XCTAssertTrue(result.isOK, "\(archive): \(result.messages)")
        return dest
    }

    private func data(_ dir: String, _ name: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: (dir as NSString).appendingPathComponent(name)))
    }

    private struct TooShort: Error { let count: Int, wanted: Range<Int> }

    /// `data[range]` of an extracted file, which a regression may have cut short: thrown, not trapped.
    private func part(_ data: Data, _ range: Range<Int>) throws -> Data {
        guard range.upperBound <= data.count else { throw TooShort(count: data.count, wanted: range) }
        return data.subdata(in: range)
    }

    /// The data track is the ISO byte for byte, and 7-Zip lists its file system; the audio track
    /// is a 44.1 kHz stereo WAV around the frames.
    private func checkDataAndAudio(_ archive: String, file: StaticString = #filePath, line: UInt = #line) throws {
        // The one data track is named after the image ("game.cue" -> "game.iso").
        let dataTrack = ((archive as NSString).lastPathComponent as NSString).deletingPathExtension + ".iso"
        let items = try list(archive)
        XCTAssertEqual(items.map(\.name), [dataTrack, "Track02.wav"], file: file, line: line)
        XCTAssertEqual(items.first?.size, UInt64(iso.count), file: file, line: line)
        XCTAssertEqual(items.last?.size, UInt64(audio.count + 44), file: file, line: line)
        let out = try extract(archive)
        XCTAssertEqual(try data(out, dataTrack), iso, "the user data of the Mode 1 sectors", file: file, line: line)
        let wav = try data(out, "Track02.wav")
        XCTAssertEqual(wav.prefix(4), Data("RIFF".utf8), file: file, line: line)
        XCTAssertEqual(try part(wav, 8..<16), Data("WAVEfmt ".utf8), file: file, line: line)
        XCTAssertEqual(wav.dropFirst(44), audio, file: file, line: line)
        // and the ISO opens in turn
        let inner = try list((out as NSString).appendingPathComponent(dataTrack))
        XCTAssertTrue(inner.contains { $0.name == "hello.txt" }, "\(inner.map(\.name))", file: file, line: line)
    }

    // MARK: - CUE/BIN

    func testCueWithOneBinOfTwoTracks() throws {
        XCTAssertGreaterThan(iso.count, 0, "hdiutil made no ISO")
        let raw = rawMode1(iso)
        try write(raw + audio, "game.bin")
        let sectors = raw.count / 2352
        try write(Data("""
            FILE "game.bin" BINARY
              TRACK 01 MODE1/2352
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 00 \(msf(sectors))
                INDEX 01 \(msf(sectors))
            """.utf8), "game.cue")
        try checkDataAndAudio(path("game.cue"))
    }

    func testCueWithABinPerTrack() throws {
        try write(rawMode1(iso), "Game (Track 1).bin")
        try write(audio, "Game (Track 2).bin")
        try write(Data("""
            REM a cue sheet as redump writes it
            FILE "Game (Track 1).bin" BINARY
              TRACK 01 MODE1/2352
                INDEX 01 00:00:00
            FILE "Game (Track 2).bin" BINARY
              TRACK 02 AUDIO
                INDEX 01 00:00:00
            """.utf8), "Game.cue")
        try checkDataAndAudio(path("Game.cue"))
    }

    /// "Game.iso.cue" names its data track "Game.iso", not "Game.iso.iso".
    func testDataTrackNameDropsADoubleExtension() throws {
        try iso.write(to: URL(fileURLWithPath: path("both.iso")))
        try write(Data("FILE \"both.iso\" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n".utf8), "both.iso.cue")
        XCTAssertEqual(try list(path("both.iso.cue")).map(\.name), ["both.iso"])
    }

    func testCueWithCookedSectors() throws {
        try write(iso, "data.iso.bin")
        try write(Data("FILE \"data.iso.bin\" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n".utf8), "data.cue")
        let items = try list(path("data.cue"))
        XCTAssertEqual(items.map(\.name), ["data.iso"])
        XCTAssertEqual(try data(try extract(path("data.cue")), "data.iso"), iso)
    }

    /// The cue sheet opens (it is one), shows no track, and names the missing file in the
    /// archive's error -- clearer than "cannot open the file as an archive".
    func testCueWithAMissingBinSaysSo() throws {
        try write(Data("FILE \"gone.bin\" BINARY\n  TRACK 01 MODE1/2352\n    INDEX 01 00:00:00\n".utf8), "gone.cue")
        let folder = try SZFolder.folder(forPath: path("gone.cue"), passwordDelegate: nil)
        try folder.loadItems()
        XCTAssertEqual(folder.itemCount, 0)
        let props = try XCTUnwrap(folder.arcProps)
        let texts = (0..<props.levelCount).map { props.displayString(atLevel: $0, propID: .error) }
        XCTAssertTrue(texts.contains { $0.contains("gone.bin") }, "\(texts)")
    }

    /// A sheet's FILE stays in the sheet's folder: an absolute path or one through ".." is not
    /// followed (a downloaded sheet could otherwise list a private file elsewhere as a track).
    func testCueCannotNameAFileOutsideItsFolder() throws {
        let outside = path("elsewhere")
        try FileManager.default.createDirectory(atPath: outside, withIntermediateDirectories: true)
        try iso.write(to: URL(fileURLWithPath: outside + "/secret.bin"))
        try FileManager.default.createDirectory(atPath: path("sheets"), withIntermediateDirectories: true)
        for (sheet, file) in [("absolute.cue", outside + "/secret.bin"), ("dotdot.cue", "../elsewhere/secret.bin")] {
            try write(Data("FILE \"\(file)\" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n".utf8),
                      "sheets/" + sheet)
            let folder = try SZFolder.folder(forPath: path("sheets/" + sheet), passwordDelegate: nil)
            try folder.loadItems()
            XCTAssertEqual(folder.itemCount, 0, sheet)
        }
        // The file next to the sheet, by its last name, is what such a FILE means.
        try iso.write(to: URL(fileURLWithPath: path("sheets/secret.bin")))
        XCTAssertEqual(try data(try extract(path("sheets/absolute.cue")), "absolute.iso"), iso)
    }

    func testATextFileIsNoCueSheet() throws {
        try write(Data("just some notes\nnothing to see\n".utf8), "notes.cue")
        XCTAssertThrowsError(try list(path("notes.cue")))
    }

    // MARK: - GDI

    func testGdiWithDataAndAudio() throws {
        try write(rawMode1(iso), "track01.bin")
        try write(audio, "track02.raw")
        try write(Data("2\n1 0 4 2352 track01.bin 0\n2 \(iso.count / 2048) 0 2352 \"track02.raw\" 0\n".utf8), "disc.gdi")
        try checkDataAndAudio(path("disc.gdi"))
    }

    // MARK: - CCD/IMG

    func testCloneCdImage() throws {
        let raw = rawMode1(iso)
        try write(raw + audio, "clone.img")
        let sectors = raw.count / 2352
        try write(Data("""
            [CloneCD]
            Version=3
            [Disc]
            TocEntries=5
            Sessions=1
            [Entry 0]
            Session=1
            Point=0xa0
            Control=0x04
            PLBA=-150
            [Entry 1]
            Session=1
            Point=0xa2
            Control=0x00
            PLBA=\(sectors + audio.count / 2352)
            [Entry 2]
            Session=1
            Point=0x01
            Control=0x04
            PLBA=0
            [Entry 3]
            Session=1
            Point=0x02
            Control=0x00
            PLBA=\(sectors)
            """.utf8), "clone.ccd")
        try checkDataAndAudio(path("clone.ccd"))
    }

    // MARK: - binary helpers

    private func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
    private func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).littleEndian) { Data($0) } }
    private func le64(_ v: Int) -> Data { withUnsafeBytes(of: UInt64(v).littleEndian) { Data($0) } }
    private func be16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).bigEndian) { Data($0) } }
    private func be32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).bigEndian) { Data($0) } }
    private func be64(_ v: Int) -> Data { withUnsafeBytes(of: UInt64(v).bigEndian) { Data($0) } }
    private func zeros(_ n: Int) -> Data { Data(count: n) }

    // MARK: - MDS/MDF

    /// An Alcohol 1.x descriptor: header, one session, two track blocks with extra blocks, and
    /// a footer naming "*.mdf".
    func testMdsWithDataAndAudio() throws {
        let raw = rawMode1(iso)
        try write(raw + audio, "alcohol.mdf")
        let dataSectors = raw.count / 2352, audioSectors = audio.count / 2352
        // offsets: header 0x58, session 0x58 (0x18), tracks 0x70 (2 x 0x50), extras 0x110 (2 x 8),
        // footer 0x120 (0x10), name 0x130
        var mds = Data("MEDIA DESCRIPTOR".utf8) + Data([1, 3]) + le16(0) + le16(1) + zeros(4) + le16(0)
        mds += zeros(8) + le32(0) + zeros(24) + le32(0) + zeros(12) + le32(0x58) + le32(0)
        XCTAssertEqual(mds.count, 0x58)
        mds += le32(-150) + le32(dataSectors + audioSectors) + le16(1) + Data([2, 0]) + le16(1) + le16(2) + le32(0) + le32(0x70)
        func track(mode: UInt8, point: UInt8, extra: Int, start: Int, offset: Int) -> Data {
            var t = Data([mode, 0, 0x14, 0, point, 0, 0, 0, 0, 0, 0, 0]) + le32(extra) + le16(2352)
            t += zeros(18) + le32(start) + le64(offset) + le32(1) + le32(0x120) + zeros(24)
            return t
        }
        mds += track(mode: 0xAA, point: 1, extra: 0x110, start: 0, offset: 0)
        mds += track(mode: 0xA9, point: 2, extra: 0x118, start: dataSectors, offset: raw.count)
        mds += le32(0) + le32(dataSectors) + le32(0) + le32(audioSectors)
        mds += le32(0x130) + le32(0) + le32(0) + le32(0)
        mds += Data("*.mdf".utf8) + Data([0])
        try write(mds, "alcohol.mds")
        try checkDataAndAudio(path("alcohol.mds"))
    }

    // MARK: - NRG

    /// A Nero 2 image: the sectors, then a DAOX chunk for both tracks, SINF, END! and the
    /// "NER5" footer pointing at the chunks.
    func testNrgWithDataAndAudio() throws {
        let raw = rawMode1(iso)
        var nrg = raw + audio
        let chunks = nrg.count
        var dao = be32(0) + zeros(14) + Data([0, 0]) + Data([1, 2])
        func entry(size: Int, mode: UInt8, index1: Int, end: Int) -> Data {
            zeros(12) + be16(size) + Data([mode, 0, 0, 0]) + be64(index1) + be64(index1) + be64(end)
        }
        dao += entry(size: 2352, mode: 0x06, index1: 0, end: raw.count)
        dao += entry(size: 2352, mode: 0x07, index1: raw.count, end: raw.count + audio.count)
        nrg += Data("DAOX".utf8) + be32(dao.count) + dao
        nrg += Data("SINF".utf8) + be32(4) + be32(2)
        nrg += Data("END!".utf8) + be32(0)
        nrg += Data("NER5".utf8) + be64(chunks)
        try write(nrg, "nero.nrg")
        try checkDataAndAudio(path("nero.nrg"))
    }

    /// Nero 1 (DAOI, 32-bit offsets, "NERO" footer) with the ISO as cooked 2048-byte sectors.
    func testNrgVersion1Cooked() throws {
        var nrg = iso
        let chunks = nrg.count
        var dao = be32(0) + zeros(14) + Data([0, 0]) + Data([1, 1])
        dao += zeros(12) + be16(2048) + Data([0, 0, 0, 0]) + be32(0) + be32(0) + be32(iso.count)
        nrg += Data("DAOI".utf8) + be32(dao.count) + dao
        nrg += Data("END!".utf8) + be32(0)
        nrg += Data("NERO".utf8) + be32(chunks)
        try write(nrg, "old.nrg")
        XCTAssertEqual(try list(path("old.nrg")).map(\.name), ["old.iso"])
        XCTAssertEqual(try data(try extract(path("old.nrg")), "old.iso"), iso)
    }

    // MARK: - CDI

    /// A DiscJuggler 3.5 image: both tracks' sectors (data with a 150-sector pregap), then the
    /// descriptor and the version / header-size footer.
    func testCdiWithDataAndAudio() throws {
        let raw = rawMode1(iso)
        let pregap = Data(count: 150 * 2352)
        var cdi = pregap + raw + audio
        let header = cdi.count
        let mark = Data([0, 0, 1, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF])
        func track(pregapSectors: Int, sectors: Int, mode: Int, lba: Int) -> Data {
            var t = le32(0) + mark + mark + zeros(4) + Data([4]) + Data("t.wv".utf8)
            t += zeros(11 + 4 + 4) + le32(0) + zeros(2) + le32(pregapSectors) + le32(sectors) + zeros(6)
            t += le32(mode) + zeros(12) + le32(lba) + le32(pregapSectors + sectors) + zeros(16) + le32(2)
            t += zeros(29) + zeros(5) + le32(0)
            return t
        }
        var desc = le16(1) + le16(2)
        desc += track(pregapSectors: 150, sectors: raw.count / 2352, mode: 1, lba: 0)
        desc += track(pregapSectors: 0, sectors: audio.count / 2352, mode: 0, lba: raw.count / 2352)
        desc += zeros(4 + 8 + 1)
        cdi += desc
        let total = cdi.count + 8
        cdi += le32(0x8000_0006) + le32(total - header)
        try write(cdi, "juggler.cdi")
        try checkDataAndAudio(path("juggler.cdi"))
    }

    // MARK: - compressed images: encoders for the fixtures

    private func compress(_ data: Data, _ algorithm: compression_algorithm) -> Data {
        let capacity = data.count + 1024
        var out = Data(count: capacity)
        let n = out.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_encode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          src.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, algorithm)
            }
        }
        return out.prefix(n)
    }

    /// Raw deflate (Apple's COMPRESSION_ZLIB writes no zlib header).
    private func deflate(_ data: Data) -> Data { compress(data, COMPRESSION_ZLIB) }

    /// A zlib stream: header, raw deflate, Adler-32.
    private func zlib(_ data: Data) -> Data {
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in data { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        return Data([0x78, 0x9C]) + deflate(data) + be32(Int(b << 16 | a))
    }

    private func bzip2(_ data: Data) throws -> Data {
        let input = path("bz-in-\(UUID().uuidString)")
        try data.write(to: URL(fileURLWithPath: input))
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/bzip2")
        p.arguments = ["-k", "-f", input]
        try p.run()
        p.waitUntilExit()
        return try Data(contentsOf: URL(fileURLWithPath: input + ".bz2"))
    }

    private func blocks(_ data: Data, _ size: Int) -> [Data] {
        stride(from: 0, to: data.count, by: size).map { data.subdata(in: $0..<min($0 + size, data.count)) }
    }

    /// A compressed image opens straight into the file system it holds (its image is the
    /// archive's main subfile, as for VHD); opened as its own format it is one "<name>.iso",
    /// which extracts to the image byte for byte.
    private func checkSingleISO(_ archive: String, format: String, expected: Data? = nil,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        let want = expected ?? iso
        let items = try list(archive)
        XCTAssertTrue(items.contains { $0.name == "hello.txt" }, "\(items.map(\.name))", file: file, line: line)
        let folder = try SZFolder.folder(forPath: archive, formatHint: format, passwordDelegate: nil)
        try folder.loadItems()
        XCTAssertEqual(folder.itemCount, 1, file: file, line: line)
        XCTAssertEqual(folder.sizeOfItem(at: 0), UInt64(want.count), file: file, line: line)
        let dest = path("out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        let o = SZExtractOptions()
        o.outputDirectory = dest
        o.outDirMode = .direct
        o.overwriteMode = .overwrite
        o.formatHint = format
        let result = try XCTUnwrap(SZArchiveExtractor.extractArchives(at: [archive], options: o, progress: nil))
        XCTAssertTrue(result.isOK, "\(result.messages)", file: file, line: line)
        let name = folder.nameOfItem(at: 0)
        XCTAssertEqual(try data(dest, name), want, "\(name)", file: file, line: line)
    }

    // MARK: - BIN without its cue sheet

    /// A raw .bin opened on its own: one data track, the ISO inside.
    func testRawBinWithoutCue() throws {
        XCTAssertGreaterThan(iso.count, 0, "hdiutil made no ISO")
        try write(rawMode1(iso), "alone.bin")
        let items = try list(path("alone.bin"))
        XCTAssertEqual(items.map(\.name), ["alone.iso"])
        XCTAssertEqual(items.first?.size, UInt64(iso.count))
        let out = try extract(path("alone.bin"))
        XCTAssertEqual(try data(out, "alone.iso"), iso)
    }

    /// The same with 96 bytes of subchannel after every sector (2448-byte stride).
    func testRawBinWithSubchannel() throws {
        let raw = rawMode1(iso)
        var withSub = Data()
        for i in 0..<(raw.count / 2352) {
            withSub.append(raw.subdata(in: (i * 2352)..<((i + 1) * 2352)))
            withSub.append(Data(count: 96))
        }
        try write(withSub, "sub.bin")
        let out = try extract(path("sub.bin"))
        XCTAssertEqual(try data(out, "sub.iso"), iso)
    }

    /// Any file named .bin is not a disc: no sync pattern, no archive.
    func testABinWithoutSyncIsNoDisc() throws {
        try write(Data(repeating: 0x41, count: 2352 * 20), "firmware.bin")
        XCTAssertThrowsError(try list(path("firmware.bin")))
    }

    // MARK: - GameCube

    /// A minimal GameCube disc: header, bi2, apploader, a DOL, and an FST with a folder.
    private func gameCubeDisc() -> Data {
        var d = Data(count: 0x6000)
        func put(_ bytes: Data, _ at: Int) { d.replaceSubrange(at..<(at + bytes.count), with: bytes) }
        put(Data("GTSTE8".utf8), 0)
        put(Data([0xC2, 0x33, 0x9F, 0x3D]), 0x1C)
        put(Data("Test Game".utf8), 0x20)
        put(be32(0x3000), 0x420)                       // DOL
        put(be32(0x4000), 0x424)                       // FST offset
        // apploader: 0x10 bytes of code after its 0x20 header
        put(be32(0x10), 0x2440 + 0x14)
        // DOL: text section 0 at 0x100, 0x20 bytes
        put(be32(0x100), 0x3000)
        put(be32(0x20), 0x3000 + 0x90)
        // FST: root (4 entries), "dir" (dir, next 3), "a.txt" in dir, "b.bin" at the root
        let strings = Data("dir\0a.txt\0b.bin\0".utf8)
        var fst = Data()
        fst += Data([1, 0, 0, 0]) + be32(0) + be32(4)
        fst += Data([1, 0, 0, 0]) + be32(0) + be32(3)
        fst += Data([0, 0, 0, 4]) + be32(0x5000) + be32(5)
        fst += Data([0, 0, 0, 10]) + be32(0x5100) + be32(3)
        fst += strings
        put(fst, 0x4000)
        put(be32(fst.count), 0x428)
        put(Data("hello".utf8), 0x5000)
        put(Data([1, 2, 3]), 0x5100)
        return d
    }

    func testGameCubeDisc() throws {
        for name in ["game.gcm", "game.iso"] {                 // rippers use either extension
            try write(gameCubeDisc(), name)
            let out = try extract(path(name))
            XCTAssertEqual(try data(out, "files/dir/a.txt"), Data("hello".utf8), name)
            XCTAssertEqual(try data(out, "files/b.bin"), Data([1, 2, 3]), name)
            XCTAssertEqual(try data(out, "sys/boot.bin").count, 0x440, name)
            XCTAssertEqual(try data(out, "sys/bi2.bin").count, 0x2000, name)
            XCTAssertEqual(try data(out, "sys/apploader.img").count, 0x30, name)
            XCTAssertEqual(try data(out, "sys/main.dol").count, 0x120, name)
            XCTAssertEqual(try data(out, "sys/fst.bin").count, 4 * 12 + 16, name)
            XCTAssertEqual(Set(try list(path(name)).map(\.name)), ["files", "sys"], name)
        }
    }

    func testAWiiDiscIsNotOpenedAsGameCube() throws {
        var d = gameCubeDisc()
        d.replaceSubrange(0x1C..<0x20, with: Data(count: 4))
        d.replaceSubrange(0x18..<0x1C, with: Data([0x5D, 0x1C, 0x9E, 0xA3]))
        try write(d, "wii.gcm")
        XCTAssertThrowsError(try list(path("wii.gcm")))
    }

    // MARK: - Xbox (XDVDFS)

    /// An XDVDFS game partition: the volume descriptor in sector 32, the root table in sector 48
    /// with default.xex and the folder media/ (its table in sector 49, holding a.bin).
    private func xdvdfsPartition() -> Data {
        var d = Data(count: 0x22000)
        func put(_ bytes: Data, _ at: Int) { d.replaceSubrange(at..<(at + bytes.count), with: bytes) }
        let magic = Data("MICROSOFT*XBOX*MEDIA".utf8)
        put(magic, 0x10000)
        put(le32(48), 0x10000 + 20)
        put(le32(2048), 0x10000 + 24)
        put(magic, 0x10000 + 0x7EC)
        func entry(left: Int, right: Int, sector: Int, size: Int, attrib: UInt8, _ name: String) -> Data {
            var e = le16(left) + le16(right) + le32(sector) + le32(size) + Data([attrib, UInt8(name.utf8.count)])
            e += Data(name.utf8)
            while e.count % 4 != 0 { e.append(0xFF) }
            return e
        }
        // root: "default.xex" with "media" as its right subtree
        let first = entry(left: 0, right: 0, sector: 0x40, size: 5, attrib: 0x20, "default.xex")
        let root = entry(left: 0, right: first.count / 4, sector: 0x40, size: 5, attrib: 0x20, "default.xex")
            + entry(left: 0, right: 0, sector: 49, size: 2048, attrib: 0x10, "media")
        put(root + Data(repeating: 0xFF, count: 2048 - root.count), 48 * 2048)
        let media = entry(left: 0, right: 0, sector: 0x41, size: 3, attrib: 0x20, "a.bin")
        put(media + Data(repeating: 0xFF, count: 2048 - media.count), 49 * 2048)
        put(Data("xex!\n".utf8), 0x40 * 2048)
        put(Data([7, 8, 9]), 0x41 * 2048)
        return d
    }

    private func checkXbox(_ archive: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let out = try extract(archive)
        XCTAssertEqual(try data(out, "default.xex"), Data("xex!\n".utf8), file: file, line: line)
        XCTAssertEqual(try data(out, "media/a.bin"), Data([7, 8, 9]), file: file, line: line)
        XCTAssertEqual(Set(try list(archive).map(\.name)), ["default.xex", "media"], file: file, line: line)
    }

    func testXboxXiso() throws {
        try write(xdvdfsPartition(), "game.iso")
        try checkXbox(path("game.iso"))
        try write(xdvdfsPartition(), "game.xiso")
        try checkXbox(path("game.xiso"))
    }

    /// A damaged or crafted XISO whose folder points back at its own table is refused, quickly:
    /// each directory table is read once (it once nested up to 64 copies of a table of up to 64 MiB).
    func testXboxDirectoryCycleIsRefused() throws {
        var d = xdvdfsPartition()
        // "media" (sector 49) holds a folder "loop" whose table is sector 49 again.
        var e = le16(0) + le16(0) + le32(49) + le32(2048) + Data([0x10, 4]) + Data("loop".utf8)
        e += Data(repeating: 0xFF, count: 2048 - e.count)
        d.replaceSubrange(49 * 2048..<50 * 2048, with: e)
        try write(d, "cycle.xiso")
        let start = Date()
        XCTAssertThrowsError(try list(path("cycle.xiso")))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    /// A whole Xbox 360 disc (XGD2): a DVD-video partition that ISO / UDF can open, the game
    /// partition at 0xFD90000. The game is what opens.
    func testWholeXbox360DiscOpensTheGamePartition() throws {
        XCTAssertGreaterThan(iso.count, 0, "hdiutil made no ISO")
        let url = URL(fileURLWithPath: path("xgd2.iso"))
        try iso.write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seek(toOffset: 0xFD90000)
        try handle.write(contentsOf: xdvdfsPartition())
        try handle.close()
        try checkXbox(path("xgd2.iso"))
    }

    // MARK: - CSO / ZSO

    /// A PSP CSO v1: 2048-byte blocks, deflated, the first stored (bit 31) as the format allows.
    func testCsoDeflate() throws {
        let parts = blocks(iso, 2048)
        var body = Data(), index: [UInt32] = []
        let start = 0x18 + (parts.count + 1) * 4
        for (i, part) in parts.enumerated() {
            index.append(UInt32(start + body.count) | (i == 0 ? 0x8000_0000 : 0))
            body += i == 0 ? part : deflate(part)
        }
        index.append(UInt32(start + body.count))
        var cso = Data("CISO".utf8) + le32(0x18) + le64(iso.count) + le32(2048) + Data([1, 0]) + le16(0)
        for v in index { cso += le32(Int(v)) }
        try write(cso + body, "game.cso")
        try checkSingleISO(path("game.cso"), format: "CSO")
    }

    /// ZSO: the same layout, LZ4 blocks.
    func testZsoLz4() throws {
        let parts = blocks(iso, 2048)
        var body = Data(), index: [UInt32] = []
        let start = 0x18 + (parts.count + 1) * 4
        for part in parts {
            index.append(UInt32(start + body.count))
            body += compress(part, COMPRESSION_LZ4_RAW)
        }
        index.append(UInt32(start + body.count))
        var zso = Data("ZISO".utf8) + le32(0x18) + le64(iso.count) + le32(2048) + Data([1, 0]) + le16(0)
        for v in index { zso += le32(Int(v)) }
        try write(zso + body, "game.zso")
        try checkSingleISO(path("game.zso"), format: "ZSO")
    }

    /// A Wii compact ISO: 32 KB blocks, an all-zero block left out of the file.
    func testWiiCiso() throws {
        let blockSize = 0x8000
        var image = iso
        image += Data(count: (blockSize - image.count % blockSize) % blockSize)   // whole blocks
        image += Data(count: blockSize)                                           // an empty block
        image += Data(repeating: 0x5A, count: blockSize)                          // and data after it
        var map = Data(count: 0x8000 - 8), body = Data()
        for (i, part) in blocks(image, blockSize).enumerated() {
            if part.allSatisfy({ $0 == 0 }) { continue }
            map[i] = 1
            body += part
        }
        try write(Data("CISO".utf8) + le32(blockSize) + map + body, "wii.ciso")
        try checkSingleISO(path("wii.ciso"), format: "CSO", expected: image)
    }

    // MARK: - ISZ

    /// UltraISO: 64-byte header, an obfuscated table of 3-byte entries (zlib, zero, bzip2,
    /// stored), the blocks.
    func testIszMixedBlocks() throws {
        let blockSize = 0x4000
        var image = iso
        image += Data(count: (2048 - image.count % 2048) % 2048)
        let parts = blocks(image, blockSize)
        var entries: [(UInt32, UInt32)] = [], body = Data()
        for (i, part) in parts.enumerated() {
            if part.allSatisfy({ $0 == 0 }) { entries.append((0, UInt32(part.count))); continue }
            switch i % 3 {
            case 0: let z = zlib(part); entries.append((2, UInt32(z.count))); body += z
            case 1:
                var bz = try bzip2(part)
                bz[0] = 0; bz[1] = 0; bz[2] = 0                   // as UltraISO stores it
                entries.append((3, UInt32(bz.count))); body += bz
            default: entries.append((1, UInt32(part.count))); body += part
            }
        }
        var table = Data()
        for (kind, size) in entries {
            let v = kind << 22 | size
            table += Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF)])
        }
        let key: [UInt8] = [0xB6, 0x8C, 0xA5, 0xDE]
        for i in 0..<table.count { table[i] ^= key[i % 4] }
        let ptrOffset = 64, dataOffset = 64 + table.count
        var h = Data("IsZ!".utf8) + Data([64, 1]) + le32(0) + le16(2048) + le32(image.count / 2048)
        h += Data([0]) + le64(0) + le32(parts.count) + le32(blockSize) + Data([3, 0])
        h += le32(ptrOffset) + le32(0) + le32(dataOffset) + Data([0])
        h += Data(count: 64 - h.count)
        try write(h + table + body, "ultra.isz")
        try checkSingleISO(path("ultra.isz"), format: "ISZ", expected: image)
    }

    // MARK: - zisofs

    func testZisofsFile() throws {
        let blockSize = 1 << 15
        let parts = blocks(iso, blockSize)
        var pointers: [Int] = [], body = Data()
        let start = 16 + (parts.count + 1) * 4
        for part in parts {
            pointers.append(start + body.count)
            body += zlib(part)
        }
        pointers.append(start + body.count)
        var z = Data([0x37, 0xE4, 0x53, 0x96, 0xC9, 0xDB, 0xD6, 0x07]) + le32(iso.count) + Data([4, 15, 0, 0])
        for p in pointers { z += le32(p) }
        try write(z + body, "packed.iso.zisofs")
        try checkSingleISO(path("packed.iso.zisofs"), format: "zisofs")
    }

    // MARK: - ECM

    /// The EDC of a CD sector, bit by bit (independent of the handler's table).
    private func edc(_ d: Data) -> UInt32 {
        var crc: UInt32 = 0
        for byte in d {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xD801_8001 : crc >> 1 }
        }
        return crc
    }

    /// An ECM record header: type and count - 1, 5 bits then 7 per byte.
    private func ecmHeader(type: Int, count: UInt32) -> Data {
        var n = count &- 1
        var out = Data([UInt8(type) | UInt8((n & 0x1F) << 2)])
        n >>= 5
        while n != 0 {
            out[out.count - 1] |= 0x80
            out.append(UInt8(n & 0x7F))
            n >>= 7
        }
        return out
    }

    /// Mode 1 sectors (address + data stored), 5 Mode 2 Form 1 sectors (subheader + data
    /// stored) and raw audio bytes; the handler rebuilds sync, header and EDC / ECC.
    func testEcmRebuildsTheSectors() throws {
        let raw = rawMode1(iso)
        let mode1 = raw.count / 2352
        var ecm = Data("ECM".utf8) + Data([0])
        ecm += ecmHeader(type: 1, count: UInt32(mode1))
        for i in 0..<mode1 {
            let s = raw.subdata(in: (i * 2352)..<((i + 1) * 2352))
            ecm += s.subdata(in: 12..<15) + s.subdata(in: 16..<2064)
        }
        let form1 = 5
        let sub = Data([0, 0, 0x08, 0])
        ecm += ecmHeader(type: 2, count: UInt32(form1))
        for i in 0..<form1 { ecm += sub + Data(repeating: UInt8(0x40 + i), count: 2048) }
        ecm += ecmHeader(type: 0, count: UInt32(audio.count))
        ecm += audio
        ecm += Data([0xFC, 0xFF, 0xFF, 0xFF, 0x3F]) + le32(0)      // end of records, image EDC
        // The end mark's EDC (0 so far) is that of the whole image, whose sectors are checked below.
        try write(ecm, "game.bin.ecm")
        let (unchecked, dir) = try tryExtract(path("game.bin.ecm"))
        XCTAssertEqual(unchecked.firstFailure, .dataError)
        try write(ecm.dropLast(4) + le32(Int(edc(data(dir, "game.bin")))), "game.bin.ecm")

        let folder = try SZFolder.folder(forPath: path("game.bin.ecm"), formatHint: "ECM", passwordDelegate: nil)
        try folder.loadItems()
        XCTAssertEqual(folder.itemCount, 1)
        XCTAssertEqual(folder.nameOfItem(at: 0), "game.bin")
        let total = mode1 * 2352 + form1 * 2336 + audio.count
        XCTAssertEqual(folder.sizeOfItem(at: 0), UInt64(total))
        let bin = try data(try extract(path("game.bin.ecm")), "game.bin")
        XCTAssertEqual(bin.count, total)
        for i in [0, 1, mode1 / 2, mode1 - 1] {
            let s = try part(bin, (i * 2352)..<((i + 1) * 2352))
            XCTAssertEqual(s.prefix(12), Data([0] + [UInt8](repeating: 0xFF, count: 10) + [0]), "sync \(i)")
            XCTAssertEqual(s[15], 1, "mode \(i)")
            XCTAssertEqual(s.subdata(in: 12..<15), raw.subdata(in: (i * 2352 + 12)..<(i * 2352 + 15)), "address \(i)")
            XCTAssertEqual(s.subdata(in: 16..<2064), iso.subdata(in: (i * 2048)..<((i + 1) * 2048)), "data \(i)")
            let stored = s.subdata(in: 0x810..<0x814).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            XCTAssertEqual(UInt32(littleEndian: stored), edc(s.prefix(0x810)), "EDC \(i)")
            XCTAssertFalse(s.subdata(in: 0x81C..<0x930).allSatisfy { $0 == 0 }, "ECC \(i)")
        }
        let f1 = try part(bin, (mode1 * 2352)..<(mode1 * 2352 + 2336))
        XCTAssertEqual(f1.prefix(8), sub + sub, "the subheader, written twice")
        XCTAssertEqual(try part(f1, 8..<2056), Data(repeating: 0x40, count: 2048))
        let f1edc = try part(f1, 0x808..<0x80C).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        XCTAssertEqual(UInt32(littleEndian: f1edc), edc(f1.prefix(0x808)), "Form 1 EDC")
        XCTAssertEqual(bin.suffix(audio.count), audio)
    }

    // MARK: - CHD

    /// A CHD v4 file around `logical`: deflated hunks, the second stored, all-zero hunks as
    /// "mini" entries, and `metadata` (tag, text) entries chained at the end.
    private func chd(_ logical: Data, hunkBytes: Int, metadata: [(String, String)]) -> Data {
        var hunks = blocks(logical, hunkBytes)
        if let last = hunks.last, last.count < hunkBytes { hunks[hunks.count - 1] = last + Data(count: hunkBytes - last.count) }
        let mapStart = 108, dataStart = mapStart + hunks.count * 16
        var map = Data(), body = Data()
        for (i, hunk) in hunks.enumerated() {
            if hunk.allSatisfy({ $0 == 0 }) {
                map += be64(0) + be32(0) + be16(0) + Data([0, 3])
                continue
            }
            let stored = i == 1
            let packed = stored ? hunk : deflate(hunk)
            map += be64(dataStart + body.count) + be32(0) + be16(packed.count & 0xFFFF) + Data([UInt8(packed.count >> 16), stored ? 0x12 : 0x11])  // 0x10: no CRC
            body += packed
        }
        var meta = Data()
        let metaStart = dataStart + body.count
        for (k, entry) in metadata.enumerated() {
            let text = Data(entry.1.utf8) + Data([0])
            let here = metaStart + meta.count
            let next = k + 1 < metadata.count ? here + 16 + text.count : 0
            meta += Data(entry.0.utf8) + be32(text.count) + be64(next) + text
        }
        var h = Data("MComprHD".utf8) + be32(108) + be32(4) + be32(0) + be32(1) + be32(hunks.count)
        h += be64(logical.count) + be64(metadata.isEmpty ? 0 : metaStart) + be32(hunkBytes) + zeros(60)
        XCTAssertEqual(h.count, 108)
        return h + map + body + meta
    }

    /// A CD: frames of 2352 + 96 bytes, each track padded to 4 frames, audio big-endian.
    func testChdCdWithDataAndAudio() throws {
        func frames(_ sectors: Data, swap: Bool) -> (Data, Int) {
            var out = Data()
            let n = sectors.count / 2352
            for f in 0..<n {
                var s = sectors.subdata(in: (f * 2352)..<((f + 1) * 2352))
                if swap { for j in stride(from: 0, to: s.count, by: 2) { s.swapAt(s.startIndex + j, s.startIndex + j + 1) } }
                out += s + Data(count: 96)
            }
            let padded = (n + 3) / 4 * 4
            out += Data(count: (padded - n) * 2448)
            return (out, n)
        }
        let (dataFrames, dataCount) = frames(rawMode1(iso), swap: false)
        let (audioFrames, audioCount) = frames(audio, swap: true)
        let logical = dataFrames + audioFrames
        let file = chd(logical, hunkBytes: 8 * 2448, metadata: [
            ("CHT2", "TRACK:1 TYPE:MODE1_RAW SUBTYPE:NONE FRAMES:\(dataCount) PREGAP:0 PGTYPE:MODE1 PGSUB:RW POSTGAP:0"),
            ("CHT2", "TRACK:2 TYPE:AUDIO SUBTYPE:NONE FRAMES:\(audioCount) PREGAP:0 PGTYPE:AUDIO PGSUB:RW POSTGAP:0"),
        ])
        try write(file, "arcade.chd")
        try checkDataAndAudio(path("arcade.chd"))
    }

    /// A hard disk: no track list, one image.
    func testChdHardDisk() throws {
        let disk = iso + Data(count: 4096)
        try write(chd(disk, hunkBytes: 4096, metadata: []), "disk.chd")
        let items = try list(path("disk.chd"))
        XCTAssertEqual(items.map(\.name), ["image.img"])
        XCTAssertEqual(try data(try extract(path("disk.chd")), "image.img"), disk)
    }

    /// A stored ISZ (no block table) whose header claims ~10^14 one-byte blocks is refused at
    /// once instead of building a block list of that length.
    func testIszHeaderWithAnAbsurdStoredSizeIsRefused() throws {
        var h = Data("IsZ!".utf8) + Data([64, 1]) + le32(0) + le16(0xFFFF) + le32(0xFFFF_FFFF)
        h += Data([0]) + le64(0) + le32(0) + le32(1) + Data([0, 0])
        h += le32(0) + le32(0) + le32(64) + Data([0])
        h += Data(count: 64 - h.count)
        try write(h + Data(count: 4096), "absurd.isz")
        let start = Date()
        XCTAssertThrowsError(try list(path("absurd.isz")))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    // MARK: - ISZ segments

    /// An ISZ split into three files (.isz, .i01, .i02), the first block cut by a segment end.
    func testIszInSegments() throws {
        let blockSize = 0x4000
        var image = iso
        image += Data(count: (2048 - image.count % 2048) % 2048)
        let parts = blocks(image, blockSize)
        var body = Data(), table = Data()
        for part in parts {
            let z = zlib(part)
            let v = UInt32(2) << 22 | UInt32(z.count)
            table += Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF)])
            body += z
        }
        let key: [UInt8] = [0xB6, 0x8C, 0xA5, 0xDE]
        for i in 0..<table.count { table[i] ^= key[i % 4] }
        // first file: header, block table, segment table (3 entries + end), then data
        let segOffset = 64 + table.count
        let dataOffset = segOffset + 4 * 24
        let firstData = 700                      // a cut inside the first block
        let secondData = body.count / 2 - firstData
        let header2 = 64                         // later segments start with a header too
        let cut1 = body.subdata(in: 0..<firstData)
        let cut2 = body.subdata(in: firstData..<(firstData + secondData))
        let cut3 = body.subdata(in: (firstData + secondData)..<body.count)
        let size1 = dataOffset + cut1.count, size2 = header2 + cut2.count, size3 = header2 + cut3.count
        func seg(_ size: Int, _ chunkOffset: Int, _ left: Int) -> Data {
            le64(size) + le32(0) + le32(0) + le32(chunkOffset) + le32(left)
        }
        // left_size: bytes of a cut chunk that continue in the next file; chk_off: the next whole
        // chunk -- here the data continues straight on, so chk_off = header + left of the cut
        var segs = seg(size1, dataOffset, 0) + seg(size2, header2, 0) + seg(size3, header2, 0) + zeros(24)
        for i in 0..<segs.count { segs[i] ^= key[i % 4] }
        var h = Data("IsZ!".utf8) + Data([64, 1]) + le32(0) + le16(2048) + le32(image.count / 2048)
        h += Data([0]) + le64(size1) + le32(parts.count) + le32(blockSize) + Data([3, 0])
        h += le32(64) + le32(segOffset) + le32(dataOffset) + Data([0])
        h += Data(count: 64 - h.count)
        try write(h + table + segs + cut1, "split.isz")
        try write(Data(count: header2) + cut2, "split.i01")
        try write(Data(count: header2) + cut3, "split.i02")
        try checkSingleISO(path("split.isz"), format: "ISZ", expected: image)
    }

    // MARK: - sessions

    /// A two-session cue sheet: each session gets an ISO of the disc up to its end, the second
    /// after the Red Book gap of 11400 sectors.
    func testTwoSessionsGiveAnIsoEach() throws {
        let raw = rawMode1(iso)
        let n = raw.count / 2352
        try write(raw, "s1.bin")
        try write(raw, "s2.bin")
        try write(Data("""
            REM SESSION 01
            FILE "s1.bin" BINARY
              TRACK 01 MODE1/2352
                INDEX 01 00:00:00
            REM SESSION 02
            FILE "s2.bin" BINARY
              TRACK 02 MODE1/2352
                INDEX 01 00:00:00
            """.utf8), "multi.cue")
        let items = try list(path("multi.cue"))
        XCTAssertEqual(items.map(\.name), ["Track01.iso", "Track02.iso", "Session1.iso", "Session2.iso"])
        let second = n + 11400
        XCTAssertEqual(items[2].size, UInt64(n * 2048))
        XCTAssertEqual(items[3].size, UInt64((second + n) * 2048))
        let out = try extract(path("multi.cue"))
        let s2 = try data(out, "Session2.iso")
        XCTAssertEqual(s2.prefix(iso.count), iso, "session 1 at LBA 0")
        XCTAssertTrue(try part(s2, (n * 2048)..<(second * 2048)).allSatisfy { $0 == 0 }, "the gap")
        XCTAssertEqual(try part(s2, (second * 2048)..<((second + n) * 2048)), iso, "session 2 at its LBA")
    }

    // MARK: - CD-ROM XA

    private func bcd(_ v: Int) -> UInt8 { UInt8((v / 10) << 4 | (v % 10)) }

    /// A raw Mode 2 sector: sync, header, subheader twice, Form 1 or Form 2 data.
    private func xaSector(_ lba: Int, form2: Bool, _ payload: Data) -> Data {
        var s = Data([0x00] + [UInt8](repeating: 0xFF, count: 10) + [0x00])
        let a = lba + 150
        s += Data([bcd(a / 4500), bcd((a / 75) % 60), bcd(a % 75), 2])
        let sub = Data([1, 0, form2 ? 0x64 : 0x08, 0])        // file 1, video / data
        s += sub + sub
        let size = form2 ? 2324 : 2048
        s += payload.prefix(size) + Data(count: size - min(size, payload.count))
        s += Data(count: 2352 - s.count)
        return s
    }

    /// A directory record with its XA attributes.
    private func record(_ name: String, lba: Int, size: Int, dir: Bool, xa attr: UInt16) -> Data {
        let n = Data(name.utf8)
        let pad = n.count % 2 == 0 ? 1 : 0
        let len = 33 + n.count + pad + 14
        var r = Data([UInt8(len), 0]) + le32(lba) + be32(lba) + le32(size) + be32(size) + zeros(7)
        r += Data([dir ? 2 : 0, 0, 0]) + le16(1) + be16(1) + Data([UInt8(n.count)]) + n + zeros(pad)
        r += zeros(4) + Data([UInt8(attr >> 8), UInt8(attr & 0xFF)]) + Data("XA".utf8) + Data([1]) + zeros(5)
        return r
    }

    /// A Mode 2 track whose ISO 9660 file system has a plain file and a Form 2 file (as a Video
    /// CD's MPEG or a PlayStation .STR): the track's folder ("vcd") holds both, the Form 2 one as a RIFF
    /// CDXA file of its raw sectors.
    func testXaForm2FilesAsRiffCdxa() throws {
        let text = Data("plain file on an XA disc\n".utf8)
        let movieSectors = 3
        // LBA 16 PVD, 17 terminator, 18 root, 19 the text, 20-22 the movie
        var root = record("\u{0}", lba: 18, size: 2048, dir: true, xa: 0x8D55)
        root += record("\u{1}", lba: 18, size: 2048, dir: true, xa: 0x8D55)
        root += record("README.TXT;1", lba: 19, size: text.count, dir: false, xa: 0x0D55)
        root += record("MOVIE.DAT;1", lba: 20, size: movieSectors * 2048, dir: false, xa: 0x1555)
        var pvd = Data([1]) + Data("CD001".utf8) + Data([1]) + zeros(149)
        pvd += record("\u{0}", lba: 18, size: 2048, dir: true, xa: 0x8D55).prefix(34)
        var track = Data()
        for lba in 0..<16 { track += xaSector(lba, form2: false, Data()) }
        track += xaSector(16, form2: false, pvd)
        track += xaSector(17, form2: false, Data([255]) + Data("CD001".utf8) + Data([1]))
        track += xaSector(18, form2: false, root)
        track += xaSector(19, form2: false, text)
        var movieRaw = Data()
        for k in 0..<movieSectors {
            let s = xaSector(20 + k, form2: true, Data(repeating: UInt8(0xA0 + k), count: 2324))
            movieRaw += s
            track += s
        }
        try write(track, "vcd.bin")
        try write(Data("FILE \"vcd.bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n".utf8), "vcd.cue")

        let top = try list(path("vcd.cue"))
        XCTAssertTrue(top.contains { $0.name == "vcd.iso" }, "\(top.map(\.name))")
        XCTAssertTrue(top.contains { $0.name == "vcd" }, "the XA folder: \(top.map(\.name))")
        let out = try extract(path("vcd.cue"))
        XCTAssertEqual(try data(out, "vcd/README.TXT"), text)
        let movie = try data(out, "vcd/MOVIE.DAT")
        XCTAssertEqual(movie.count, 44 + movieSectors * 2352)
        XCTAssertEqual(movie.prefix(4), Data("RIFF".utf8))
        XCTAssertEqual(try part(movie, 8..<16), Data("CDXAfmt ".utf8))
        XCTAssertEqual(try part(movie, 26..<28), Data("XA".utf8), "the XA record as the fmt data")
        XCTAssertEqual(try part(movie, 36..<40), Data("data".utf8))
        XCTAssertEqual(movie.dropFirst(44), movieRaw, "the raw sectors")
    }

    // MARK: - damaged, cut off and crafted images

    /// Extracts without asking for success.
    private func tryExtract(_ archive: String, format: String? = nil) throws -> (result: SZExtractResult, dir: String) {
        let dest = path("out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        let o = SZExtractOptions()
        o.outputDirectory = dest
        o.outDirMode = .direct
        o.overwriteMode = .overwrite
        o.formatHint = format
        return (try SZArchiveExtractor.extractArchives(at: [archive], options: o, progress: nil), dest)
    }

    /// Runs `body` on another thread and fails when it takes longer than `seconds`.
    private func within(_ seconds: Double, file: StaticString = #filePath, line: UInt = #line,
                        _ body: @escaping () -> Void) {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async { body(); done.signal() }
        XCTAssertEqual(done.wait(timeout: .now() + seconds), .success, "still running", file: file, line: line)
    }

    /// Session numbers come from the sheet: an absurd one neither hangs the open nor lists sessions.
    func testAbsurdSessionNumbers() throws {
        try write(rawMode1(iso), "s.bin")
        try write(rawMode1(iso), "s.img")
        try write(Data("""
            REM SESSION 4294967295
            FILE "s.bin" BINARY
              TRACK 01 MODE1/2352
                INDEX 01 00:00:00
            """.utf8), "s.cue")
        try write(Data("[CloneCD]\n[Entry 0]\nSession=4294967295\nPoint=0x01\nControl=0x04\nPLBA=0\n".utf8), "s.ccd")
        within(20) {
            for name in ["s.cue", "s.ccd"] {
                XCTAssertEqual(try? self.list(self.path(name)).map(\.name), ["s.iso"], name)
            }
        }
    }

    /// A Mode 2 image full of directory records that all point at large, overlapping directories.
    func testOverlappingXaDirectoriesAreBounded() throws {
        let sectors = 3000
        var pvd = Data([1]) + Data("CD001".utf8) + Data([1]) + zeros(149)
        pvd += record("\u{0}", lba: 20, size: 1 << 24, dir: true, xa: 0x8D55).prefix(34)
        var track = Data()
        for lba in 0..<sectors {
            guard lba >= 20 else { track += xaSector(lba, form2: false, lba == 16 ? pvd : Data()); continue }
            let one = record("D", lba: lba, size: 1 << 24, dir: true, xa: 0x8D55)
            var table = Data()
            while table.count + one.count <= 2048 { table += one }
            track += xaSector(lba, form2: false, table)
        }
        try write(track, "deep.bin")
        within(30) { XCTAssertEqual(try? self.list(self.path("deep.bin")).map(\.name), ["deep.iso"]) }
    }

    /// The GameCube file table limits its names (255 bytes) and its depth (64 folders).
    func testGameCubeTableLimits() throws {
        func disc(_ entries: [Data], _ strings: Data) -> Data {
            var d = gameCubeDisc()
            let fst = Data([1, 0, 0, 0]) + be32(0) + be32(entries.count + 1) + entries.reduce(Data(), +) + strings
            d.replaceSubrange(0x4000..<(0x4000 + fst.count), with: fst)
            d.replaceSubrange(0x428..<0x42C, with: be32(fst.count))
            return d
        }
        func name(_ n: Int) -> Data { Data(repeating: 0x61, count: n) + Data([0]) }
        let file = Data([0, 0, 0, 0]) + be32(0x5000) + be32(5)
        func nested(_ n: Int) -> [Data] { (0..<n).map { _ in Data([1, 0, 0, 0]) + be32(0) + be32(n + 1) } }
        try write(disc([file], name(255)), "ok.gcm")
        XCTAssertNoThrow(try list(path("ok.gcm")))
        try write(disc(nested(64), name(1)), "nested.gcm")
        XCTAssertNoThrow(try list(path("nested.gcm")))
        try write(disc([file], name(256)), "long.gcm")
        XCTAssertThrowsError(try list(path("long.gcm")))
        try write(disc(nested(65), name(1)), "deep.gcm")
        XCTAssertThrowsError(try list(path("deep.gcm")))
    }

    /// A cue sheet as a Windows editor saves it: "UTF-8 with BOM".
    func testCueWithAByteOrderMark() throws {
        try write(iso, "bom.bin")
        try write(Data([0xEF, 0xBB, 0xBF]) + Data("FILE \"bom.bin\" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n".utf8),
                  "bom.cue")
        XCTAssertEqual(try list(path("bom.cue")).map(\.name), ["bom.iso"])
    }

    /// A Video CD as rips have it: the file system in track 1, the movie it lists in track 2, which
    /// lies behind a pregap of 150 sectors on the disc.
    func testAMovieInTheSecondTrackIsFoundBehindItsPregap() throws {
        let first = 30, movieSectors = 3
        let movieLba = first + 150
        var root = record("\u{0}", lba: 18, size: 2048, dir: true, xa: 0x8D55)
        root += record("\u{1}", lba: 18, size: 2048, dir: true, xa: 0x8D55)
        root += record("MOVIE.DAT;1", lba: movieLba, size: movieSectors * 2048, dir: false, xa: 0x1555)
        var pvd = Data([1]) + Data("CD001".utf8) + Data([1]) + zeros(149)
        pvd += record("\u{0}", lba: 18, size: 2048, dir: true, xa: 0x8D55).prefix(34)
        var track1 = Data()
        for lba in 0..<first { track1 += xaSector(lba, form2: false, lba == 16 ? pvd : (lba == 18 ? root : Data())) }
        var movie = Data()
        for k in 0..<movieSectors { movie += xaSector(movieLba + k, form2: true, Data(repeating: UInt8(0xA0 + k), count: 2324)) }
        let tail = xaSector(movieLba + movieSectors, form2: true, Data(repeating: 0xEE, count: 2324))
        let pregap = Data(count: 150 * 2352)
        let track2 = movie + tail

        func check(_ name: String, line: UInt = #line) throws {
            let out = try extract(path(name))
            XCTAssertEqual(try data(out, "Track01/MOVIE.DAT").dropFirst(44), movie, name, line: line)
        }
        // CUE: the pregap at the start of the track's own file ...
        try write(track1, "v1.bin")
        try write(pregap + track2, "v2.bin")
        let head = "FILE \"v1.bin\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n"
        try write(Data((head + "FILE \"v2.bin\" BINARY\n  TRACK 02 MODE2/2352\n    INDEX 00 00:00:00\n    INDEX 01 00:02:00\n").utf8), "stored.cue")
        try check("stored.cue")
        // ... or left out of the files
        try write(track2, "v2short.bin")
        try write(Data((head + "FILE \"v2short.bin\" BINARY\n  TRACK 02 MODE2/2352\n    PREGAP 00:02:00\n    INDEX 01 00:00:00\n").utf8), "left-out.cue")
        try check("left-out.cue")

        // NRG: index 0 and index 1 of a DAO track
        var nrg = pregap + track1 + pregap + track2
        let chunks = nrg.count, start2 = 150 * 2352 + track1.count
        func entry(index0: Int, index1: Int, end: Int) -> Data {
            zeros(12) + be16(2352) + Data([6, 0, 0, 0]) + be64(index0) + be64(index1) + be64(end)
        }
        let dao = be32(0) + zeros(14) + Data([0, 0]) + Data([1, 2])
            + entry(index0: 0, index1: 150 * 2352, end: start2)
            + entry(index0: start2, index1: start2 + 150 * 2352, end: chunks)
        nrg += Data("DAOX".utf8) + be32(dao.count) + dao + Data("END!".utf8) + be32(0)
        nrg += Data("NER5".utf8) + be64(chunks)
        try write(nrg, "movie.nrg")
        try check("movie.nrg")

        // CHD v4, where chdman wrote PREGAP:150 PGTYPE:MODE1 in all three cases: stored at the end of
        // track 1's frames (one .bin), at the start of track 2's (a .bin per track), or not at all
        func frames(_ raw: Data) -> Data {
            var out = Data()
            for f in 0..<(raw.count / 2352) { out += raw.subdata(in: (f * 2352)..<((f + 1) * 2352)) + Data(count: 96) }
            return out + Data(count: (4 - raw.count / 2352 % 4) % 4 * 2448)
        }
        var addressed = Data()                          // the pregap's sectors with their addresses
        for lba in first..<movieLba { addressed += xaSector(lba, form2: true, Data()) }
        for (name, one, two) in [("single.chd", track1 + addressed, track2), ("single-empty.chd", track1 + pregap, track2),
                                 ("per-track.chd", track1, addressed + track2), ("per-track-empty.chd", track1, pregap + track2),
                                 ("left-out.chd", track1, track2)] {
            func meta(_ n: Int, _ raw: Data, _ gap: Int) -> (String, String) {
                ("CHT2", "TRACK:\(n) TYPE:MODE2_RAW SUBTYPE:NONE FRAMES:\(raw.count / 2352) PREGAP:\(gap) PGTYPE:MODE1 PGSUB:NONE POSTGAP:0")
            }
            try write(chd(frames(one) + frames(two), hunkBytes: 8 * 2448, metadata: [meta(1, one, 0), meta(2, two, 150)]), name)
            try check(name)
        }

        // The movie runs to the end of the image: cut there, it is an error, not zeros.
        let whole = track1 + pregap + movie
        try write(whole, "whole.bin")
        try check2("whole.bin", cut: false)
        try write(whole.dropLast(2352), "cut-movie.bin")
        try check2("cut-movie.bin", cut: true)
        func check2(_ name: String, cut: Bool) throws {
            let r = try tryExtract(path(name)).result
            XCTAssertEqual(r.errorCount, cut ? 1 : 0, "\(name): \(r.messages)")
            XCTAssertEqual(r.firstFailure, cut ? .unexpectedEnd : .OK, name)
        }
    }

    /// Track 1 of a CD-ROM XA disc: `sectors` sectors whose file system lists `files`. The addresses
    /// in the sector headers are what `header` makes of the LBA.
    private func xaTrack(sectors: Int, files: [(name: String, lba: Int, sectors: Int, attr: UInt16)],
                         start: Int = 0, header: (Int) -> Int = { $0 }) -> Data {
        var root = record("\u{0}", lba: start + 18, size: 2048, dir: true, xa: 0x8D55)
        root += record("\u{1}", lba: start + 18, size: 2048, dir: true, xa: 0x8D55)
        for f in files { root += record(f.name + ";1", lba: f.lba, size: f.sectors * 2048, dir: false, xa: f.attr) }
        var pvd = Data([1]) + Data("CD001".utf8) + Data([1]) + zeros(149)
        pvd += record("\u{0}", lba: start + 18, size: 2048, dir: true, xa: 0x8D55).prefix(34)
        var track = Data()
        for lba in 0..<sectors {
            track += xaSector(header(lba), form2: false, lba == 16 ? pvd : (lba == 18 ? root : Data()))
        }
        return track
    }

    /// Form 2 sectors, each with its own content.
    private func movie(_ lba: Int, _ sectors: Int, _ byte: UInt8) -> Data {
        (0..<sectors).reduce(into: Data()) { $0 += xaSector(lba + $1, form2: true, Data(repeating: byte &+ UInt8($1 & 0x3F), count: 2324)) }
    }

    /// A CHD v4 of raw sectors, stored as each track's type says.
    private func cdChd(_ tracks: [(type: String, pregap: Int, raw: Data)]) -> Data {
        var logical = Data(), meta: [(String, String)] = []
        for (i, t) in tracks.enumerated() {
            let n = t.raw.count / 2352
            for f in 0..<n {
                let sector = t.raw.subdata(in: (f * 2352)..<((f + 1) * 2352))
                logical += (t.type == "MODE2" ? sector.dropFirst(16) + zeros(16) : sector) + zeros(96)
            }
            logical += zeros((4 - n % 4) % 4 * 2448)
            meta.append(("CHT2", "TRACK:\(i + 1) TYPE:\(t.type) SUBTYPE:NONE FRAMES:\(n) PREGAP:\(t.pregap) PGTYPE:MODE1 PGSUB:NONE POSTGAP:0"))
        }
        return chd(logical, hunkBytes: 8 * 2448, metadata: meta)
    }

    /// An audio track does not tell its address: a pregap may be missing before it, so no file that
    /// lies there is called cut (a PlayStation disc's T2.DA).
    func testAFileInAnAudioTrackOfAChdIsNotCut() throws {
        let sound = Data(repeating: 0x21, count: 10 * 2352)
        func check(_ name: String, attr: UInt16, _ tracks: [(type: String, pregap: Int, raw: Data)],
                   cut: Bool, line: UInt = #line) throws {
            let one = xaTrack(sectors: 30, files: [("T2.DA", 180, 10, attr), ("A.STR", 20, 1, 0x1555)])
            try write(cdChd([("MODE2_RAW", 0, one)] + tracks), name)
            XCTAssertEqual(try tryExtract(path(name)).result.firstFailure, cut ? .unexpectedEnd : .OK, name, line: line)
        }
        try check("cdda.chd", attr: 0x4555, [("AUDIO", 150, sound)], cut: false)
        // CD audio is the audio track; as a plain file it would be zeros
        let cdda = try tryExtract(path("cdda.chd")).dir
        XCTAssertFalse(FileManager.default.fileExists(atPath: cdda + "/cdda/T2.DA"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cdda + "/cdda/A.STR"))
        try check("counted.chd", attr: 0x0555, [("AUDIO", 150, sound)], cut: false)
        // a data track that tells its address, and the only track
        try check("whole.chd", attr: 0x0555, [("MODE2_RAW", 150, movie(180, 10, 1))], cut: false)
        try check("short.chd", attr: 0x0555, [("MODE2_RAW", 150, movie(180, 9, 1))], cut: true)
        try check("one.chd", attr: 0x0555, [], cut: true)

        // the data track's own .bin holds no audio
        try write(xaTrack(sectors: 30, files: [("T2.DA", 180, 10, 0x4555), ("A.STR", 20, 1, 0x1555)]), "Game (Track 1).bin")
        XCTAssertEqual(try tryExtract(path("Game (Track 1).bin")).result.firstFailure, .OK)
    }

    /// A stored pregap needs no guess: tracks without an address follow each other.
    func testAMovieInA2336TrackOfAChdBehindItsStoredPregap() throws {
        let length = 200
        let empty = zeros(150 * 2352)
        let form1 = (0..<150).reduce(into: Data()) { $0 += xaSector(30 + $1, form2: false, Data()) }
        let a = movie(180, length, 0x40)
        // `listed`: the file can be longer than its track
        for (name, gap, listed) in [("empty", empty, length), ("form1", form1, length), ("longer", empty, length + 2)] {
            let one = xaTrack(sectors: 30, files: [("A.DAT", 180, listed, 0x1555)])
            for (layout, tracks) in [("previous", [one + gap, a]), ("own", [one, gap + a])] {
                let file = "\(name)-\(layout).chd"
                try write(cdChd(tracks.enumerated().map { ("MODE2", $0.offset == 0 ? 0 : 150, $0.element) }), file)
                let out = try extract(path(file))
                XCTAssertEqual(try data(out, "Track01/A.DAT").dropFirst(44).prefix(a.count), a, file)
            }
        }
    }

    /// The first track starts at LBA 0 whatever its sectors say, and is not trimmed.
    func testTheFirstTrackOfAChdKeepsItsSectors() throws {
        let gap = zeros(150 * 2352)
        for (name, header) in [("constant", { _ in -150 }), ("constant-later", { _ in 75 }), ("from-zero", { $0 - 150 }),
                               ("from-four-seconds", { $0 + 150 })] as [(String, (Int) -> Int)] {
            let one = xaTrack(sectors: 200, files: [("A.DAT", 350, 3, 0x1555)], header: header)
            let two = (0..<3).reduce(into: Data()) { $0 += xaSector(header(350 + $1), form2: true, Data(repeating: UInt8($1 + 1), count: 2324)) }
            try write(cdChd([("MODE2_RAW", 0, one + gap), ("MODE2_RAW", 150, two)]), "\(name).chd")
            let out = try extract(path("\(name).chd"))
            XCTAssertEqual(try data(out, "Track01.iso").count, 350 * 2048, name)
            XCTAssertEqual(try data(out, "Track01/A.DAT").dropFirst(44), two, name)
        }
        // Track 1 proves nothing: no headers, one address for all, an empty first sector. The addresses
        // of track 2 are 150 too high.
        let two = movie(500, 3, 0x40)
        let shifted = xaTrack(sectors: 200, files: [("A.DAT", 350, 3, 0x1555)], header: { $0 + 150 })
        let same = xaTrack(sectors: 200, files: [("A.DAT", 350, 3, 0x1555)], header: { _ in 0 })
        for (name, type, one) in [("no-headers", "MODE2", shifted), ("same", "MODE2_RAW", same),
                                  ("empty-first", "MODE2_RAW", zeros(2352) + shifted.dropFirst(2352))] {
            try write(cdChd([(type, 0, Data(one) + gap), ("MODE2_RAW", 150, two)]), "\(name).chd")
            let (result, dir) = try tryExtract(path("\(name).chd"))
            XCTAssertEqual(result.firstFailure, .OK, name)
            XCTAssertEqual(try data(dir, "Track01/A.DAT").dropFirst(44), two, name)
        }
        // An audio track 1 proves nothing either.
        let first = xaTrack(sectors: 20, files: [("A.DAT", 220, 3, 0x1555)], start: 200, header: { $0 + 350 })
        let after = movie(370, 3, 0x40)
        let second = first + after
        try write(cdChd([("AUDIO", 0, zeros(200 * 2352)), ("MODE2_RAW", 150, second)]), "audio-first.chd")
        XCTAssertEqual(try data(try extract(path("audio-first.chd")), "audio-first/A.DAT").dropFirst(44), after)
        // Addresses that agree with the count confirm it: a file that is cut there is reported.
        let start = xaTrack(sectors: 20, files: [("A.DAT", 220, 3, 0x1555)], start: 200, header: { $0 + 200 })
        for stored in [3, 2] {
            try write(cdChd([("AUDIO", 0, zeros(200 * 2352)), ("MODE2_RAW", 0, start + movie(220, stored, 0x40))]), "agree.chd")
            XCTAssertEqual(try tryExtract(path("agree.chd")).result.firstFailure, stored == 3 ? .OK : .unexpectedEnd)
        }
        // no file system at sector 16
        let plain = (0..<200).reduce(into: Data()) { $0 += xaSector($1 - 150, form2: false, Data(repeating: UInt8($1), count: 2048)) }
        try write(cdChd([("MODE2_RAW", 0, plain)]), "plain.chd")
        let iso = try data(try extract(path("plain.chd")), "plain.iso")
        XCTAssertEqual(iso.count, 200 * 2048)
        XCTAssertEqual(iso.first, 0)
    }

    /// The gap of track 2 at the end of track 1's file (INDEX 00 there, INDEX 01 in the next FILE), as
    /// EAC writes it.
    func testCueWithTheGapInThePreviousFile() throws {
        let gap = Data(repeating: 0x33, count: 2352 * 4)
        try write(audio + gap, "a1.bin")
        try write(audio, "a2.bin")
        try write(Data("""
            FILE "a1.bin" BINARY
              TRACK 01 AUDIO
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 00 00:00:10
            FILE "a2.bin" BINARY
                INDEX 01 00:00:00
            """.utf8), "gap.cue")
        let out = try extract(path("gap.cue"))
        XCTAssertEqual(try data(out, "Track01.wav").dropFirst(44), audio + gap)
        XCTAssertEqual(try data(out, "Track02.wav").dropFirst(44), audio)
    }

    /// PREGAP on an audio track 1 lies on top of the disc's first 2 seconds; written as exactly
    /// 2 seconds it means those. (Seen in the second session's address.)
    func testPregapOfTheFirstAudioTrack() throws {
        try write(audio, "p1.bin")
        try write(rawMode1(iso), "p2.bin")
        for (pregap, extra) in [("", 0), ("PREGAP 00:02:00\n", 0), ("PREGAP 00:00:32\n", 32)] {
            try write(Data(("FILE \"p1.bin\" BINARY\n  TRACK 01 AUDIO\n" + pregap + "INDEX 01 00:00:00\nREM SESSION 02\n"
                + "FILE \"p2.bin\" BINARY\n  TRACK 02 MODE1/2352\n    INDEX 01 00:00:00\n").utf8), "p.cue")
            let session = try XCTUnwrap(try list(path("p.cue")).first { $0.name == "Session2.iso" })
            XCTAssertEqual(session.size, UInt64((extra + 10 + 11400) * 2048 + iso.count), pregap)
        }
    }

    /// A DVD's .mds gives the track length where a CD's points to its extra block.
    func testMdsOfADvdReportsACutDataFile() throws {
        var mds = Data("MEDIA DESCRIPTOR".utf8) + Data([1, 3]) + le16(0x10) + le16(1) + zeros(4) + le16(0)
        mds += zeros(8) + le32(0) + zeros(24) + le32(0) + zeros(12) + le32(0x58) + le32(0)
        mds += le32(0) + le32(iso.count / 2048) + le16(1) + Data([1, 0]) + le16(1) + le16(1) + le32(0) + le32(0x70)
        mds += Data([0x02, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]) + le32(iso.count / 2048) + le16(2048)
        mds += zeros(18) + le32(0) + le64(0) + le32(1) + le32(0) + zeros(24)
        try write(mds, "dvd.mds")
        try write(iso, "dvd.mdf")
        XCTAssertEqual(try data(try extract(path("dvd.mds")), "dvd.iso"), iso)
        try write(iso.prefix(iso.count / 2), "dvd.mdf")
        XCTAssertEqual(try tryExtract(path("dvd.mds")).result.firstFailure, .unexpectedEnd)
        // Split over two files: not supported, but not cut.
        mds.replaceSubrange((0x70 + 0x30)..<(0x70 + 0x34), with: le32(2))
        try write(mds, "dvd.mds")
        let split = try tryExtract(path("dvd.mds")).result
        XCTAssertFalse(split.isOK)
        XCTAssertTrue(split.messages.contains { $0.contains("Unsupported") }, "\(split.messages)")
        XCTAssertFalse(split.messages.contains { $0.contains("Unexpected end") }, "\(split.messages)")
    }

    /// A CloneCD image of two sessions: the .img holds them one after the other, without the
    /// 11400 sectors between them on the disc; some images have the second one's pregap or all of it.
    func testCloneCdWithTwoSessions() throws {
        var second = iso
        second.replaceSubrange(0..<4, with: Data("two!".utf8))
        let raw1 = rawMode1(iso), n = raw1.count / 2352, start2 = n + 11400
        let raw2 = rawMode1(second, startLBA: start2)
        var ccd = "[CloneCD]\nVersion=3\n"
        for (i, e) in [(1, "0xa2", n), (1, "0x01", 0), (2, "0xa2", start2 + n), (2, "0x02", start2)].enumerated() {
            ccd += "[Entry \(i)]\nSession=\(e.0)\nPoint=\(e.1)\nControl=0x04\nPLBA=\(e.2)\n"
        }
        for (name, gap) in [("plain", 0), ("pregap", 150), ("whole", 11400)] {
            try write(raw1 + Data(count: gap * 2352) + raw2, name + ".img")
            try write(Data(ccd.utf8), name + ".ccd")
            XCTAssertEqual(try list(path(name + ".ccd")).map(\.name),
                           ["Track01.iso", "Track02.iso", "Session1.iso", "Session2.iso"], name)
            let out = try extract(path(name + ".ccd"))
            XCTAssertEqual(try data(out, "Track01.iso"), iso, name)
            XCTAssertEqual(try data(out, "Track02.iso"), second, name)
            XCTAssertEqual(try data(out, "Session2.iso").suffix(iso.count), second, name)
        }
    }

    /// An image that ends before its descriptor says is an error, not zeros.
    func testCutOffImagesAreReported() throws {
        // CCD (its lead-out says how long the disc is), cut in the middle of the data track
        let raw = rawMode1(iso), n = raw.count / 2352
        try write(raw.prefix(n / 2 * 2352), "cut.img")
        try write(Data("[CloneCD]\n[Entry 0]\nSession=1\nPoint=0xa2\nPLBA=\(n)\n[Entry 1]\nSession=1\nPoint=0x01\nControl=0x04\nPLBA=0\n".utf8), "cut.ccd")
        let ccd = try tryExtract(path("cut.ccd"))
        XCTAssertFalse(ccd.result.isOK)
        XCTAssertEqual(ccd.result.firstFailure, .unexpectedEnd, "\(ccd.result.messages)")
        XCTAssertEqual(try data(ccd.dir, "cut.iso"), iso.prefix(n / 2 * 2048))

        // CSO and ZSO with stored blocks, cut in the last one
        for (magic, format) in [("CISO", "CSO"), ("ZISO", "ZSO")] {
            let count = iso.count / 2048, start = 0x18 + (count + 1) * 4
            var file = Data(magic.utf8) + le32(0x18) + le64(iso.count) + le32(2048) + Data([1, 0]) + le16(0)
            for i in 0...count { file += le32((start + i * 2048) | (i < count ? 0x8000_0000 : 0)) }
            file += iso
            let name = "cut." + format.lowercased()
            try write(file, name)
            XCTAssertTrue(try tryExtract(path(name), format: format).result.isOK, format)
            try write(file.dropLast(1000), name)
            XCTAssertFalse(try tryExtract(path(name), format: format).result.isOK, format)
        }
    }

    /// A block that unpacks to its full length but fails its own checksum is a data error.
    func testBlockChecksumsAreChecked() throws {
        let blockSize = 1 << 15
        let part = iso.subdata(in: blockSize..<(2 * blockSize))       // the volume descriptors
        // zisofs: the Adler-32 behind the block
        for damaged in [false, true] {
            var z = zlib(part)
            if damaged { z[z.count - 1] ^= 1 }
            let start = 16 + 2 * 4
            let file = Data([0x37, 0xE4, 0x53, 0x96, 0xC9, 0xDB, 0xD6, 0x07]) + le32(part.count) + Data([4, 15, 0, 0])
                + le32(start) + le32(start + z.count) + z
            try write(file, "sum.zisofs")
            XCTAssertEqual(try tryExtract(path("sum.zisofs"), format: "zisofs").result.isOK, !damaged, "zisofs")
        }
        // ISZ: zlib's Adler-32, bzip2's block CRC (bytes 10-13)
        for (kind, damaged) in [(2, false), (2, true), (3, false), (3, true)] {
            var z = kind == 2 ? zlib(part) : try bzip2(part)
            if damaged { z[kind == 2 ? z.count - 1 : 12] ^= 1 }
            let v = kind << 22 | z.count
            var table = Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF)])
            for (i, key) in [UInt8(0xB6), 0x8C, 0xA5].enumerated() { table[i] ^= key }
            var h = Data("IsZ!".utf8) + Data([64, 1]) + le32(0) + le16(2048) + le32(part.count / 2048)
            h += Data([0]) + le64(0) + le32(1) + le32(blockSize) + Data([3, 0]) + le32(64) + le32(0) + le32(67) + Data([0])
            h += Data(count: 64 - h.count)
            try write(h + table + z, "sum.isz")
            XCTAssertEqual(try tryExtract(path("sum.isz"), format: "ISZ").result.isOK, !damaged, "ISZ kind \(kind)")
        }
    }

    /// A damaged hunk fails the track it lies in; the next track is still extracted.
    func testADamagedChdHunkFailsOnlyItsTrack() throws {
        func frames(_ sectors: Data) -> Data {
            var out = Data()
            for f in 0..<(sectors.count / 2352) { out += sectors.subdata(in: (f * 2352)..<((f + 1) * 2352)) + Data(count: 96) }
            return out + Data(count: (4 - sectors.count / 2352 % 4) % 4 * 2448)
        }
        let raw = rawMode1(iso)
        var file = chd(frames(raw) + frames(audio), hunkBytes: 8 * 2448, metadata: [
            ("CHT2", "TRACK:1 TYPE:MODE1_RAW SUBTYPE:NONE FRAMES:\(raw.count / 2352) PREGAP:0 PGTYPE:MODE1 PGSUB:RW POSTGAP:0"),
            ("CHT2", "TRACK:2 TYPE:AUDIO SUBTYPE:NONE FRAMES:\(audio.count / 2352) PREGAP:0 PGTYPE:AUDIO PGSUB:RW POSTGAP:0"),
        ])
        // hunk 2 (the volume descriptors): an invalid deflate block type
        let entry = file.subdata(in: (108 + 32)..<(108 + 40)).reduce(0) { $0 << 8 | Int($1) }
        file[entry] = 0xFF
        try write(file, "bad.chd")
        let (result, dir) = try tryExtract(path("bad.chd"))
        XCTAssertEqual(result.errorCount, 1, "\(result.messages)")
        XCTAssertEqual(result.firstFailure, .dataError)
        XCTAssertEqual(try data(dir, "Track02.wav").count, 44 + audio.count)

        // The map puts the first hunk of track 1 at an impossible offset.
        file[108] = 0x80
        try write(file, "bad-map.chd")
        let second = try tryExtract(path("bad-map.chd"))
        XCTAssertFalse(second.result.isOK)
        XCTAssertEqual(try data(second.dir, "Track02.wav").count, 44 + audio.count)
    }

    // MARK: - Quick Look

    /// The one-file disc images preview in Finder (the extension may read only the file itself):
    /// a disc lists its tracks, a compressed image the files of the ISO inside.
    func testQuickLookPreviewsOneFileImages() throws {
        // NRG: the tracks
        let raw = rawMode1(iso)
        var nrg = raw + audio
        let chunks = nrg.count
        var dao = be32(0) + zeros(14) + Data([0, 0]) + Data([1, 2])
        func entry(size: Int, mode: UInt8, index1: Int, end: Int) -> Data {
            zeros(12) + be16(size) + Data([mode, 0, 0, 0]) + be64(index1) + be64(index1) + be64(end)
        }
        dao += entry(size: 2352, mode: 0x06, index1: 0, end: raw.count)
        dao += entry(size: 2352, mode: 0x07, index1: raw.count, end: raw.count + audio.count)
        nrg += Data("DAOX".utf8) + be32(dao.count) + dao + Data("END!".utf8) + be32(0)
        nrg += Data("NER5".utf8) + be64(chunks)
        try write(nrg, "preview.nrg")
        let disc = ArchivePreviewBuilder.build(path: path("preview.nrg"))
        XCTAssertEqual(disc.root.children.map(\.name).sorted(), ["Track02.wav", "preview.iso"], "\(disc.status)")

        // CSO: the ISO's own files
        let parts = blocks(iso, 2048)
        var body = Data(), index: [UInt32] = []
        let start = 0x18 + (parts.count + 1) * 4
        for part in parts {
            index.append(UInt32(start + body.count))
            body += deflate(part)
        }
        index.append(UInt32(start + body.count))
        var cso = Data("CISO".utf8) + le32(0x18) + le64(iso.count) + le32(2048) + Data([1, 0]) + le16(0)
        for v in index { cso += le32(Int(v)) }
        try write(cso + body, "preview.cso")
        let image = ArchivePreviewBuilder.build(path: path("preview.cso"))
        XCTAssertTrue(image.root.children.contains { $0.name == "hello.txt" },
                      "\(image.root.children.map(\.name)) \(image.status)")
    }

    /// The Quick Look extension declares the eight one-file disc types (not the ones whose data
    /// is in a file next to the descriptor, which the sandboxed extension cannot read).
    func testQuickLookDeclaresTheOneFileDiscTypes() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../QuickLook/Info.plist").standardizedFileURL
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        let ext = try XCTUnwrap(plist["NSExtension"] as? [String: Any])
        let attributes = try XCTUnwrap(ext["NSExtensionAttributes"] as? [String: Any])
        let types = try XCTUnwrap(attributes["QLSupportedContentTypes"] as? [String])
        for e in ["nrg", "cdi", "chd", "cso", "ciso", "zso", "isz", "ecm"] {
            XCTAssertTrue(types.contains("org.7-zip.\(e)-archive"), e)
        }
        for e in ["cue", "ccd", "mds", "gdi"] {
            XCTAssertFalse(types.contains("org.7-zip.\(e)-archive"), "\(e) needs files the sandbox cannot open")
        }
    }
}
