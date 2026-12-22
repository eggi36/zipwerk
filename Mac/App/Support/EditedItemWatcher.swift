// EditedItemWatcher.swift -- notices changes of a file opened from an archive (TempOpen.swift), and
// of a folder opened from one. Foundation only: also compiled into the unit tests.

import Foundation

/// Watches one path. An editor may save by writing a new file and renaming it over the old one, so
/// the file at the path changes identity: a watcher of the file alone would stay on the old one
/// after the first save. The folder is watched as well, and the file opened again when another one
/// has taken its name. Main queue.
final class EditedFileWatcher {

    private let path: String
    private let onChange: () -> Void
    private var fileSource: DispatchSourceFileSystemObject?
    private var folderSource: DispatchSourceFileSystemObject?
    private var watched: (device: dev_t, inode: ino_t)?

    init(path: String, onChange: @escaping () -> Void) {
        self.path = path
        self.onChange = onChange
        // The folder first: a file that replaces this one from now on is seen.
        folderSource = Self.source(for: (path as NSString).deletingLastPathComponent, events: .write) { [weak self] _ in
            self?.watchFile(reporting: true)
        }?.source
        watchFile(reporting: false)
    }

    deinit { cancel() }

    func cancel() {
        fileSource?.cancel()
        fileSource = nil
        folderSource?.cancel()
        folderSource = nil
    }

    /// Watches the file that has the name now; `reporting`: another one than before is a change.
    private func watchFile(reporting: Bool) {
        var info = stat()
        guard stat(path, &info) == 0 else { return }            // between two steps of a save
        if let watched, watched == (info.st_dev, info.st_ino) { return }
        guard let (source, identity) = Self.source(for: path, events: [.write, .rename, .delete, .extend], handler: { [weak self] events in
            guard let self else { return }
            self.onChange()
            if !events.isDisjoint(with: [.rename, .delete]) { self.watchFile(reporting: false) }
        }) else { return }
        fileSource?.cancel()
        fileSource = source
        watched = identity
        if reporting { onChange() }
    }

    /// The descriptor belongs to the source: it is closed when the source has been cancelled,
    /// whether or not the watcher still exists then.
    private static func source(for path: String, events: DispatchSource.FileSystemEvent,
                               handler: @escaping (DispatchSource.FileSystemEvent) -> Void)
        -> (source: DispatchSourceFileSystemObject, identity: (device: dev_t, inode: ino_t))? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        fstat(descriptor, &info)
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: events, queue: .main)
        source.setEventHandler { [unowned source] in handler(source.data) }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return (source, (info.st_dev, info.st_ino))
    }
}

/// What a folder holds, to tell later whether the user changed anything in it. Folder dates and
/// Finder's .DS_Store do not count: looking at the folder in Finder changes them.
struct FolderContents: Equatable {

    private struct Item: Equatable {
        var type: FileAttributeType?
        var size: UInt64
        var date: Date?
    }

    private var items: [String: Item] = [:]

    init(of path: String) {
        guard let paths = FileManager.default.enumerator(atPath: path) else { return }
        while let item = paths.nextObject() as? String {
            guard (item as NSString).lastPathComponent != ".DS_Store" else { continue }
            let attributes = paths.fileAttributes ?? [:]
            let type = attributes[.type] as? FileAttributeType
            let isFolder = type == .typeDirectory
            items[item] = Item(type: type, size: isFolder ? 0 : (attributes[.size] as? NSNumber)?.uint64Value ?? 0,
                               date: isFolder ? nil : attributes[.modificationDate] as? Date)
        }
    }
}
