// CopyMoveDialog.swift -- CCopyDialog / IDD_COPY 96 (CopyDialog.cpp/.rc), built in code.
// Parity: 01b-fm-dialogs-settings.md 4.5. 320 x 144 du, resizable (OnSize stretches the combo
// and the info text); the .rc caption "Copy" is replaced by Title (IDS_COPY 6000 / IDS_MOVE 6001).
// Label IDT_COPY 100 = IDS_COPY_TO 6002 / IDS_MOVE_TO 6003, the edit combo IDC_COPY 101 lists
// the CopyHistory and starts with Value, "..." IDB_COPY_SET_PATH 102 browses for a folder, and
// IDT_COPY_INFO 103 (SS_NOPREFIX | SS_LEFTNOWORDWRAP) shows at most kCopyDialog_NumInfoLines
// = 11 lines of Info (CopyDialog.h:11). OnOK (:99-103) reads the edit text back untrimmed.
//
// macOS addition (docs/parity.md, "Extract from an open archive"; taken over from
// yrambler2001/7zip-macos 1.3.0): when items are extracted out of an archive, the Extract dialog's
// sub-folder row -- IDX_EXTRACT_NAME_ENABLE 131 with IDE_EXTRACT_NAME 130 (ExtractDialog.rc) -- sits
// under the path, checked by default and filled with the archive's GetSubFolderNameForExtract name.

import AppKit

/// The Copy / Move destination dialog. Main thread only.
enum CopyMoveDialog {

    /// `move` picks the Move titles, `info` is the pre-formatted multi-line info text.
    /// Returns the typed destination path, or nil when cancelled.
    static func run(move: Bool, value: String, history: [String], info: String,
                    parent: NSWindow?) -> String? {
        // IDD_COPY 96: Title = IDS_COPY 6000 "Copy" / IDS_MOVE 6001 "Move" (App.cpp); IDT_COPY 100:
        // IDS_COPY_TO 6002 "Copy to:" / IDS_MOVE_TO 6003 "Move to:".
        run(title: move ? Lang.text(6001, "Move") : Lang.text(6000, "Copy"),
            label: move ? Lang.text(6003, "Move to:") : Lang.text(6002, "Copy to:"),
            value: value, history: history, info: info, parent: parent,
            confirm: move ? Lang.text(6001, "Move") : Lang.text(6000, "Copy"))
    }

    /// The same dialog with another caption and label: Combine (IDS_COMBINE 7400 + the first
    /// part's name, IDS_COMBINE_TO 7401, PanelSplitFile.cpp:412-492).
    /// `confirm` names the confirming button (HIG), OK when nil.
    static func run(title: String, label: String, value: String, history: [String], info: String,
                    parent: NSWindow?, confirm: String? = nil) -> String? {
        let dialog = CopyMoveDialogController(title: title, label: label, value: value, history: history,
                                              info: info, folderName: nil, parent: parent, confirm: confirm)
        return dialog.run()?.path
    }

    /// The Copy dialog for items extracted out of an archive, with the sub-folder row (see the
    /// file comment). `path` is the combo's text as typed; `folderName` is the trimmed name when
    /// the box is checked and the name is not empty, else nil.
    static func runExtract(value: String, history: [String], info: String, folderName: String,
                           parent: NSWindow?) -> (path: String, folderName: String?)? {
        let dialog = CopyMoveDialogController(title: Lang.text(6000, "Copy"), label: Lang.text(6002, "Copy to:"),
                                              value: value, history: history, info: info,
                                              folderName: folderName, parent: parent,
                                              confirm: Lang.text(6000, "Copy"))
        return dialog.run()
    }
}

private final class CopyMoveDialogController: NSObject {

    /// kCopyDialog_NumInfoLines (CopyDialog.h:11)
    private static let numInfoLines = 11

    private let window: NSWindow
    private let combo = WinComboBox()                  // IDC_COPY 101 (MY_COMBO_WITH_EDIT)
    private let nameEnableBox = DialogKit.checkbox("", target: nil, action: nil)   // IDX_EXTRACT_NAME_ENABLE 131
    private let nameField = NSTextField()               // IDE_EXTRACT_NAME 130
    private let hasNameRow: Bool
    private var result: (path: String, folderName: String?)?

