// LinkMaker.swift -- the file-system part of File > Link... (LinkDialog.swift, 01b §4.10): makes the
// link, and replaces what is at its path only once the new link exists.
//
// Foundation only: the unit tests compile it.

import Foundation

enum LinkMaker {

    /// Creates a link at `path`. `target` is what a symbolic link stores (it may be relative);
    /// `resolvedTarget` is the same item as an absolute path, which link(2) takes.
    ///
    /// Only a symbolic link, a regular file or an empty folder at `path` is replaced; anything else
    /// is EEXIST (the dialog refuses a file with data before it calls this). The new link is made
    /// under a temporary name beside `path` and then renamed over it, so a link that cannot be made
    /// (no such target, another volume) leaves what was there.
    static func create(at linkPath: String, hard: Bool, target: String, resolvedTarget: String) throws {
        // `lstat("link/")` and `rmdir("link/")` follow the link.
        var path = linkPath
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        var old = stat()
        guard !isSameItem(path, resolvedTarget, hard: hard) else {
            guard lstat(path, &old) == 0 else { throw failure(hard ? ENOENT : ELOOP, path) }
            throw failure(!hard && old.st_mode & S_IFMT == S_IFLNK ? ELOOP : EEXIST, path)
        }

        guard lstat(path, &old) == 0 else {
            try make(at: path, hard: hard, target: target, resolvedTarget: resolvedTarget)
            return
        }
        let kind = old.st_mode & S_IFMT
        let isFolder = kind == S_IFDIR
        guard kind == S_IFLNK || kind == S_IFREG || (isFolder && isEmptyFolder(path)) else {
            throw failure(EEXIST, path)
        }
        let folder = (path as NSString).deletingLastPathComponent
        let temporary = (folder as NSString).appendingPathComponent(".7zLink-\(UUID().uuidString)")
        try make(at: temporary, hard: hard, target: target, resolvedTarget: resolvedTarget)
        // rename(2) does not put a link in the place of a folder.
        guard !isFolder || rmdir(path) == 0, rename(temporary, path) == 0 else {
            let code = errno
            unlink(temporary)
            throw failure(code, path)
        }
    }

    /// Whether the link would take the place of its own target or of a folder on the way to it: the
    /// same item, also under another spelling, through a link or as another hard link. A symbolic
    /// link also needs every link its target goes through; more than 32 of them count as a loop.
    static func isSameItem(_ path: String, _ target: String, hard: Bool) -> Bool {
        var link = stat(), item = stat()
        let exists = lstat(path, &link) == 0
        // Nothing at `path` yet: it is known by its folder and its name.
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        if !exists {
            let place = (path as NSString).standardizingPath, goal = (target as NSString).standardizingPath
            if goal == place || goal.hasPrefix(place + "/") { return true }
            guard stat(parent, &link) == 0 else { return false }
        }
        let options: String.CompareOptions = pathconf(parent, _PC_CASE_SENSITIVE) == 1 ? [] : .caseInsensitive
        var prefix = target.hasPrefix("/") ? "/" : ""
        var rest = Array(target.unicodeScalars.split(separator: "/").map(String.init).reversed())
        var links = 0
        while let component = rest.popLast() {
            let folder = prefix
            prefix += component
            if lstat(prefix, &item) == 0 {
                if exists, item.st_dev == link.st_dev, item.st_ino == link.st_ino { return true }
                if !hard, item.st_mode & S_IFMT == S_IFLNK,
                   let next = try? FileManager.default.destinationOfSymbolicLink(atPath: prefix) {
                    links += 1
                    guard links <= 32 else { return true }
                    rest += next.unicodeScalars.split(separator: "/").map(String.init).reversed()
                    prefix = next.hasPrefix("/") ? "/" : folder
                    continue
                }
            } else if !exists, component.compare(name, options: options) == .orderedSame,
                      stat(folder.isEmpty ? "." : folder, &item) == 0,
                      item.st_dev == link.st_dev, item.st_ino == link.st_ino {
                return true
            }
            prefix += "/"
        }
        return exists && stat(target, &item) == 0 && item.st_dev == link.st_dev && item.st_ino == link.st_ino
    }

    private static func make(at path: String, hard: Bool, target: String, resolvedTarget: String) throws {
        let status = hard ? link(resolvedTarget, path) : symlink(target, path)
        if status != 0 { throw failure(errno, nil) }
    }

    private static func isEmptyFolder(_ path: String) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: path))?.isEmpty ?? false
    }

    private static func failure(_ code: Int32, _ path: String?) -> NSError {
        let text = String(cString: strerror(code)) + (path.map { ":\n" + $0 } ?? "")
        return NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSLocalizedDescriptionKey: text])
    }
}
