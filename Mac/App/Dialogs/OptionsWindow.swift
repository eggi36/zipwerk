// OptionsWindow.swift -- the Options window (Tools > Options, IDM_OPTIONS 900): the macOS
// equivalent of 7zFM's property sheet, OptionsDialog.cpp:13-50 / 01b-fm-dialogs-settings.md
// section 4.22. One NSTabView with the Windows page order and the Windows page titles
// (LangString_OnlyFromLangFile(IDD_*) with the .rc caption as fallback), OK / Cancel / Apply /
// Help, and per-page change tracking so a page writes only what the user touched.
//
// Windows property sheets apply per page: Apply and OK run every changed page's OnApply, a page
// that returns "invalid" keeps the sheet open on that page, and a page that has already been
// applied is not rolled back by Cancel. This window behaves the same way.

import Cocoa
import SevenZipKit

// MARK: - Page protocol

/// One property-sheet page.
protocol OptionsPage: AnyObject {
    /// `IDD_*` resource id -- also the lang id of the tab title.
    var pageID: UInt32 { get }
    /// The `.rc` caption, used when the lang file has no string for `pageID`.
    var fallbackTitle: String { get }
    /// `7-zip.chm` topic of the page's Help button (OnNotifyHelp).
    var helpTopic: String { get }
    /// OnInit: (re)load the stored values into the controls.
    func pageDidLoad()
    /// OnApply: write the changed values. false = PSNRET_INVALID (stay on this page).
    func applyPage() -> Bool
    /// Whether anything on the page changed since the last apply (Changed()).
    var pageIsChanged: Bool { get }
    /// Undo anything the page applied live (only the Language page does that).
    func cancelPage()
    /// Re-read every Lang string (the Language page switched language).
    func relabelPage()
}

/// Base class for the pages: an NSViewController that reports changes to the window.
class OptionsPageBase: NSViewController, OptionsPage {

    weak var owner: OptionsWindowController?

    var pageID: UInt32 { 0 }
    var fallbackTitle: String { "" }
    var helpTopic: String { "fm/options.htm" }

    private(set) var wasChanged = false
    var pageIsChanged: Bool { wasChanged }

    /// Set while pageDidLoad() fills the controls, so the control callbacks do not mark the page
    /// changed (CPropertyPage::_initMode).
    var initMode = false

    /// The page's client area: the .rc template IDD_* (316 x 296 DLU = 474 x 481 px), flipped; the
    /// page's content starts at its top (`installMac`).
    override func loadView() {
        view = RcFormView(frame: NSRect(origin: .zero, size: OptionsWindowController.pageSize))
    }

    /// Puts `content` (laid out with MacForm) at the top of the page, across its width: the Mac
    /// layout of the IDD_* template (the user asked for no Windows look, 2026-12-06).
    func installMac(_ content: NSView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
        ])
    }

    /// Changed(): enables the Apply button.
    func changed() {
        guard !initMode else { return }
        wasChanged = true
        owner?.pageControlDidChange()
    }

    func clearChanged() { wasChanged = false }

    func pageDidLoad() {}
    func applyPage() -> Bool { true }
    func cancelPage() {}
    func relabelPage() {}

    /// Runs `body` with change tracking suppressed.
    func withoutChangeTracking(_ body: () -> Void) {
        let old = initMode
        initMode = true
        body()
        initMode = old
    }
}

// MARK: - Small control factory (dialog controls keep their Windows resource id in a comment)

enum OptionsUI {

    static func label(_ langID: UInt32, _ fallback: String) -> NSTextField {
        NSTextField(labelWithString: Lang.text(langID, fallback))
    }

