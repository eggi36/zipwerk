// OpenedItemTests.swift -- an item opened from an archive or dragged out of one: noticing every
// save (EditedItemWatcher.swift), and the file promise's destination (PromisedFile.swift).

import XCTest
import SevenZipKit

final class OpenedItemTests: XCTestCase {

    private var directory = ""
    private let fm = FileManager.default

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "sz-opened-\(UUID().uuidString)"
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDown() { try? fm.removeItem(atPath: directory) }

    private func path(_ name: String) -> String { directory + "/" + name }

    private func write(_ text: String, to name: String) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: path(name)))
    }

    /// Runs the main queue until `condition` holds.
    private func wait(_ message: String, until condition: () -> Bool) {
        let end = Date(timeIntervalSinceNow: 10)
        while !condition(), Date() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        XCTAssertTrue(condition(), message)
    }

    private func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3)) }

    func testEverySaveThatReplacesTheFileIsNoticed() throws {
        try write("0", to: "a.txt")
        var changes = 0
        let watcher = EditedFileWatcher(path: path("a.txt")) { changes += 1 }
        defer { watcher.cancel() }
        for save in 1...3 {
            settle()
            changes = 0
            try write("save \(save)", to: "new")
            XCTAssertEqual(rename(path("new"), path("a.txt")), 0)
            wait("save \(save) by replacing the file") { changes > 0 }
        }
        // the original moved away, and a new file written a moment later
        settle()
        XCTAssertEqual(rename(path("a.txt"), path("a.bak")), 0)
        settle()
        changes = 0
        try write("later", to: "a.txt")
        wait("a file written after the old one was moved away") { changes > 0 }
        // and a save in place
        settle()
        changes = 0
        let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path("a.txt")))
        handle.write(Data("in place".utf8))
        try handle.close()
        wait("a save in place") { changes > 0 }
        // another file in the folder is none
        settle()
        changes = 0
        try write("x", to: "other")
        settle()
        XCTAssertEqual(changes, 0)
    }

    func testClosedWatcherLeavesNoDescriptorOpen() throws {
        try write("0", to: "a.txt")
        func openDescriptors() -> Int {
            (0..<getdtablesize()).reduce(0) { count, fd in
                var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
                guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return count }
                return count + (String(cString: buffer).contains((directory as NSString).lastPathComponent) ? 1 : 0)
            }
        }
        var watcher: EditedFileWatcher? = EditedFileWatcher(path: path("a.txt")) {}
        XCTAssertEqual(openDescriptors(), 2)
        watcher?.cancel()
        watcher = nil                                       // as TempOpenSession.finish does
        XCTAssertNil(watcher)
        wait("the descriptors are closed") { openDescriptors() == 0 }
    }

    func testFolderContents() throws {
        try fm.createDirectory(atPath: path("d/sub"), withIntermediateDirectories: true)
        try write("a", to: "d/sub/a.txt")
        let before = FolderContents(of: path("d"))
        XCTAssertEqual(before, FolderContents(of: path("d")))
        try write("finder", to: "d/.DS_Store")
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: path("d/sub"))
        XCTAssertEqual(before, FolderContents(of: path("d")), "looking at it in Finder is no change")
        try write("ab", to: "d/sub/a.txt")
        XCTAssertNotEqual(before, FolderContents(of: path("d")))
        try write("a", to: "d/new")
        XCTAssertNotEqual(before, FolderContents(of: path("d")))
    }

    // MARK: - file promises

    func testPromiseUsesTheURLItIsGiven() throws {
        try write("old", to: "a.txt")
        try fm.createDirectory(atPath: path("staging"), withIntermediateDirectories: true)
        try write("new", to: "staging/a.txt")
        let taken = URL(fileURLWithPath: path("a.txt"))
        XCTAssertThrowsError(try PromisedFile.deliver(from: path("staging"), prefix: "", to: taken))
        XCTAssertEqual(try String(contentsOf: taken, encoding: .utf8), "old", "never overwritten")

        let url = URL(fileURLWithPath: path("a 2.txt"))
        try PromisedFile.deliver(from: path("staging"), prefix: "", to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "new")
        XCTAssertThrowsError(try PromisedFile.deliver(from: path("staging"), prefix: "", to: URL(fileURLWithPath: path("b"))),
                             "nothing was extracted")
    }

    /// An item of a sub-folder in the flat view arrives without that folder, a folder whole.
    func testPromiseFromTheFlatViewAndOfAFolder() throws {
        try SZCodecs.loadCodecs()
        let fixture = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/test.7z").path
        let folder = try SZFolder.folder(forPath: fixture, passwordDelegate: nil)
        folder.flatMode = true
        try folder.loadItems()
        let index = try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == "inner.txt" })
        let prefix = folder.prefixOfItem(at: index)
        XCTAssertEqual(prefix, "sub/deep/")
        try promise(index, prefix, of: folder, to: "renamed.txt")
        XCTAssertEqual(try String(contentsOfFile: path("renamed.txt"), encoding: .utf8), "deep file\n")

        folder.flatMode = false
        try folder.loadItems()
        let sub = try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == "sub" })
        try promise(sub, "", of: folder, to: "sub 2")
        XCTAssertTrue(fm.fileExists(atPath: path("sub 2/deep/inner.txt")))
    }

    /// Names that begin with "._" are items like any other, but the "._X" the system adds next to X
    /// on a volume without extended attributes is not one.
    func testPromiseOfAnItemNamedLikeACompanion() throws {
        for (folder, prefix) in [("top", ""), ("flat", "sub/")] {
            try fm.createDirectory(atPath: path(folder + "/" + prefix), withIntermediateDirectories: true)
            try write(folder, to: folder + "/" + prefix + "._a.txt")
            let url = URL(fileURLWithPath: path(folder + ".txt"))
            try PromisedFile.deliver(from: path(folder), prefix: prefix, to: url)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), folder)
        }
        try fm.createDirectory(atPath: path("pair"), withIntermediateDirectories: true)
        try write("item", to: "pair/b.txt")
        try write("companion", to: "pair/._b.txt")
        XCTAssertEqual(try PromisedFile.names(in: path("pair")).sorted(), ["._b.txt", "b.txt"])
        try PromisedFile.deliver(from: path("pair"), prefix: "", to: URL(fileURLWithPath: path("b.txt")))
        XCTAssertEqual(try String(contentsOfFile: path("b.txt"), encoding: .utf8), "item")

        XCTAssertEqual(PromisedFile.withoutCompanions(["._b", "b", "._c"], items: []), ["b", "._c"])
        XCTAssertEqual(PromisedFile.withoutCompanions(["._b", "b"], items: ["b", "._b"]), ["._b", "b"])
        XCTAssertThrowsError(try PromisedFile.names(in: path("missing")))
    }

    /// The archive of a promise closes when nobody can ask for it any more, and only on the
    /// panel's queue: closed, forgotten by the pasteboard, or with the panel.
    func testPromiseLetsGoOfItsFolderOnTheQueue() throws {
        let queue = DispatchQueue(label: "panel")
        let promises = PromisedItems()
        func make() throws -> (PromisedItem, () -> Bool) {
            try autoreleasepool {
                let folder = try SZFolder.folder(forPath: directory, passwordDelegate: nil)
                let item = PromisedItem(folder: folder, row: PanelRow(engineIndex: 0, name: "a", displayName: "a", isDirectory: false, size: 0),
                                        folderPath: directory, updateCount: 0, queue: queue)
                promises.add(item)
                return (item, { [weak folder] in autoreleasepool { folder != nil } })
            }
        }
        /// `release` alone frees nothing; the queue does.
        func check(_ isOpen: () -> Bool, _ message: String, release: () -> Void) {
            queue.suspend()
            release()
            XCTAssertTrue(isOpen(), message + ": not on this thread")
            queue.resume()
            queue.sync {}
            XCTAssertFalse(isOpen(), message)
        }
        let (cancelled, cancelledIsOpen) = try make()
        check(cancelledIsOpen, "a cancelled drag") {
            promises.dragBegan(1)
            promises.dragEnded(1, mayBeAskedFor: false)
        }
        XCTAssertNil(cancelled.folder)

        // A second drag from the list while the operation of the first one's drop still runs.
        let (first, firstIsOpen) = try make()
        promises.dragBegan(2)
        let (second, secondIsOpen) = try make()
        promises.dragBegan(3)
        check(firstIsOpen, "the first drag") { promises.dragEnded(2, mayBeAskedFor: false) }
        XCTAssertNil(first.folder)
        XCTAssertTrue(secondIsOpen(), "the first drag's end closed an item of the second")
        check(secondIsOpen, "the second drag") { promises.dragEnded(3, mayBeAskedFor: false) }
        XCTAssertNil(second.folder)

        var (dropped, droppedIsOpen): (PromisedItem?, () -> Bool) = try make()
        autoreleasepool {
            promises.dragBegan(4)
            promises.dragEnded(4, mayBeAskedFor: true)
        }
        let (taken, takenIsOpen) = try make()
        autoreleasepool {
            promises.dragBegan(5)
            promises.dragEnded(5, mayBeAskedFor: true)
            promises.dragBegan(6)                           // a later drag
            promises.dragEnded(6, mayBeAskedFor: false)
        }
        queue.sync {}
        XCTAssertTrue(droppedIsOpen() && takenIsOpen(), "the receiver may still ask")
        XCTAssertNotNil(dropped)
        check(droppedIsOpen, "the pasteboard was cleared") { dropped = nil }
        check(takenIsOpen, "the panel went away") { promises.closeAll() }
        XCTAssertNil(taken.folder)
    }

    func testQuitWaitsForAFolderBeingReleasedButNotForEver() throws {
        let queue = DispatchQueue(label: "panel")
        let held = HeldFolder(try SZFolder.folder(forPath: directory, passwordDelegate: nil))
        queue.suspend()
        held.release(on: queue)
        XCTAssertFalse(HeldFolder.waitForReleases(timeout: 0.05))
        queue.resume()
        XCTAssertTrue(HeldFolder.waitForReleases(timeout: 10))
        XCTAssertNil(held.folder)
    }

    private func promise(_ index: Int, _ prefix: String, of folder: SZFolder, to name: String) throws {
        let url = URL(fileURLWithPath: path(name))
        let staging = try PromisedFile.stagingDirectory(for: url)
        defer { try? fm.removeItem(at: staging) }
        _ = try folder.extractItems(at: [NSNumber(value: index)], toPath: staging.path + "/", pathMode: .curPaths,
                                    overwriteMode: .overwrite, testMode: false, progress: nil)
        try PromisedFile.deliver(from: staging.path, prefix: prefix, to: url)
    }
}
