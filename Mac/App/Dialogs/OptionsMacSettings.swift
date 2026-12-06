// OptionsMacSettings.swift -- the macOS additions on Options > Settings (IDD_SETTINGS 2500). 7zFM
// has no theme, Quick Look or reset; until 1.3.0 they were a "macOS" tab after Language, and the
// user had them moved onto the Settings page, under its own controls (OptionsSettingsPage.swift).
// The rows, in dialog units on the 316 x 296 DLU page, below IDD_SETTINGS' last row (y 158):
//
//   Theme:  [System v]          label + CBS_DROPDOWNLIST row, as "Archive format:" in IDD_COMPRESS
//                               (LTEXT 2 DLU under the combo's top). `AppTheme`, FM.Theme.
//   File names in old archives: [Automatic (... – 850) v]   the same label + drop-down row: the
//                               code page names without a UTF-8 mark are read with
//                               (`ArchiveNameEncoding`, Options.ArchiveNameCodePage). 7zFM has no
//                               such control; Windows uses the system OEM code page (7z -mcp).
//   [x] Quick Look preview for archives  quicklook: the preview extension's PlugInKit election
//                               (`QuickLookExtensionControl`, default on), lang 9970. Read from
//                               `pluginkit` when the page opens, written on Apply, exactly like
//                               Options > 7-Zip's "Integrate 7-Zip to shell context menu"
//                               (OptionsMenuPage). Disabled in a copy without the extension.
//   [ ] Leave out Mac files when compressing   Compression.ExcludeMacResourceForks: every way of
//                               compressing, the Add to Archive dialog's box starts from it.
//   [x] Leave out Mac files when extracting    Extraction.ExcludeMacMetadata (default on).
//                               Both written on Apply; texts from `MacTerm` (no lang ID).
//   [Reset All Settings...]     fix112: PUSHBUTTON, lang 9960. Asks (WinMessageBox, Yes / No, lang
//                               9961), then empties the settings domain and restarts the app
//                               (`SettingsReset`). Acts at once, not on Apply: the sheet's pending
//                               changes are dropped with everything else.
//
// Apply / OK write what changed; the theme takes effect at once (`AppTheme` follows FM.Theme).

import Cocoa

extension RcDialog {
    /// A template that is not in the generated `RcTemplates` (a page with macOS rows).
    init(template: RcTemplate) { self.template = template }
}

/// The macOS rows' control IDs and template places (macOS only, outside every 7-Zip ID block).
enum OptionsMacSettings {
    static let themeLabel = 9900        // LTEXT "Theme:"
    static let themeCombo = 9910        // COMBOBOX, CBS_DROPDOWNLIST
    static let namesLabel = 9901        // LTEXT "File names in old archives:"
    static let namesCombo = 9911        // COMBOBOX, CBS_DROPDOWNLIST
    static let quickLook = 9935         // checkbox, lang 9970 "Quick Look preview for archives" (quicklook)
    static let excludeMacCompress = 9936 // checkbox, MacTerm.excludeMacFilesCompressing
    static let excludeMacExtract = 9937  // checkbox, MacTerm.excludeMacFilesExtracting
    static let resetAll = 9940          // PUSHBUTTON, lang 9960 "Reset All Settings..." (fix112)

    static let controls: [RcControl] = [
        RcControl(id: themeLabel, kind: .ltext, x: 8, y: 184, width: 76, height: 8, text: "Theme:"),
        RcControl(id: themeCombo, kind: .comboList, x: 88, y: 182, width: 120, height: 64, text: ""),
        RcControl(id: namesLabel, kind: .ltext, x: 8, y: 202, width: 76, height: 8, text: "File names in old archives:"),
        RcControl(id: namesCombo, kind: .comboList, x: 88, y: 200, width: 200, height: 120, text: ""),
        RcControl(id: quickLook, kind: .check, x: 8, y: 220, width: 300, height: 10, text: "Quick Look preview for archives"),
        RcControl(id: excludeMacCompress, kind: .check, x: 8, y: 234, width: 300, height: 10,
                  text: "Leave out Mac files when compressing"),
        RcControl(id: excludeMacExtract, kind: .check, x: 8, y: 248, width: 300, height: 10,
                  text: "Leave out Mac files when extracting"),
        RcControl(id: resetAll, kind: .push, x: 8, y: 266, width: 100, height: 14, text: "Reset All Settings..."),
    ]
}

extension OptionsSettingsPage {

