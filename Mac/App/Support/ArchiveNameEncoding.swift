// ArchiveNameEncoding.swift -- the macOS setting for names in legacy archives (Options > Settings,
// "File names in old archives"). 7zFM has no such control: Windows reads a name without the UTF-8
// mark with the system's OEM code page, and 7z.exe takes -mcp. On a Mac there is no system OEM
// code page, so "Automatic" stands for the one Windows would use for the first preferred language
// (Mac/Core/Platform/MacCodePage.cpp); this picker lets a user read an archive from another
// country (a Chinese zip on a German Mac). Names that are ASCII or valid UTF-8 are not affected.

import Foundation
import SevenZipKit

enum ArchiveNameEncoding {
    /// `Options.ArchiveNameCodePage`: 0 automatic, 65001 UTF-8 only, else a Windows code page.
    static let automatic = 0
    static let utf8Only = 65001

    /// The code pages the picker offers, in the order shown: the DOS (OEM) code pages first, as
    /// Windows uses them for archives, then the Windows (ANSI) ones some zippers wrote.
    static let offered: [Int] = [437, 850, 852, 866, 737, 775, 857, 862, 720, 874,
                                 932, 936, 949, 950, 1258,
                                 1250, 1251, 1252, 1253, 1254, 1255, 1256, 1257]
        .filter { SZSettings.isArchiveNameCodePageSupported(UInt32($0)) }

    /// "Western (DOS Latin 1) – 850", the system's localized name of the encoding.
    static func title(_ codePage: Int) -> String {
        let cf = CFStringConvertWindowsCodepageToEncoding(UInt32(codePage))
        let ns = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
        return "\(String.localizedName(of: ns)) – \(codePage)"
    }

    static var automaticTitle: String {
        "\(MacTerm.automatic.title) (\(title(Int(SZSettings.systemArchiveNameCodePage))))"
    }
}

extension Settings {
    /// What the picker stores; anything the engine cannot decode reads as automatic.
    static var archiveNameCodePage: Int {
        get {
            let value = integer(SZSettingsKeyArchiveNameCodePage, default: ArchiveNameEncoding.automatic)
            return value == ArchiveNameEncoding.utf8Only || ArchiveNameEncoding.offered.contains(value)
                ? value : ArchiveNameEncoding.automatic
        }
        set {
            setOptionalInteger(newValue == ArchiveNameEncoding.automatic ? nil : newValue,
                               SZSettingsKeyArchiveNameCodePage)
        }
    }
}
