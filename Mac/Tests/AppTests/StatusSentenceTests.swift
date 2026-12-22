// StatusSentenceTests.swift -- the status bar sentence (PanelStatusSentence.swift).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class StatusSentenceTests: AppHostTestCase {

    private func b(_ n: UInt64) -> String { StatusTerm.bytes(n) }

    func testFolderSentences() {
        let en = StatusTerm.english
        var f = PanelStatusFacts(total: 13, selected: 0, selectedSize: 0, isArchive: false, available: 182_000_000_000)
        XCTAssertEqual(f.sentence(en), "13 items · \(b(182_000_000_000)) available")
        f.selected = 1; f.selectedSize = 296
        XCTAssertEqual(f.sentence(en), "1 of 13 selected · \(b(296)) · \(b(182_000_000_000)) available")
        var damaged = PanelStatusFacts(total: 1, selected: 0, selectedSize: 0, isArchive: true)
        damaged.size = 1
        damaged.packSize = .max
        XCTAssertFalse(damaged.sentence(en).isEmpty)          // must not trap
        f = PanelStatusFacts(total: 1, selected: 0, selectedSize: 0, isArchive: false)
        XCTAssertEqual(f.sentence(en), "1 item", "no free space known yet: left out")
        var plural = en
        plural["selectedOne"] = nil
        XCTAssertTrue(PanelStatusFacts(total: 13, selected: 1, selectedSize: 0, isArchive: false).sentence(plural)
                        .hasPrefix("1 of 13 selected"), "no singular text: the plural one")
    }

    func testArchiveSentences() {
        let en = StatusTerm.english
        var f = PanelStatusFacts(total: 27, selected: 0, selectedSize: 0, isArchive: true,
                                 files: 24, folders: 3, size: 1000, packSize: 650, available: 5)
        XCTAssertEqual(f.sentence(en), "24 files, 3 folders · \(b(1000)) → \(b(650)) (65 %)",
                       "no free space inside an archive")
        f.packSize = nil
        XCTAssertEqual(f.sentence(en), "24 files, 3 folders · \(b(1000))")
        f = PanelStatusFacts(total: 1, selected: 0, selectedSize: 0, isArchive: true, files: 1, folders: 0)
        XCTAssertEqual(f.sentence(en), "1 file")
    }

    /// The status texts' lang IDs are fixed (the LangMac files hold them in this layout).
    func testStatusLangIDs() {
        XCTAssertEqual(StatusTerm.langID("selected"), 10_100)
        XCTAssertEqual(StatusTerm.langID("available"), 10_101)
        XCTAssertEqual(StatusTerm.langID("item.zero"), 10_102)
        XCTAssertEqual(StatusTerm.langID("file.one"), 10_109)
        XCTAssertEqual(StatusTerm.langID("folder.other"), 10_119)
        XCTAssertEqual(StatusTerm.langID("selectedOne"), 10_120)
        XCTAssertNil(StatusTerm.langID("item.several"))
    }

    /// The noun takes the plural form of the count in each language (CLDR).
    func testPluralForms() {
        func cat(_ n: Int, _ code: String) -> String { PluralRule.category(of: n, language: code) }
        XCTAssertEqual([1, 2, 5, 21, 22, 25, 11, 112].map { cat($0, "ru") }, ["one", "few", "many", "one", "few", "many", "many", "many"])
        XCTAssertEqual([1, 2, 5, 21, 22].map { cat($0, "pl") }, ["one", "few", "many", "many", "few"])
        XCTAssertEqual([1, 2, 5].map { cat($0, "cs") }, ["one", "few", "other"])
        XCTAssertEqual([1, 2, 3, 5, 101].map { cat($0, "sl") }, ["one", "two", "few", "other", "one"])
        XCTAssertEqual([0, 1, 2, 3, 11, 100].map { cat($0, "ar") }, ["zero", "one", "two", "few", "many", "other"])
        XCTAssertEqual([0, 1, 2].map { cat($0, "fr") }, ["one", "one", "other"])
        XCTAssertEqual([1, 2].map { cat($0, "ja") }, ["other", "other"])
        XCTAssertEqual([1, 2, 20].map { cat($0, "ro") }, ["one", "few", "other"])
        XCTAssertEqual([1, 2].map { cat($0, "de") }, ["one", "other"])

        defer { useLanguage("-") }
        useLanguage("ru")
        let ru = StatusTerm.current
        XCTAssertNotNil(ru)
        let f = PanelStatusFacts(total: 3, selected: 0, selectedSize: 0, isArchive: false)
        let g = PanelStatusFacts(total: 5, selected: 0, selectedSize: 0, isArchive: false)
        XCTAssertNotEqual(f.sentence(ru).replacingOccurrences(of: "3", with: ""),
                          g.sentence(ru).replacingOccurrences(of: "5", with: ""), "ru: 3 and 5 take different forms")
        useLanguage("fr")
        XCTAssertTrue(PanelStatusFacts(total: 13, selected: 1, selectedSize: 0, isArchive: false).sentence()
                        .hasPrefix("1 sur 13 sélectionné ·"), "Finder's singular form")
        XCTAssertTrue(PanelStatusFacts(total: 13, selected: 2, selectedSize: 0, isArchive: false).sentence()
                        .hasPrefix("2 sur 13 sélectionnés"))
        useLanguage("hu")
        XCTAssertTrue(PanelStatusFacts(total: 13, selected: 1, selectedSize: 0, isArchive: false).sentence()
                        .hasPrefix("13 közül 1 kijelölve"), "the count and total in the language's order")
        useLanguage("lt")
        XCTAssertNil(StatusTerm.current, "no LangMac/lt.txt: the Windows text")
        useLanguage("de")
        XCTAssertEqual(PanelStatusFacts(total: 1, selected: 0, selectedSize: 0, isArchive: false).sentence(), "1 Objekt")
        XCTAssertTrue(PanelStatusFacts(total: 2, selected: 1, selectedSize: 0, isArchive: false).sentence()
                        .hasPrefix("1 von 2 ausgewählt"))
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
