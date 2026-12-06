// ExtractLayoutTests.swift -- IDD_EXTRACT 3400 laid out the Mac way: labels on the left, the
// destination with a folder icon and "Choose…", the password without a box, the confirming button
// named after the action (01b §4.25). Every Windows control is still there.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class ExtractLayoutTests: AppHostTestCase {

    private func views(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    private func present(_ body: @escaping (NSWindow) -> Void) {
        var options = ExtractDialog.Options()
        options.directoryPath = TestPaths.fixtures + "/test/"
        options.archivePath = TestPaths.fixture("test.7z")
        XCTAssertTrue(ModalProbe.present({ _ = ExtractDialog.run(options) }, inspect: body))
    }

    func testMacLayoutKeepsEveryControl() {
        present { window in
            let all = self.views(window.contentView!)
            let buttons = all.compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor }
            let titles = buttons.map(\.title)
            XCTAssertTrue(titles.contains("Extract"), "the confirming button is named after the action: \(titles)")
            XCTAssertFalse(titles.contains("OK"), "\(titles)")
            XCTAssertTrue(titles.contains("Choose…"), "\(titles)")
            XCTAssertTrue(titles.contains("Into new folder:"), "\(titles)")
            XCTAssertTrue(titles.contains("Eliminate duplication of root folder"), "\(titles)")
            XCTAssertTrue(buttons.contains { $0.bezelStyle == .helpButton }, "Help is the round ?")
            XCTAssertFalse(all.contains { $0 is WinGroupBox }, "no box round the password")
            let labels = all.compactMap { $0 as? NSTextField }.filter { !$0.isEditable && !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue)
            for text in ["Destination:", "Paths:", "Existing files:", "Password:"] {
                XCTAssertTrue(labels.contains(text), "\(text) in \(labels)")
            }
            // the history combo, both popups and the password field are there and usable
            XCTAssertEqual(all.compactMap { $0 as? WinComboBox }.first?.stringValue, TestPaths.fixtures + "/")
            XCTAssertEqual(all.compactMap { $0 as? NSPopUpButton }.count, 2)
            XCTAssertTrue(all.contains { $0 is NSSecureTextField && !$0.isHiddenOrHasHiddenAncestor })
            // labels right-aligned against their controls, buttons at the bottom right
            let ok = buttons.first { $0.title == "Extract" }!, cancel = buttons.first { $0.title == "Cancel" }!
            let okFrame = ok.convert(ok.bounds, to: nil), cancelFrame = cancel.convert(cancel.bounds, to: nil)
            XCTAssertGreaterThan(okFrame.minX, cancelFrame.maxX, "Extract to the right of Cancel")
            XCTAssertEqual(window.contentView!.bounds.width - okFrame.maxX, DialogKit.margin, accuracy: 2)
            self.shot(window, "extract-mac")
        }
    }

    func testChoosingTheSubfolderBoxShowsTheNameField() {
        present { window in
            let all = self.views(window.contentView!)
            let box = all.compactMap { $0 as? NSButton }.first { $0.title == "Into new folder:" }!
            let name = all.compactMap { $0 as? NSTextField }.first { $0.stringValue == "test/" }
            XCTAssertNotNil(name, "the archive's folder name is in the field")
            let wasOn = box.state == .on
            box.performClick(nil)
            XCTAssertEqual(name?.isHidden, wasOn)
            box.performClick(nil)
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
