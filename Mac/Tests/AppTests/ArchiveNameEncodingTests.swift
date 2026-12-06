// ArchiveNameEncodingTests.swift -- Options > Settings, "File names in old archives"
// (ArchiveNameEncoding.swift, OptionsMacSettings.swift): the pop-up shows the stored choice,
// Apply writes the one picked, Automatic removes the key, and the row fits on the page without
// overlapping its neighbours. The engine side is NameCodePageTests (SevenZipKitTests).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class ArchiveNameEncodingTests: AppHostTestCase {

    override var screenshotPrefix: String { "names" }

    private var saved: Int?

    override func setUpWithError() throws {
        try super.setUpWithError()
        saved = Settings.optionalInteger(SZSettingsKeyArchiveNameCodePage)
    }

    override func tearDown() {
        if let window = OptionsWindowController.shared.window, window.isVisible { ModalProbe.close(window) }
        Settings.setOptionalInteger(saved, SZSettingsKeyArchiveNameCodePage)
        super.tearDown()
    }

    private func views<T: NSView>(_ type: T.Type, in view: NSView?) -> [T] {
        guard let view else { return [] }
        return ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    private func settingsPage() throws -> (OptionsWindowController, NSWindow, OptionsSettingsPage) {
        let controller = OptionsWindowController.shared
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(ModalProbe.present({ OptionsWindowController.showOptions() }) { _ in })
        let tabs = try XCTUnwrap(views(NSTabView.self, in: window.contentView).first)
        let page = try XCTUnwrap(tabs.tabViewItems.compactMap { $0.viewController as? OptionsSettingsPage }.first)
        controller.selectPage(tabs.tabViewItems.firstIndex { $0.viewController === page } ?? 4)
        window.contentView?.layoutSubtreeIfNeeded()
        return (controller, window, page)
    }

    func testThePickerShowsAndStoresTheChoice() throws {
        Settings.archiveNameCodePage = 936
        let (controller, window, page) = try settingsPage()
        XCTAssertEqual(page.namesPopup.selectedItem?.tag, 936, "the stored choice is shown")
        XCTAssertEqual(page.namesPopup.item(at: 0)?.tag, ArchiveNameEncoding.automatic)
        XCTAssertTrue(page.namesPopup.item(at: 0)?.title.contains("\(SZSettings.systemArchiveNameCodePage)") ?? false,
                      "Automatic names the code page it stands for")

        page.namesPopup.selectItem(withTag: 932)
        page.namesChosen(nil)
        controller.applyChangedPages()
        XCTAssertEqual(Settings.archiveNameCodePage, 932)
        XCTAssertEqual(SZSettings.integer(forKey: SZSettingsKeyArchiveNameCodePage, defaultValue: 0), 932,
                       "the engine reads the same key")

        page.namesPopup.selectItem(at: 0)
        page.namesChosen(nil)
        controller.applyChangedPages()
        XCTAssertFalse(SZSettings.hasKey(SZSettingsKeyArchiveNameCodePage), "Automatic removes the key")

        // The row: label left of the pop-up, both inside the page, no overlap with the rows
        // above (Theme) and below (Quick Look).
        let form = try XCTUnwrap(page.namesPopup.superview)
        let label = page.namesLabel.frame, popup = page.namesPopup.frame
        XCTAssertLessThanOrEqual(label.maxX, popup.minX)
        XCTAssertLessThanOrEqual(popup.maxX, form.bounds.maxX)
        XCTAssertFalse(popup.intersects(page.themePopup.frame))
        XCTAssertFalse(popup.intersects(page.quickLookBox.frame))
        XCTAssertFalse(page.quickLookBox.frame.intersects(page.resetButton.frame))
        shot(window, "options-settings")
        ModalProbe.close(window)
    }

    private func shot(_ window: NSWindow, _ name: String) {
        guard let data = DlgSnap.png(window) else { return XCTFail("no image for \(name)") }
        try? FileManager.default.createDirectory(atPath: TestPaths.screenshots, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: TestPaths.screenshots).appendingPathComponent("names-\(name).png"))
    }
}