    func loadMacRows(_ rc: RcDialog) {
        themePopup.removeAllItems()
        for theme in AppTheme.allCases {
            themePopup.addItem(withTitle: theme.title)
            themePopup.lastItem?.representedObject = theme.rawValue
        }
        themePopup.target = self
        themePopup.action = #selector(themeChosen(_:))
        themePopup.setAccessibilityIdentifier("optionsTheme")
        themeLabel.setAccessibilityIdentifier("optionsThemeLabel")
        form.add(themeLabel, rc, OptionsMacSettings.themeLabel)
        form.add(themePopup, rc, OptionsMacSettings.themeCombo)
        namesPopup.target = self
        namesPopup.action = #selector(namesChosen(_:))
        namesPopup.setAccessibilityIdentifier("optionsArchiveNames")
        namesLabel.setAccessibilityIdentifier("optionsArchiveNamesLabel")
        fillNamesPopup()
        form.add(namesLabel, rc, OptionsMacSettings.namesLabel)
        form.add(namesPopup, rc, OptionsMacSettings.namesCombo)
        quickLookBox = OptionsUI.checkbox(PreviewLangID.checkbox, "Quick Look preview for archives",
                                          self, #selector(quickLookClicked(_:)))
        quickLookBox.setAccessibilityIdentifier("optionsMacQuickLook")
        form.add(quickLookBox, rc, OptionsMacSettings.quickLook)
        excludeMacCompressBox = NSButton(checkboxWithTitle: MacTerm.excludeMacFilesCompressing.title,
                                         target: self, action: #selector(macFilesClicked(_:)))
        excludeMacCompressBox.setAccessibilityIdentifier("optionsMacExcludeCompress")
        form.add(excludeMacCompressBox, rc, OptionsMacSettings.excludeMacCompress)
        excludeMacExtractBox = NSButton(checkboxWithTitle: MacTerm.excludeMacFilesExtracting.title,
                                        target: self, action: #selector(macFilesClicked(_:)))
        excludeMacExtractBox.setAccessibilityIdentifier("optionsMacExcludeExtract")
        form.add(excludeMacExtractBox, rc, OptionsMacSettings.excludeMacExtract)
        resetButton = NSButton(title: SettingsReset.buttonTitle, target: self, action: #selector(resetAllClicked(_:)))
        resetButton.bezelStyle = .rounded
        resetButton.setAccessibilityIdentifier("optionsMacResetAll")
        form.add(resetButton, rc, OptionsMacSettings.resetAll)
    }

    func macPageDidLoad() {
        selectTheme(Settings.theme)
        themeChanged = false
        selectNames(Settings.archiveNameCodePage)
        namesChanged = false
        quickLookChanged = false
        excludeMacCompressBox.state = Settings.compressExcludeMacResourceForks ? .on : .off
        excludeMacExtractBox.state = Settings.extractExcludeMacMetadata ? .on : .off
        refreshQuickLookState()
    }

    func relabelMacRows() {
        themeLabel.stringValue = AppTheme.labelText
        fitThemeRow()
        for (i, theme) in AppTheme.allCases.enumerated() { themePopup.item(at: i)?.title = theme.title }
        themePopup.needsDisplay = true
        let names = selectedNames
        fillNamesPopup()
        selectNames(names)
        namesLabel.stringValue = MacTerm.archiveNames.title
        fitLabelRow(namesLabel, namesPopup)
        quickLookBox.title = Lang.text(PreviewLangID.checkbox, "Quick Look preview for archives")
        excludeMacCompressBox.title = MacTerm.excludeMacFilesCompressing.title
        excludeMacExtractBox.title = MacTerm.excludeMacFilesExtracting.title
        resetButton.title = SettingsReset.buttonTitle
    }

    /// The pop-up follows its label, 8 pt after the text, like the rows above start at the
    /// margin: the template's 76-DLU label leaves room for a long translation, and the Mac rule
    /// that a label left of its control hugs it (RcFormView) put a short "Theme:" far right.
    func fitThemeRow() {
        fitLabelRow(themeLabel, themePopup)
    }

    func fitLabelRow(_ labelField: NSTextField, _ popup: NSPopUpButton) {
        guard labelField.frame.width > 0 else { return }
        let needed = ceil(labelField.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 100_000, height: 100_000)).width
                          ?? labelField.intrinsicContentSize.width)
        var label = labelField.frame
        label.size.width = needed
        labelField.frame = label
        popup.setFrameOrigin(NSPoint(x: label.maxX + 8, y: popup.frame.minY))
        // The pop-up keeps the template's width but never runs past the page's right margin.
        let limit = form.bounds.maxX - 12 - popup.frame.minX
        if limit > 80, popup.frame.width > limit {
            popup.setFrameSize(NSSize(width: limit, height: popup.frame.height))
        }
    }

    func applyMacRows() {
        if themeChanged {
            Settings.theme = selectedTheme             // AppTheme applies it at once
            themeChanged = false
        }
        Settings.compressExcludeMacResourceForks = excludeMacCompressBox.state == .on
        Settings.extractExcludeMacMetadata = excludeMacExtractBox.state == .on
        if namesChanged {
            Settings.archiveNameCodePage = selectedNames   // read by the engine at the next open
            namesChanged = false
        }
        applyQuickLook()
    }

    // MARK: Mac files

    @objc func macFilesClicked(_ sender: Any?) {
        changed()
    }

    // MARK: Theme

    var selectedTheme: AppTheme {
        (themePopup.selectedItem?.representedObject as? String).flatMap(AppTheme.init(rawValue:)) ?? Settings.defaultTheme
    }

    func selectTheme(_ theme: AppTheme) {
        themePopup.selectItem(at: AppTheme.allCases.firstIndex(of: theme) ?? 0)
    }

    @objc func themeChosen(_ sender: Any?) {
        themeChanged = true
        changed()
    }

    // MARK: File names in old archives

    func fillNamesPopup() {
        namesPopup.removeAllItems()
        namesPopup.addItem(withTitle: ArchiveNameEncoding.automaticTitle)
        namesPopup.lastItem?.tag = ArchiveNameEncoding.automatic
        namesPopup.addItem(withTitle: MacTerm.utf8Only.title)
        namesPopup.lastItem?.tag = ArchiveNameEncoding.utf8Only
        namesPopup.menu?.addItem(.separator())
        for codePage in ArchiveNameEncoding.offered {
            namesPopup.addItem(withTitle: ArchiveNameEncoding.title(codePage))
            namesPopup.lastItem?.tag = codePage
        }
    }

    var selectedNames: Int { namesPopup.selectedItem?.tag ?? ArchiveNameEncoding.automatic }

    func selectNames(_ codePage: Int) {
        if !namesPopup.selectItem(withTag: codePage) { namesPopup.selectItem(at: 0) }
    }

    @objc func namesChosen(_ sender: Any?) {
        namesChanged = true
        changed()
    }

    // MARK: Quick Look (quicklook scope)

    /// The box shows PlugInKit's state for this copy's extension (on unless elected ignore);
    /// checked while unknown, which is the default.
    func refreshQuickLookState(completion: (() -> Void)? = nil) {
        let embedded = quickLookAppexPath
        quickLookBox.isEnabled = embedded != nil
        if !quickLookChanged { quickLookBox.state = embedded == nil ? .off : .on }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let state = QuickLookExtensionControl.currentState(embeddedPath: embedded)
            DispatchQueue.main.async {
                self?.showQuickLook(state)
                completion?()
            }
        }
    }

    private func showQuickLook(_ state: QuickLookExtensionControl.State) {
        quickLookState = state
        quickLookBox.isEnabled = state != .notEmbedded
        // A click that has not been applied yet wins over a late answer from pluginkit. A copy
        // that is not registered yet (never launched from where it is) counts as on: its first
        // launch registers it, and nothing has elected it off.
        if !quickLookChanged {
            let on: Bool
            switch state {
            case .enabled, .notRegistered: on = true
            case .otherCopy(_, let enabled): on = enabled
            case .disabled, .notEmbedded: on = false
            }
            quickLookBox.state = on ? .on : .off
        }
        quickLookBox.toolTip = QuickLookExtensionControl.describe(state)
    }

    @objc func quickLookClicked(_ sender: Any?) {
        guard quickLookAppexPath != nil else { return }
        quickLookChanged = true
        changed()
    }

    /// Apply's PlugInKit half: elect use (claiming the registration) or ignore, off the main thread.
    func applyQuickLook(completion: (() -> Void)? = nil) {
        guard quickLookChanged, let embedded = quickLookAppexPath else { completion?(); return }
        quickLookChanged = false
        let wanted = quickLookBox.state == .on
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let state = QuickLookExtensionControl.setEnabled(wanted, embeddedPath: embedded)
            DispatchQueue.main.async {
                self?.showQuickLook(state)
                completion?()
            }
        }
    }

    // MARK: Reset All Settings

    /// Reset All Settings... (fix112): Yes empties the domain and restarts; No leaves everything,
    /// the sheet's unapplied changes included.
    @objc func resetAllClicked(_ sender: Any?) {
        SettingsReset.confirmAndRun(owner: view.window)
    }
}

/// quicklook: the checkbox's lang ID (macOS addition, the preview's block 9970-9979; the preview's
/// own texts are `PreviewText.LangID` in Mac/QuickLook).
enum PreviewLangID {
    static let checkbox: UInt32 = 9970
}
