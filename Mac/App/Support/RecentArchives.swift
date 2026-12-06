// RecentArchives.swift -- File > Open Recent (macOS addition; 7zFM has no list of opened archives,
// only the folder history of the address bar, FM.FolderHistory, 01 §3.10).
//
// The outermost archive file a panel enters is noted (`PanelViewController.apply`), newest first,
// in FM.RecentArchives, by its canonical path (`realpath`: symlinks such as /tmp -> /private/tmp
// resolved, the name in the case the volume stores it), so one file is listed once. Only the path
// being noted is resolved -- it was just opened, so its volume answers.
//
// Up to `storedLimit` entries are kept, and the submenu shows the first `limit` of them that are
// available. Nothing is deleted because it is missing: an archive on an ejected disk or an
// unmounted share comes back with its volume. Listing never touches a volume that may hang: an
// entry is looked for only on a mounted local volume (`getfsstat` with MNT_NOWAIT reads the
// kernel's mount table and asks no file system); on a mounted network volume it is shown without a
// look; under /Volumes/<name> with nothing mounted there it is hidden.
//
// An entry opens the way a Finder double-click does (`CommandExecutor.openInFileManager`: a window
// of its own). The same files go to macOS's recent documents, so the Dock menu and Apple menu >
// Recent Items list them too -- not from a test instance, which must not touch the user's lists.

import AppKit
import SevenZipKit
import UniformTypeIdentifiers

enum RecentArchives {
    static let key = "FM.RecentArchives"
    static let limit = 10
    /// Entries kept, shown or not: room for the archives of volumes that are offline right now.
    static let storedLimit = 50

    static var paths: [String] { Settings.stringArray(key) }

    /// Puts `path` at the top (moving it if it is already listed). Missing entries stay stored;
    /// only the oldest beyond `storedLimit` are dropped.
    static func note(_ path: String) {
        guard path.hasPrefix("/"), !isTemporary(path) else { return }
        let path = canonicalPath(path)
        let list = unique([path] + paths)
        Settings.setStringArray(Array(list.prefix(storedLimit)), key)
        if !SZSettings.usesOverrideSuite {
            NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path))
        }
    }

    /// `realpath(3)`: symlinks resolved (`/tmp/x.zip` is `/private/tmp/x.zip`) and, on a
    /// case-insensitive volume, every component in the case stored on disk, so `/A/X.ZIP` and
    /// `/a/x.zip` are one entry. A path that cannot be resolved is only standardised. Asks the
    /// file system: only for the path that was just opened.
    static func canonicalPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return (path as NSString).standardizingPath }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The paths in order, each once (standardised as text, without asking the file system).
    private static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.map { ($0 as NSString).standardizingPath }.filter { seen.insert($0).inserted }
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

    /// The first `limit` stored archives that are available (see the header), each once.
    static var existing: [String] { available(in: MountTable.current()) }

    static func available(in mounts: MountTable) -> [String] {
        Array(unique(paths).filter { path in
            switch mounts.volume(of: path) {
            case .notMounted: return false
            case .local: return FileManager.default.fileExists(atPath: path)
            case .network: return true            // shown without a look: the share may hang
            }
        }.prefix(limit))
    }

    /// Menu titles: the file name, and the folder after it when two listed files share a name
    /// ("data.zip — Downloads"), as Finder's Open Recent does. Taken from the paths, without
    /// asking the file system.
    static func titles(for paths: [String]) -> [String] {
        let names = paths.map { ($0 as NSString).lastPathComponent }
        return paths.indices.map { i in
            let clash = names.indices.contains { $0 != i && names[$0] == names[i] }
            guard clash else { return names[i] }
            let folder = ((paths[i] as NSString).deletingLastPathComponent as NSString).lastPathComponent
            return "\(names[i]) — \(folder)"
        }
    }

    /// The icon of the archive's type, not of the file (which would be read).
    static func icon(for path: String) -> NSImage {
        let type = UTType(filenameExtension: (path as NSString).pathExtension) ?? .data
        let icon = NSWorkspace.shared.icon(for: type)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}

/// The kernel's mount table (`getfsstat(MNT_NOWAIT)`: no file system is asked).
struct MountTable {
    enum Volume { case local, network, notMounted }

    let mounts: [(path: String, isLocal: Bool)]

    static func current() -> MountTable {
        // getmntinfo_r_np: getfsstat into a buffer of its own, which the caller frees.
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        guard count > 0, let list else { return MountTable(mounts: [("/", true)]) }
        defer { free(list) }
        let mounts = UnsafeBufferPointer(start: list, count: Int(count)).map { fs -> (path: String, isLocal: Bool) in
            var name = fs.f_mntonname
            let path = withUnsafeBytes(of: &name) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            return (path, fs.f_flags & UInt32(MNT_LOCAL) != 0)
        }
        return MountTable(mounts: mounts)
    }

    /// The volume holding `path`: the mount with the longest matching prefix. A path under
    /// /Volumes/<name> with no volume mounted at /Volumes/<name> is `.notMounted` (it would
    /// otherwise belong to the root volume, where it simply does not exist).
    func volume(of path: String) -> Volume {
        var best: (path: String, isLocal: Bool)?
        for mount in mounts {
            let prefix = mount.path.hasSuffix("/") ? mount.path : mount.path + "/"
            guard path == mount.path || path.hasPrefix(prefix) else { continue }
            if best == nil || mount.path.count > best!.path.count { best = mount }
        }
        guard let best else { return .notMounted }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Volumes", best.path.count < "/Volumes/\(parts[1])".count {
            return .notMounted
        }
        return best.isLocal ? .local : .network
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
            item.image = RecentArchives.icon(for: path)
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
