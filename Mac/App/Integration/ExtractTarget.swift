// ExtractTarget.swift -- the output folder of an extract command, as the engine takes it.
//
// On Windows a "*" cannot be part of a file name, so the engine replaces every "*" of the output
// path with the archive's name (NExtractOutDirMode::k_ReplaceAsterisk, Extract.cpp). On macOS a
// folder or an archive can have a "*" in its name: "Extract Here" in "/A*B/" wrote to "/AfooB/".
// So it is decided here which "*" are names and which one stands for the archive.
//
// Foundation only: the app, the extensions (URLCommandPolicy) and the unit tests share it.

import Foundation

struct ExtractTarget: Equatable {

    /// NExtractOutDirMode, with the raw values of `SZExtractOutDirMode` and `-spo{d,c,r}`.
    enum Mode: Int {
        case direct = 0, addArchiveName, replaceAsterisk
    }

    var directory: String
    var mode: Mode

    /// Where the extraction into `path` goes. A "*" is a name when it is in the archives' own
    /// folder, in a folder that exists, or in the sub-folder named after the only archive; a
    /// component that is just "*" outside the archives' folder always stands for the archive.
    /// nil: both kinds are mixed in a way the engine has no mode for.
    /// By code point, as the engine does: a "*" with a combining mark after it is one `Character`.
    static func resolve(_ path: String, archives: [String],
                        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> ExtractTarget? {
        let path = path.isEmpty || path.hasSuffix("/") ? path : path + "/"
        guard path.unicodeScalars.contains("*") else { return ExtractTarget(directory: path, mode: .direct) }

        var known = ""
        if let first = archives.first {
            let folder = (first as NSString).deletingLastPathComponent
            let prefix = folder.hasSuffix("/") ? folder : folder + "/"
            if path.unicodeScalars.starts(with: prefix.unicodeScalars) { known = prefix }
        }
        let ownFolder = archives.count == 1
            ? ArchiveNaming.subfolderNameForExtract((archives[0] as NSString).lastPathComponent) : nil

        let components = path.unicodeScalars.dropFirst(known.unicodeScalars.count)
            .split(separator: "/", omittingEmptySubsequences: false)
            .dropLast().map(String.init)                       // the empty one after the last "/"
        var walked = known
        var nameHasAsterisk = known.unicodeScalars.contains("*")
        var patterns: [Int] = []
        for (index, component) in components.enumerated() {
            walked += component
            if component.unicodeScalars.contains("*") {
                if component == ownFolder || (component != "*" && exists(walked)) {
                    nameHasAsterisk = true
                } else {
                    patterns.append(index)
                }
            }
            walked += "/"
        }
        if patterns.isEmpty { return ExtractTarget(directory: path, mode: .direct) }
        if !nameHasAsterisk { return ExtractTarget(directory: path, mode: .replaceAsterisk) }
        guard patterns == [components.count - 1], components.last == "*" else { return nil }
        return ExtractTarget(directory: String(path.dropLast(2)), mode: .addArchiveName)
    }
}
