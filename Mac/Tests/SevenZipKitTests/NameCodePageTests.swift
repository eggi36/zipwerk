// NameCodePageTests.swift -- names in legacy archives (no UTF-8 flag) are read with an OEM code
// page, as on Windows: the one of the first preferred language, or the one set in
// "Options.ArchiveNameCodePage". ASCII and valid UTF-8 names stay UTF-8. The engine hook is
// `g_Apple_MultiByteToUnicode` in CPP/Common/StringConvert.cpp, implemented in
// Mac/Core/Platform/MacCodePage.cpp (Mac/docs/upstream-patches.md).

import XCTest
import SevenZipKit

final class NameCodePageTests: XCTestCase {

    private let fm = FileManager.default
    private let suite = "io.github.eggi36.zipwerk.tests.namecodepage"

    override func setUp() {
        super.setUp()
        setenv(SZSettingsSuiteEnvironmentVariable, suite, 1)
        SZSettings.removeKey(SZSettingsKeyArchiveNameCodePage)
    }

    override func tearDown() {
        SZSettings.removeKey(SZSettingsKeyArchiveNameCodePage)
        CFPreferencesAppSynchronize(suite as CFString)
        unsetenv(SZSettingsSuiteEnvironmentVariable)
        super.tearDown()
    }

    private func tempDir(_ name: String) throws -> String {
        let path = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("sz-cp-\(name)-\(UUID().uuidString)")
        try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return path
    }

    /// A stored zip whose entry names are the given raw bytes, without the UTF-8 flag (bit 11),
    /// "made by" MS-DOS -- what an old Windows or DOS zipper writes.
    private func legacyZip(_ names: [[UInt8]], at path: String) throws {
        var out = Data(), central = Data()
        func le16(_ v: Int, _ d: inout Data) { d.append(UInt8(v & 0xff)); d.append(UInt8((v >> 8) & 0xff)) }
        func le32(_ v: UInt32, _ d: inout Data) { for i in 0..<4 { d.append(UInt8((v >> (8 * UInt32(i))) & 0xff)) } }
        let body = Data("hello\n".utf8)
        // CRC-32 of "hello\n".
        let crc: UInt32 = 0x363A3020
        for name in names {
            let offset = UInt32(out.count)
            le32(0x04034b50, &out); le16(20, &out); le16(0, &out); le16(0, &out)
            le16(0, &out); le16(0, &out); le32(crc, &out)
            le32(UInt32(body.count), &out); le32(UInt32(body.count), &out)
            le16(name.count, &out); le16(0, &out); out.append(contentsOf: name); out.append(body)

            le32(0x02014b50, &central); le16(20, &central); le16(20, &central); le16(0, &central)
            le16(0, &central); le16(0, &central); le16(0, &central); le32(crc, &central)
            le32(UInt32(body.count), &central); le32(UInt32(body.count), &central)
            le16(name.count, &central); le16(0, &central); le16(0, &central); le16(0, &central)
            le16(0, &central); le32(0, &central); le32(offset, &central); central.append(contentsOf: name)
        }
        var end = Data()
        le32(0x06054b50, &end); le16(0, &end); le16(0, &end); le16(names.count, &end); le16(names.count, &end)
        le32(UInt32(central.count), &end); le32(UInt32(out.count), &end); le16(0, &end)
        try (out + central + end).write(to: URL(fileURLWithPath: path))
    }

    private func bytes(_ s: String, _ encoding: CFStringEncodings) -> [UInt8] {
        let enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
        return Array(s.data(using: enc)!)
    }

