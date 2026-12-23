// CoreEdgeTests.swift -- rare cases of the bridge: special files and volumes without an exclusive
// rename, hostile item names, legacy names with a broken byte, checksum files, archives whose name
// tells no format, and links in absolute paths or loops.

import XCTest
import SevenZipKit

final class CoreEdgeTests: XCTestCase {

    private let fm = FileManager.default
    private var work = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        try SZCodecs.loadCodecs()
        // /private/...: absolute archive paths must not go through a link of their own
        let temp = try XCTUnwrap(realpath(NSTemporaryDirectory(), nil))
        defer { free(temp) }
        work = (String(cString: temp) as NSString).appendingPathComponent("sz-edge-\(UUID().uuidString.prefix(8))")
        try fm.createDirectory(atPath: work, withIntermediateDirectories: true)
        addTeardownBlock { [work] in try? FileManager.default.removeItem(atPath: work) }
    }

    private func path(_ name: String) -> String { (work as NSString).appendingPathComponent(name) }

    private func write(_ text: String, _ name: String) throws {
        try fm.createDirectory(atPath: (path(name) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path(name)))
    }

    private func read(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }

    /// Runs `body` on another thread; a hang fails the test.
    private func offMain<T>(_ body: @escaping () throws -> T) throws -> T {
        var result: Result<T, Error>?
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            result = Result { try body() }
            done.signal()
        }
        guard done.wait(timeout: .now() + 60) == .success else {
            XCTFail("the operation hangs")
            throw CocoaError(.userCancelled)
        }
        return try result!.get()
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    private func index(of name: String, in folder: SZFolder) throws -> Int {
        try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == name }, name)
    }

    // MARK: - file-system folder

    func testAPipeIsReportedAndTheRestIsCopied() throws {
        try write("text", "src/tree/file.txt")
        XCTAssertEqual(mkfifo(path("src/tree/a-pipe"), 0o600), 0)
        try fm.createDirectory(atPath: path("dest"), withIntermediateDirectories: true)
        let folder = try SZFileSystemFolder.folder(withPath: path("src"))
        let progress = FSProgressStub()
        let i = NSNumber(value: try index(of: "tree", in: folder))
        try offMain { try folder.copyItems(at: [i], toPath: self.path("dest") + "/", move: false, delegate: progress) }
        XCTAssertEqual(read("dest/tree/file.txt"), "text")
        XCTAssertFalse(fm.fileExists(atPath: path("dest/tree/a-pipe")))
        XCTAssertEqual(progress.messages.filter { $0.contains("a-pipe") }.count, 1, "\(progress.messages)")
    }

    /// A small exFAT volume, mounted once for the class: no RENAME_EXCL, and not the volume of `work`.
    private static var mount: Result<String, Error>?
    private static var image = ""

    override class func tearDown() {
        if case .success(let path)? = mount {
            _ = try? run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", path])
        }
        try? FileManager.default.removeItem(atPath: image)
        mount = nil
        super.tearDown()
    }

    /// An empty folder on that volume.
    private func exFATFolder() throws -> String {
        if Self.mount == nil {
            Self.mount = Result {
                Self.image = (NSTemporaryDirectory() as NSString).appendingPathComponent("sz-exfat-\(UUID().uuidString)")
                let mount = Self.image + "/mount", file = Self.image + "/ex.dmg"
                try FileManager.default.createDirectory(atPath: mount, withIntermediateDirectories: true)
                guard try Self.run("/usr/bin/hdiutil", ["create", "-quiet", "-size", "8m", "-fs", "ExFAT", "-volname", "SZEDGE", file]) == 0,
                      try Self.run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-mountpoint", mount, file]) == 0
                else { throw XCTSkip("no exFAT image") }
                return mount
            }
        }
        let folder = try Self.mount!.get() + "/" + UUID().uuidString
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return folder
    }

    private func text(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }

    /// The new name finds the item itself there.
    func testRenameThatChangesOnlyTheCaseOnExFAT() throws {
        let volume = try exFATFolder()
        for (name, text) in [("readme.txt", "a"), ("other.txt", "b"), ("\u{FC}ber.txt", "c")] {
            try Data(text.utf8).write(to: URL(fileURLWithPath: volume + "/" + name))
        }
        let folder = try SZFileSystemFolder.folder(withPath: volume)
        XCTAssertThrowsError(try folder.renameItem(at: index(of: "readme.txt", in: folder), to: "OTHER.txt"))
        XCTAssertEqual(text(volume + "/other.txt"), "b", "another file is not replaced")
        try folder.renameItem(at: index(of: "readme.txt", in: folder), to: "README.txt")
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: volume).contains("README.txt"))
        XCTAssertEqual(text(volume + "/README.txt"), "a")

        // beyond ASCII, and another normalization of one name
        for name in ["\u{DC}ber.txt", "U\u{308}ber.txt"] {
            let folder = try SZFileSystemFolder.folder(withPath: volume)
            let i = try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0).lowercased().hasSuffix("ber.txt") })
            XCTAssertNoThrow(try folder.renameItem(at: i, to: name), name)
            XCTAssertEqual(text(volume + "/" + name), "c")
        }
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: volume).contains { $0 == "\u{DC}ber.txt" })
    }

    /// Moved to another volume: a pipe stays where it is, before the file it would replace is touched,
    /// its folder stays with it, and everything else is moved.
    func testMovingAPipeToAnotherVolume() throws {
        let volume = try exFATFolder()
        try write("one", "src/a-tree/one.txt")
        try write("two", "src/b.txt")
        XCTAssertEqual(mkfifo(path("src/a-tree/pipe"), 0o600), 0)
        try fm.createDirectory(atPath: volume + "/a-tree", withIntermediateDirectories: true)
        try Data("old".utf8).write(to: URL(fileURLWithPath: volume + "/a-tree/pipe"))
        let folder = try SZFileSystemFolder.folder(withPath: path("src"))
        let items = try ["a-tree", "b.txt"].map { NSNumber(value: try index(of: $0, in: folder)) }
        let progress = FSProgressStub()
        try offMain { try folder.copyItems(at: items, toPath: volume + "/", move: true, delegate: progress) }
        XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
        XCTAssertTrue(progress.overwriteQuestions.isEmpty)
        XCTAssertEqual(text(volume + "/a-tree/pipe"), "old")
        XCTAssertEqual(text(volume + "/a-tree/one.txt"), "one")
        XCTAssertEqual(text(volume + "/b.txt"), "two")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("src")), ["a-tree"])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("src/a-tree")), ["pipe"])
    }

    func testMovingAPipeWithinTheVolumeRenamesIt() throws {
        try fm.createDirectory(atPath: path("src"), withIntermediateDirectories: true)
        try fm.createDirectory(atPath: path("dest"), withIntermediateDirectories: true)
        XCTAssertEqual(mkfifo(path("src/pipe"), 0o600), 0)
        let folder = try SZFileSystemFolder.folder(withPath: path("src"))
        let i = NSNumber(value: try index(of: "pipe", in: folder))
        let progress = FSProgressStub()
        try offMain { try folder.copyItems(at: [i], toPath: self.path("dest") + "/", move: true, delegate: progress) }
        XCTAssertEqual(progress.messages, [])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("dest")), ["pipe"])
    }

    /// The name a delegate suggests for "Auto Rename" is used when it is free.
    func testASuggestedNameIsUsedAsGiven() throws {
        try write("new", "src/f.txt")
        let folder = try SZFileSystemFolder.folder(withPath: path("src"))
        let i = NSNumber(value: try index(of: "f.txt", in: folder))
        for (n, suggestion, taken, expected) in [(0, "free.txt", false, "free.txt"), (1, "taken.txt", true, "taken_1.txt")] {
            for whole in [false, true] {
                let dest = "dest\(n)\(whole)"
                try write("old", dest + "/f.txt")
                if taken { try write("other", dest + "/" + suggestion) }
                let progress = FSProgressStub()
                progress.overwriteAnswer = .autoRename
                progress.suggestedName = whole ? path(dest + "/" + suggestion) : suggestion
                try folder.copyItems(at: [i], toPath: path(dest) + "/", move: false, delegate: progress)
                XCTAssertEqual(read(dest + "/" + expected), "new")
                XCTAssertEqual(read(dest + "/f.txt"), "old")
                if taken { XCTAssertEqual(read(dest + "/" + suggestion), "other") }
                // the same through the interface archive folders share
                if !whole {
                    try fm.removeItem(atPath: path(dest + "/" + expected))
                    let generic: SZFolder = folder
                    try generic.copyItems(at: [i], toPath: path(dest) + "/", progress: progress)
                    XCTAssertEqual(read(dest + "/" + expected), "new")
                    if taken { XCTAssertEqual(read(dest + "/" + suggestion), "other") }
                }
            }
        }
    }

    /// For one item, a path without a separator at the end is its new path, not a folder to put it in
    /// (CApp::OnCopy, 01 §3.10 step 5): this is how the panel copies and moves under a new name.
    func testCopyAndMoveUnderANewName() throws {
        try write("one", "src/a.txt")
        try write("two", "src/tree/two.txt")
        try write("old", "dest/taken.txt")
        let folder: SZFolder = try SZFileSystemFolder.folder(withPath: path("src"))
        let file = NSNumber(value: try index(of: "a.txt", in: folder))
        let tree = NSNumber(value: try index(of: "tree", in: folder))
        try offMain { try folder.copyItems(at: [file], toPath: self.path("dest/b.txt"), progress: nil) }
        XCTAssertEqual(read("dest/b.txt"), "one")
        try offMain { try folder.copyItems(at: [tree], toPath: self.path("dest/tree2"), progress: nil) }
        XCTAssertEqual(read("dest/tree2/two.txt"), "two")
        // the name of an existing file: it is replaced after the question
        let progress = FSProgressStub()
        try offMain { try folder.copyItems(at: [file], toPath: self.path("dest/taken.txt"), progress: progress) }
        XCTAssertEqual(progress.overwriteQuestions.count, 1)
        XCTAssertEqual(read("dest/taken.txt"), "one")
        try offMain { try folder.moveItems(at: [file], toPath: self.path("dest/c.txt"), progress: nil) }
        XCTAssertEqual(read("dest/c.txt"), "one")
        try offMain { try folder.moveItems(at: [tree], toPath: self.path("dest/tree3"), progress: nil) }
        XCTAssertEqual(read("dest/tree3/two.txt"), "two")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("src")), [])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("dest")).sorted(),
                       ["b.txt", "c.txt", "taken.txt", "tree2", "tree3"])
    }

    /// A symlink in the place of the file it leads to, by itself or through another link, would take the
    /// content away: it is reported and left out, and the rest is copied.
    func testALinkDoesNotReplaceTheFileItLeadsTo() throws {
        try write("text", "real/report.txt")
        for (dir, target) in ["docs": "../real/report.txt", "desk": "../docs/report.txt"] {
            try fm.createDirectory(atPath: path(dir), withIntermediateDirectories: true)
            try fm.createSymbolicLink(atPath: path(dir + "/report.txt"), withDestinationPath: target)
        }
        for dir in ["docs", "desk"] {
            for move in [false, true] {
                try write("next", dir + "/next.txt")
                let folder = try SZFileSystemFolder.folder(withPath: path(dir))
                let items = try ["report.txt", "next.txt"].map { NSNumber(value: try index(of: $0, in: folder)) }
                let progress = FSProgressStub()
                try offMain {
                    try folder.copyItems(at: items, toPath: self.path("real") + "/", move: move, delegate: progress)
                }
                XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
                XCTAssertTrue(progress.messages.first?.contains("a link onto the file it leads to") == true)
                XCTAssertTrue(progress.overwriteQuestions.isEmpty)
                XCTAssertEqual(read("real/next.txt"), "next")
                XCTAssertEqual(fm.fileExists(atPath: path(dir + "/next.txt")), !move)
                XCTAssertEqual(read(dir + "/report.txt"), "text")
                try fm.removeItem(atPath: path("real/next.txt"))
            }
        }
    }

    /// What a link led to before the operation counts, not what it leads to when its turn comes. `docs/latest`
    /// is replaced first, so `desk/report.txt` leads nowhere then; `one.txt` and `two.txt` in docs are one file.
    func testALinkThatLedToTheFileBeforeTheCopy() throws {
        try write("text", "docs/report.txt")
        try write("both", "docs/one.txt")
        try fm.linkItem(atPath: path("docs/one.txt"), toPath: path("docs/two.txt"))
        try fm.createDirectory(atPath: path("desk"), withIntermediateDirectories: true)
        for (name, target) in ["docs/latest": "report.txt", "desk/latest": "../docs/latest", "desk/report.txt": "latest",
                               "desk/one.txt": "../docs/one.txt", "desk/two.txt": "../docs/one.txt"] {
            try fm.createSymbolicLink(atPath: path(name), withDestinationPath: target)
        }
        let items = ["latest", "report.txt", "one.txt", "two.txt"].map { path("desk/" + $0) }
        let progress = FSProgressStub()
        try offMain {
            try SZFileSystemFolder.copy(paths: items, toDirectory: self.path("docs"), move: false, delegate: progress)
        }
        XCTAssertEqual(progress.overwriteQuestions.count, 1)
        XCTAssertEqual(progress.messages.count, 3, "\(progress.messages)")
        XCTAssertEqual(read("docs/report.txt"), "text")
        XCTAssertEqual(read("docs/one.txt"), "both")
        XCTAssertEqual(read("docs/two.txt"), "both")
    }

    /// The same in a move: `b` stays. `readme.txt` leads to its own file, which was moved before it, and `dead`
    /// to nothing; both replace a file as any item does, after the question.
    func testALinkMovedAfterWhatItLeadsTo() throws {
        try write("text", "to/b")
        for name in ["readme.txt", "dead"] { try write("old", "to/" + name) }
        try write("new", "from/docs/readme.txt")
        for (name, target) in ["a": "../to/b", "b": "a", "readme.txt": "docs/readme.txt", "dead": "nowhere"] {
            try fm.createSymbolicLink(atPath: path("from/" + name), withDestinationPath: target)
        }
        let folder = try SZFileSystemFolder.folder(withPath: path("from"))
        let items = try ["a", "b", "docs", "readme.txt", "dead"].map { NSNumber(value: try index(of: $0, in: folder)) }
        let progress = FSProgressStub()
        try offMain { try folder.copyItems(at: items, toPath: self.path("to") + "/", move: true, delegate: progress) }
        XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
        XCTAssertTrue(progress.messages.first?.contains("a link onto the file it leads to") == true)
        XCTAssertEqual(progress.overwriteQuestions.count, 2)
        XCTAssertEqual(read("to/b"), "text")
        XCTAssertEqual(read("to/a"), "text")
        XCTAssertEqual(read("to/readme.txt"), "new")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("to/dead")), "nowhere")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("from")), ["b"])
    }

    /// A file and a link to it from another folder, moved to one place, on this volume and on another: the link
    /// does not replace the file that has just arrived, even when it leads to another one from there.
    func testALinkDoesNotReplaceTheFileMovedBeforeIt() throws {
        for dest in [path("dest"), try exFATFolder()] {
            try write("new", "src/readme.txt")
            for folder in [path("src/docs"), dest + "/docs"] {
                try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
            }
            try Data("old".utf8).write(to: URL(fileURLWithPath: dest + "/readme.txt"))
            try fm.createSymbolicLink(atPath: path("src/docs/readme.txt"), withDestinationPath: "../readme.txt")
            let items = ["src/readme.txt", "src/docs/readme.txt"].map(path)
            let progress = FSProgressStub()
            try offMain {
                try SZFileSystemFolder.copy(paths: items, toDirectory: dest + "/docs", move: true, delegate: progress)
            }
            XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
            XCTAssertTrue(progress.overwriteQuestions.isEmpty)
            XCTAssertEqual(text(dest + "/docs/readme.txt"), "new")
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("src/docs/readme.txt")), "../readme.txt")
            try fm.removeItem(atPath: path("src"))
        }
    }

    /// The text of a link is copied as it is, also when it is not UTF-8. A volume that takes only UTF-8 gets it
    /// converted, and the rest is copied.
    func testTheTextOfALinkIsCopiedByteForByte() throws {
        for dir in ["src", "dest"] { try fm.createDirectory(atPath: path(dir), withIntermediateDirectories: true) }
        try write("next", "src/next.txt")
        let bytes: [UInt8] = [0x61, 0xFF, 0xFE, 0x62]
        XCTAssertEqual(symlink(bytes.map { CChar(bitPattern: $0) } + [0], path("src/link")), 0)
        let volume = try exFATFolder()
        for dest in [path("dest"), volume] {
            let items = ["src/link", "src/next.txt"].map(path)
            let progress = FSProgressStub()
            try offMain { try SZFileSystemFolder.copy(paths: items, toDirectory: dest, move: false, delegate: progress) }
            XCTAssertEqual(progress.messages, [])
            XCTAssertEqual(text(dest + "/next.txt"), "next")
        }
        var copied = [UInt8](repeating: 0, count: 64)
        let length = copied.withUnsafeMutableBytes { readlink(path("dest/link"), $0.baseAddress!, $0.count) }
        XCTAssertEqual(Array(copied.prefix(max(length, 0))), bytes)
        XCTAssertNoThrow(try fm.destinationOfSymbolicLink(atPath: volume + "/link"))
    }

    /// An item that cannot be read does not cost the file it was to replace. A move within the volume needs no
    /// reading.
    func testAnItemThatCannotBeReadReplacesNothing() throws {
        try XCTSkipIf(geteuid() == 0, "root reads everything")
        let names = ["file.txt", "link", "next.txt"]
        for name in names { try write("old", "dest/" + name) }
        for name in ["file.txt", "next.txt"] { try write("new", "src/" + name) }
        try fm.createSymbolicLink(atPath: path("src/link"), withDestinationPath: "next.txt")
        XCTAssertEqual(chmod(path("src/file.txt"), 0), 0)
        XCTAssertEqual(lchmod(path("src/link"), 0), 0)
        for move in [false, true] {
            let progress = FSProgressStub()
            try offMain {
                try SZFileSystemFolder.copy(paths: names.map { self.path("src/" + $0) }, toDirectory: self.path("dest"),
                                            move: move, delegate: progress)
            }
            XCTAssertEqual(progress.messages.count, move ? 0 : 2, "\(progress.messages)")
            XCTAssertEqual(progress.overwriteQuestions.count, move ? 3 : 1)
            if !move {
                XCTAssertEqual(names.map { read("dest/" + $0) }, ["old", "old", "new"])
                XCTAssertEqual(progress.total, 3, "only what is copied counts")
            }
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("src")), [])
    }

    /// The same for an item that a move within the volume cannot take from its folder: a locked file, and one in
    /// a folder that may not be changed. A link to a locked file is not locked.
    func testAnItemThatCannotBeMovedReplacesNothing() throws {
        try XCTSkipIf(geteuid() == 0, "root may do everything")
        let names = ["src/locked.txt", "shut/file.txt", "src/next.txt"]
        for name in names {
            try write("new", name)
            try write("old", "dest/" + (name as NSString).lastPathComponent)
        }
        try fm.createSymbolicLink(atPath: path("src/link"), withDestinationPath: "locked.txt")
        try write("old", "dest/link")
        XCTAssertEqual(chflags(path("src/locked.txt"), UInt32(UF_IMMUTABLE)), 0)
        XCTAssertEqual(chmod(path("shut"), 0o555), 0)
        defer { chflags(path("src/locked.txt"), 0); chmod(path("shut"), 0o755) }
        let items = (names + ["src/link"]).map(path)
        let progress = FSProgressStub()
        try offMain { try SZFileSystemFolder.copy(paths: items, toDirectory: self.path("dest"), move: true, delegate: progress) }
        XCTAssertEqual(progress.messages.count, 2, "\(progress.messages)")
        XCTAssertEqual(progress.overwriteQuestions.count, 2)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("dest/link")), "locked.txt")
        XCTAssertEqual(["locked.txt", "file.txt", "next.txt"].map { read("dest/" + $0) }, ["old", "old", "new"])
        XCTAssertEqual(names.map { fm.fileExists(atPath: path($0)) }, [true, true, false])
    }

    /// To another volume a locked file is copied, and the original is unlocked and deleted.
    func testALockedFileIsMovedToAnotherVolume() throws {
        let volume = try exFATFolder()
        try write("new", "locked.txt")
        try Data("old".utf8).write(to: URL(fileURLWithPath: volume + "/locked.txt"))
        XCTAssertEqual(chflags(path("locked.txt"), UInt32(UF_IMMUTABLE)), 0)
        defer { chflags(path("locked.txt"), 0) }
        let progress = FSProgressStub()
        try offMain { try SZFileSystemFolder.copy(paths: [self.path("locked.txt")], toDirectory: volume, move: true, delegate: progress) }
        XCTAssertEqual(progress.messages.count, 0, "\(progress.messages)")
        XCTAssertEqual(progress.overwriteQuestions.count, 1)
        XCTAssertEqual(text(volume + "/locked.txt"), "new")
        XCTAssertFalse(fm.fileExists(atPath: path("locked.txt")))
    }

    /// A folder that cannot be read stays, with the folders above it, and the rest is moved. The same for one
    /// that can be listed (0444) while its items cannot be looked at.
    func testMovingAFolderThatCannotBeRead() throws {
        try XCTSkipIf(geteuid() == 0, "root reads everything")
        for mode: mode_t in [0, 0o444] {
            let volume = try exFATFolder(), src = "src\(mode)"
            for name in ["tree/one.txt", "tree/closed/two.txt", "next.txt"] { try write(name, src + "/" + name) }
            XCTAssertEqual(chmod(path(src + "/tree/closed"), mode), 0)
            defer { chmod(path(src + "/tree/closed"), 0o755) }
            let items = [src + "/tree", src + "/next.txt"].map(path)
            let progress = FSProgressStub()
            try offMain { try SZFileSystemFolder.copy(paths: items, toDirectory: volume, move: true, delegate: progress) }
            XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
            for name in ["tree/one.txt", "next.txt"] { XCTAssertEqual(text(volume + "/" + name), name) }
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: path(src + "/tree")), ["closed"])
            XCTAssertFalse(fm.fileExists(atPath: path(src + "/next.txt")))
        }
    }

    /// The same inside a folder moved into one of its name: the folder stays with the link, and only with it.
    func testAFolderKeepsTheLinkThatWasLeftOut() throws {
        try write("text", "to/work/report.txt")
        try write("next", "from/work/next.txt")
        try fm.createSymbolicLink(atPath: path("from/work/report.txt"), withDestinationPath: path("to/work/report.txt"))
        let folder = try SZFileSystemFolder.folder(withPath: path("from"))
        let work = NSNumber(value: try index(of: "work", in: folder))
        let progress = FSProgressStub()
        try offMain { try folder.copyItems(at: [work], toPath: self.path("to") + "/", move: true, delegate: progress) }
        XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
        XCTAssertEqual(read("to/work/report.txt"), "text")
        XCTAssertEqual(read("to/work/next.txt"), "next")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: path("from/work")), ["report.txt"])
    }

    /// A link that leads elsewhere replaces a file as before, after the question, even another link to the same
    /// file. One that leads to the folder in its place is refused as any file is, and the rest is copied.
    func testOtherLinksAreCopiedAsBefore() throws {
        try write("text", "real/report.txt")
        try write("old", "docs/a.txt")
        try write("in it", "docs/real/kept.txt")
        try write("next", "desk/next.txt")
        for (name, target) in ["a.txt": "../real/report.txt", "b.txt": "../real/report.txt", "real": "../docs/real"] {
            try fm.createSymbolicLink(atPath: path("desk/" + name), withDestinationPath: target)
        }
        try fm.createSymbolicLink(atPath: path("docs/b.txt"), withDestinationPath: path("real/report.txt"))
        let folder = try SZFileSystemFolder.folder(withPath: path("desk"))
        let items = try ["real", "a.txt", "b.txt", "next.txt"].map { NSNumber(value: try index(of: $0, in: folder)) }
        let progress = FSProgressStub()
        try offMain { try folder.copyItems(at: items, toPath: self.path("docs") + "/", move: false, delegate: progress) }
        XCTAssertEqual(progress.overwriteQuestions.count, 2)
        XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
        XCTAssertTrue(progress.messages.first?.contains("Cannot replace folder with file") == true)
        for name in ["a.txt", "b.txt"] {
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("docs/" + name)), "../real/report.txt")
        }
        XCTAssertEqual(read("docs/real/kept.txt"), "in it")
        XCTAssertEqual(read("docs/next.txt"), "next")
        XCTAssertEqual(read("real/report.txt"), "text")
    }

    // MARK: - opening an item from an archive

    /// A stored zip with one file whose name is given as it is.
    private func zip(name: String, _ text: String, to file: String) throws {
        func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8((v >> (8 * $0)) & 0xFF) }) }
        let body = Data(text.utf8), n = Data(name.utf8)
        let crc = ~body.reduce(~UInt32(0)) { c, b in
            (0..<8).reduce(c ^ UInt32(b)) { c, _ in (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
        }
        let common = le(0, 2) + le(0, 2) + le(0, 4) + le(Int(crc), 4) + le(body.count, 4) + le(body.count, 4) + le(n.count, 2) + le(0, 2)
        let local = le(0x04034b50, 4) + le(20, 2) + common + n + body
        let central = le(0x02014b50, 4) + le(20, 2) + le(20, 2) + common + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(0, 4) + n
        let end = le(0x06054b50, 4) + le(0, 4) + le(1, 2) + le(1, 2) + le(central.count, 4) + le(local.count, 4) + le(0, 2)
        try (local + central + end).write(to: URL(fileURLWithPath: path(file)))
    }

    /// An item called ".." is written as "_", and that file is the one opened, not the temp folder.
    func testAnItemNamedLikeTheParentFolder() throws {
        try zip(name: "..", "hostile", to: "a.zip")
        let folder = try XCTUnwrap(SZFolder.folder(forPath: path("a.zip"), passwordDelegate: nil))
        XCTAssertEqual(folder.nameOfItem(at: 0), "..")
        let file = try SZTempOpen.extractItem(at: 0, of: folder, archiveFilePath: path("a.zip"),
                                              archiveLevelCount: 1, zoneMode: .none, progress: nil)
        defer { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        XCTAssertEqual(try String(contentsOfFile: file.filePath, encoding: .utf8), "hostile")
        XCTAssertEqual((file.filePath as NSString).deletingLastPathComponent, file.directoryPath)
    }

    func testAnArchiveBehindALinkPassesItsQuarantineOn() throws {
        try zip(name: "a.txt", "text", to: "a.zip")
        let value = "0081;00000000;7-Zip;"
        guard setxattr(path("a.zip"), "com.apple.quarantine", value, value.utf8.count, 0, 0) == 0 else {
            throw XCTSkip("the volume does not support extended attributes")
        }
        try fm.createSymbolicLink(atPath: path("link.zip"), withDestinationPath: "a.zip")
        let folder = try XCTUnwrap(SZFolder.folder(forPath: path("link.zip"), passwordDelegate: nil))
        let file = try SZTempOpen.extractItem(at: 0, of: folder, archiveFilePath: path("link.zip"),
                                              archiveLevelCount: 1, zoneMode: .all, progress: nil)
        defer { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        XCTAssertGreaterThan(getxattr(file.filePath, "com.apple.quarantine", nil, 0, 0, 0), 0)
    }

    // MARK: - legacy names

    func testAByteTheCodePageLacksCostsOnlyItself() {
        func name(_ bytes: [UInt8], _ codePage: UInt32) -> String {
            SZSettings.archiveName(fromBytes: Data(bytes), codePage: codePage)
        }
        XCTAssertEqual(name([0x83, 0x5C, 0xFF, 0x83, 0x74, 0x2E, 0x74], 932), "ソ\u{FFFD}フ.t")
        XCTAssertEqual(name([0x66, 0x81, 0x20, 0x72], 936), "f\u{FFFD} r")
        XCTAssertEqual(name([0xC4, 0xE3, 0x81], 936), "你\u{FFFD}", "cut in the middle of a character")
    }

    /// Windows' OEM code page of the English regions.
    func testEnglishRegions() {
        for (tag, cp) in [("en", 437), ("en-US", 437), ("en-IN", 437), ("en-ZA", 437), ("en-Latn-US", 437),
                          ("en-GB", 850), ("en-AU", 850), ("en-CA", 850), ("en-IE", 850), ("en-NZ", 850), ("en-DE", 850),
                          ("en-150", 850)] as [(String, UInt32)] {
            XCTAssertEqual(SZSettings.archiveNameCodePage(forLanguage: tag), cp, tag)
        }
    }

    // MARK: - checksums

    func testChecksumFileKeepsUnusualNames() throws {
        let names = [" a.txt", "*a.txt", "  b.txt", " *c.txt", "a\\new.txt", "plain.txt"]
        for name in names { try write(name, "sums/" + name) }
        let file = path("sums/list.sha256")
        try offMain {
            _ = try SZHasher.writeChecksumFile(at: file, forPaths: names.map { self.path("sums/" + $0) },
                                               relativeTo: self.path("sums"), method: "SHA256", recursive: true, progress: nil)
        }
        let v = try offMain { try SZHasher.verifyChecksumFile(at: file, progress: nil) }
        XCTAssertEqual(v.numOK, UInt(names.count), v.messages.joined(separator: "\n"))
        XCTAssertTrue(v.succeeded)
    }

    func testTagLineWithTheMethodInAnotherCase() throws {
        try write("hello\n", "a.txt")
        try write("sha256 (a.txt) = 5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03\n", "tags.txt")
        let v = try offMain { try SZHasher.verifyChecksumFile(at: self.path("tags.txt"), progress: nil) }
        XCTAssertEqual(v.numOK, 1, v.messages.joined(separator: "\n"))
        XCTAssertEqual(v.methodNames, ["SHA256"])
    }

    /// A flat view hands over single files of sub-folders: their names count from the folder shown, as
    /// they do when the folder itself is walked.
    func testNamesOfAFlatViewCountFromTheFolderShown() throws {
        try write("one", "tree/sub/deep/inner.txt")
        try write("two", "tree/top.txt")
        try write("three", "outside.txt")
        func hash(_ paths: [String], base: String) throws -> SZHashResults {
            try offMain {
                try SZHasher.hash(paths: paths.map(self.path), relativeTo: self.path(base), methods: ["SHA256"],
                                  recursive: false, progress: nil)
            }
        }
        let flat = try hash(["tree/sub/deep/inner.txt", "tree/top.txt", "outside.txt"], base: "tree/")
        XCTAssertEqual(Set(flat.fileResults.map(\.path)), ["sub/deep/inner.txt", "top.txt", "outside.txt"])
        // the same file under another name gives another sum of data and names
        let bare = try hash(["tree/sub/deep/inner.txt", "tree/top.txt", "outside.txt"], base: "tree/sub/deep")
        XCTAssertEqual(flat.dataDigests, bare.dataDigests)
        XCTAssertNotEqual(flat.dataAndNamesDigests, bare.dataAndNamesDigests)
    }

    func testAnIncompleteChecksumFileTellsItsErrors() throws {
        try write("a", "sums/a.txt")
        try write("b", "sums/locked.txt")
        XCTAssertEqual(chmod(path("sums/locked.txt"), 0), 0)
        let results = try offMain {
            try SZHasher.writeChecksumFile(at: self.path("list.sha256"), forPaths: [self.path("sums")],
                                           relativeTo: self.work, method: "SHA256", recursive: true, progress: nil)
        }
        XCTAssertEqual(results.numErrors, 1)
        XCTAssertEqual(read("list.sha256")?.hasSuffix("  sums/a.txt\n"), true)
    }

    // MARK: - updating archives

    private func names(_ archive: String) throws -> [String] {
        let folder = try XCTUnwrap(SZFolder.folder(forPath: path(archive), passwordDelegate: nil))
        return (0..<folder.itemCount).map { folder.nameOfItem(at: $0) }.sorted()
    }

    private func makeArchive(_ archive: String, format: String) throws {
        for name in ["a.txt", "b.txt"] { try write(name, name) }
        let options = SZUpdateOptions(archivePath: path(archive))
        options.formatName = format
        options.nameMode = .exact
        try offMain {
            _ = try SZUpdater.update(with: options, sourcePaths: [self.path("a.txt"), self.path("b.txt")], progress: nil)
        }
    }

    func testDeletingNoItemsIsAnError() throws {
        try makeArchive("two.7z", format: "7z")
        XCTAssertThrowsError(try offMain {
            try SZUpdater.deleteItems(named: [], fromArchiveAt: self.path("two.7z"), options: nil, progress: nil)
        })
        XCTAssertEqual(try names("two.7z"), ["a.txt", "b.txt"])
    }

    /// The format of an archive called "backup.dat" comes from the archive itself.
    func testChangingAnArchiveWhoseNameTellsNoFormat() throws {
        try write("c", "c.txt")
        for format in ["7z", "zip"] {
            let file = path("backup.dat")
            try? fm.removeItem(atPath: file)
            try makeArchive("backup.dat", format: format)
            let pair = SZRenamePair.pair(oldName: "a.txt", newName: "z.txt", wildcardParsing: false)
            let renamed = try offMain {
                try SZUpdater.renameItems(pairs: [pair], inArchiveAt: file, itemSpecs: [], options: nil, progress: nil)
            }
            XCTAssertEqual(renamed.archivePath, file)
            XCTAssertEqual(try names("backup.dat"), ["b.txt", "z.txt"])
            _ = try offMain { try SZUpdater.deleteItems(named: ["b.txt"], fromArchiveAt: file, options: nil, progress: nil) }
            _ = try offMain { try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: file, options: nil, progress: nil) }
            XCTAssertEqual(try names("backup.dat"), ["c.txt", "z.txt"])
            XCTAssertEqual(try SZFolder.folder(forPath: file, formatHint: format, passwordDelegate: nil).itemCount, 2, format)
        }
        // no archive, and one that cannot be changed
        try write("text", "note.dat")
        XCTAssertThrowsError(try offMain {
            try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: self.path("note.dat"), options: nil, progress: nil)
        })
        XCTAssertEqual(read("note.dat"), "text")
        XCTAssertThrowsError(try offMain {
            try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: self.path("none.dat"), options: nil, progress: nil)
        })
        XCTAssertFalse(fm.fileExists(atPath: path("none.dat")))
    }

    /// The engine alone would descend to the innermost archive and put that in place of the file.
    func testAnArchiveInsideAnArchiveIsRefused() throws {
        try write("c", "c.txt")
        try write("data", "data.txt")
        let tar = ["--no-mac-metadata", "--format", "gnutar", "-C", work]
        for (name, data, option) in [("gz.dat", "data.tar.gz", "-czf"), ("tar.dat", "data.tar", "-cf")] {
            XCTAssertEqual(try Self.run("/usr/bin/tar", tar + [option, path(data), "data.txt"]), 0)
            // a Debian package: an ar archive
            var deb = Data("!<arch>\n".utf8)
            for (member, body) in [("debian-binary", Data("2.0\n".utf8)), (data, try XCTUnwrap(fm.contents(atPath: path(data))))] {
                func field(_ s: String, _ n: Int) -> String { s.padding(toLength: n, withPad: " ", startingAt: 0) }
                deb += Data((field(member, 16) + field("0", 12) + field("0", 6) + field("0", 6) + field("100644", 8)
                    + field(String(body.count), 10) + "`\n").utf8) + body
                if body.count % 2 != 0 { deb.append(0x0A) }
            }
            try deb.write(to: URL(fileURLWithPath: path(name)))
        }
        for (name, item) in [("gz.dat", "data.tar"), ("tar.dat", "data.txt")] {
            let file = path(name)
            let before = fm.contents(atPath: file)
            let pair = SZRenamePair.pair(oldName: item, newName: "other", wildcardParsing: false)
            XCTAssertThrowsError(try offMain {
                try SZUpdater.renameItems(pairs: [pair], inArchiveAt: file, itemSpecs: [], options: nil, progress: nil)
            }, name)
            XCTAssertThrowsError(try offMain {
                try SZUpdater.deleteItems(named: [item], fromArchiveAt: file, options: nil, progress: nil)
            }, name)
            XCTAssertThrowsError(try offMain {
                try SZUpdater.addPaths([self.path("c.txt")], toArchiveAt: file, options: nil, progress: nil)
            }, name)
            XCTAssertEqual(fm.contents(atPath: file), before, name)
        }
    }

    /// Adding a name an archive holds twice (GetUpdatePairInfoList throws) ended the app.
    func testAddingANameTheArchiveHoldsTwiceIsAnError() throws {
        try makeArchive("twice.zip", format: "zip")
        var data = try XCTUnwrap(fm.contents(atPath: path("twice.zip")))
        while let r = data.range(of: Data("b.txt".utf8)) { data.replaceSubrange(r, with: Data("a.txt".utf8)) }
        try data.write(to: URL(fileURLWithPath: path("twice.zip")))
        try write("new", "add/a.txt")

        let folder = try SZFolder.folder(forPath: path("twice.zip"), formatHint: nil, passwordDelegate: nil)
        XCTAssertEqual(folder.itemCount, 2)
        let progress = FSProgressStub()
        XCTAssertThrowsError(try offMain {
            try folder.copyItems(named: ["a.txt"], fromFolderPath: self.path("add"), moveMode: false, progress: progress)
        }) { XCTAssertEqual($0.localizedDescription, progress.messages.first, "one text, shown once") }
        XCTAssertEqual(progress.messages.count, 1, "\(progress.messages)")
        XCTAssertTrue(progress.messages.first?.contains("a.txt") ?? false, "\(progress.messages)")
        XCTAssertEqual(fm.contents(atPath: path("twice.zip")), data, "the archive is unchanged")
    }

    /// A folder that keeps a file is not among the deleted paths.
    func testDeletedPathsAreGone() throws {
        try write("a", "move/kept/a.txt")
        try write("b", "move/kept/locked.txt")
        try write("c", "move/gone/c.txt")
        XCTAssertEqual(chmod(path("move/kept/locked.txt"), 0), 0)
        let options = SZUpdateOptions(archivePath: path("moved.zip"))
        options.formatName = "zip"
        options.deleteAfterCompressing = true
        let result = try offMain {
            try SZUpdater.update(with: options, sourcePaths: [self.path("move/kept"), self.path("move/gone")], progress: nil)
        }
        XCTAssertTrue(fm.fileExists(atPath: path("move/kept/locked.txt")))
        XCTAssertFalse(result.deletedPaths.isEmpty)
        for deleted in result.deletedPaths { XCTAssertFalse(fm.fileExists(atPath: deleted), deleted) }
        XCTAssertTrue(result.deletedPaths.contains(path("move/kept/a.txt")), "\(result.deletedPaths)")
    }

    // MARK: - links

    private func extract(_ archive: String, _ pathMode: SZExtractPathMode = .fullPaths, to out: String = "out",
                         overwrite: SZOverwriteMode = .overwrite) throws -> SZExtractResult {
        let options = SZExtractOptions()
        options.outputDirectory = path(out)
        options.outDirMode = .direct
        options.overwriteMode = overwrite
        options.pathMode = pathMode
        return try offMain {
            try XCTUnwrap(SZArchiveExtractor.extractArchives(at: [self.path(archive)], options: options, progress: nil))
        }
    }

    /// A tar of `items`, in this order; absolute paths stay absolute.
    private func tar(_ archive: String, in folder: String, _ items: [String]) throws {
        XCTAssertEqual(try Self.run("/usr/bin/tar", ["--no-mac-metadata", "--format", "gnutar", "-b", "20", "-n", "-cPf",
                                                     path(archive), "-C", path(folder)] + items), 0)
    }

    private func link(_ name: String, _ target: String) throws {
        try fm.createDirectory(atPath: (path(name) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: path(name), withDestinationPath: target)
    }

    private func target(_ name: String) -> String? { try? fm.destinationOfSymbolicLink(atPath: path(name)) }

    /// A circle leads nowhere, and no short proof tells it from a chain that leads out: it is broken up.
    func testLinksThatRunInACircleAreRemoved() throws {
        for (name, target) in ["self": "self", "a": "b", "b": "a", "sub/c": "d", "sub/d": "c"] { try link("src/" + name, target) }
        try tar("loop.tar", in: "src", ["self", "a", "b", "sub/c", "sub/d"])
        let result = try extract("loop.tar")
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was removed") }, "\(result.messages)")
        XCTAssertNil(target("out/self"))
        XCTAssertFalse(target("out/a") != nil && target("out/b") != nil)
        XCTAssertFalse(target("out/sub/c") != nil && target("out/sub/d") != nil)
    }

    /// Two items `a`: the harmless one does not vouch for the one that was renamed and leads out.
    func testALinkRenamedNextToACircleIsRemoved() throws {
        try write("secret", "outside/x")
        try link("out/sub/ext", path("outside"))
        try link("one/a", "a")
        try link("two/a", "z/ext/x")
        try link("two/z", "sub")
        try tar("twice.tar", in: "one", ["a", "-C", path("two"), "a", "z"])
        let result = try extract("twice.tar", overwrite: .rename)
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was removed") }, "\(result.messages)")
        XCTAssertEqual(target("out/z"), "sub")
        for name in try fm.contentsOfDirectory(atPath: path("out")) {
            XCTAssertNotEqual(target("out/" + name), "z/ext/x", name)
        }
    }

    /// More links than the kernel follows give ELOOP as well, but this chain leads out of the folder
    /// once it is opened by its real path.
    func testALongChainThatLeadsOutIsRemoved() throws {
        let depth = 30
        try write("secret", "outside/x")
        let deepest = Array(repeating: "d", count: depth).joined(separator: "/")
        try link("real/out/" + deepest + "/ext", path("outside"))
        try link("s1", "s2")
        try link("s2", "s3")
        try link("s3", "real")
        try link("src/a", Array(repeating: "L", count: depth).joined(separator: "/") + "/ext/x")
        var items = ["a"]
        for i in 0..<depth {
            items.append(Array(repeating: "d", count: i).map { $0 + "/" }.joined() + "L")
            try link("src/" + items[i + 1], "d")
        }
        try tar("chain.tar", in: "src", items)
        let result = try extract("chain.tar", to: "s1/out")
        XCTAssertTrue(result.messages.contains { $0.contains("Dangerous link via another link was removed") }, "\(result.messages)")
        XCTAssertNil(target("real/out/a"), "opened as \(text(path("real/out/a")) ?? "-")")
        XCTAssertEqual(target("real/out/L"), "d")
    }

    /// "Absolute pathnames" writes to any place by design, also through a link that is there already.
    func testAHardLinkWithAnAbsolutePath() throws {
        try write("text", "abs/file.txt")
        try fm.createDirectory(atPath: path("abs/dir"), withIntermediateDirectories: true)
        try fm.linkItem(atPath: path("abs/file.txt"), toPath: path("abs/dir/hard"))
        try tar("abs.tar", in: ".", [path("abs/file.txt"), path("abs/dir/hard")])
        try fm.removeItem(atPath: path("abs"))
        try link("abs/dir", path("elsewhere"))
        try fm.createDirectory(atPath: path("elsewhere"), withIntermediateDirectories: true)
        // the engine looks for the target of a hard link in the output folder
        try write("text", "out" + path("abs/file.txt"))
        let result = try extract("abs.tar", .absPaths)
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertEqual(read("elsewhere/hard"), "text")
    }
}
