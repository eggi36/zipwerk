// PromisedFile.swift -- the last step of a drag out of an archive: the item extracted into a folder
// of its own goes to the URL the receiver of the file promise asked for ("Always use the supplied
// URL", NSFilePromiseProvider.h). Foundation only: also compiled into the unit tests.

import Foundation

enum PromisedFile {

    /// Moves what was extracted into `directory` to `url`. `prefix` is the item's path below the
    /// folder it was dragged from (flat view, `PanelRow.prefix`); the engine may have corrected its
    /// names, so the levels are walked, not looked up. Fails when nothing was extracted, or when
    /// `url` exists: nobody was asked about replacing it.
    static func deliver(from directory: String, prefix: String, to url: URL) throws {
        let manager = FileManager.default
        var path = directory
        for _ in 0...prefix.split(separator: "/").count {
            let names = try manager.contentsOfDirectory(atPath: path)
            guard names.count == 1 else {
                throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
            }
            path = (path as NSString).appendingPathComponent(names[0])
        }
        // moveItem never replaces: it fails when the name is taken.
        try manager.moveItem(atPath: path, toPath: url.path)
    }

    /// A folder on the volume of `url`, so the move is a rename. The caller removes it.
    static func stagingDirectory(for url: URL) throws -> URL {
        try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: url.deletingLastPathComponent(), create: true)
    }
}
