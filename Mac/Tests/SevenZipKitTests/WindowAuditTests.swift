// WindowAuditTests.swift -- the layout audit of the app-hosted tests (AppTests/WindowAudit.swift)
// looks inside the selected page of a tab view. The windows here are never ordered in.

import AppKit
import XCTest

final class WindowAuditTests: XCTestCase {

    /// A 400 x 300 window with a borderless tab view of two pages, like Options.
    private func makeWindow(selected: [NSView], unselected: [NSView] = []) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let tabs = NSTabView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        tabs.tabViewType = .noTabsNoBorder
        for (label, controls) in [("First", selected), ("Second", unselected)] {
            let item = NSTabViewItem(identifier: label)
            item.label = label
            let page = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            controls.forEach(page.addSubview)
            item.view = page
            tabs.addTabViewItem(item)
        }
        window.contentView?.addSubview(tabs)
        tabs.selectTabViewItem(at: 0)
        return window
    }

    private func button(_ title: String, _ frame: NSRect) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.frame = frame
        return button
    }

    func testACleanPageHasNoDefects() {
        let window = makeWindow(selected: [button("A", NSRect(x: 20, y: 20, width: 100, height: 24)),
                                           button("B", NSRect(x: 140, y: 20, width: 100, height: 24))])
        XCTAssertEqual(WindowAudit.defects(window, name: "clean"), [])
    }

    func testAControlOfTheSelectedPageThatLeavesTheWindowIsFound() {
        let window = makeWindow(selected: [button("A", NSRect(x: 350, y: 20, width: 100, height: 24))])
        let defects = WindowAudit.defects(window, name: "clipped")
        // AppKit's own subviews of the button may be reported too.
        XCTAssertTrue(defects.first?.hasPrefix("CLIPPED clipped > tabs > page \"First\" > button") ?? false, "\(defects)")
    }

    func testControlsOfTheSelectedPageThatCoverEachOtherAreFound() {
        let window = makeWindow(selected: [button("A", NSRect(x: 20, y: 20, width: 100, height: 24)),
                                           button("B", NSRect(x: 90, y: 20, width: 100, height: 24))])
        let defects = WindowAudit.defects(window, name: "overlap")
        XCTAssertEqual(defects.count, 1, "\(defects)")
        XCTAssertTrue(defects.first?.hasPrefix("OVERLAP") ?? false, "\(defects)")
    }

    func testAnUnselectedPageIsNotAudited() {
        let window = makeWindow(selected: [], unselected: [button("A", NSRect(x: 350, y: 20, width: 100, height: 24))])
        XCTAssertEqual(WindowAudit.defects(window, name: "unselected"), [])
    }
}
