// ComboDialog.swift -- CComboDialog / IDD_COMBO 98 (ComboDialog.cpp/.rc), built in code.
// Parity: 01b-fm-dialogs-settings.md 4.4. 240 x 64 du, MY_MODAL_RESIZE_DIALOG_STYLE: the
// caption is `Title`, static IDT_COMBO 100 shows `Static`, the edit combo IDC_COMBO 101 is
// pre-filled with `Value` and lists `Strings`; OnOK (:60-64) reads the edit text back.
//
// Callers (01b 4.4): Select/Deselect by mask (PanelSelect.cpp), Create Folder / Create File /
// Comment (PanelOperations.cpp) and the Browse dialog's "+" button (Dlg_CreateFolder).

import AppKit

/// The single-value input dialog. Main thread only.
enum ComboDialog {

    /// Returns the edit-field text, or nil when the user cancelled.
    /// `confirm` names the confirming button after the action (HIG); OK when nil.
    static func run(title: String, label: String, value: String = "",
                    strings: [String] = [], parent: NSWindow?, confirm: String? = nil) -> String? {
        let dialog = ComboDialogController(title: title, label: label, value: value,
                                           strings: strings, parent: parent, confirm: confirm)
        return dialog.run()
    }
}

private final class ComboDialogController: NSObject {

    private let window: NSWindow
    private let combo = WinComboBox()                  // IDC_COMBO 101 (MY_COMBO_WITH_EDIT)
    private var result: String?

    init(title: String, label: String, value: String, strings: [String], parent: NSWindow?, confirm: String?) {
        // IDD_COMBO 98: caption "Combo" in the .rc, replaced by Title at OnInit.
        window = DialogKit.window(title: title, resizable: true)
        super.init()

        // ComboDialog.cpp:35-37: SetText(Value) + AddString(Strings[i]).
        combo.isEditable = true
        combo.completes = true
        combo.usesDataSource = false
        combo.numberOfVisibleItems = 12
        if !strings.isEmpty { combo.addItems(withObjectValues: strings) }
        combo.stringValue = value

        // IDD_COMBO 98 the Mac way (MacForm): the caption as a bold heading (a sheet has no title
        // bar, and this one dialog serves Rename, Create Folder, Create File, Comment and Select),
        // the label left of the combo, Cancel and the confirming button.
        let heading = MacForm.section(title)
        MacForm.shrinkable(heading, width: 420)       // a Comment title names the file
        heading.toolTip = title
        MacForm.width(combo, 300, minimum: true)
        let text = label.replacingOccurrences(of: "&", with: "")
        let grid = MacForm.grid([[MacForm.label(text.hasSuffix(":") ? text : text + ":"), combo]])  // IDT_COMBO 100 / IDC_COMBO 101
        MacForm.centre(grid.row(at: 0))
        let buttons = MacForm.buttonRow(trailing: [
            MacForm.cancelButton(target: self, action: #selector(cancelClicked)),                    // IDCANCEL
            MacForm.confirmButton(confirm ?? Lang.text(401, "OK"), target: self, action: #selector(okClicked)), // IDOK
        ])
        let body = MacForm.body([heading, grid], buttons: buttons)
        MacForm.stretch(grid, in: body)
        body.setCustomSpacing(12, after: heading)
        DialogKit.install(body, in: window, parent: parent, minimumWidth: 440)
        window.initialFirstResponder = combo
    }

    /// Runs modally on the main thread; the whole value is selected first so typing replaces it.
    func run() -> String? {
        // native-look: a sheet of the main window (DialogKit.sheetParent), else a window.
        if DialogKit.sheetParent(for: window) == nil { window.makeKeyAndOrderFront(nil) }
        combo.selectText(nil)
        DialogKit.runModal(for: window, asSheet: true)
        window.orderOut(nil)
        return result
    }

    @objc private func okClicked() {
        result = combo.stringValue                       // OnOK: _comboBox.GetText(Value)
        NSApp.stopModal()
    }

    @objc private func cancelClicked() {
        result = nil
        NSApp.stopModal()
    }
}
