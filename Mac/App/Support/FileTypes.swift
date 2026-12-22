// FileTypes.swift -- the single source of truth for the file types 7-Zip associates itself with.
//
// Windows takes this list from string resource 100 of 7z.dll
// (CPP/7zip/Bundles/Format7zF/resource.rc:36-39, parsed by CCodecIcons::LoadIcons as "ext:index"
// pairs and turned into the Options > System rows by CExtDatabase::Read) -- see
// 03-shell-integration-inventory.md section 3.1. The pairs below are that resource string,
// verbatim and in the same order, with the icon index naming CPP/7zip/Archive/Icons/*.ico
// (resource.rc:6-32).
//
// NOTE: 03 section 3.1 and PROGRESS section 7.2 say "39 extensions"; the 26.03 resource string
// actually holds 40 (the prose miscounts its own table). All 40 are listed here, then the 14
// disc-image extensions of the formats this port adds (Iso7z's list).
//
// Plain data on purpose: no AppKit, no engine calls. The `finder` scope generates the
// CFBundleDocumentTypes / UTImportedTypeDeclarations entries from `FileTypes.all`; the Options >
// System page renders one row per entry. Shape documented in ai/api/options.md.

import Foundation
import UniformTypeIdentifiers

/// One associable file type (one row of the Options > System list, one document type).
struct SevenZipFileType: Equatable {

    /// Lowercase extension without a dot, as the resource lists it ("7z", "tbz2", "001").
    let ext: String

    /// Windows icon resource index inside 7z.dll (0-26); also the `DefaultIcon` index written by
    /// NRegistryAssoc::AddShellExtensionInfo.
    let iconIndex: Int

    /// Name of the archive handler that owns the extension (SZCodecs format name, lowercase as
    /// the engine reports it). `SZCodecs.format(forExtension:)` stays authoritative at runtime;
    /// this field lets the extension and the Info.plist generator work without loading codecs.
    let format: String

    /// `<EXT> Archive` -- the ProgID title Windows writes (SystemPage.cpp:304-305).
    var localizedDescription: String { ext.uppercased() + " Archive" }

    /// `7-Zip.<ext>` -- the Windows ProgID; kept as the imported UTI's identifier suffix so the
    /// two platforms stay auditable.
    var progID: String { "7-Zip." + ext }

    /// `CPP/7zip/Archive/Icons/<name>.ico` for `iconIndex`.
    var iconFileName: String { FileTypes.iconNames[iconIndex] ?? "7z" }

    /// The system UTI for the extension when macOS already declares one (public.zip-archive,
    /// com.apple.disk-image, ...), else nil: those need a UTImportedTypeDeclaration.
    var systemUTType: UTType? {
        guard let t = UTType(filenameExtension: ext), t.isDeclared, !t.identifier.hasPrefix("dyn.") else { return nil }
        return t
    }

    /// UTI to pass to `NSWorkspace.setDefaultApplication(at:toOpen:)`: the system type when there
    /// is one, else the type this app imports (`org.7-zip.<ext>-archive`).
    var utType: UTType? { systemUTType ?? UTType(importedTypeIdentifier) }

    /// Identifier this app declares for extensions macOS does not know (03 section 6.1).
    var importedTypeIdentifier: String { "org.7-zip." + ext + "-archive" }
}

/// Who gets a type that Options > System releases: macOS has no "remove default handler" call, so
/// releasing means making another application the default.
enum AssociationRelease {

    /// The application that owned the type before us, else the first other one that opens it. nil
    /// when nobody else does: the type cannot be released then.
    static func newOwner(remembered: URL?, candidates: [URL], isOurs: (URL) -> Bool) -> URL? {
        if let remembered, !isOurs(remembered) { return remembered }
        return candidates.first { !isOurs($0) }
    }
}

/// What Options > System knows about each type (keyed by its UTI): who has it, what the user clicked
/// and what the system has been asked. Several extensions can share a type (gz and gzip), and macOS
/// has one default application per type, so their rows share one state and the last click counts.
/// Requests are answered asynchronously; a type has at most one open.
struct AssociationStates {

    /// Who opens a type, as the system says, and whether that is this app.
    struct Reading {
        var owner: URL?
        var isOurs: Bool
    }

