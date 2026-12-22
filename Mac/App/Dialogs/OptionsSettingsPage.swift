// OptionsSettingsPage.swift -- Options > Settings (IDD_SETTINGS 2500, "Settings"): the file
// manager's own behaviour switches (CFmSettings) plus the unpack memory limit.
// 01b-fm-dialogs-settings.md section 4.19 / 5.2, 01-fm-feature-inventory.md section 9 #16.
//
// Windows-only rows: "Use large memory pages" (IDX_SETTINGS_LARGE_PAGES 2508) is not shown
// (dlgfeel finding 19; macOS has no SeLockMemoryPrivilege, 01 section 9 #16). "Show system menu" is kept with its Windows caption: on
// macOS it adds Finder's own commands to the panel context menu (01 section 9 #2). The page is
// laid out the Mac way (MacForm), not on the template's rects.
//
// Under the Windows rows the macOS additions that used to be a tab of their own (the
// user's request; OptionsMacSettings.swift): Theme, "Quick Look preview for archives" and Reset
// All Settings....

import Cocoa
import SevenZipKit

final class OptionsSettingsPage: OptionsPageBase {

    override var pageID: UInt32 { 2500 }                      // IDD_SETTINGS
    override var fallbackTitle: String { "Settings" }
    override var helpTopic: String { "FM/options.htm#settings" }

    // The macOS rows (OptionsMacSettings.swift).
    let themeLabel = NSTextField(labelWithString: AppTheme.labelText)
    let themePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let namesLabel = NSTextField(labelWithString: MacTerm.archiveNames.title)
    let namesPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    var namesChanged = false
    var resetButton: NSButton!
    var quickLookBox: NSButton!
    var excludeMacCompressBox: NSButton!
    var excludeMacExtractBox: NSButton!
    /// The preview extension's state as `pluginkit` last reported it (nil while checking).
    var quickLookState: QuickLookExtensionControl.State?
    /// The appex this copy carries; nil disables the box. Tests inject a path.
    var quickLookAppexPath: String? = QuickLookExtensionControl.embeddedAppexPath
    var quickLookChanged = false
    /// Counts the elections asked for; an answer from before the newest one is out of date.
    var quickLookRequests = 0
    var themeChanged = false

    /// The seven CFmSettings checkboxes, in SettingsPage2.rc order.
    private struct Flag {
        let langID: UInt32
        let fallback: String
        let get: () -> Bool
        let set: (Bool) -> Void
    }

    private var flags: [Flag] = []
    private var boxes: [NSButton] = []
    private var memSetBox: NSButton!          // IDX_SETTINGS_MEM_SET 100
    private var memField: NSTextField!        // IDE_SETTINGS_MEM_SPIN_EDIT 101
    private var memStepper: NSStepper!        // IDC_SETTINGS_MEM_SPIN 102
    private let memLabel = NSTextField(wrappingLabelWithString: "")   // IDT_MEM_USAGE_EXTRACT 7816
    private let memUnit = NSTextField(labelWithString: "GB")   // IDT_SETTINGS_MEM_GB 103
    private var fmChanged = false
    private var memChanged = false

    /// SettingsPage.cpp:217-228: 64 when the RAM size is unknown, else min(RAM_GB - 1, 16384).
    private var maxMemGB: Int {
        let ram = ProcessInfo.processInfo.physicalMemory
        guard ram > 0 else { return 64 }
        let gb = Int(ram >> 30)
        return max(1, min(gb - 1, 16384))
    }

    private var ramGB: Int { Int(ProcessInfo.processInfo.physicalMemory >> 30) }