    static func checkbox(_ langID: UInt32, _ fallback: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: Lang.text(langID, fallback), target: target, action: action)
        b.tag = Int(langID)
        return b
    }

    static func radio(_ langID: UInt32, _ fallback: String, _ target: AnyObject, _ action: Selector) -> NSButton {
        let b = NSButton(radioButtonWithTitle: Lang.text(langID, fallback), target: target, action: action)
        b.tag = Int(langID)
        return b
    }

    /// The browse button next to a path field: "Choose…" for Windows' "...".
    static func browseButton(_ target: AnyObject, _ action: Selector) -> NSButton {
        let b = NSButton(title: MacForm.chooseTitle(), target: target, action: action)
        b.bezelStyle = .rounded
        return b
    }

    static func textField(_ target: AnyObject, _ action: Selector) -> NSTextField {
        let f = NSTextField(string: "")
        f.target = target
        f.action = action
        f.isEditable = true
        f.isSelectable = true
        f.usesSingleLineMode = true
        f.cell?.lineBreakMode = .byTruncatingHead
        return f
    }

    /// A report-style list view (SysListView32) the Mac way: an inset list with alternating
    /// rows in a bezelled scroll view, full-row selection.
    static func listTable(_ table: NSTableView, header: Bool) -> NSScrollView {
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.allowsColumnReordering = false
        if !header { table.headerView = nil }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        return scroll
    }

    static func column(_ id: String, _ title: String, width: CGFloat, alignment: NSTextAlignment = .left) -> NSTableColumn {
        let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        c.title = title
        c.width = width
        c.minWidth = 10
        c.resizingMask = [.userResizingMask, .autoresizingMask]
        c.headerCell.alignment = alignment
        return c
    }

    /// A list cell: the list font, `inset` px from the column's aligned edge (LVCFMT_LEFT text is
    /// 6 px in, as in the main list, PanelMetrics).
    static func cellText(_ text: String, alignment: NSTextAlignment = .left) -> NSTableCellView {
        let cell = NSTableCellView()
        let field = NSTextField(labelWithString: text)
        field.font = PanelMetrics.listFont
        field.alignment = alignment
        field.lineBreakMode = .byTruncatingTail
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        cell.textField = field
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

// MARK: - The window

final class OptionsWindowController: NSWindowController, NSWindowDelegate, NSTabViewDelegate, NSToolbarDelegate {

    static var shared: OptionsWindowController {
        if let instance { return instance }
        let fresh = OptionsWindowController()
        instance = fresh
        return fresh
    }
    private static var instance: OptionsWindowController?

    // The property sheet as 7zFM 26.03 shows it (dlgfeel-data/win/dlg-options-*.txt): a fixed
    // 494 x 550 client area (no WS_THICKFRAME), the tab control at 6,7 482x507, the page at
    // 10,29 474x481 (the IDD_* templates' 316 x 296 DLU), and the four 75 x 23 buttons at y 520.
    // sffont: the horizontal metrics are stretched by DLU.scaleX with the pages (316 DLU wide), so
    // a wider dialog font keeps Windows' proportions; at scale 1 they are the pixels above.
    static var pageWidth: CGFloat { DLU.x(316) }
    static var clientSize: NSSize {
        // native-look: a Settings window -- the page with a 20 pt margin and a strip for Help.
        NSSize(width: pageWidth + 40, height: 481 + 10 + 44)
    }
    /// native-look: the Mac look's page area (no tabs; the toolbar switches the pages).
    static var macPageRect: NSRect { NSRect(x: 20, y: 10, width: pageWidth, height: 481) }
    static var pageRect: NSRect { NSRect(x: 10, y: 29, width: pageWidth, height: 481) }
    static var pageSize: NSSize { pageRect.size }
    /// native-look: the toolbar symbol of each page (System Settings style pane switcher).
    private static func macSymbol(_ page: OptionsPageBase) -> String {
        switch page.pageID {
        case 2200: return "archivebox"                          // IDD_SYSTEM: file associations
        case 2300: return "contextualmenu.and.cursorarrow"      // IDD_MENU: the "7-Zip" context menu
        case 2400: return "folder"                              // IDD_FOLDERS
        case 2103: return "square.and.pencil"                   // IDD_EDIT
        case 2500: return "gearshape"                           // IDD_SETTINGS
        case 2101: return "globe"                               // IDD_LANG
        default: return "gearshape"
        }
    }

    private let tabView = NSTabView()
    private var pages: [OptionsPageBase] = []
    private let helpButton = NSButton()
    private var languageWasChanged = false      // CLangPage::LangWasChanged

    init() {
        // Not resizable: a property sheet has a fixed frame (user finding 14).
        // native-look: a Settings window can be minimised (HIG "Settings").
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.clientSize),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = Lang.text(2100, "Options")     // IDS_OPTIONS 2100
        window.tabbingMode = .disallowed
        TestAnimations.apply(to: window)
        InactiveWindowAnimations.adopt(window)
        window.isReleasedWhenClosed = false          // the controller reuses it on every open
        super.init(window: window)
        window.delegate = self
        buildContent()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Tools > Options (IDM_OPTIONS 900).
    static func showOptions() {
        let controller = shared
        let wasVisible = controller.window?.isVisible ?? false
        controller.reloadPages()
        controller.showWindow(nil)
        // The property sheet is centred on the main window (PropertySheet with the main window as
        // its parent), not on the screen.
        if !wasVisible, let window = controller.window { DialogKit.center(window, over: nil) }
        controller.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Layout

    private func buildContent() {
        guard let window else { return }
        let content = OptionsSheetView(frame: NSRect(origin: .zero, size: Self.clientSize))
        content.owner = self

        // The small-screen templates IDD_SYSTEM_2, IDD_MENU_2, IDD_FOLDERS_2, IDD_EDIT_2,
        // IDD_SETTINGS_2, IDD_LANG_2 -- and likewise IDD_BENCH_2, IDD_COMPRESS_2, IDD_EXTRACT_2,
        // IDD_OVERWRITE_2, IDD_PROGRESS_2 of the other dialogs -- are not ported: macOS always gets
        // the full-size dialog (01 §9 #14, PROGRESS "Not applicable on macOS").
        // Page order = OptionsDialog.cpp:13-20. 26.03 has no Plugins page (user finding 22).
        pages = [
            OptionsSystemPage(),      // IDD_SYSTEM 2200
            OptionsMenuPage(),        // IDD_MENU 2300  ("7-Zip")
            OptionsFoldersPage(),     // IDD_FOLDERS 2400
            OptionsEditorPage(),      // IDD_EDIT 2103
            OptionsSettingsPage(),    // IDD_SETTINGS 2500
            OptionsLanguagePage(),    // IDD_LANG 2101 (the macOS rows are on Settings: OptionsMacSettings.swift)
        ]
        tabView.tabViewType = .noTabsNoBorder
        tabView.drawsBackground = false
        // native-look: no tab strip; the window's toolbar switches the pages.
        tabView.frame = Self.macPageRect
        for page in pages {
            page.owner = self
            let item = NSTabViewItem(viewController: page)
            item.label = pageTitle(page)
            tabView.addTabViewItem(item)
        }
        // Only now: adding the first item selects it, and that must not overwrite the stored
        // "last page" before reloadPages() has read it.
        tabView.delegate = self
        // HIG "Settings": no OK, Cancel or Apply (IDOK / IDCANCEL / ID_APPLY_NOW); every change
        // applies at once. Help stays (IDHELP -> lang 409).
        configure(helpButton, Lang.text(409, "Help"), #selector(helpPressed(_:)))

        buildMacChrome(content)
        window.contentView = content
        window.setContentSize(Self.clientSize)
        window.contentMinSize = Self.clientSize
        window.contentMaxSize = Self.clientSize
    }

    // MARK: native-look: a Mac Settings window
    //
    // HIG "Settings": a toolbar of panes, the window title is the pane's name, and a change takes
    // effect at once -- no OK, Cancel or Apply. The pages are the same; only the commit differs:
    // every changed() applies the page right away (text fields when their editing ends), and a
    // page that refuses its value (OnApply -> PSNRET_INVALID) stays on screen with its message.

    private func buildMacChrome(_ content: NSView) {
        guard let window else { return }
        content.addSubview(tabView)
        content.addSubview(helpButton)                                       // IDHELP
        helpButton.setAccessibilityLabel(helpButton.title)
        helpButton.toolTip = helpButton.title
        helpButton.title = ""
        helpButton.bezelStyle = .helpButton
        let size = helpButton.intrinsicContentSize
        helpButton.frame = NSRect(x: Self.clientSize.width - 20 - size.width,
                                  y: Self.macPageRect.maxY + (Self.clientSize.height - Self.macPageRect.maxY - size.height) / 2,
                                  width: size.width, height: size.height)
        let toolbar = NSToolbar(identifier: "sz.options.mac")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbarStyle = .preference
        window.toolbar = toolbar
        NotificationCenter.default.addObserver(self, selector: #selector(macTextDidEndEditing(_:)),
                                               name: NSControl.textDidEndEditingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(macAppWillTerminate(_:)),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    private func macItemID(_ index: Int) -> NSToolbarItem.Identifier { .init("sz.options.page.\(index)") }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        pages.indices.map(macItemID)
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let index = pages.indices.first(where: { macItemID($0) == itemIdentifier }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        let title = pageTitle(pages[index])
        item.label = title
        item.paletteLabel = title
        item.image = NSImage(systemSymbolName: Self.macSymbol(pages[index]), accessibilityDescription: title)
        item.tag = index
        item.target = self
        item.action = #selector(macPaneSelected(_:))
        return item
    }

    @objc private func macPaneSelected(_ sender: NSToolbarItem) {
        selectPage(sender.tag)
        syncMacPane()          // the toolbar marks the clicked pane, even one the tab view refused
    }

    /// The window title names the pane on screen (HIG), and the toolbar marks it.
    private func syncMacPane() {
        guard let window, let item = tabView.selectedTabViewItem,
              let index = tabView.tabViewItems.firstIndex(of: item) else { return }
        window.title = pageTitle(pages[index])
        window.toolbar?.selectedItemIdentifier = macItemID(index)
        fitMacWindow(to: pages[index], animate: window.isVisible)
    }

    /// The pane's height: its lowest visible control plus the margin and the Help strip. The
    /// window takes it with its top edge kept, as System Settings-style windows do; the page view
    /// keeps the template's full size (the content view is flipped, so the part below is clipped).
    func macContentHeight(for page: OptionsPageBase) -> CGFloat {
        page.view.layoutSubtreeIfNeeded()                  // the pages are Auto Layout (MacForm)
        let bottom = page.view.subviews.filter { !$0.isHidden }.map(\.frame.maxY).max() ?? Self.macPageRect.height
        return min(Self.clientSize.height, max(220, Self.macPageRect.minY + ceil(bottom) + 10 + 44))
    }

    private func fitMacWindow(to page: OptionsPageBase, animate: Bool) {
        guard let window else { return }
        let height = macContentHeight(for: page)
        let size = NSSize(width: Self.clientSize.width, height: height)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.contentMinSize = size
        window.contentMaxSize = size
        window.setFrame(frame, display: true, animate: animate)
        let help = helpButton.frame.size
        helpButton.frame.origin = NSPoint(x: Self.clientSize.width - 20 - help.width, y: height - 22 - help.height / 2)
    }

    /// native-look: commit what changed; a text field commits when its editing ends.
    private func macApplyNow() {
        guard !isApplying, let window, window.isVisible else { return }
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor { return }
        applyChangedPages()
    }

    @objc private func macTextDidEndEditing(_ note: Notification) {
        guard !isApplying, let field = note.object as? NSView, field.window === window,
              pages.contains(where: { $0.pageIsChanged }) else { return }
        // After AppKit has finished ending the edit (the field editor is gone then).
        MainRunLoop.perform { [weak self] in self?.macApplyNow() }
    }

    @objc private func macAppWillTerminate(_ note: Notification) {
        guard window?.isVisible == true else { return }
        commitEditing()
    }

    /// Set while the pages are being applied. Another apply can be waiting on the main run loop,
    /// which the error box of a refused page runs; it would show the same box again.
    private var isApplying = false

    /// Ends the edit in progress and applies the pages. The end of the edit is not queued for
    /// `macApplyNow` as well.
    @discardableResult
    private func commitEditing() -> Bool {
        isApplying = true
        window?.makeFirstResponder(nil)
        isApplying = false
        return applyChangedPages()
    }

    private func configure(_ button: NSButton, _ title: String, _ action: Selector) {
        button.title = title
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
    }

    /// The number of pages (PSM_GETTABCONTROL item count).
    var pageCount: Int { pages.count }

    /// PSM_SETCURSEL: show page `index`.
    func selectPage(_ index: Int) {
        tabView.selectTabViewItem(at: index)
    }

    /// Ctrl+Tab / Ctrl+Shift+Tab / Ctrl+PgDn / Ctrl+PgUp move between the pages, as in every
    /// property sheet.
    fileprivate func cyclePage(by delta: Int) {
        guard !pages.isEmpty else { return }
        let current = tabView.selectedTabViewItem.map { tabView.indexOfTabViewItem($0) } ?? 0
        tabView.selectTabViewItem(at: (current + delta + pages.count) % pages.count)
    }

    /// Page titles come only from the lang file, with the .rc caption as fallback
    /// (LangString_OnlyFromLangFile(page.ID), OptionsDialog.cpp).
    private func pageTitle(_ page: OptionsPageBase) -> String {
        // pageID 0 means "no IDD_* resource" (the macOS-only Plugins page); lang id 0 is the
        // product name, so it must not be used as a title.
        if page.pageID != 0, let translated = Lang.translated(page.pageID), !translated.isEmpty {
            return Lang.stripMnemonic(Lang.dropAccelerator(translated))
        }
        return page.fallbackTitle
    }

    // MARK: Open / close

    private func reloadPages() {
        for page in pages {
            // NSTabView loads a page's view lazily, but OnInit touches its controls.
            page.loadViewIfNeeded()
            page.clearChanged()
            page.withoutChangeTracking { page.pageDidLoad() }
        }
        languageWasChanged = false
        let index = min(max(Settings.optionsLastPage, 0), pages.count - 1)
        tabView.selectTabViewItem(at: index)
        window?.title = Lang.text(2100, "Options")
        syncMacPane()
    }

    /// A control on a page changed (OptionsPageBase.changed()). native-look: applied at once.
    func pageControlDidChange() {
        macApplyNow()
    }

    /// The Language page switched language: re-label this window, the menu bar and the toolbars
    /// (OptionsDialog.cpp:31-50 -> MyLoadMenu(true), ReloadToolbars, ReloadLangItems).
    func languageDidChange() {
        languageWasChanged = true
        window?.title = Lang.text(2100, "Options")
        helpButton.toolTip = Lang.text(409, "Help")
        helpButton.setAccessibilityLabel(helpButton.toolTip)
        for (item, page) in zip(tabView.tabViewItems, pages) { item.label = pageTitle(page) }
        for item in window?.toolbar?.items ?? [] where pages.indices.contains(item.tag) {
            item.label = pageTitle(pages[item.tag])
            item.paletteLabel = item.label
        }
        for (i, page) in pages.enumerated() {
            tabView.tabViewItem(at: i).label = pageTitle(page)
            page.loadViewIfNeeded()
            page.withoutChangeTracking { page.relabelPage() }
        }
        syncMacPane()
        OptionsPostApply.reloadLangItems()
    }

    /// PSN_APPLY on every changed page, in page order (what closing the window and every change
    /// on screen do; internal for the tests, whose probe has closed the window already).
    @discardableResult
    func applyChangedPages() -> Bool {
        isApplying = true
        defer { isApplying = false }
        for (i, page) in pages.enumerated() where page.pageIsChanged {
            if page.applyPage() {
                page.clearChanged()
            } else {
                if tabView.selectedTabViewItem !== tabView.tabViewItem(at: i) { tabView.selectTabViewItem(at: i) }
                return false
            }
        }
        Settings.synchronize()
        OptionsPostApply.settingsApplied(languageChanged: languageWasChanged)
        return true
    }

    /// OnNotifyHelp (PSN_HELP -> each page's OnNotifyHelp -> ShowHelpWindow(k*Topic)): the
    /// active page's topic in the bundled help (01 section 9 #17, opsgaps).
    @objc func helpPressed(_ sender: Any?) {
        Help.show(topic: currentHelpTopic)
    }

    /// The kHelpTopic of the page on screen.
    var currentHelpTopic: String {
        (tabView.selectedTabViewItem?.viewController as? OptionsPageBase)?.helpTopic ?? Help.options
    }

    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        guard let item = tabViewItem, let index = tabView.tabViewItems.firstIndex(of: item) else { return }
        Settings.optionsLastPage = index
        syncMacPane()
    }

    func tabView(_ tabView: NSTabView, shouldSelect tabViewItem: NSTabViewItem?) -> Bool {
        // native-look: a field being edited commits before its pane goes away, and a pane whose
        // value was refused stays on screen. `applyChangedPages` itself may go to the refused pane.
        guard !isApplying, let window else { return true }
        let hasPendingChange = window.isVisible && pages.contains { $0.pageIsChanged }
        guard hasPendingChange || window.firstResponder is NSTextView else { return true }
        return commitEditing()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // native-look: closing commits; a refused value keeps the window open on its page.
        return commitEditing()
    }
}

/// The sheet's client area: flipped like the .rc, and the property sheet's page keys.
final class OptionsSheetView: RcFormView {
    weak var owner: OptionsWindowController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.contains(.control), !mods.contains(.command), !mods.contains(.option),
           let key = event.charactersIgnoringModifiers?.unicodeScalars.first.map({ Int($0.value) }) {
            switch key {
            case 0x09, 0x19:                    // Tab, Shift+Tab (backtab)
                owner?.cyclePage(by: mods.contains(.shift) || key == 0x19 ? -1 : 1)
                return true
            case NSPageDownFunctionKey:
                owner?.cyclePage(by: 1)
                return true
            case NSPageUpFunctionKey:
                owner?.cyclePage(by: -1)
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
