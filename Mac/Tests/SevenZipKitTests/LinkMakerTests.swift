// LinkMakerTests.swift -- File > Link... replaces what is at "Link from" only by a link that could
// be made (LinkMaker.swift).

import XCTest

final class LinkMakerTests: XCTestCase {

    private var root = ""
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = (NSTemporaryDirectory() as NSString).appendingPathComponent("linkmaker-\(UUID().uuidString)")
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(atPath: root) }

    private func path(_ name: String) -> String { root + "/" + name }

    private func create(_ from: String, to: String, hard: Bool) throws {
        try LinkMaker.create(at: path(from), hard: hard, target: path(to), resolvedTarget: path(to))
    }

    private func names() throws -> [String] { try fm.contentsOfDirectory(atPath: root).sorted() }

    func testTheTargetItselfIsNeverReplaced() throws {
        XCTAssertTrue(fm.createFile(atPath: path("empty"), contents: Data()))
        try fm.createDirectory(atPath: path("folder"), withIntermediateDirectories: false)
        try fm.createSymbolicLink(atPath: path("alias"), withDestinationPath: path("empty"))
        for hard in [true, false] {
            XCTAssertThrowsError(try create("empty", to: "empty", hard: hard))
            XCTAssertThrowsError(try create("empty", to: "alias", hard: hard), "the target leads to it")
        }
        XCTAssertThrowsError(try create("folder", to: "folder", hard: false))
        XCTAssertThrowsError(try create("folder/", to: "folder", hard: false))
        XCTAssertEqual(try names(), ["alias", "empty", "folder"])
        XCTAssertEqual(try fm.attributesOfItem(atPath: path("empty"))[.type] as? FileAttributeType, .typeRegular)
        XCTAssertEqual(try fm.attributesOfItem(atPath: path("folder"))[.type] as? FileAttributeType, .typeDirectory)
    }

    /// A target that is reached through the link itself is gone with the link.
    func testATargetBelowTheLinkIsRefused() throws {
        try fm.createDirectory(atPath: path("v1/sub"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: path("current"), withDestinationPath: "v1")
        XCTAssertThrowsError(try create("current", to: "current/sub", hard: false))
        // the same way through an alias of the parent folder
        try fm.createSymbolicLink(atPath: path("parent"), withDestinationPath: root)
        XCTAssertThrowsError(try create("current", to: "parent/current/sub", hard: false))
        XCTAssertThrowsError(try create("parent/current", to: "current/sub", hard: false))
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("current")), "v1")
        try create("current", to: "v1/sub", hard: false)
        XCTAssertThrowsError(try create("new", to: "new/sub", hard: false), "nothing there yet")
    }

    /// The target goes through another link that leads to this one, or round in circles.
    func testATargetThatNeedsTheLinkIsRefused() throws {
        try fm.createDirectory(atPath: path("v1/sub"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: path("current"), withDestinationPath: "v1")
        try fm.createSymbolicLink(atPath: path("alias"), withDestinationPath: "current")
        try fm.createSymbolicLink(atPath: path("far"), withDestinationPath: path("alias"))
        try fm.createSymbolicLink(atPath: path("loop"), withDestinationPath: "loop")
        try fm.createSymbolicLink(atPath: path("other"), withDestinationPath: "v1")
        for target in ["alias/sub", "alias", "far/sub", "loop/sub"] {
            XCTAssertThrowsError(try create("current", to: target, hard: false), target) {
                XCTAssertEqual(($0 as NSError).code, Int(ELOOP), target)
            }
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("current")), "v1")
        }
        try create("current", to: "other/sub", hard: false)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("current")), path("other/sub"))
    }

    /// The same when nothing is at the link's place yet and the other link waits for it.
    func testANewLinkThatClosesACircleIsRefused() throws {
        try fm.createSymbolicLink(atPath: path("waiting"), withDestinationPath: "new")
        for target in ["waiting", "waiting/sub"] {
            XCTAssertThrowsError(try create("new", to: target, hard: false), target) {
                XCTAssertEqual(($0 as NSError).code, Int(ELOOP), "nothing is there that could exist already")
            }
        }
        XCTAssertThrowsError(try create("new", to: "new", hard: true)) {
            XCTAssertEqual(($0 as NSError).code, Int(ENOENT))
        }
        try create("new", to: "elsewhere", hard: false)
        XCTAssertEqual(try names(), ["new", "waiting"])
    }

    func testATargetBelowTheLinkInAnotherCaseIsRefused() throws {
        try fm.createDirectory(atPath: path("v1/sub"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: path("current"), withDestinationPath: "v1")
        try XCTSkipUnless(fm.fileExists(atPath: path("CURRENT")), "a case-sensitive volume")
        XCTAssertThrowsError(try create("current", to: "Current/sub", hard: false))
        XCTAssertThrowsError(try create("new", to: "NEW/sub", hard: false), "nothing there yet")
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("current")), "v1")
    }

    func testAFailedLinkLeavesWhatWasThere() throws {
        XCTAssertTrue(fm.createFile(atPath: path("empty"), contents: Data()))
        try fm.createSymbolicLink(atPath: path("old"), withDestinationPath: "somewhere")
        XCTAssertThrowsError(try create("old", to: "missing", hard: true))
        XCTAssertThrowsError(try create("empty", to: "missing", hard: true))
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("old")), "somewhere")
        XCTAssertEqual(try names(), ["empty", "old"], "nothing removed, no temporary link left")
    }

    func testALinkAnEmptyFileAndAnEmptyFolderAreReplaced() throws {
        try Data("x".utf8).write(to: URL(fileURLWithPath: path("target")))
        try fm.createDirectory(atPath: path("dir"), withIntermediateDirectories: false)
        XCTAssertTrue(fm.createFile(atPath: path("file"), contents: Data()))
        try fm.createDirectory(atPath: path("folder"), withIntermediateDirectories: false)
        try fm.createSymbolicLink(atPath: path("link"), withDestinationPath: "old")

        try create("file", to: "target", hard: true)
        try create("link", to: "target", hard: false)
        try create("folder", to: "dir", hard: false)
        try create("new", to: "target", hard: true)
        XCTAssertEqual(try fm.attributesOfItem(atPath: path("target"))[.referenceCount] as? Int, 3)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("link")), path("target"))
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: path("folder")), path("dir"))
        XCTAssertEqual(try names(), ["dir", "file", "folder", "link", "new", "target"])
    }

    func testAFolderWithContentsIsKept() throws {
        try Data("x".utf8).write(to: URL(fileURLWithPath: path("target")))
        try fm.createDirectory(atPath: path("folder/inner"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try create("folder", to: "target", hard: false))
        XCTAssertTrue(fm.fileExists(atPath: path("folder/inner")))
    }
}
