// ThemeTests.swift -- the theme scope (ai/reports/theme.md): Options > macOS (Theme, Show
// grid lines), the forced Light / Dark themes through the setting, the contrast of every text in
// the main window and the dialogs under each, the screenshots, and the first-launch Finder
// integration decision (pure logic, no PlugInKit call ever reaches the machine).

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class ThemeTests: AppHostTestCase {

    override var screenshotPrefix: String { "theme" }

    private var controllers: [MainWindowController] = []
    private var savedTheme: String?
    private var savedShowGrid: Bool?
    private var savedNumPanels = 1
    private var savedPanelPath: String?
    private var savedListMode = 3
    private var savedLastPage = 0
    private var savedAppearance: NSAppearance?

    override func setUpWithError() throws {
        try super.setUpWithError()
        savedTheme = Settings.string(Settings.Key.theme)
        savedShowGrid = Settings.hasKey(Settings.Key.showGrid) ? Settings.showGrid : nil
        savedNumPanels = Settings.numPanels
        savedPanelPath = Settings.panelPath(0)
        savedListMode = Settings.listMode(0)
        savedLastPage = Settings.optionsLastPage
        savedAppearance = NSApp.appearance
    }

    override func tearDown() {
        while NSApp.modalWindow != nil { NSApp.abortModal() }
        if let window = OptionsWindowController.shared.window, window.isVisible { ModalProbe.close(window) }
        for controller in controllers { controller.window?.close() }
        controllers = []
        Settings.setString(savedTheme, Settings.Key.theme)
        if let savedShowGrid { Settings.showGrid = savedShowGrid } else { Settings.removeKey(Settings.Key.showGrid) }
        Settings.numPanels = savedNumPanels
        Settings.setPanelPath(savedPanelPath, 0)
        Settings.setListMode(savedListMode, 0)
        Settings.optionsLastPage = savedLastPage
        NSApp.appearance = savedAppearance
        super.tearDown()
    }

    // MARK: - helpers

    private func views<T: NSView>(_ type: T.Type, in view: NSView?) -> [T] {
        guard let view else { return [] }
        return ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// The part of `frame` the field's text covers, by its alignment.
    static func textRect(_ frame: NSRect, _ field: NSTextField) -> NSRect {
        var rect = frame
        let w = min(rect.width, field.intrinsicContentSize.width)
        switch field.alignment {
        case .right: rect.origin.x = rect.maxX - w
        case .center: rect.origin.x = rect.midX - w / 2
        default: break
        }
        rect.size.width = w
        return rect
    }

    private func force(_ theme: AppTheme) {
        Settings.theme = theme                      // AppTheme follows the key at once
        XCTAssertEqual(NSApp.appearance?.name, theme.appearance?.name, "\(theme) applied")
    }

    private func makeWindow() -> MainWindowController {
        Settings.numPanels = 1
        Settings.setListMode(3, 0)
        let controller = MainWindowController()
        controllers.append(controller)
        controller.window?.setContentSize(NSSize(width: 900, height: 520))
        controller.showWindow(nil)
        let panel = controller.focusedPanel
        var done = false
        panel.navigate(to: TestPaths.fixtures) { _ in done = true }
        XCTAssertTrue(wait(for: "fixtures listed") { done && !panel.rows.isEmpty })
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        return controller
    }

    private func openOptions() throws -> (OptionsWindowController, NSWindow, NSTabView) {
        let controller = OptionsWindowController.shared
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(ModalProbe.present({ OptionsWindowController.showOptions() }) { _ in })
        let tabs = try XCTUnwrap(views(NSTabView.self, in: window.contentView).first)
        return (controller, window, tabs)
    }

    private func page<T: OptionsPageBase>(_ type: T.Type, _ tabs: NSTabView) throws -> T {
        try XCTUnwrap(tabs.tabViewItems.compactMap { $0.viewController as? T }.first)
    }

    private func shot(_ window: NSWindow, _ name: String) {
        guard let data = DlgSnap.png(window) else { return XCTFail("no image for \(name)") }
        try? FileManager.default.createDirectory(atPath: TestPaths.screenshots, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: TestPaths.screenshots).appendingPathComponent("theme-\(name).png"))
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = "theme-\(name).png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Every enabled, visible text of `window` -- labels, check boxes, radio buttons, drop-down
    /// titles -- against what is drawn behind it: WCAG contrast >= 4.5.
    private func checkTexts(in window: NSWindow, _ what: String, minimum: Int = 3) {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        var measured = 0
        for field in views(NSTextField.self, in: window.contentView) {
            guard !field.isHiddenOrHasHiddenAncestor, field.isEnabled, !field.stringValue.isEmpty,
                  field.frame.width > 4, field.alphaValue > 0.5,
                  field.textColor != .disabledControlTextColor, !(field is NSComboBox),
                  !(field.textColor?.isEqual(NSColor.secondaryLabelColor) ?? false) else { continue }
            // only a field shown whole (not a list row scrolled under its clip view)
            let rect = Self.textRect(field.bounds, field)
            guard field.visibleRect.insetBy(dx: -1, dy: -1).contains(rect.insetBy(dx: 0, dy: 2)) else { continue }
            guard let m = ContrastProbe.measure(field, rect) else { continue }
            if m.text == m.background { continue }                 // nothing drawn (clipped out)
            measured += 1
            XCTAssertGreaterThanOrEqual(m.ratio, 4.5, "\(what): '\(field.stringValue)' \(m.text) on \(m.background)")
        }
        for button in views(NSButton.self, in: window.contentView) {
            guard !button.isHiddenOrHasHiddenAncestor, button.isEnabled, !button.title.isEmpty,
                  button.frame.width > 30 else { continue }
            let isPopup = button is NSPopUpButton
            let role = button.accessibilityRole()
            let isCheck = !isPopup && (role == .checkBox || role == .radioButton)
            if !isPopup, !isCheck { continue }                      // push buttons: AppKit's own bezel
            var rect = button.bounds
            if isCheck { rect.origin.x += 18; rect.size.width -= 18 }
            else { rect = rect.insetBy(dx: 4, dy: 4); rect.size.width -= 17 }
            guard rect.width > 4, let m = ContrastProbe.measure(button, rect) else { continue }
            measured += 1
            XCTAssertGreaterThanOrEqual(m.ratio, 4.5, "\(what): '\(button.title)' \(m.text) on \(m.background)")
        }
        XCTAssertGreaterThanOrEqual(measured, minimum, "\(what): texts measured")
    }

    // MARK: - the setting

    /// System is the default (absent or unknown); every choice, System included, is stored.
    func testThemeSettingDefaultsToSystemAndAppliesAtOnce() {
        Settings.removeKey(Settings.Key.theme)
        XCTAssertEqual(Settings.theme, .system, "absent = System")
        force(.dark)
        XCTAssertEqual(Settings.string(Settings.Key.theme), "dark")
        force(.light)
        XCTAssertEqual(Settings.string(Settings.Key.theme), "light")
        force(.system)
        XCTAssertEqual(Settings.string(Settings.Key.theme), "system", "System is stored, so it survives the default")
        XCTAssertNil(NSApp.appearance, "System leaves the appearance to macOS")
        XCTAssertEqual(Settings.theme, .system)
        Settings.setString("bogus", Settings.Key.theme)
        XCTAssertEqual(Settings.theme, .system, "an unknown value reads as the default")
        // A test reset replaces the domain and posts keyless notifications: the theme follows.
        Settings.setString("dark", Settings.Key.theme)
        NSApp.appearance = nil
        Settings.notifyAllGroups()
        XCTAssertEqual(NSApp.appearance?.name, .darkAqua, "re-applied after a domain reset")
    }

    // MARK: - Options > macOS

    // MARK: - Show grid lines

    func testGridLinesAreOffByDefaultAndOnlyOnTheSettingsPage() throws {
        Settings.removeKey(Settings.Key.showGrid)
        force(.light)
        XCTAssertFalse(Settings.showGrid, "LVS_EX_GRIDLINES off on a fresh install")
        let main = makeWindow()
        let panel = main.focusedPanel
        panel.applyListSettings()
        XCTAssertEqual(panel.tableView.gridStyleMask, [], "the list draws no grid by default")
        XCTAssertEqual(gridInk(panel), 0, "no grid pixels by default")

        let (controller, window, tabs) = try openOptions()
        let settings = try page(OptionsSettingsPage.self, tabs)
        let settingsBox = try XCTUnwrap(views(NSButton.self, in: settings.view).first { $0.tag == 2505 })
        XCTAssertEqual(settingsBox.state, .off)
        XCTAssertEqual(views(NSButton.self, in: settings.view).filter { $0.title == settingsBox.title }.count, 1,
                       "one grid box, also with the macOS rows on the page")
        XCTAssertFalse(tabs.tabViewItems.contains { $0.label == "macOS" }, "no macOS tab any more")

        // On screen a change applies at once; the probe has closed the window, so the test commits
        // as closing it would.
        settingsBox.performClick(nil)                      // on
        controller.applyChangedPages()
        XCTAssertTrue(Settings.showGrid)
        XCTAssertTrue(wait(for: "grid on in the panel") { panel.tableView.gridStyleMask != [] })
        XCTAssertGreaterThan(gridInk(panel), 0, "Apply redraws the list with grid lines")

        settingsBox.performClick(nil)                      // off
        controller.applyChangedPages()
        XCTAssertFalse(Settings.showGrid)
        XCTAssertTrue(wait(for: "grid off in the panel") { panel.tableView.gridStyleMask == [] })
        XCTAssertEqual(gridInk(panel), 0, "Apply redraws the list without them: \(gridInkInfo)")

        // persisted, and a fresh open shows it
        Settings.showGrid = true
        ModalProbe.close(window)
        let (_, _, tabs2) = try openOptions()
        let box2 = try XCTUnwrap(views(NSButton.self, in: try page(OptionsSettingsPage.self, tabs2).view).first { $0.tag == 2505 })
        XCTAssertEqual(box2.state, .on)
    }

    /// Pixels on the first column's right edge that differ from the row background 10 pt to the
    /// left of it (the rows are striped, so "not white" is no grid), over the listed rows.
    private var gridInkInfo = ""

    private func gridInk(_ panel: PanelViewController) -> Int {
        let table = panel.tableView
        panel.listFocusOverride = false
        table.deselectAll(nil)
        table.layoutSubtreeIfNeeded()
        table.display()
        let rows = table.rect(ofRow: max(0, table.numberOfRows - 1)).maxY
        let column = table.rect(ofColumn: 0)
        let strip = NSRect(x: column.maxX - 2, y: 0, width: 3, height: rows)
        let pixels = ContrastProbe.pixels(of: table, in: strip)
        let background = ContrastProbe.pixels(of: table, in: strip.offsetBy(dx: -10, dy: 0))
        panel.listFocusOverride = nil
        let ink = zip(pixels, background).filter { !$0.0.isClose(to: $0.1, tolerance: 6) }.map(\.0)
        gridInkInfo = "mask=\(table.gridStyleMask.rawValue) strip=\(strip) colours=\(Set(ink).prefix(6)) window=\(table.window?.title ?? "nil") rows=\(table.numberOfRows)"
        return ink.count
    }

    // MARK: - fits

    // MARK: - forced themes: contrast + screenshots

    func testMainWindowIsReadableInBothForcedThemes() throws {
        continueAfterFailure = true
        let main = makeWindow()
        let window = try XCTUnwrap(main.window)
        for theme in [AppTheme.light, .dark] {
            force(theme)
            // The window takes NSApp's new appearance on a later pass of the run loop when the
            // Mac itself is in the other mode.
            let wanted: NSAppearance.Name = theme == .dark ? .darkAqua : .aqua
            XCTAssertTrue(wait(for: "the window in \(theme)") {
                window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == wanted
            })
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            checkTexts(in: window, "main \(theme)", minimum: 1)
            // the list's cells, the header titles, the toolbar labels
            let panel = main.focusedPanel
            panel.listFocusOverride = true
            panel.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            panel.refreshSelectionAppearance()
            let table = panel.tableView
            table.layoutSubtreeIfNeeded()
            var cells = 0
            for r in 0..<min(4, table.numberOfRows) {
                for c in 0..<table.numberOfColumns {
                    guard let field = (table.view(atColumn: c, row: r, makeIfNecessary: false) as? NSTableCellView)?.textField,
                          !field.stringValue.isEmpty else { continue }
                    let rect = Self.textRect(field.convert(field.bounds, to: table), field)
                    guard table.visibleRect.contains(rect), let m = ContrastProbe.measure(table, rect) else { continue }
                    cells += 1
                    XCTAssertGreaterThanOrEqual(m.ratio, 4.5, "\(theme) row \(r) '\(field.stringValue)': \(m.text) on \(m.background)")
                }
            }
            XCTAssertGreaterThan(cells, 4)
            if let header = table.headerView {
                for c in 0..<min(3, table.numberOfColumns) {
                    let rect = header.headerRect(ofColumn: c).insetBy(dx: 4, dy: 3)
                    guard let m = ContrastProbe.measure(header, rect) else { continue }
                    XCTAssertGreaterThanOrEqual(m.ratio, 4.5, "\(theme) header \(c): \(m.text) on \(m.background)")
                }
            }
            // the address field's text
            let combo = panel.pathCombo
            if let m = ContrastProbe.measure(combo, combo.bounds.insetBy(dx: 30, dy: 4)) {
                XCTAssertGreaterThanOrEqual(m.ratio, 4.5, "\(theme) address: \(m.text) on \(m.background)")
            }
            panel.listFocusOverride = nil
            shot(window, "main-\(theme.rawValue)")
        }
    }

    func testDialogsAreReadableInBothForcedThemes() throws {
        continueAfterFailure = true
        try SZCodecs.loadCodecs()
        let fixtures = TestPaths.fixtures, archive = TestPaths.fixture("test.7z")
        for theme in [AppTheme.light, .dark] {
            force(theme)
            // Options: every page, and the macOS tab's screenshots
            let (controller, window, tabs) = try openOptions()
            for index in 0..<controller.pageCount {
                controller.selectPage(index)
                window.contentView?.layoutSubtreeIfNeeded()
                checkTexts(in: window, "Options page \(index) \(theme)", minimum: 1)
            }
            controller.selectPage(4)                        // Settings, with the macOS rows
            // quicklook: the host carries no QuickLook.appex, so its box is disabled ("This copy of
            // 7-Zip has no Quick Look extension."). The screenshot shows what an installed copy
            // shows: this copy's extension registered, never elected -- on (QuickLookPreviewTests).
            let mac = try page(OptionsSettingsPage.self, tabs)
            let savedRunner = FinderExtensionControl.runner
            FinderExtensionControl.runner = { args in
                args.first == "-m" ? (0, " " + "    io.github.eggi36.zipwerk.QuickLook(1.2.0)\tX\t2026\t"
                                      + "/Applications/Zipwerk.app/Contents/PlugIns/QuickLook.appex\n") : (0, "")
            }
            mac.quickLookAppexPath = "/Applications/Zipwerk.app/Contents/PlugIns/QuickLook.appex"
            var stateRead = false
            mac.refreshQuickLookState { stateRead = true }
            XCTAssertTrue(wait(for: "Quick Look state") { stateRead })
            FinderExtensionControl.runner = savedRunner
            XCTAssertTrue(mac.quickLookBox.isEnabled)
            XCTAssertEqual(mac.quickLookBox.state, .on, "on by default in an installed copy")
            shot(window, "options-settings-\(theme.rawValue)")
            ModalProbe.close(window)
            // Add to Archive
            var input = CompressDialogInput()
            input.directoryPrefix = fixtures + "/"
            input.archiveBaseName = "test"
            input.itemPaths = [archive]
            // With "More Options" open, so the method, dictionary and other rows are measured too.
            let more = Settings.bool(CompressDialogController.moreOptionsKey)
            Settings.setBool(true, CompressDialogController.moreOptionsKey)
            defer { Settings.setBool(more, CompressDialogController.moreOptionsKey) }
            XCTAssertTrue(ModalProbe.present(timeout: 60, { _ = CompressDialogController.run(input) }) { w in
                self.checkTexts(in: w, "Compress \(theme)", minimum: 10)
                if theme == .dark { self.shot(w, "compress-dark") }
            })
            // a message box
            XCTAssertTrue(ModalProbe.present({
                _ = WinMessageBox.run("Theme test: " + archive, caption: "7-Zip", buttons: .yesNoCancel,
                                      icon: .question, owner: nil)
            }) { w in
                self.checkTexts(in: w, "message box \(theme)", minimum: 0)
                if let text = self.views(NSTextField.self, in: w.contentView).first,
                   let m = ContrastProbe.measure(text, text.bounds) {
                    XCTAssertGreaterThanOrEqual(m.ratio, 4.5, "message box text \(theme): \(m.text) on \(m.background)")
                }
                if theme == .dark { self.shot(w, "msgbox-dark") }
            })
            // progress (the 7zG-mode window too)
            // with "Details" open, so the Windows values are measured too
            Settings.setBool(true, ProgressDialog.detailsKey)
            let progress = ProgressDialog(title: "Extracting", showCompressionInfo: true)
            Settings.setBool(false, ProgressDialog.detailsKey)
            var snapshot = ProgressSnapshot()
            snapshot.totalBytes = 4 << 20
            snapshot.completedBytes = 1 << 20
            snapshot.status = .extracting
            snapshot.elapsed = 1
            progress.update(snapshot)
            progress.window.makeKeyAndOrderFront(nil)
            checkTexts(in: progress.window, "progress \(theme)", minimum: 3)
            progress.window.orderOut(nil)
        }
    }

    // MARK: - first launch Finder integration (pure decision; no pluginkit)

    private func env(_ change: (inout FirstLaunchIntegration.Environment) -> Void = { _ in }) -> FirstLaunchIntegration.Environment {
        var e = FirstLaunchIntegration.Environment(
            testSupport: false, xctestLoaded: false, bundleIdentifier: "io.github.eggi36.zipwerk",
            bundlePath: "/Applications/Zipwerk.app", homeDirectory: "/Users/someone",
            hasEmbeddedAppex: true, markerSet: false, cascadedDefined: false)
        change(&e)
        return e
    }

    func testFirstLaunchDecision() {
        typealias F = FirstLaunchIntegration
        XCTAssertEqual(F.decide(env()), .enable, "fresh, installed in /Applications")
        XCTAssertEqual(F.decide(env { $0.bundlePath = "/Users/someone/Applications/Zipwerk.app" }), .enable, "~/Applications")
        XCTAssertEqual(F.decide(env { $0.bundlePath = "/Applications/Utilities/Zipwerk.app" }), .enable, "a subfolder")
        XCTAssertEqual(F.decide(env { $0.markerSet = true }), .alreadyDone, "only once")
        XCTAssertEqual(F.decide(env { $0.cascadedDefined = true }), .alreadyDone, "the user chose already")
        for path in ["/Volumes/7-Zip/Zipwerk.app", "/Users/someone/Downloads/Zipwerk.app",
                     "/Users/someone/src/7zip/Mac/build/Debug/Zipwerk.app",
                     "/private/var/folders/xy/T/AppTranslocation/ABC/d/Zipwerk.app",
                     "/ApplicationsX/Zipwerk.app"] {
            guard case .deferred = F.decide(env { $0.bundlePath = path }) else { XCTFail("\(path) must defer"); continue }
        }
        for e in [env { $0.testSupport = true }, env { $0.xctestLoaded = true },
                  env { $0.bundleIdentifier = "io.github.eggi36.zipwerk-host" },
                  env { $0.bundleIdentifier = "io.github.eggi36.zipwerk-p1" },
                  env { $0.bundleIdentifier = nil }, env { $0.hasEmbeddedAppex = false },
                  env { $0.testSupport = true; $0.markerSet = false }] {
            guard case .skip = F.decide(e) else { XCTFail("\(e) must skip"); continue }
        }
        // This very process (the test host) never qualifies.
        guard case .skip = F.decide(F.currentEnvironment()) else { return XCTFail("the test host must skip") }
    }

    func testFirstLaunchRunWritesOnceAndNeverReenables() {
        let marker = FirstLaunchIntegration.markerKey
        let savedMarker = Settings.hasKey(marker)
        let savedCascaded = Settings.cascadedMenu
        defer {
            if savedMarker { Settings.setBool(true, marker) } else { Settings.removeKey(marker) }
            Settings.cascadedMenu = savedCascaded
        }
        Settings.removeKey(marker)
        Settings.cascadedMenu = nil
        var elections = 0
        // fresh: cascaded on, marker set, the PlugInKit half called once
        var e = env { $0.cascadedDefined = Settings.cascadedMenu != nil; $0.markerSet = Settings.hasKey(marker) }
        XCTAssertEqual(FirstLaunchIntegration.run(e) { elections += 1 }, .enable)
        XCTAssertEqual(elections, 1)
        XCTAssertEqual(Settings.cascadedMenu, true)
        XCTAssertTrue(Settings.hasKey(marker))
        // the user unticks Cascaded; the next launches leave it alone
        Settings.cascadedMenu = false
        e = env { $0.cascadedDefined = Settings.cascadedMenu != nil; $0.markerSet = Settings.hasKey(marker) }
        XCTAssertEqual(FirstLaunchIntegration.run(e) { elections += 1 }, .alreadyDone)
        XCTAssertEqual(elections, 1, "never re-enabled")
        XCTAssertEqual(Settings.cascadedMenu, false)
        // a deferred (DMG) launch writes nothing
        Settings.removeKey(marker)
        Settings.cascadedMenu = nil
        e = env { $0.bundlePath = "/Volumes/7-Zip/Zipwerk.app" }
        guard case .deferred = FirstLaunchIntegration.run(e, elect: { elections += 1 }) else { return XCTFail("defer") }
        XCTAssertFalse(Settings.hasKey(marker))
        XCTAssertNil(Settings.cascadedMenu)
        XCTAssertEqual(elections, 1)
    }

    /// The PlugInKit half with the runner replaced: which commands it would send.
    func testFirstLaunchElectionCommands() throws {
        let saved = FinderExtensionControl.runner
        defer { FinderExtensionControl.runner = saved }
        let scratch = (TestPaths.artifacts as NSString).appendingPathComponent("theme-\(UUID().uuidString)/Zipwerk.app/Contents/PlugIns")
        defer { try? FileManager.default.removeItem(atPath: ((scratch as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent) }
        for name in ["FinderSync", "QuickActionExtract", "QuickActionCompress"] {
            try FileManager.default.createDirectory(atPath: scratch + "/\(name).appex", withIntermediateDirectories: true)
        }
        let appex = FinderExtensionControl.canonical(scratch + "/FinderSync.appex")
        var calls: [[String]] = []
        FinderExtensionControl.runner = { args in
            calls.append(args)
            if args.first == "-m", args.contains("io.github.eggi36.zipwerk.QuickActionExtract") {
                return (0, "+    io.github.eggi36.zipwerk.QuickActionExtract(26.03)\tX\t2026\t/Volumes/Old/Zipwerk.app/Contents/PlugIns/QuickActionExtract.appex\n")
            }
            if args.first == "-m", args.contains(FinderExtensionControl.identifier) {
                return (0, "+    \(FinderExtensionControl.identifier)(26.03)\tX\t2026\t\(appex)\n")
            }
            return (0, "")
        }
        FirstLaunchIntegration.electAll(embeddedPath: appex)
        XCTAssertTrue(calls.contains(["-e", "use", "-i", FinderExtensionControl.identifier]), "\(calls)")
        for id in FirstLaunchIntegration.quickActionIdentifiers {
            XCTAssertTrue(calls.contains(["-e", "use", "-i", id]), "\(id) elected")
        }
        XCTAssertTrue(calls.contains(["-r", "/Volumes/Old/Zipwerk.app/Contents/PlugIns/QuickActionExtract.appex"]),
                      "another copy's Quick Action removed")
        XCTAssertTrue(calls.contains { $0.first == "-a" && $0.last?.hasSuffix("QuickActionCompress.appex") == true })
    }
}