    private struct State {
        var reading: Reading
        /// What the user wants.
        var wantsOurs: Bool
        var request: (number: Int, wantsOurs: Bool)?
        var isSettled: Bool { request == nil && wantsOurs == reading.isOurs }
    }

    private var states: [String: State] = [:]
    private var requestCount = 0

    func isOurs(_ type: String) -> Bool { states[type]?.reading.isOurs ?? false }
    func owner(_ type: String) -> URL? { states[type]?.reading.owner }
    func wantsOurs(_ type: String) -> Bool { states[type]?.wantsOurs ?? false }

    /// The page is loaded: only what the system says counts. Forgets the clicks and the open
    /// requests too, so one that is never answered does not lock its type.
    mutating func load(_ readings: [String: Reading]) {
        states = readings.mapValues { State(reading: $0, wantsOurs: $0.isOurs) }
    }

    mutating func click(_ type: String, wantsOurs: Bool) { states[type]?.wantsOurs = wantsOurs }

    /// The types to ask the system for: clicked, and without an open request.
    var typesToRequest: [String] {
        states.filter { $0.value.request == nil && $0.value.wantsOurs != $0.value.reading.isOurs }.keys.sorted()
    }

    /// Notes the request for `type` and returns its number for `finishRequest`.
    mutating func startRequest(_ type: String) -> Int {
        requestCount += 1
        if let wanted = states[type]?.wantsOurs { states[type]?.request = (requestCount, wanted) }
        return requestCount
    }

    /// The system answered. A click made meanwhile stays, to be applied next; without one the row
    /// shows what the system says now. The answer to a forgotten request changes nothing.
    mutating func finishRequest(_ number: Int, for type: String, reading: Reading) {
        guard let state = states[type], let request = state.request, request.number == number else { return }
        let wanted = state.wantsOurs == request.wantsOurs ? reading.isOurs : state.wantsOurs
        states[type] = State(reading: reading, wantsOurs: wanted)
    }

    /// A new reading of a type; ignored while a request is open or a click is not applied.
    mutating func refresh(_ type: String, reading: Reading) {
        guard states[type]?.isSettled == true else { return }
        states[type] = State(reading: reading, wantsOurs: reading.isOurs)
    }
}

enum FileTypes {