    override func loadView() {
        super.loadView()
        flags = [
            // IDX_SETTINGS_SHOW_DOTS 2501
            Flag(langID: 2501, fallback: "Show \"..\" item", get: { Settings.showDots },
                 set: { Settings.showDots = $0 }),
            // IDX_SETTINGS_SHOW_REAL_FILE_ICONS 2502
            Flag(langID: 2502, fallback: "Show real file icons", get: { Settings.showRealFileIcons },
                 set: { Settings.showRealFileIcons = $0 }),
            // IDX_SETTINGS_FULL_ROW 2504
            Flag(langID: 2504, fallback: "Full row select", get: { Settings.fullRow },
                 set: { Settings.fullRow = $0 }),
            // IDX_SETTINGS_SHOW_GRID 2505
            Flag(langID: 2505, fallback: "Show grid lines", get: { Settings.showGrid },
                 set: { Settings.showGrid = $0 }),
            // IDX_SETTINGS_SINGLE_CLICK 2506
            Flag(langID: 2506, fallback: "Single-click to open an item", get: { Settings.singleClick },
                 set: { Settings.singleClick = $0 }),
            // IDX_SETTINGS_ALTERNATIVE_SELECTION 2507
            Flag(langID: 2507, fallback: "Alternative selection mode", get: { Settings.alternativeSelection },
                 set: { Settings.alternativeSelection = $0 }),
            // IDX_SETTINGS_SHOW_SYSTEM_MENU 2503
            Flag(langID: 2503, fallback: "Show system menu", get: { Settings.showSystemMenu },
                 set: { Settings.showSystemMenu = $0 }),
        ]
        boxes = flags.map { flag in
            OptionsUI.checkbox(flag.langID, flag.fallback, self, #selector(flagClicked(_:)))
        }

        memSetBox = NSButton(checkboxWithTitle: "", target: self, action: #selector(memSetClicked(_:)))
        memField = NSTextField(string: "1")
        memField.alignment = .right
        memField.delegate = self
        memStepper = NSStepper()
        memStepper.target = self
        memStepper.action = #selector(memStepped(_:))
        memStepper.minValue = 1
        memStepper.maxValue = Double(maxMemGB)
        memStepper.increment = 1
        memStepper.valueWraps = false
        memUnit.textColor = .secondaryLabelColor
        MacForm.width(memField, 56)

        // IDD_SETTINGS the Mac way (MacForm): the seven boxes in one column; IDT_MEM_USAGE_EXTRACT
        // 7816 wrapping over IDX_SETTINGS_MEM_SET 100 (no ":"), the field with its stepper and
        // "GB / n GB (RAM)"; then the macOS rows.
        let flagColumn = MacForm.column(boxes, spacing: 6)               // IDX 2501-2507
        flagColumn.setCustomSpacing(14, after: boxes[boxes.count - 2])     // Show system menu stands apart
        let memRow = MacForm.row([memSetBox, memField, memStepper, memUnit], spacing: 4, alignment: .centerY) // IDX 100 / IDE 101 / IDC 102 / IDT 103
        memRow.setCustomSpacing(2, after: memSetBox)
        let memColumn = MacForm.column([memLabel, memRow], spacing: 6)                           // IDT_MEM_USAGE_EXTRACT 7816
        let content = MacForm.column([flagColumn, memColumn], spacing: 20)
        installMac(content)
        memLabel.preferredMaxLayoutWidth = OptionsWindowController.pageWidth
        memLabel.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor).isActive = true
        loadMacRows(into: content)
    }

    // MARK: OnInit

    override func pageDidLoad() {
        for (index, flag) in flags.enumerated() { boxes[index].state = flag.get() ? .on : .off }
        // SettingsPage.cpp:229-240: unchecked (spin disabled) when MemLimit is 0 or -1.
        let limit = Settings.extractMemLimitGB
        let enabled = limit > 0
        memSetBox.state = enabled ? .on : .off
        let value = enabled ? min(limit, maxMemGB) : 1
        memField.stringValue = String(value)
        memStepper.maxValue = Double(maxMemGB)
        memStepper.integerValue = value
        fmChanged = false
        memChanged = false
        enableMemControls()
        macPageDidLoad()
        relabelPage()
    }

    override func relabelPage() {
        for (index, flag) in flags.enumerated() { boxes[index].title = Lang.text(flag.langID, flag.fallback) }
        memLabel.stringValue = Lang.text(7816, "Maximum amount of RAM memory usage allowed to unpack archives:")
        memSetBox.setAccessibilityLabel(memLabel.stringValue)
        // IDT_SETTINGS_MEM_GB 103 becomes "GB / <RAM> GB (RAM)" once the RAM size is known.
        memUnit.stringValue = ramGB > 0 ? "GB / \(ramGB) GB (RAM)" : "GB"
        relabelMacRows()
    }

    private func enableMemControls() {
        let on = memSetBox.state == .on
        memField.isEnabled = on
        memStepper.isEnabled = on
    }

    @objc private func flagClicked(_ sender: Any?) {
        fmChanged = true
        changed()
    }

    @objc private func memSetClicked(_ sender: Any?) {
        enableMemControls()
        memChanged = true
        changed()
    }

    @objc private func memStepped(_ sender: Any?) {
        memField.stringValue = String(memStepper.integerValue)
        memChanged = true
        changed()
    }

    // MARK: OnApply (SettingsPage.cpp:272-321)

    override func applyPage() -> Bool {
        if fmChanged {
            for (index, flag) in flags.enumerated() { flag.set(boxes[index].state == .on) }
            fmChanged = false
        }
        if memChanged {
            if memSetBox.state == .on {
                // ConvertStringToUInt32, <= 2^30, else E_INVALIDARG and the page stays invalid.
                guard let value = UInt32(memField.stringValue.trimmingCharacters(in: .whitespaces)),
                      value >= 1, value <= (1 << 30) else {
                    // ShowErrorMessage(MyFormatMessage(E_INVALIDARG)) -- not a lang string
                    WinMessageBox.run(SZErrors.message(forHRESULT: 0x8007_0057), icon: .error,
                                      owner: view.window)
                    return false
                }
                Settings.extractMemLimitGB = Int(value)
            } else {
                Settings.extractMemLimitGB = -1
            }
            memChanged = false
        }
        applyMacRows()
        return true
    }
}

extension OptionsSettingsPage: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, field === memField else { return }
        if let value = Int(field.stringValue), value >= 1 { memStepper.integerValue = value }
        memChanged = true
        changed()
    }
}
