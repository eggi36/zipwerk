// RecentArchives.swift -- File > Open Recent (macOS addition; 7zFM has no list of opened archives,
// only the folder history of the address bar, FM.FolderHistory, 01 §3.10).
//
// The outermost archive file a panel enters is noted (`PanelViewController.apply`), newest first,
// at most `limit`, in FM.RecentArchives, by its canonical path (`realpath`: symlinks such as /tmp ->
// /private/tmp resolved, the name in the case the volume stores it), so one file is listed once.
// Archives that no longer exist are dropped whenever one is noted, so they never take one of the
// `limit` places. The submenu lists those that still exist and opens one the
// way a Finder double-click does (`CommandExecutor.openInFileManager`: a window of its own). The
// same files go to macOS's recent documents, so the Dock menu and Apple menu > Recent Items list
// them too -- not from a test instance, which must not touch the user's lists.

import AppKit
import SevenZipKit

enum RecentArchives {
    static let key = "FM.RecentArchives"
    static let limit = 10

    static var paths: [String] { Settings.stringArray(key) }

    /// Puts `path` at the top (moving it if it is already listed) and drops entries that no
    /// longer exist, so the list holds up to `limit` existing archives.
    static func note(_ path: String) {
        guard path.hasPrefix("/"), !isTemporary(path) else { return }
        let path = canonicalPath(path)
        let list = unique([path] + paths.filter { FileManager.default.fileExists(atPath: $0) })
        Settings.setStringArray(Array(list.prefix(limit)), key)
        if !SZSettings.usesOverrideSuite {
            NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path))
        }
    }

    /// `realpath(3)`: symlinks resolved (`/tmp/x.zip` is `/private/tmp/x.zip`) and, on a
    /// case-insensitive volume, every component in the case stored on disk, so `/A/X.ZIP` and
    /// `/a/x.zip` are one entry. A path that cannot be resolved is only standardised.
    static func canonicalPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return (path as NSString).standardizingPath }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The paths in order, each canonical file once (earlier versions stored the paths as given).
    private static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.map(canonicalPath).filter { seen.insert($0).inserted }
    }

    /// A copy Zipwerk made itself (a nested archive opened outside, a drag-out): not a file the
    /// user opened.
    static func isTemporary(_ path: String) -> Bool {
        let resolved = (path as NSString).resolvingSymlinksInPath
        return [SZSettings.temporaryDirectory, NSTemporaryDirectory()].contains { dir in
            let base = (dir as NSString).resolvingSymlinksInPath
            return !base.isEmpty && (resolved + "/").hasPrefix(base.hasSuffix("/") ? base : base + "/")
        }
    }

    static func clear() {
        Settings.removeKey(key)
        if !SZSettings.usesOverrideSuite { NSDocumentController.shared.clearRecentDocuments(nil) }
    }

    /// The listed archives that still exist, each once.
    static var existing: [String] {
        Array(unique(paths.filter { FileManager.default.fileExists(atPath: $0) }).prefix(limit))
    }

    /// Menu titles: the file name, and the folder after it when two listed files share a name
    /// ("data.zip — Downloads"), as Finder's Open Recent does.
    static func titles(for paths: [String]) -> [String] {
        let names = paths.map { FileManager.default.displayName(atPath: $0) }
        return paths.indices.map { i in
            let clash = names.indices.contains { $0 != i && names[$0] == names[i] }
            guard clash else { return names[i] }
            let folder = FileManager.default.displayName(atPath: (paths[i] as NSString).deletingLastPathComponent)
            return "\(names[i]) — \(folder)"
        }
    }
}

/// File > Open Recent: rebuilt each time it opens.
final class RecentArchivesMenuDelegate: NSObject, NSMenuDelegate {
    static let shared = RecentArchivesMenuDelegate()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let list = RecentArchives.existing
        for (path, title) in zip(list, RecentArchives.titles(for: list)) {
            let item = NSMenuItem(title: title, action: #selector(AppDelegate.fileOpenRecent(_:)), keyEquivalent: "")
            item.representedObject = path
            item.toolTip = path
            let icon = NSWorkspace.shared.icon(forFile: path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        if !list.isEmpty { menu.addItem(.separator()) }
        // Enabled by AppDelegate.validateMenuItem (the menu auto-enables its items).
        menu.addItem(NSMenuItem(title: MacTerm.clearMenu.title, action: #selector(AppDelegate.fileClearRecent(_:)),
                                keyEquivalent: ""))
    }
}

extension AppDelegate {
    @objc func fileOpenRecent(_ sender: Any?) {
        guard let path = (sender as? NSMenuItem)?.representedObject as? String else { return }
        CommandExecutor.openInFileManager(paths: [path], formatHint: nil)
    }

    @objc func fileClearRecent(_ sender: Any?) {
        RecentArchives.clear()
    }
}
