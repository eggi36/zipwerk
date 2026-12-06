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
// entry is looked for only on a mounted local volume of a type macOS itself provides (`getfsstat`
// with MNT_NOWAIT reads the kernel's mount table and asks no file system); on a network volume, an
// automount point (autofs: /net, /home) or a volume of another type (FUSE) it is shown without a
// look; under /Volumes/<name> with nothing mounted there it is hidden. A /Volumes/<name> that is a
// symlink on the root volume (/Volumes/Macintosh HD -> /) stands for its target: `lstat` and
// `readlink` of that one entry of /Volumes, which is on the root volume.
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

    /// The paths in order, each once (normalised as text, without asking the file system).
    private static func unique(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.map(MountTable.normalized).filter { seen.insert($0).inserted }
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

    /// Each entry by the path its volume is found at (an old entry stored through a /Volumes
    /// symlink is shown, and listed once, by its target).
    static func available(in mounts: MountTable) -> [String] {
        var seen = Set<String>()
        var shown: [String] = []
        for stored in paths {
            let (path, volume) = mounts.locate(MountTable.normalized(stored))
            guard seen.insert(path).inserted else { continue }
            switch volume {
            case .notMounted: continue
            case .local: if !FileManager.default.fileExists(atPath: path) { continue }
            case .network: break                    // shown without a look: the volume may hang
            }
            shown.append(path)
            if shown.count == limit { break }
        }
        return shown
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

    /// A mount point, its file-system type (`f_fstypename`) and MNT_LOCAL.
    let mounts: [(path: String, type: String, isLocal: Bool)]
    /// The target of a symlink, nil for anything else (`lstat` + `readlink`).
    var symlinkTarget: (String) -> String? = MountTable.readSymlink

    /// The local file systems macOS itself provides, where a look does not hang. Every other
    /// type -- autofs (an automount point that mounts on first look), FUSE (macfuse, osxfuse,
    /// fuse-t: a user process that may not answer, even when it says `local`) -- counts as
    /// network: shown without a look.
    /// Not `lifs`: the type of user-space (UserFS / FSKit) volumes, which a module outside the
    /// kernel answers for. The names are what each file system reports, so a third-party module
    /// that reports one of these names is trusted like Apple's.
    static let lookableTypes: Set<String> = ["apfs", "hfs", "msdos", "exfat", "ntfs", "udf", "cd9660", "devfs"]

    init(mounts: [(path: String, type: String, isLocal: Bool)],
         symlinkTarget: @escaping (String) -> String? = MountTable.readSymlink) {
        // /System/Volumes/Data/home is /home too (the root volume's firmlinks): an automount
        // point there also covers the path the user sees.
        let data = "/System/Volumes/Data/"
        let aliases = mounts.filter { $0.path.hasPrefix(data) }
            .map { (path: "/" + String($0.path.dropFirst(data.count)), type: $0.type, isLocal: $0.isLocal) }
        self.mounts = mounts + aliases.filter { alias in !mounts.contains { $0.path == alias.path } }
        self.symlinkTarget = symlinkTarget
    }

    static func current() -> MountTable {
        // getmntinfo_r_np: getfsstat into a buffer of its own, which the caller frees.
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        guard count > 0, let list else { return MountTable(mounts: [("/", "apfs", true)]) }
        defer { free(list) }
        let mounts = UnsafeBufferPointer(start: list, count: Int(count)).map { fs -> (path: String, type: String, isLocal: Bool) in
            var name = fs.f_mntonname
            let path = withUnsafeBytes(of: &name) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            var typeName = fs.f_fstypename
            let type = withUnsafeBytes(of: &typeName) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            return (path, type, fs.f_flags & UInt32(MNT_LOCAL) != 0)
        }
        return MountTable(mounts: mounts)
    }

    static func readSymlink(_ path: String) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let length = readlink(path, &buffer, Int(PATH_MAX))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private func mount(of path: String) -> (path: String, type: String, isLocal: Bool)? {
        var best: (path: String, type: String, isLocal: Bool)?
        for mount in mounts {
            let prefix = mount.path.hasSuffix("/") ? mount.path : mount.path + "/"
            guard path == mount.path || path.hasPrefix(prefix) else { continue }
            if best == nil || mount.path.count > best!.path.count { best = mount }
        }
        return best
    }

    /// `path` with a leading /Volumes/<name> that nothing is mounted at but that is a symlink
    /// (/Volumes/Macintosh HD -> /) replaced by its target, and the volume it is then on.
    func locate(_ path: String) -> (path: String, volume: Volume) {
        var path = path
        for _ in 0..<4 {
            let parts = path.split(separator: "/", omittingEmptySubsequences: true)
            guard parts.count >= 2, parts[0] == "Volumes" else { break }
            let entry = "/Volumes/\(parts[1])"
            if let best = mount(of: path), best.path.count >= entry.count { break }   // mounted there
            guard let target = symlinkTarget(entry) else { break }
            let base = target.hasPrefix("/") ? target : "/Volumes/" + target
            path = MountTable.normalized(base + "/" + parts.dropFirst(2).joined(separator: "/"))
        }
        return (path, volume(ofResolved: path))
    }

    /// `path` with `.`, `..` and repeated or trailing slashes taken out, as text only (unlike
    /// `standardizingPath`, which looks at the file system for `/private` and symlinks).
    static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast(); continue }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    /// The volume holding `path` (see `locate`).
    func volume(of path: String) -> Volume { locate(path).volume }

    /// The mount with the longest matching prefix. A path under /Volumes/<name> with no volume
    /// mounted at /Volumes/<name> is `.notMounted` (it would otherwise belong to the root volume,
    /// where it simply does not exist).
    private func volume(ofResolved path: String) -> Volume {
        guard let best = mount(of: path) else { return .notMounted }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Volumes", best.path.count < "/Volumes/\(parts[1])".count {
            return .notMounted
        }
        return best.isLocal && MountTable.lookableTypes.contains(best.type) ? .local : .network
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