    init(title: String, label: String, value: String, history: [String], info: String, folderName: String?,
         parent: NSWindow?, confirm: String?) {
        hasNameRow = folderName != nil
        window = DialogKit.window(title: title, resizable: true)
        super.init()

        // CopyDialog.cpp:30-32: AddString(Strings[i]) + SetText(Value).
        combo.isEditable = true
        combo.completes = true
        combo.usesDataSource = false
        combo.numberOfVisibleItems = 12
        if !history.isEmpty { combo.addItems(withObjectValues: history) }
        combo.stringValue = value

        // IDD_COPY 96 the Mac way (MacForm): "Copy to:" left of the combo and "Choose…"
        // (IDB_COPY_SET_PATH 102), the info lines under it, Cancel and the confirming button
        // named after the operation.
        MacForm.width(combo, 380, minimum: true)
        let choose = MacForm.chooseButton(target: self, action: #selector(browseClicked))   // IDB_COPY_SET_PATH 102
        var rows: [[NSView]] = [[MacForm.label(label),                                        // IDT_COPY 100
                                 MacForm.row([combo, choose], alignment: .centerY)]]        // IDC_COPY 101
        if let folderName {
            // The sub-folder row, as in the Extract dialog: "Into new folder" and the name.
            nameEnableBox.title = MacTerm.intoNewFolder.title(windows: "")
            nameEnableBox.state = .on
            nameEnableBox.target = self
            nameEnableBox.action = #selector(toggleName)
            nameField.stringValue = folderName
            nameField.translatesAutoresizingMaskIntoConstraints = false
            nameField.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
            rows.append([NSGridCell.emptyContentView, MacForm.row([nameEnableBox, nameField])])
        }
        let grid = MacForm.grid(rows)
        MacForm.centre(grid.row(at: 0))
        // IDT_COPY_INFO 103 (SS_NOPREFIX | SS_LEFTNOWORDWRAP): at most kCopyDialog_NumInfoLines
        // lines, never wrapped.
        let lines = info.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .prefix(Self.numInfoLines)
        let infoField = MacForm.note(lines.joined(separator: "\n"))
        // The info lines arrive bidi-isolated (PanelFormat.itemsInfo); a left-to-right base
        // keeps "Files: 1" in that order in Arabic or Hebrew too (`Bidi`, requests.md).
        Bidi.makeLeftToRight(infoField)
        infoField.cell?.wraps = false
        infoField.lineBreakMode = .byTruncatingMiddle
        infoField.isHidden = info.isEmpty
        // each line shortened in the middle at the dialog's width, never widening it
        infoField.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        infoField.translatesAutoresizingMaskIntoConstraints = false
        infoField.widthAnchor.constraint(lessThanOrEqualToConstant: 520).isActive = true
        infoField.toolTip = info
        let buttons = MacForm.buttonRow(trailing: [
            MacForm.cancelButton(target: self, action: #selector(cancelClicked)),                    // IDCANCEL
            MacForm.confirmButton(confirm ?? Lang.text(401, "OK"), target: self, action: #selector(okClicked)), // IDOK
        ])
        let body = MacForm.body([grid, infoField], buttons: buttons)
        MacForm.stretch(grid, in: body)
        DialogKit.install(body, in: window, parent: parent, minimumWidth: 560)
        window.initialFirstResponder = combo
    }

    /// Runs modally on the main thread; the whole value is selected first so typing replaces it.
    func run() -> (path: String, folderName: String?)? {
        // native-look: a sheet of the main window (DialogKit.sheetParent), else a window.
        if DialogKit.sheetParent(for: window) == nil { window.makeKeyAndOrderFront(nil) }
        combo.selectText(nil)
        DialogKit.runModal(for: window, asSheet: true)
        window.orderOut(nil)
        return result
    }

    /// OnButtonSetPath (CopyDialog.cpp:84-97): MyBrowseForFolder(IDS_SET_FOLDER 6007, current
    /// text); the answer is a dir prefix and replaces the text.
    @objc private func browseClicked() {
        // IDS_SET_FOLDER has no built-in English string on Windows (01b §4.5); every call site
        // (Copy, Split, Combine, Link) uses the same fallback, the line of the English template
        // `Lang/en.ttt`.
        let title = Lang.text(6007, "Select destination folder.")
        guard let path = BrowseDialog.forFolder(title: title, initialPath: combo.stringValue, parent: window) else {
            return
        }
        combo.stringValue = path
    }

    /// OnButtonClicked IDX_EXTRACT_NAME_ENABLE (ExtractDialog.cpp:263-264): show / hide the edit.
    @objc private func toggleName() {
        nameField.isHidden = nameEnableBox.state != .on
        DialogKit.refreshKeyViewLoop(window)
    }

    @objc private func okClicked() {
        // OnOK: _path.GetText(Value), untrimmed; the name as ExtractDialog's OnOK reads it (Trim).
        var name: String?
        if hasNameRow, nameEnableBox.state == .on {
            let trimmed = nameField.stringValue.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { name = trimmed }
        }
        result = (combo.stringValue, name)
        NSApp.stopModal()
    }

    @objc private func cancelClicked() {
        result = nil
        NSApp.stopModal()
    }
}
