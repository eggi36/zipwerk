// CompressLayoutTests.swift -- IDD_COMPRESS 4000 laid out the Mac way: name, place, format, level,
// password and the Mac-files box in view, every technical control under "More Options"
// (remembered), the confirming button named "Create", or "Add" for an archive that is there (01b §4.19).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class CompressLayoutTests: AppHostTestCase {

    override func tearDown() {
        Settings.setBool(false, CompressDialogController.moreOptionsKey)
        super.tearDown()
    }

    private func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    private func shown(_ window: NSWindow) -> [NSView] {
        views(window.contentView!).filter { !$0.isHiddenOrHasHiddenAncestor && $0.visibleRect.height > 0 }
    }

    private func present(_ body: @escaping (NSWindow) -> Void) {
        let fixtures = TestPaths.fixtures
        var input = CompressDialogInput()
        input.directoryPrefix = fixtures + "/"
        input.archiveBaseName = fixtures + "/test"
        input.itemPaths = [TestPaths.fixture("test.7z")]
        XCTAssertTrue(ModalProbe.present(timeout: 60, { _ = CompressDialogController.run(input) }, inspect: body))
    }

    private func texts(_ views: [NSView]) -> [String] {
        views.compactMap { ($0 as? NSTextField)?.stringValue } + views.compactMap { ($0 as? NSButton)?.title }
    }

    /// A change of the dictionary fills the thread and block-size lists again (their Auto lines
    /// change) and keeps what was chosen in them (SaveOptionsInMem, CompressDialog.cpp:1383-1404).
    func testChangingTheDictionaryKeepsThreadsAndNonSolid() {
        present { window in
            func popup(_ title: String) -> NSPopUpButton? {
                self.views(window.contentView!).compactMap { $0 as? NSPopUpButton }
                    .first { $0.itemTitles.contains(title) }
            }
            func choose(_ title: String, in popup: NSPopUpButton?) {
                popup?.selectItem(withTitle: title)
                popup?.sendAction(popup?.action, to: popup?.target)
            }
            guard let format = popup("7z") else { return XCTFail("no format list") }
            choose("7z", in: format)
            let dictionary = popup("3840 MB"), solid = popup("Non-solid"), threads = popup("2")
            choose("2", in: threads)
            choose("Non-solid", in: solid)
            choose("16 MB", in: dictionary)
            XCTAssertEqual(dictionary?.titleOfSelectedItem, "16 MB")
            XCTAssertEqual(threads?.titleOfSelectedItem, "2")
            XCTAssertEqual(solid?.titleOfSelectedItem, "Non-solid")
        }
    }

    func testBasicsInViewAndTheRestUnderMoreOptions() {
        present { window in
            let basics = self.texts(self.shown(window))
            // fixtures/test.7z is there already, so the confirming button says Add, not Create.
            for text in ["Save As:", "Where:", "Format:", "Level:", "Password:", "Choose…", "Add", "Cancel",
                         "More Options", CompressDialogController.excludeMacResourceForksTitle] {
                XCTAssertTrue(basics.contains(text), "\(text) in \(basics)")
            }
            XCTAssertFalse(basics.contains("OK"), "\(basics)")
            XCTAssertFalse(basics.contains("Dictionary size:"), "technical options are folded: \(basics)")
            XCTAssertFalse(self.views(window.contentView!).contains { $0 is WinGroupBox }, "no boxes")
            let compact = window.frame
            self.shot(window, "compress-mac")

            let disclosure = self.views(window.contentView!).compactMap { $0 as? NSButton }
                .first { $0.accessibilityIdentifier() == "compressMoreOptions" }!
            disclosure.performClick(nil)
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(window.frame.height, compact.height + 100)
            // the top edge stays, unless the screen has no room below: then it moves up, never down
            XCTAssertGreaterThanOrEqual(window.frame.maxY, compact.maxY - 1, "the top edge stays")
            let all = self.texts(self.shown(window))
            for text in ["Compression method:", "Dictionary size:", "Word size:", "Solid Block size:",
                         "Number of CPU threads:", "Split to volumes, bytes:", "Parameters:", "Update mode:",
                         "Path mode:", "Encryption method:", "Create SFX archive", "Compress shared files",
                         "Delete files after compression", "Options"] {
                XCTAssertTrue(all.contains(text), "\(text) under More Options: \(all)")
            }
            XCTAssertTrue(Settings.bool(CompressDialogController.moreOptionsKey), "remembered")
            self.shot(window, "compress-mac-more")
        }
        present { window in
            XCTAssertTrue(self.texts(self.shown(window)).contains("Dictionary size:"), "opens as it was left")
        }
    }

    /// A format change keeps the password typed so far, whether it is shown or not (01b §4.23,
    /// UpdatePasswordControl).
    func testAFormatChangeKeepsThePassword() {
        let show = Settings.compressShowPassword
        defer { Settings.compressShowPassword = show }
        for shown in [true, false] {
            Settings.compressShowPassword = shown
            present { window in
                let all = self.views(window.contentView!)
                guard let field = all.compactMap({ $0 as? NSTextField }).first(where: {
                          !$0.isHiddenOrHasHiddenAncestor && $0.accessibilityIdentifier() == "compressPassword" }),
                      let formats = all.compactMap({ $0 as? NSPopUpButton }).first(where: {
                          $0.itemTitles.contains("7z") && $0.itemTitles.contains("zip") }) else {
                    return XCTFail("no password field or format list")
                }
                field.stringValue = "secret"
                let other = formats.titleOfSelectedItem == "zip" ? "7z" : "zip"
                formats.selectItem(withTitle: other)
                NSApp.sendAction(formats.action!, to: formats.target, from: formats)
                XCTAssertEqual(field.stringValue, "secret", "shown: \(shown)")
            }
        }
    }

    private func shot(_ window: NSWindow, _ name: String) {
        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? FileManager.default.createDirectory(atPath: TestPaths.screenshots, withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: TestPaths.screenshots).appendingPathComponent("\(name).png"))
    }
}
