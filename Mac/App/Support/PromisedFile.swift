// PromisedFile.swift -- the last step of a drag out of an archive: the item extracted into a folder
// of its own goes to the URL the receiver of the file promise asked for ("Always use the supplied
// URL", NSFilePromiseProvider.h), and what a promise keeps until then. No AppKit: also compiled
// into the unit tests.

import Foundation
import SevenZipKit

enum PromisedFile {

    /// Moves what was extracted into `directory` to `url`. `prefix` is the item's path below the
    /// folder it was dragged from (flat view, `PanelRow.prefix`); the engine may have corrected its
    /// names, so the levels are walked, not looked up. Fails when nothing was extracted, or when
    /// `url` exists: nobody was asked about replacing it.
    static func deliver(from directory: String, prefix: String, to url: URL) throws {
        let manager = FileManager.default
        var path = directory
        for _ in 0...prefix.split(separator: "/").count {
            let names = withoutCompanions(try self.names(in: path))
            guard names.count == 1 else {
                throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: url.path])
            }
            path = (path as NSString).appendingPathComponent(names[0])
        }
        // moveItem never replaces: it fails when the name is taken.
        try manager.moveItem(atPath: path, toPath: url.path)
    }

    /// Every name in a folder. `FileManager.contentsOfDirectory(atPath:)` leaves out those that begin
    /// with "._", and an archive can hold such items.
    static func names(in directory: String) throws -> [String] {
        guard let stream = opendir(directory) else { throw failure(directory) }
        defer { closedir(stream) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
            errno = 0
        }
        guard errno == 0 else { throw failure(directory) }
        return names
    }

    private static func failure(_ path: String) -> Error {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
    }

    /// `names` without the "._X" the system puts next to X on a volume that has no extended
    /// attributes of its own (exFAT). A "._X" in `items` is an item, not a companion.
    static func withoutCompanions(_ names: [String], items: Set<String> = []) -> [String] {
        let all = Set(names)
        return names.filter { !$0.hasPrefix("._") || items.contains($0) || !all.contains(String($0.dropFirst(2))) }
    }

    /// A folder on the volume of `url`, so the move is a rename. The caller removes it.
    static func stagingDirectory(for url: URL) throws -> URL {
        try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: url.deletingLastPathComponent(), create: true)
    }
}

/// What a promise needs when it is kept: the panel may show another folder by then.
///
/// The drag pasteboard holds the promise until something else is dragged, long after the drop or a
/// cancelled drag, so the folder (and with it the open archive) is let go with `close()`. That
/// always happens on the panel's queue: the engine's reference counts are not atomic. For the same
/// reason `folder` is read only there, or with the queue parked.
final class PromisedItem {
    let row: PanelRow
    let folderPath: String
    let updateCount: Int
    private let held: HeldFolder
    private let queue: DispatchQueue

    init(folder: SZFolder, row: PanelRow, folderPath: String, updateCount: Int, queue: DispatchQueue) {
        held = HeldFolder(folder)
        self.row = row
        self.folderPath = folderPath
        self.updateCount = updateCount
        self.queue = queue
    }

    deinit { held.release(on: queue) }

    /// nil once closed: a promise asked for after that fails.
    var folder: SZFolder? { held.folder }

    /// Any thread.
    func close() { held.release(on: queue) }
}

/// A folder reference that is dropped on the queue that owns the folder.
final class HeldFolder {
    private(set) var folder: SZFolder?

    init(_ folder: SZFolder?) { self.folder = folder }

    /// The block carries this object, not the folder: a reference of the caller's could be the last.
    func release(on queue: DispatchQueue) {
        queue.async(group: Self.pending) { self.folder = nil }
    }

    private static let pending = DispatchGroup()

    /// At quit: waits for the releases under way, because a nested archive deletes its temp copy
    /// with its last reference. Bounded: a queue can be waiting for the main thread.
    @discardableResult
    static func waitForReleases(timeout: TimeInterval = 2) -> Bool {
        pending.wait(timeout: .now() + timeout) == .success
    }
}

/// The promises a panel has made and that something still holds. Main thread only.
final class PromisedItems {
    /// Made for the drag that is beginning.
    private var beginning = NSHashTable<PromisedItem>.weakObjects()
    /// Of the drags that have not ended, by `NSDraggingSession.draggingSequenceNumber`: another can
    /// begin while the operation of a drop still runs.
    private var dragged: [Int: NSHashTable<PromisedItem>] = [:]
    /// Of earlier drags that another app took: it may ask for them at any later time.
    private let taken = NSHashTable<PromisedItem>.weakObjects()

    func add(_ item: PromisedItem) { beginning.add(item) }

    func dragBegan(_ drag: Int) {
        dragged[drag] = beginning
        beginning = .weakObjects()
    }

    /// `mayBeAskedFor` is false after a cancelled drag and a drop on one of our own panels, which
    /// never ask for a promise.
    func dragEnded(_ drag: Int, mayBeAskedFor: Bool) {
        for item in dragged.removeValue(forKey: drag)?.allObjects ?? [] {
            if mayBeAskedFor { taken.add(item) } else { item.close() }
        }
    }

    /// The panel goes away: nobody is left to keep a promise.
    func closeAll() {
        for table in [beginning, taken] + dragged.values {
            for item in table.allObjects { item.close() }
        }
    }
}
