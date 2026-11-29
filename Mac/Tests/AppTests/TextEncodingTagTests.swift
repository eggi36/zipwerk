// TextEncodingTagTests.swift -- the `com.apple.TextEncoding` tag on temp copies of text files
// (TextEncodingTag.swift): Quick Look showed a GBK text from an archive as Mac OS Roman.

import Foundation
import XCTest
@testable import SevenZipAppHost

final class TextEncodingTagTests: XCTestCase {

    private func encoded(_ text: String, _ encoding: CFStringEncoding) -> Data {
        let ns = CFStringConvertEncodingToNSStringEncoding(encoding)
        return text.data(using: String.Encoding(rawValue: ns))!
    }

    func testGuessesTheEncodingsOfWindowsArchives() {
        let cases: [(String, CFStringEncoding, String)] = [
            ("版权所有 2001 JoWooD Productions Software AG, Inc.\n警告：\n",
             CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue), "gb18030;1586"),
            ("Größe Übung äöü ß Straße\n", CFStringEncoding(CFStringBuiltInEncodings.windowsLatin1.rawValue),
             "windows-1252;1280"),
            ("Größe Übung äöü ß Straße\n", CFStringBuiltInEncodings.UTF8.rawValue, "utf-8;134217984"),
            ("日本語のテキストです。警告\n", CFStringEncoding(CFStringEncodings.dosJapanese.rawValue), "cp932;1056"),
            ("Привет мир, это текст\n", CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue),
             "windows-1251;1282"),
        ]
        for (text, encoding, expected) in cases {
            XCTAssertEqual(TextEncodingTag.value(for: encoded(text, encoding)), expected, text)
        }
    }

    func testLeavesAloneWhatQuickLookReadsCorrectly() {
        XCTAssertNil(TextEncodingTag.value(for: Data()))
        XCTAssertNil(TextEncodingTag.value(for: Data("plain ascii\n".utf8)))
        XCTAssertNil(TextEncodingTag.value(for: Data([0xEF, 0xBB, 0xBF]) + Data("Größe\n".utf8)))
        XCTAssertNil(TextEncodingTag.value(for: Data([0xFF, 0xFE, 0x41, 0x00])))
        XCTAssertNil(TextEncodingTag.value(for: Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0xC3, 0xA4])))
    }

    func testATruncatedSampleIsCutAtTheLastLine() {
        var data = Data(String(repeating: "Größe äöü\n", count: 10).utf8)
        data.append(Data("ä".utf8).prefix(1))          // half a character at the sample's end
        XCTAssertEqual(TextEncodingTag.value(for: data, truncated: true), "utf-8;134217984")
    }

    func testOnlyTextTypesAreRead() {
        XCTAssertTrue(TextEncodingTag.mayBeText("License.txt"))
        XCTAssertTrue(TextEncodingTag.mayBeText("README"))
        XCTAssertTrue(TextEncodingTag.mayBeText("game.nfo-unknown-ext"))
        XCTAssertFalse(TextEncodingTag.mayBeText("photo.jpg"))
        XCTAssertFalse(TextEncodingTag.mayBeText("manual.pdf"))
    }

    func testTagsTheFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("License.txt")
        try encoded("版权所有 警告：\n", CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)).write(to: file)

        TextEncodingTag.tag(fileAt: file.path)

        var buffer = [CChar](repeating: 0, count: 64)
        let length = getxattr(file.path, TextEncodingTag.attributeName, &buffer, buffer.count, 0, 0)
        XCTAssertGreaterThan(length, 0)
        XCTAssertEqual(String(decoding: buffer.prefix(max(length, 0)).map { UInt8(bitPattern: $0) },
                              as: UTF8.self), "gb18030;1586")
    }
}
