// OptionsMacSettings.swift -- the macOS additions on Options > Settings (IDD_SETTINGS 2500). 7zFM
// has no theme, Quick Look or reset; until 1.3.0 they were a "macOS" tab after Language, and the
// user had them moved onto the Settings page, under its own controls (OptionsSettingsPage.swift).
// The rows, under IDD_SETTINGS' own controls:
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

/// The macOS rows' control IDs (macOS only, outside every 7-Zip ID block).
enum OptionsMacSettings {
    static let themeLabel = 9900        // LTEXT "Theme:"
    static let themeCombo = 9910        // COMBOBOX, CBS_DROPDOWNLIST
    static let namesLabel = 9901        // LTEXT "File names in old archives:"
    static let namesCombo = 9911        // COMBOBOX, CBS_DROPDOWNLIST
    static let quickLook = 9935         // checkbox, lang 9970 "Quick Look preview for archives" (quicklook)
    static let excludeMacCompress = 9936 // checkbox, MacTerm.excludeMacFilesCompressing
    static let excludeMacExtract = 9937  // checkbox, MacTerm.excludeMacFilesExtracting
    static let resetAll = 9940          // PUSHBUTTON, lang 9960 "Reset All Settings..." (fix112)
}

extension OptionsSettingsPage {

    func loadMacRows(into content: NSStackView) {
        themePopup.removeAllItems()
        for theme in AppTheme.allCases {
            themePopup.addItem(withTitle: theme.title)
            themePopup.lastItem?.representedObject = theme.rawValue
        }
        themePopup.target = self
        themePopup.action = #selector(themeChosen(_:))
        themePopup.setAccessibilityIdentifier("optionsTheme")
        themeLabel.setAccessibilityIdentifier("optionsThemeLabel")
        namesPopup.target = self
        namesPopup.action = #selector(namesChosen(_:))
        namesPopup.setAccessibilityIdentifier("optionsArchiveNames")
        namesLabel.setAccessibilityIdentifier("optionsArchiveNamesLabel")
        fillNamesPopup()
        quickLookBox = OptionsUI.checkbox(PreviewLangID.checkbox, "Quick Look preview for archives",
                                          self, #selector(quickLookClicked(_:)))
        quickLookBox.setAccessibilityIdentifier("optionsMacQuickLook")
        excludeMacCompressBox = NSButton(checkboxWithTitle: MacTerm.excludeMacFilesCompressing.title,
                                         target: self, action: #selector(macFilesClicked(_:)))
        excludeMacCompressBox.setAccessibilityIdentifier("optionsMacExcludeCompress")
        excludeMacExtractBox = NSButton(checkboxWithTitle: MacTerm.excludeMacFilesExtracting.title,
                                        target: self, action: #selector(macFilesClicked(_:)))
        excludeMacExtractBox.setAccessibilityIdentifier("optionsMacExcludeExtract")
        resetButton = NSButton(title: SettingsReset.buttonTitle, target: self, action: #selector(resetAllClicked(_:)))
        resetButton.bezelStyle = .rounded
        resetButton.setAccessibilityIdentifier("optionsMacResetAll")
        // Theme: and File names in old archives: with their pop-ups (9900 / 9910, 9901 / 9911),
        // the Quick Look and Mac-files boxes (9935, 9936, 9937), Reset All Settings... (9940);
        // the IDs are the controls' tags. Each row starts at the margin with its pop-up right after
        // its own label, as asked for "Theme:" (FeedbackTests), so the two pop-ups do not line up.
        for (view, id) in [(themeLabel, OptionsMacSettings.themeLabel), (namesLabel, OptionsMacSettings.namesLabel)] {
            view.tag = id
        }
        themePopup.tag = OptionsMacSettings.themeCombo
        namesPopup.tag = OptionsMacSettings.namesCombo
        quickLookBox.tag = OptionsMacSettings.quickLook
        excludeMacCompressBox.tag = OptionsMacSettings.excludeMacCompress
        excludeMacExtractBox.tag = OptionsMacSettings.excludeMacExtract
        resetButton.tag = OptionsMacSettings.resetAll
        let popups = MacForm.column([MacForm.row([themeLabel, themePopup]), MacForm.row([namesLabel, namesPopup])])
        content.addArrangedSubview(popups)
        let boxes = MacForm.column([quickLookBox, excludeMacCompressBox, excludeMacExtractBox], spacing: 6)
        content.addArrangedSubview(boxes)
        content.addArrangedSubview(resetButton)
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
        for (i, theme) in AppTheme.allCases.enumerated() { themePopup.item(at: i)?.title = theme.title }
        themePopup.needsDisplay = true
        let names = selectedNames
        fillNamesPopup()
        selectNames(names)
        namesLabel.stringValue = MacTerm.archiveNames.title
        quickLookBox.title = Lang.text(PreviewLangID.checkbox, "Quick Look preview for archives")
        excludeMacCompressBox.title = MacTerm.excludeMacFilesCompressing.title
        excludeMacExtractBox.title = MacTerm.excludeMacFilesExtracting.title
        resetButton.title = SettingsReset.buttonTitle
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
        let request = quickLookRequests
        FinderExtensionControl.launchQueue.async(qos: .userInitiated, flags: .enforceQoS) { [weak self] in
            let state = QuickLookExtensionControl.currentState(embeddedPath: embedded)
            DispatchQueue.main.async {
                if let self, self.quickLookRequests == request { self.showQuickLook(state) }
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
        quickLookRequests += 1
        let request = quickLookRequests
        FinderExtensionControl.launchQueue.async(qos: .userInitiated, flags: .enforceQoS) { [weak self] in
            let state = QuickLookExtensionControl.setEnabled(wanted, embeddedPath: embedded)
            DispatchQueue.main.async {
                if let self, self.quickLookRequests == request { self.showQuickLook(state) }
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