    /// 7z.dll string resource 100, in resource order. Format names from
    /// 03-shell-integration-inventory.md section 3.2 (REGISTER_ARC* tables).
    static let all: [SevenZipFileType] = [
        SevenZipFileType(ext: "7z", iconIndex: 0, format: "7z"),
        SevenZipFileType(ext: "zip", iconIndex: 1, format: "zip"),
        SevenZipFileType(ext: "rar", iconIndex: 3, format: "Rar5"),
        SevenZipFileType(ext: "001", iconIndex: 9, format: "Split"),
        SevenZipFileType(ext: "cab", iconIndex: 7, format: "Cab"),
        SevenZipFileType(ext: "iso", iconIndex: 8, format: "Iso"),
        SevenZipFileType(ext: "xz", iconIndex: 23, format: "xz"),
        SevenZipFileType(ext: "txz", iconIndex: 23, format: "xz"),
        SevenZipFileType(ext: "lzma", iconIndex: 16, format: "lzma"),
        SevenZipFileType(ext: "tar", iconIndex: 13, format: "tar"),
        SevenZipFileType(ext: "cpio", iconIndex: 12, format: "Cpio"),
        SevenZipFileType(ext: "bz2", iconIndex: 2, format: "bzip2"),
        SevenZipFileType(ext: "bzip2", iconIndex: 2, format: "bzip2"),
        SevenZipFileType(ext: "tbz2", iconIndex: 2, format: "bzip2"),
        SevenZipFileType(ext: "tbz", iconIndex: 2, format: "bzip2"),
        SevenZipFileType(ext: "gz", iconIndex: 14, format: "gzip"),
        SevenZipFileType(ext: "gzip", iconIndex: 14, format: "gzip"),
        SevenZipFileType(ext: "tgz", iconIndex: 14, format: "gzip"),
        SevenZipFileType(ext: "tpz", iconIndex: 14, format: "gzip"),
        SevenZipFileType(ext: "zst", iconIndex: 26, format: "zstd"),
        SevenZipFileType(ext: "tzst", iconIndex: 26, format: "zstd"),
        SevenZipFileType(ext: "z", iconIndex: 5, format: "Z"),
        SevenZipFileType(ext: "taz", iconIndex: 5, format: "Z"),
        SevenZipFileType(ext: "lzh", iconIndex: 6, format: "Lzh"),
        SevenZipFileType(ext: "lha", iconIndex: 6, format: "Lzh"),
        SevenZipFileType(ext: "rpm", iconIndex: 10, format: "Rpm"),
        SevenZipFileType(ext: "deb", iconIndex: 11, format: "Ar"),
        SevenZipFileType(ext: "arj", iconIndex: 4, format: "Arj"),
        SevenZipFileType(ext: "vhd", iconIndex: 20, format: "VHD"),
        SevenZipFileType(ext: "vhdx", iconIndex: 20, format: "VHDX"),
        SevenZipFileType(ext: "wim", iconIndex: 15, format: "wim"),
        SevenZipFileType(ext: "swm", iconIndex: 15, format: "wim"),
        SevenZipFileType(ext: "esd", iconIndex: 15, format: "wim"),
        SevenZipFileType(ext: "fat", iconIndex: 21, format: "FAT"),
        SevenZipFileType(ext: "ntfs", iconIndex: 22, format: "NTFS"),
        SevenZipFileType(ext: "dmg", iconIndex: 17, format: "Dmg"),
        SevenZipFileType(ext: "hfs", iconIndex: 18, format: "HFS"),
        SevenZipFileType(ext: "xar", iconIndex: 19, format: "Xar"),
        SevenZipFileType(ext: "squashfs", iconIndex: 24, format: "SquashFS"),
        SevenZipFileType(ext: "apfs", iconIndex: 25, format: "APFS"),
        // Disc images after Iso7z (Mac/Core/Handlers): the descriptor or container extensions,
        // not the generic .bin / .img their data files use. ISO's icon.
        SevenZipFileType(ext: "cue", iconIndex: 8, format: "CUE"),
        SevenZipFileType(ext: "ccd", iconIndex: 8, format: "CCD"),
        SevenZipFileType(ext: "gdi", iconIndex: 8, format: "GDI"),
        SevenZipFileType(ext: "mds", iconIndex: 8, format: "MDS"),
        // The Alcohol 120% data file on its own: a raw image opens by its sync signature (BIN,
        // DiscRaw.cpp), a 2048-byte one as ISO. Open the .mds for the track list.
        SevenZipFileType(ext: "mdf", iconIndex: 8, format: "BIN"),
        SevenZipFileType(ext: "nrg", iconIndex: 8, format: "NRG"),
        SevenZipFileType(ext: "cdi", iconIndex: 8, format: "CDI"),
        SevenZipFileType(ext: "chd", iconIndex: 8, format: "CHD"),
        SevenZipFileType(ext: "cso", iconIndex: 8, format: "CSO"),
        SevenZipFileType(ext: "ciso", iconIndex: 8, format: "CSO"),
        SevenZipFileType(ext: "zso", iconIndex: 8, format: "ZSO"),
        SevenZipFileType(ext: "isz", iconIndex: 8, format: "ISZ"),
        SevenZipFileType(ext: "ecm", iconIndex: 8, format: "ECM"),
        SevenZipFileType(ext: "gcm", iconIndex: 8, format: "GCM"),     // GameCube (DiscRaw.cpp)
    ]

    /// Icon resource index -> `CPP/7zip/Archive/Icons/<name>.ico` (resource.rc:6-32).
    static let iconNames: [Int: String] = [
        0: "7z", 1: "zip", 2: "bz2", 3: "rar", 4: "arj", 5: "z", 6: "lzh", 7: "cab", 8: "iso",
        9: "split", 10: "rpm", 11: "deb", 12: "cpio", 13: "tar", 14: "gz", 15: "wim", 16: "lzma",
        17: "dmg", 18: "hfs", 19: "xar", 20: "vhd", 21: "fat", 22: "ntfs", 23: "xz",
        24: "squashfs", 25: "apfs", 26: "zst",
    ]

    static func type(forExtension ext: String) -> SevenZipFileType? {
        let lower = ext.lowercased()
        return all.first { $0.ext == lower }
    }

    /// Extensions in resource order.
    static var extensions: [String] { all.map(\.ext) }
}
