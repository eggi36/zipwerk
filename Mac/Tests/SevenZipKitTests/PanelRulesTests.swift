// PanelRulesTests.swift -- small rules of the panel (PanelLogic.swift): the selection mask of a
// path, the target of a drop, the name a rename gives, the keys that belong to a text.

import XCTest

final class PanelRulesTests: XCTestCase {

    private func row(_ name: String, folder: Bool, index: Int = 0) -> PanelRow {
        PanelRow(engineIndex: index, name: name, displayName: name, isDirectory: folder, size: 0)
    }

    func testMaskOnlyWhenNothingHasTheName() {
        let existing: Set<String> = ["/d/What now?", "/d/a*.zip"]
        func mask(_ path: String) -> String? { PanelMask.selectionMask(inPath: path) { existing.contains($0) } }
        XCTAssertEqual(mask("/d/*.txt"), "*.txt")
        XCTAssertEqual(mask("/d/x?"), "x?")
        XCTAssertNil(mask("/d/plain"))
        XCTAssertNil(mask("/d/What now?"), "a folder that exists")
        XCTAssertNil(mask("/d/a*.zip"), "an archive that exists")
        XCTAssertNil(mask("/d/a.zip/What?/"), "a folder's own path, here inside an archive")
        XCTAssertNil(mask("/d/What now?/sub/"))
        XCTAssertNil(PanelMask.selectionMask(inPath: "~/x?") { $0 == NSHomeDirectory() + "/x?" }, "the tilde is expanded")
    }

    func testDropTarget() {
        let rows = [PanelRow.parent, row("sub", folder: true), row("a.txt", folder: false, index: 1)]
        XCTAssertEqual(PanelRules.dropTarget(row: 1, rows: rows, isArchive: false), 1)
        XCTAssertEqual(PanelRules.dropTarget(row: 0, rows: rows, isArchive: false), -1)
        XCTAssertEqual(PanelRules.dropTarget(row: 2, rows: rows, isArchive: false), -1)
        XCTAssertEqual(PanelRules.dropTarget(row: 9, rows: rows, isArchive: false), -1)
        XCTAssertEqual(PanelRules.dropTarget(row: 1, rows: rows, isArchive: true), -1,
                       "inside an archive a drop goes to the open folder")
    }

    func testWhatADropCanMove() {
        func can(_ from: String?, _ to: String?, readOnly: Bool = false) -> Bool {
            PanelRules.canMoveDrop(fromArchive: from != nil, sourceIsReadOnly: readOnly, toArchive: to != nil,
                                   sameArchive: from == to)
        }
        XCTAssertTrue(can(nil, nil))
        XCTAssertTrue(can(nil, "/a.zip"))
        XCTAssertTrue(can("/a.zip", "/b.zip"))
        XCTAssertFalse(can("/a.zip", nil), "the engine cannot move an item to disk")
        XCTAssertFalse(can("/a.zip", "/a.zip"))
        XCTAssertFalse(can("/a.xar", "/b.zip", readOnly: true), "the originals could not be deleted")
    }

    func testRenameWithoutAChange() {
        XCTAssertNil(PanelRules.newName(typed: " notes.txt", old: " notes.txt"))
        XCTAssertNil(PanelRules.newName(typed: "Icon\r", old: "Icon\r"))
        XCTAssertNil(PanelRules.newName(typed: "  ", old: "a"))
        XCTAssertNil(PanelRules.newName(typed: "a ", old: "a"))
        XCTAssertEqual(PanelRules.newName(typed: "notes.txt", old: " notes.txt"), "notes.txt")
        XCTAssertEqual(PanelRules.newName(typed: "b ", old: "a"), "b")
    }

    func testOptionKeysThatTypeACharacter() {
        for key in ["5", "%", "l", " "] { XCTAssertTrue(PanelRules.optionKeyTypes(key), key) }
        for key in ["\r", "\t", "\u{1B}", "\u{7F}", "\u{F700}", "\u{F70F}", ""] {
            XCTAssertFalse(PanelRules.optionKeyTypes(key), key.debugDescription)
        }
        XCTAssertFalse(PanelRules.optionKeyTypes(nil))
    }
}
