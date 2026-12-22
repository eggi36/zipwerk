// SharedArchiveTests.swift -- several SZFolder objects of one open archive (the panel's, and the one
// an editor's temp file was opened from) stay valid when one of them updates it, and an edited item
// goes back into the item it came from (OnOpenItemChanged, PanelItemOpen.cpp:1068-1087; 01 §3.9).

import XCTest
import SevenZipKit

final class SharedArchiveTests: UpdaterTestCase {

    /// a.txt, b.txt, c.txt and sub/a.txt, sub/x.txt.
    private func makeArchive(_ format: String = "zip") throws -> String {
        let source = try tempDir("shared-src") as NSString
        try FileManager.default.createDirectory(atPath: source.appendingPathComponent("sub"),
                                                withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt", "c.txt", "sub/a.txt", "sub/x.txt"] {
            try "old \(name)".write(toFile: source.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let archive = (try tempDir("shared") as NSString).appendingPathComponent("shared." + format)
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = format
        _ = try update(options, ["a.txt", "b.txt", "c.txt", "sub"].map(source.appendingPathComponent))
        return archive
    }

    private func names(_ folder: SZFolder) -> [String] {
        (0..<folder.itemCount).map { folder.nameOfItem(at: $0) }.sorted()
    }

    private func index(_ name: String, _ folder: SZFolder) throws -> Int {
        try XCTUnwrap((0..<folder.itemCount).first { folder.nameOfItem(at: $0) == name }, "no \(name)")
    }

    private func open(_ name: String, in folder: SZFolder) throws -> SZTempFile {
        let file = try SZTempOpen.extractItem(at: try index(name, folder), of: folder, archiveFilePath: nil,
                                              archiveLevelCount: 1, zoneMode: .none, progress: nil)
        addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
        return file
    }

    private func edit(_ file: SZTempFile, _ text: String) throws {
        try text.write(toFile: file.filePath, atomically: true, encoding: .utf8)
    }

    /// Path in the archive -> contents, read from the file on disk.
    private func contents(_ archive: String) throws -> [String: String] {
        var found: [String: String] = [:]
        func read(_ folder: SZFolder, _ prefix: String) throws {
            for i in 0..<folder.itemCount {
                let name = folder.nameOfItem(at: i)
                if folder.isDirectory(at: i) {
                    try read(try folder.bindToFolder(at: i), prefix + name + "/")
                } else {
                    found[prefix + name] = try String(contentsOfFile: try open(name, in: folder).filePath, encoding: .utf8)
                }
            }
        }
        try read(try SZFolder.folder(forPath: archive, passwordDelegate: nil), "")
        return found
    }

    func testAnUpdateThroughOneFolderKeepsTheOthersValid() throws {
        for format in ["zip", "7z"] {
            let archive = try makeArchive(format)
            let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            let sub = try root.bindToFolder(named: "sub")
            let again = try root.bindToFolder(named: "sub")
            let flat = try XCTUnwrap(root.archive).rootFolder()
            flat.flatMode = true
            try flat.loadItems()
            XCTAssertEqual(flat.itemCount, 6)

            try sub.deleteItems(at: [NSNumber(value: try index("x.txt", sub))], progress: nil)

            XCTAssertEqual(names(root), ["a.txt", "b.txt", "c.txt", "sub"], format)
            XCTAssertEqual(names(sub), ["a.txt"], format)
            XCTAssertEqual(names(again), ["a.txt"], format)
            XCTAssertEqual(again.path, "sub/", format)
            XCTAssertEqual(names(flat), ["a.txt", "a.txt", "b.txt", "c.txt", "sub"], format)
            for folder in [root, sub, again, flat] { try folder.loadItems() }

            // and the other way round
            try root.deleteItems(at: [NSNumber(value: try index("b.txt", root))], progress: nil)
            XCTAssertEqual(names(sub), ["a.txt"], format)
            XCTAssertEqual(names(root), ["a.txt", "c.txt", "sub"], format)
        }
    }

    func testAFolderThatIsGoneLeavesTheOneAboveIt() throws {
        let archive = try makeArchive()
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let sub = try root.bindToFolder(named: "sub")
        let edited = try open("a.txt", in: sub)
        try edit(edited, "edited")
        try root.deleteItems(at: [NSNumber(value: try index("sub", root))], progress: nil)
        XCTAssertEqual(names(sub), ["a.txt", "b.txt", "c.txt"])
        // The other a.txt is not the one that was opened.
        XCTAssertThrowsError(try SZTempOpen.updateItem(of: edited, in: sub, progress: nil))
        XCTAssertEqual(try contents(archive)["a.txt"], "old a.txt")
    }

    func testAnEditGoesBackIntoItsOwnItemAfterTheIndexesMoved() throws {
        let archive = try makeArchive()
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let edited = try open("b.txt", in: folder)
        try edit(edited, "new b")
        try folder.deleteItems(at: [NSNumber(value: try index("a.txt", folder))], progress: nil)
        try folder.loadItems()
        try SZTempOpen.updateItem(of: edited, in: folder, progress: nil)
        XCTAssertEqual(try contents(archive), ["b.txt": "new b", "c.txt": "old c.txt",
                                               "sub/a.txt": "old sub/a.txt", "sub/x.txt": "old sub/x.txt"])

        // The item itself is deleted: nothing is written.
        try folder.loadItems()
        try folder.deleteItems(at: [NSNumber(value: try index("b.txt", folder))], progress: nil)
        try folder.loadItems()
        XCTAssertThrowsError(try SZTempOpen.updateItem(of: edited, in: folder, progress: nil))
        XCTAssertEqual(try contents(archive)["c.txt"], "old c.txt")
    }

    func testAnEditGoesBackThroughAFolderShownFlatMeanwhile() throws {
        let archive = try makeArchive()
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        root.flatMode = true
        try root.loadItems()
        let i = try XCTUnwrap((0..<root.itemCount).first {
            root.prefixOfItem(at: $0) + root.nameOfItem(at: $0) == "sub/a.txt" })
        let edited = try SZTempOpen.extractItem(at: i, of: root, archiveFilePath: nil, archiveLevelCount: 1,
                                                zoneMode: .none, progress: nil)
        addTeardownBlock { SZTempOpen.removeTemporaryDirectory(atPath: edited.directoryPath) }
        try edit(edited, "new sub/a")
        root.flatMode = false
        try root.loadItems()
        try SZTempOpen.updateItem(of: edited, in: root, progress: nil)
        let now = try contents(archive)
        XCTAssertEqual(now["sub/a.txt"], "new sub/a")
        XCTAssertEqual(now["a.txt"], "old a.txt")
    }

    /// A stored zip with two items named a.txt: "first" and "other".
    private func makeArchiveWithTwins() throws -> String {
        let source = try tempDir("twins-src") as NSString
        try "first".write(toFile: source.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "other".write(toFile: source.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        let archive = (try tempDir("twins") as NSString).appendingPathComponent("twins.zip")
        let options = SZUpdateOptions(archivePath: archive)
        options.formatName = "zip"
        options.properties = [SZUpdateProperty(name: "x", value: "0")]
        _ = try update(options, ["a.txt", "b.txt"].map(source.appendingPathComponent))
        var data = try Data(contentsOf: URL(fileURLWithPath: archive))
        while let range = data.range(of: Data("b.txt".utf8)) { data.replaceSubrange(range, with: Data("a.txt".utf8)) }
        try data.write(to: URL(fileURLWithPath: archive))
        return archive
    }

    func testTwoItemsOfOneNameAreNotTakenForEachOther() throws {
        let archive = try makeArchiveWithTwins()
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        XCTAssertEqual(names(folder), ["a.txt", "a.txt"])
        let rows = (0..<2).map {
            PanelRow(engineIndex: $0, name: folder.nameOfItem(at: $0), displayName: "", isDirectory: false, size: 5) }
        XCTAssertEqual(PanelItemLookup.engineIndices(of: rows, in: folder), [0, 1])
        let edited = try open("a.txt", in: folder)
        try edit(edited, "edited")

        try folder.deleteItems(at: [0], progress: nil)
        try folder.loadItems()
        // One is left, and nothing says which.
        XCTAssertEqual(names(folder), ["a.txt"])
        XCTAssertEqual(try XCTUnwrap(folder.archive).updateCount, 1)
        let ambiguous = PanelItemLookup.repeatedPaths(in: rows)
        XCTAssertEqual(ambiguous, ["a.txt"])
        XCTAssertEqual(PanelItemLookup.repeatedPaths(in: [rows[0]]), [])
        XCTAssertEqual(PanelItemLookup.engineIndices(of: [rows[0]], in: folder, ambiguous: ambiguous), [])
        XCTAssertEqual(PanelItemLookup.undecided([rows[0]], in: folder, ambiguous: ambiguous)?.name, "a.txt")
        XCTAssertNil(PanelItemLookup.undecided([rows[0]], in: folder, ambiguous: []))
        XCTAssertThrowsError(try SZTempOpen.updateItem(of: edited, in: folder, progress: nil))
        XCTAssertEqual(try contents(archive), ["a.txt": "other"])
    }

    /// Two panels, windows or programs with the same archive open: an update starts from the archive as
    /// this object read it, and would undo what the other one wrote.
    func testAnArchiveChangedElsewhereIsNotOverwritten() throws {
        let archive = try makeArchive()
        let one = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let two = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        try one.deleteItems(at: [NSNumber(value: try index("a.txt", one))], progress: nil)
        XCTAssertThrowsError(try two.deleteItems(at: [NSNumber(value: try index("b.txt", two))], progress: nil)) {
            XCTAssertTrue($0.localizedDescription.contains("“shared.zip” was changed"), $0.localizedDescription)
        }
        XCTAssertEqual(Set(try contents(archive).keys), ["b.txt", "c.txt", "sub/a.txt", "sub/x.txt"])
        // The one that wrote it goes on, and so does the other after opening it again.
        try one.loadItems()
        try one.deleteItems(at: [NSNumber(value: try index("b.txt", one))], progress: nil)
        try XCTUnwrap(two.archive).reopen()
        XCTAssertEqual(names(two), ["c.txt", "sub"], "a folder object from before has the new listing")
        let again = try XCTUnwrap(two.archive).rootFolder()
        try again.deleteItems(at: [NSNumber(value: try index("c.txt", again))], progress: nil)
        XCTAssertEqual(Set(try contents(archive).keys), ["sub/a.txt", "sub/x.txt"])
    }

    /// Runs `work` once, at the given step of an update, then cancels when `cancels`.
    private final class Meanwhile: NSObject, SZProgressDelegate {
        private var work: (() throws -> Void)?
        enum Step { case packing, moving, reopening }
        private let step: Step
        private let cancels: Bool
        private(set) var error: Error?
        private(set) var ran = false
        init(_ step: Step = .packing, cancels: Bool = false, _ work: @escaping () throws -> Void) {
            self.step = step
            self.work = work
            self.cancels = cancels
        }
        func progressSetTotal(_ total: UInt64) {}
        func progressSetCompleted(_ completed: UInt64) { reached(.packing) }
        func progressMoveArchive(from sourcePath: String, toPath destinationPath: String, size: UInt64) { reached(.moving) }
        func progressClearCancelState() { reached(.reopening) }
        private func reached(_ now: Step) {
            guard now == step, let work else { return }
            self.work = nil
            ran = true
            do { try work() } catch { self.error = error }
        }
        func progressSetRatioInfo(inSize: UInt64, outSize: UInt64) {}
        func progressSetCurrentFile(_ path: String, isDirectory: Bool) {}
        func progressSetNumFilesProcessed(_ numFiles: UInt64) {}
        func progressAskOverwriteExisting(_ existName: String, existTime: Date?, existSize: NSNumber?,
                                          newName: String, newTime: Date?, newSize: NSNumber?,
                                          suggestedName: AutoreleasingUnsafeMutablePointer<NSString?>?) -> SZOverwriteAnswer { .cancel }
        func progressAskPassword(forPath path: String) -> String? { nil }
        func progressShowMessage(_ message: String) {}
        func progressSetOperationResult(_ result: SZOperationResult, path: String, isEncrypted: Bool) {}
        func progressCheckBreak() -> Bool { cancels && ran }
    }

    func testAChangeMadeElsewhereDuringAnUpdateIsNotOverwritten() throws {
        for cancels in [false, true] {
            let archive = try makeArchive()
            let one = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            let two = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            let progress = Meanwhile(cancels: cancels) { [self] in
                try two.deleteItems(at: [NSNumber(value: try index("a.txt", two))], progress: nil)
            }
            XCTAssertThrowsError(try one.deleteItems(at: [NSNumber(value: try index("b.txt", one))], progress: progress)) {
                XCTAssertEqual($0.localizedDescription.contains("“shared.zip” was changed"), !cancels, $0.localizedDescription)
            }
            XCTAssertTrue(progress.ran)
            XCTAssertNil(progress.error)
            let expected: Set = ["b.txt", "c.txt", "sub/a.txt", "sub/x.txt"]
            XCTAssertEqual(Set(try contents(archive).keys), expected)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(
                atPath: (archive as NSString).deletingLastPathComponent), ["shared.zip"], "no temporary archive is left")
            if cancels {
                // The old listing is still the one shown: the next update is refused as well.
                XCTAssertEqual(try XCTUnwrap(one.archive).updateCount, 0)
                XCTAssertThrowsError(try one.deleteItems(at: [NSNumber(value: try index("b.txt", one))], progress: nil))
                XCTAssertEqual(Set(try contents(archive).keys), expected)
            } else {
                // The archive was read again.
                XCTAssertEqual(names(one), ["b.txt", "c.txt", "sub"])
                try one.deleteItems(at: [NSNumber(value: try index("b.txt", one))], progress: nil)
                XCTAssertEqual(Set(try contents(archive).keys), expected.subtracting(["b.txt"]))
            }
        }
    }

    func testAFolderOfAClosedArchiveIsEmpty() throws {
        let folder = try SZFolder.folder(forPath: try makeArchive(), passwordDelegate: nil)
        let sub = try folder.bindToFolder(named: "sub")
        let archive = try XCTUnwrap(folder.archive)
        archive.close()
        XCTAssertEqual(folder.itemCount, 0)
        XCTAssertEqual(sub.itemCount, 0)
        XCTAssertTrue(sub.isGone)
        XCTAssertThrowsError(try sub.loadItems())
        try archive.reopen()
        XCTAssertFalse(sub.isGone)
        XCTAssertEqual(names(folder), ["a.txt", "b.txt", "c.txt", "sub"])
        XCTAssertEqual(names(sub), ["a.txt", "x.txt"])

        // A failed attempt leaves them empty, and the next one brings them back.
        let path = archive.path, away = path + ".away"
        archive.close()
        try FileManager.default.moveItem(atPath: path, toPath: away)
        XCTAssertThrowsError(try archive.reopen())
        XCTAssertEqual(sub.itemCount, 0)
        try FileManager.default.moveItem(atPath: away, toPath: path)
        try archive.reopen()
        XCTAssertEqual(names(sub), ["a.txt", "x.txt"])
    }

    /// The archive now needs a password: a mistyped one is forgotten, so the next attempt asks again.
    func testAPasswordMistypedAtAReopenIsAskedAgain() throws {
        final class Answers: NSObject, SZPasswordDelegate {
            var password = "wrong"
            var questions = 0
            func passwordForArchive(atPath path: String) -> String? { questions += 1; return password }
        }
        let answers = Answers()
        let folder = try SZFolder.folder(forPath: try makeArchive("7z"), passwordDelegate: answers)
        let archive = try XCTUnwrap(folder.archive)
        archive.close()
        let locked = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/secret.7z").path
        try FileManager.default.removeItem(atPath: archive.path)
        try FileManager.default.copyItem(atPath: locked, toPath: archive.path)
        XCTAssertThrowsError(try archive.reopen())
        XCTAssertEqual(answers.questions, 1)
        answers.password = "secret"
        try archive.reopen()
        XCTAssertEqual(answers.questions, 2)
        XCTAssertEqual(archive.password, "secret", "for what is added later")
        XCTAssertGreaterThan(folder.itemCount, 0)
        archive.close()
        try archive.reopen()
        XCTAssertEqual(answers.questions, 2, "the right one is kept")
    }

    /// The file has another password now: the known one is forgotten after it failed, even if the
    /// delegate answers with the archive's own first, as the panel's does.
    func testAKnownPasswordThatIsWrongNowIsAskedAgain() throws {
        final class Answers: NSObject, SZPasswordDelegate {
            weak var archive: SZArchive?
            var password = "secret"
            var questions = 0
            func passwordForArchive(atPath path: String) -> String? {
                if let known = archive?.password { return known }
                questions += 1
                return password
            }
        }
        let locked = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appendingPathComponent("Fixtures/secret.7z").path
        let path = (try tempDir("locked") as NSString).appendingPathComponent("a.7z")
        try FileManager.default.copyItem(atPath: locked, toPath: path)
        let answers = Answers()
        let archive = try XCTUnwrap(try SZFolder.folder(forPath: path, passwordDelegate: answers).archive)
        answers.archive = archive
        XCTAssertEqual(answers.questions, 1)

        // Any other failure keeps it.
        archive.close()
        try FileManager.default.removeItem(atPath: path)
        XCTAssertThrowsError(try archive.reopen())
        XCTAssertEqual(archive.password, "secret")

        let source = (try tempDir("other-src") as NSString).appendingPathComponent("other.txt")
        try "other".write(toFile: source, atomically: true, encoding: .utf8)
        let options = SZUpdateOptions(archivePath: path)
        options.formatName = "7z"
        options.password = "other"
        options.properties = [SZUpdateProperty(name: "he", value: "on")]
        _ = try update(options, [source])
        answers.password = "other"
        XCTAssertThrowsError(try archive.reopen())
        XCTAssertEqual(answers.questions, 1)
        try archive.reopen()
        XCTAssertEqual(answers.questions, 2)
        XCTAssertEqual(archive.password, "other")

        // Known to the archive only: it was opened without one.
        let plain = try makeArchive("7z")
        let second = Answers()
        second.password = "secret"
        let opened = try XCTUnwrap(try SZFolder.folder(forPath: plain, passwordDelegate: second).archive)
        second.archive = opened
        opened.password = "old"
        opened.close()
        try FileManager.default.removeItem(atPath: plain)
        try FileManager.default.copyItem(atPath: locked, toPath: plain)
        XCTAssertThrowsError(try opened.reopen())
        XCTAssertEqual(second.questions, 0)
        try opened.reopen()
        XCTAssertEqual(second.questions, 1)
    }

    func testAReopenCanBeCancelled() throws {
        let folder = try SZFolder.folder(forPath: try makeArchive(), passwordDelegate: nil)
        let archive = try XCTUnwrap(folder.archive)
        archive.close()
        let progress = RecordingProgress()
        progress.cancelAfterFiles = 0
        progress.progressSetOperationResult(.OK, path: "", isEncrypted: false)     // cancelled from now on
        XCTAssertThrowsError(try archive.reopen(progress: progress)) {
            XCTAssertEqual(($0 as NSError).code, SZError.Code.cancelled.rawValue)
        }
        XCTAssertTrue(folder.isGone)
        try archive.reopen()
        XCTAssertEqual(names(folder), ["a.txt", "b.txt", "c.txt", "sub"])
    }

    /// The archive's own new file is known from before it is read, so a change during that is noticed.
    func testAChangeWhileTheUpdatedArchiveIsReadIsNotOverwritten() throws {
        let archive = try makeArchive()
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let progress = Meanwhile(.reopening) { [self] in
            let other = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
            try other.deleteItems(at: [NSNumber(value: try index("c.txt", other))], progress: nil)
        }
        try folder.deleteItems(at: [NSNumber(value: try index("a.txt", folder))], progress: progress)
        XCTAssertTrue(progress.ran)
        XCTAssertNil(progress.error)
        XCTAssertThrowsError(try folder.deleteItems(at: [NSNumber(value: try index("b.txt", folder))], progress: nil)) {
            XCTAssertTrue($0.localizedDescription.contains("“shared.zip” was changed"), $0.localizedDescription)
        }
    }

    /// One of two items of one name is saved twice, after a cancelled update of the archive.
    func testAnItemWithATwinIsSavedAgainAndAgain() throws {
        let archive = try makeArchiveWithTwins()
        let folder = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let edited = try open("a.txt", in: folder)
        let cancel = Meanwhile(cancels: true) {}
        XCTAssertThrowsError(try folder.createFolder(named: "new", progress: cancel))
        for text in ["edited", "edited again"] {
            try edit(edited, text)
            // Saved once more while the update runs: that is for the next one.
            let saves = Meanwhile(.moving) { [self] in try edit(edited, "saved meanwhile") }
            try SZTempOpen.updateItem(of: edited, in: folder, progress: saves)
            XCTAssertTrue(saves.ran)
            try folder.loadItems()
            let texts = try (0..<folder.itemCount).map { i -> String in
                let file = try SZTempOpen.extractItem(at: i, of: folder, archiveFilePath: nil, archiveLevelCount: 1,
                                                      zoneMode: .none, progress: nil)
                defer { SZTempOpen.removeTemporaryDirectory(atPath: file.directoryPath) }
                return try String(contentsOfFile: file.filePath, encoding: .utf8)
            }
            XCTAssertEqual(Set(texts), [text, "other"])
        }
    }

    /// The flat view lists a/inner.zip and b/inner.zip: a changed copy goes back into its own item.
    func testANestedArchiveGoesBackIntoItsOwnItemOfTheFlatView() throws {
        let source = try tempDir("inner-src") as NSString
        let inner = try makeArchive()
        for sub in ["a", "b"] {
            try FileManager.default.createDirectory(atPath: source.appendingPathComponent(sub), withIntermediateDirectories: true)
            try FileManager.default.copyItem(atPath: inner, toPath: source.appendingPathComponent(sub + "/inner.zip"))
        }
        try "x".write(toFile: source.appendingPathComponent("0.txt"), atomically: true, encoding: .utf8)
        let outer = (try tempDir("inner-out") as NSString).appendingPathComponent("outer.7z")
        let options = SZUpdateOptions(archivePath: outer)
        options.formatName = "7z"
        _ = try update(options, ["0.txt", "a", "b"].map(source.appendingPathComponent))

        let flat = try SZFolder.folder(forPath: outer, passwordDelegate: nil)
        flat.flatMode = true
        try flat.loadItems()
        func item(_ path: String) throws -> Int {
            try XCTUnwrap((0..<flat.itemCount).first { flat.prefixOfItem(at: $0) + flat.nameOfItem(at: $0) == path }, path)
        }
        let nested = try SZArchiveOpener.openArchive(in: flat, itemIndex: try item("b/inner.zip"), formatHint: nil,
                                                     passwordDelegate: nil)
        let root = try nested.rootFolder()
        try root.deleteItems(at: [NSNumber(value: try index("a.txt", root))], progress: nil)
        XCTAssertTrue(nested.tempFileWasChanged)
        try flat.deleteItems(at: [NSNumber(value: try item("0.txt"))], progress: nil)
        try flat.loadItems()
        try nested.writeBackIntoOuterFolder(progress: nil)
        XCTAssertEqual(flat.prefixOfItem(at: nested.outerItemIndex), "b/")

        for (path, hasA) in [("a/inner.zip", true), ("b/inner.zip", false)] {
            let check = try SZArchiveOpener.openArchive(in: flat, itemIndex: try item(path), formatHint: nil, passwordDelegate: nil)
            XCTAssertEqual(names(try check.rootFolder()).contains("a.txt"), hasA, path)
        }
    }

    /// The archive cannot be opened again after a cancelled or failed update: no folder may read the
    /// freed listing, and none is left closed when it is still there.
    func testACancelledUpdateLeavesTheFoldersUsable() throws {
        let archive = try makeArchive()
        let root = try SZFolder.folder(forPath: archive, passwordDelegate: nil)
        let sub = try root.bindToFolder(named: "sub")
        for allowed in 0..<40 {
            let progress = StopLater(after: allowed)
            let file = try open("x.txt", in: sub)
            do { try SZTempOpen.updateItem(of: file, in: sub, progress: progress) } catch {}
            XCTAssertEqual(names(root), ["a.txt", "b.txt", "c.txt", "sub"], "stopped after \(allowed)")
            XCTAssertEqual(names(sub), ["a.txt", "x.txt"], "stopped after \(allowed)")
            try root.loadItems()
        }
    }

    /// Answers "stop" once `after` polls have passed.
    private final class StopLater: NSObject, SZProgressDelegate {
        private var left: Int
        init(after: Int) { left = after }
        func progressSetTotal(_ total: UInt64) {}
        func progressSetCompleted(_ completed: UInt64) {}
        func progressSetRatioInfo(inSize: UInt64, outSize: UInt64) {}
        func progressSetCurrentFile(_ path: String, isDirectory: Bool) {}
        func progressSetNumFilesProcessed(_ numFiles: UInt64) {}
        func progressAskOverwriteExisting(_ existName: String, existTime: Date?, existSize: NSNumber?,
                                          newName: String, newTime: Date?, newSize: NSNumber?,
                                          suggestedName: AutoreleasingUnsafeMutablePointer<NSString?>?) -> SZOverwriteAnswer { .cancel }
        func progressAskPassword(forPath path: String) -> String? { nil }
        func progressShowMessage(_ message: String) {}
        func progressSetOperationResult(_ result: SZOperationResult, path: String, isEncrypted: Bool) {}
        func progressCheckBreak() -> Bool { left -= 1; return left < 0 }
    }
}