    private func extractedNames(_ names: [[UInt8]]) throws -> [String] {
        let dir = try tempDir("x")
        let archive = (dir as NSString).appendingPathComponent("legacy.zip")
        try legacyZip(names, at: archive)
        let out = (dir as NSString).appendingPathComponent("out")
        let options = SZExtractOptions()
        options.outputDirectory = out
        options.outDirMode = .direct
        options.overwriteMode = .overwrite
        options.pathMode = .fullPaths
        var failure: Error?
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            do { _ = try SZArchiveExtractor.extractArchives(at: [archive], options: options, progress: nil) }
            catch { failure = error }
            done.signal()
        }
        XCTAssertEqual(done.wait(timeout: .now() + 60), .success)
        if let failure { throw failure }
        return try fm.contentsOfDirectory(atPath: out)
            .map { $0.precomposedStringWithCanonicalMapping }.sorted()
    }

    private func select(_ codePage: Int) {
        SZSettings.setInteger(codePage, forKey: SZSettingsKeyArchiveNameCodePage)
    }

    func testDOSLatinNamesAreReadWithCodePage850() throws {
        select(850)
        let names = try extractedNames([bytes("Bücher.txt", .dosLatin1), bytes("Größe Übersicht.txt", .dosLatin1)])
        XCTAssertEqual(names, ["Bücher.txt", "Größe Übersicht.txt"])
    }

    func testGBKNamesAreReadWithCodePage936() throws {
        select(936)
        let names = try extractedNames([bytes("许可证.txt", .dosChineseSimplif), bytes("说明.txt", .dosChineseSimplif)])
        XCTAssertEqual(names, ["许可证.txt", "说明.txt"].sorted())
    }

    func testShiftJISNamesAreReadWithCodePage932() throws {
        select(932)
        // ソ is 0x83 0x5C: the trail byte is a backslash, which must not split the name.
        let names = try extractedNames([bytes("テスト.txt", .dosJapanese), bytes("ソフト.txt", .dosJapanese)])
        XCTAssertEqual(names, ["ソフト.txt", "テスト.txt"])
    }

    func testValidUTF8WithoutTheFlagStaysUTF8() throws {
        select(850)
        let names = try extractedNames([Array("Bücher.txt".utf8), Array("plain.txt".utf8)])
        XCTAssertEqual(names, ["Bücher.txt", "plain.txt"])
    }

    func testUTF8OnlyKeepsThePOSIXBehaviour() throws {
        select(65001)
        let names = try extractedNames([bytes("Bücher.txt", .dosLatin1)])
        XCTAssertEqual(names.count, 1)
        XCTAssertNotEqual(names.first, "Bücher.txt")
    }

    func testAutomaticUsesTheSystemLanguagesCodePage() throws {
        let cp = SZSettings.systemArchiveNameCodePage
        XCTAssertTrue(SZSettings.isArchiveNameCodePageSupported(cp))
        let encoding = CFStringConvertWindowsCodepageToEncoding(cp)
        let nsEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
        // A name that is not valid UTF-8 in that code page.
        let sample = cp == 932 ? "テスト.txt" : cp == 936 || cp == 950 ? "說明.txt" : "Bücher.txt"
        guard let data = sample.data(using: nsEncoding), String(data: data, encoding: .utf8) == nil else {
            throw XCTSkip("no non-UTF-8 sample for code page \(cp)")
        }
        let names = try extractedNames([Array(data)])
        XCTAssertEqual(names, [sample])
    }

    func testLanguageMapping() {
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "en-US"), 437)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "de-DE"), 850)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "ru"), 866)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "pl-PL"), 852)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "zh-Hans-CN"), 936)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "zh-Hant-TW"), 950)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "zh-HK"), 950)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "ja-JP"), 932)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "ko"), 949)
        XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: "xx"), 437)
        for cp: UInt32 in [437, 737, 775, 850, 852, 857, 862, 866, 874, 932, 936, 949, 950, 1258] {
            XCTAssertTrue(SZSettings.isArchiveNameCodePageSupported(cp), "code page \(cp)")
        }
        XCTAssertFalse(SZSettings.isArchiveNameCodePageSupported(0))
        XCTAssertFalse(SZSettings.isArchiveNameCodePageSupported(65001))
    }
}
