// NativeDialogsTests.swift -- no dialog keeps the Windows look (the user's request, 2026-12-06):
// no "..." browse button, no group box, the Options pages laid out with Auto Layout, and every
// control a page had before still on it.

import XCTest
import AppKit
@testable import SevenZipAppHost

final class NativeDialogsTests: AppHostTestCase {

    private func all(_ view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(all)
    }

    func testOptionsPagesHaveNoWindowsPieces() {
        let controller = OptionsWindowController.shared
        guard let window = controller.window else { return XCTFail("no Options window") }
        _ = ModalProbe.present({ OptionsWindowController.showOptions() }) { _ in }
        defer { ModalProbe.close(window) }
        for index in 0..<controller.pageCount {
            controller.selectPage(index)
            window.contentView?.layoutSubtreeIfNeeded()
            guard let content = window.contentView else { return XCTFail("no content") }
            let views = all(content)
            let buttons = views.compactMap { $0 as? NSButton }
            XCTAssertFalse(buttons.contains { $0.title == "..." }, "page \(index) has a \"...\" button")
            XCTAssertFalse(views.contains { $0 is WinGroupBox && !$0.isHidden }, "page \(index) has a group box")
            // Every visible control lies inside the window.
            for view in views where !view.isHiddenOrHasHiddenAncestor && view is NSControl
                && view.enclosingScrollView == nil {
                let frame = view.convert(view.bounds, to: nil)
                XCTAssertTrue(content.bounds.insetBy(dx: -1, dy: -1).contains(frame),
                              "page \(index): \(type(of: view)) \(frame) outside \(content.bounds)")
            }
        }
    }

    func testFoldersPageOffersChoose() {
        let controller = OptionsWindowController.shared
        guard let window = controller.window else { return XCTFail("no Options window") }
        _ = ModalProbe.present({ OptionsWindowController.showOptions() }) { _ in }
        defer { ModalProbe.close(window) }
        controller.selectPage(2)                                  // IDD_FOLDERS
        let titles = all(window.contentView!).compactMap { ($0 as? NSButton)?.title }
        XCTAssertTrue(titles.contains(MacForm.chooseTitle()), "\(titles)")
        controller.selectPage(3)                                  // IDD_EDIT: three "Choose…"
        let editor = all(window.contentView!).compactMap { ($0 as? NSButton)?.title }
        XCTAssertEqual(editor.filter { $0 == MacForm.chooseTitle() }.count, 3)
    }
}
