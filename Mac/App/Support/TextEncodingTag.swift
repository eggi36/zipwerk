// TextEncodingTag.swift -- a macOS addition with no 7zFM counterpart: a text file extracted to a
// `7zO` temp folder (Quick Look on Space, View F3, Edit F4, Open Outside) gets the
// `com.apple.TextEncoding` attribute when its encoding is not plain ASCII. Quick Look and TextEdit
// read a text file without that attribute as UTF-8 or, failing that, as Mac OS Roman, so a GBK,
// Shift-JIS or Windows-1252 file from a Windows archive showed as mojibake. Both honour the
// attribute, and TextEdit saves an edited copy back in the same encoding.
//
// Only the temp copies are tagged; files on disk are never changed.

import Foundation
import UniformTypeIdentifiers

enum TextEncodingTag {

    static let attributeName = "com.apple.TextEncoding"

    /// The most bytes read to guess the encoding.
    static let sampleSize = 1 << 20

    /// The attribute value for `data` ("gb18030;1586": IANA name and CFStringEncoding), or nil
    /// when nothing needs a tag: empty, binary (a NUL byte), plain ASCII, a byte-order mark
    /// (which Quick Look reads by itself), or no encoding fits. `truncated` says `data` is only
    /// the start of the file; it is then cut at the last line feed so that a multibyte character
    /// split by the sample does not spoil the guess.
    static func value(for data: Data, truncated: Bool = false) -> String? {
        var sample = data
        if truncated, let lastLineFeed = sample.lastIndex(of: 0x0A) {
            sample = sample.prefix(through: lastLineFeed)
        }
        guard !sample.isEmpty, !sample.contains(0) else { return nil }
        if sample.allSatisfy({ $0 < 0x80 }) { return nil }
        let boms: [[UInt8]] = [[0xEF, 0xBB, 0xBF], [0xFE, 0xFF], [0xFF, 0xFE]]
        if boms.contains(where: { sample.starts(with: $0) }) { return nil }

        var converted: NSString?
        var lossy = ObjCBool(false)
        let encoding = NSString.stringEncoding(for: sample, encodingOptions: [.allowLossyKey: false],
                                               convertedString: &converted, usedLossyConversion: &lossy)
        guard encoding != 0, converted != nil, !lossy.boolValue else { return nil }
        let cfEncoding = CFStringConvertNSStringEncodingToEncoding(encoding)
        guard cfEncoding != kCFStringEncodingInvalidId,
              let name = CFStringConvertEncodingToIANACharSetName(cfEncoding) as String? else { return nil }
        return "\(name);\(cfEncoding)"
    }

    /// Whether a file named `name` may be text: a known type that is not text (an image, a PDF,
    /// an archive) is skipped without reading it.
    static func mayBeText(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext), !type.isDynamic else { return true }
        return type.conforms(to: .text)
    }

    /// Tags the temp copy at `path` when it is text in an encoding Quick Look would not guess.
    static func tag(fileAt path: String) {
        guard mayBeText(path), let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: sampleSize + 1) else { return }
        let truncated = data.count > sampleSize
        guard let value = value(for: truncated ? data.prefix(sampleSize) : data, truncated: truncated)
        else { return }
        _ = value.withCString { bytes in
            setxattr(path, attributeName, bytes, strlen(bytes), 0, 0)
        }
    }
}
