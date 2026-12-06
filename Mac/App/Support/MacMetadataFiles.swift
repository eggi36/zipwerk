// MacMetadataFiles.swift -- when Options > Settings' "Leave out Mac files when compressing /
// extracting" apply (macOS addition, no 7zFM counterpart). The names are Archive Utility's
// `__MACOSX` folder, AppleDouble `._*` companions and Finder's `.DS_Store`
// (`CompressMacMetadata.excludedNames`, Mac/Core/Platform/MacMetadataFiles.cpp).
//
// Compressing: the setting is off by default and applies to every way of adding files from disk
// -- Add to Archive without the dialog, the Finder menu, Quick Actions, Services, and adding to
// an archive open in a panel (File > Add, a drop from Finder, F5 from the other panel). It
// leaves out only what is inside the items added: an item the user picked itself (a dropped
// `._notes`, `__MACOSX`) is always added, whole, and so is a pick inside `__MACOSX`
// (CompressMacMetadata, MacMetadataFiles.cpp).
//
// Extracting: the setting is on by default, so it only leaves out what the user did not ask
// for. It applies when an archive is extracted and when items are copied or dragged out of an
// archive folder, except when
//  - the user picked only Mac files: the selected items are all such names (copying `__MACOSX`
//    or `._x` out of the list on purpose), or an archive's own name without its extension is one
//    (`._x.gz` holds `._x`, and nothing else);
//  - the panel shows a folder inside `__MACOSX` (the user is looking at those files);
//  - items move or travel from one archive into another: whatever is not copied would be lost
//    with the source.

import Foundation

enum MacMetadataFiles {

    /// One name: `__MACOSX`, `.DS_Store` or `._<anything>` (as the censor matches them).
    static func isMacFileName(_ name: String) -> Bool {
        name == "__MACOSX" || name == ".DS_Store" || name.hasPrefix("._")
    }

    /// Whether to leave the Mac files out when copying or extracting the items `names` out of the
    /// archive folder whose in-archive path is `folderPath` ("" at the root, "sub/" below).
    static func leaveOutWhenExtracting(itemNames names: [String], folderPath: String) -> Bool {
        guard Settings.extractExcludeMacMetadata else { return false }
        if folderPath.split(separator: "/").contains(where: { isMacFileName(String($0)) }) { return false }
        return !(!names.isEmpty && names.allSatisfy(isMacFileName))
    }

    /// Whether to leave the Mac files out when extracting the archives at `paths` (7zG `x` / `e`,
    /// the Extract commands). A single-stream archive (`._x.gz`) names its only item after itself.
    static func leaveOutWhenExtracting(archivePaths paths: [String]) -> Bool {
        guard Settings.extractExcludeMacMetadata else { return false }
        return !paths.contains { path in
            let name = (path as NSString).lastPathComponent
            return isMacFileName(name) || isMacFileName((name as NSString).deletingPathExtension)
        }
    }

    /// Whether to leave the Mac files out when adding files from disk to an archive.
    static var leaveOutWhenCompressing: Bool { Settings.compressExcludeMacResourceForks }
}
