// StatusSentenceTests.swift -- the status bar sentence (PanelStatusSentence.swift).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class StatusSentenceTests: AppHostTestCase {

    private func b(_ n: UInt64) -> String { StatusTerm.bytes(n) }

    func testFolderSentences() {
        let en = ["item": "1 item", "items": "%1 items", "selected": "%1 of %2 selected",
                  "available": "%1 available", "file": "1 file", "files": "%1 files",
                  "folder": "1 folder", "folders": "%1 folders"]
        var f = PanelStatusFacts(total: 13, selected: 0, selectedSize: 0, isArchive: false, available: 182_000_000_000)
        XCTAssertEqual(f.sentence(en), "13 items · \(b(182_000_000_000)) available")
        f.selected = 1; f.selectedSize = 296
        XCTAssertEqual(f.sentence(en), "1 of 13 selected · \(b(296)) · \(b(182_000_000_000)) available")
        f = PanelStatusFacts(total: 1, selected: 0, selectedSize: 0, isArchive: false)
        XCTAssertEqual(f.sentence(en), "1 item", "no free space known yet: left out")
    }

    func testArchiveSentences() {
        let en = ["item": "1 item", "items": "%1 items", "selected": "%1 of %2 selected",
                  "available": "%1 available", "file": "1 file", "files": "%1 files",
                  "folder": "1 folder", "folders": "%1 folders"]
        var f = PanelStatusFacts(total: 27, selected: 0, selectedSize: 0, isArchive: true,
                                 files: 24, folders: 3, size: 1000, packSize: 650, available: 5)
        XCTAssertEqual(f.sentence(en), "24 files, 3 folders · \(b(1000)) → \(b(650)) (65 %)",
                       "no free space inside an archive")
        f.packSize = nil
        XCTAssertEqual(f.sentence(en), "24 files, 3 folders · \(b(1000))")
        f = PanelStatusFacts(total: 1, selected: 0, selectedSize: 0, isArchive: true, files: 1, folders: 0)
        XCTAssertEqual(f.sentence(en), "1 file")
    }

    func testOtherLanguagesKeepTheirWindowsText() {
        let f = PanelStatusFacts(total: 13, selected: 2, selectedSize: 2048, isArchive: false, available: 10,
                                 windowsSelectedText: "2 / 13 objet(s) sélectionné(s)")
        // The free space is named (IDS_PROP_FREE_SPACE 1057), so it is not read as a second size.
        XCTAssertEqual(f.sentence(nil), "2 / 13 objet(s) sélectionné(s) · \(b(2048)) · "
                       + Bidi.labelValue(Lang.text(1057, "Free Space"), b(10)))
    }

    func testThePanelShowsTheSentenceCentred() throws {
        let controller = MainWindowController()
        controller.showWindow(nil)
        defer { controller.window?.close() }
        let panel = controller.focusedPanel
        var done = false
        panel.navigate(to: TestPaths.fixtures) { _ in done = true }
        XCTAssertTrue(wait(for: "listed") { done && !panel.rows.isEmpty })
        XCTAssertTrue(wait(for: "free space", timeout: 20) { panel.availableSpace != nil },
                      "path \(panel.snapshot?.fullPath ?? "-"), sentence '\(panel.statusSentence.stringValue)'")
        XCTAssertTrue(panel.statusSentence.stringValue.contains("·"), panel.statusSentence.stringValue)
        let sentence = panel.statusSentence
        XCTAssertFalse(sentence.isHidden)
        XCTAssertEqual(sentence.alignment, .center)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let bar = try XCTUnwrap(sentence.superview)
        XCTAssertEqual(sentence.frame.midX, bar.bounds.midX, accuracy: 1.5)
        XCTAssertTrue(panel.statusSections.allSatisfy(\.isHidden), "the Windows parts are not shown")
    }
}
