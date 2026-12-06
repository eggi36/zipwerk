// SplitDialog.swift -- File > Split file... (IDM_SPLIT 549), CSplitDialog / IDD_SPLIT 7300
// "Split File", resizable. Parity: 01b-fm-dialogs-settings.md 4.20, 01 3.14.

import AppKit
import SevenZipKit

final class SplitDialog: NSObject {

    struct Result {
        /// The destination directory (IDC_SPLIT_PATH 100).
        var path: String
        /// The parsed volume sizes (IDC_SPLIT_VOLUME 102 through ParseVolumeSizes).
        var volumeSizes: [UInt64]
    }

    private let window: NSWindow
    private let pathCombo = WinComboBox()        // IDC_SPLIT_PATH 100 (MY_COMBO_WITH_EDIT)
    private let volumeCombo = WinComboBox()      // IDC_SPLIT_VOLUME 102
    private var result: Result?
    private let filePath: String

    private init(filePath: String, path: String, parent: NSWindow?) {
        self.filePath = filePath
        // CSplitDialog::OnInit: the caption gets " <FilePath>" appended ("Split File b.bin" in
        // 7zFM 25.01, ai/reports/wincompare.md); IDD_SPLIT has no separate file-name label.
        let caption = Lang.text(7300, "Split File")
        window = DialogKit.window(title: filePath.isEmpty ? caption : caption + " " + filePath, resizable: true)
        super.init()

        pathCombo.stringValue = path
        pathCombo.usesDataSource = false
        pathCombo.completes = false

        volumeCombo.usesDataSource = false
        volumeCombo.removeAllItems()
        volumeCombo.addItems(withObjectValues: SZSplitVolumePresets())     // AddVolumeItems
        volumeCombo.stringValue = SZSplitVolumePresets().first ?? "10M"    // first entry selected

        // IDD_SPLIT 7300 the Mac way (MacForm): the file as a heading (a sheet has no title bar),
        // the labels left of the path and the volume size, "Choose…" for IDB_SPLIT_PATH 101 "...",
        // the confirming button "Split".
        let heading = MacForm.section(caption + " " + (filePath as NSString).lastPathComponent)
        MacForm.shrinkable(heading, width: 520)
        heading.toolTip = filePath
        MacForm.width(pathCombo, 340, minimum: true)
        MacForm.width(volumeCombo, 160)
        let choose = MacForm.chooseButton(target: self, action: #selector(browseClicked))      // IDB_SPLIT_PATH 101
        let volumeText = Lang.dialogText(7300, 7302, "Split to volumes,  bytes:")
            .replacingOccurrences(of: ",  ", with: ", ")
        let grid = MacForm.grid([
            [MacForm.label(Lang.text(7301, "Split to:")), MacForm.row([pathCombo, choose], alignment: .centerY)], // IDT_SPLIT_PATH 7301 / IDC 100
            [MacForm.label(volumeText), volumeCombo],                                                             // IDT_SPLIT_VOLUME 7302 / IDC 102
        ])
        MacForm.centre(grid.row(at: 0))
        MacForm.centre(grid.row(at: 1))
        let buttons = MacForm.buttonRow(trailing: [
            MacForm.cancelButton(target: self, action: #selector(cancelClicked)),                                  // IDCANCEL
            MacForm.confirmButton(MacTerm.split.title(windows: Lang.text(401, "OK")), target: self, action: #selector(okClicked)), // IDOK
        ])
        let body = MacForm.body([heading, grid], buttons: buttons)
        MacForm.stretch(grid, in: body, fixedRows: [1])     // the volume size keeps its width
        body.setCustomSpacing(12, after: heading)
        DialogKit.install(body, in: window, parent: parent, minimumWidth: 560)
        window.initialFirstResponder = pathCombo           // CSplitDialog: the path has the focus (recheck §6)
    }

    @objc private func browseClicked() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = Lang.text(6007, "Select destination folder.")        // IDS_SET_FOLDER
        panel.directoryURL = URL(fileURLWithPath: pathCombo.stringValue)
        if panel.runModal() == .OK, let url = panel.url {
            pathCombo.stringValue = url.path + "/"
        }
    }

    /// OnOK (:102-115): ParseVolumeSizes must succeed, else IDS_INCORRECT_VOLUME_SIZE 7307
    /// and the dialog stays open.
    @objc private func okClicked() {
        guard let sizes = SZSplitFile.parseVolumeSizes(volumeCombo.stringValue), !sizes.isEmpty else {
            // SplitDialog.cpp:110: "7-Zip", MB_ICONERROR.
            WinMessageBox.run(Lang.text(7307, "Incorrect volume size"), icon: .error, owner: window)
            return
        }
        result = Result(path: pathCombo.stringValue, volumeSizes: sizes.map { $0.uint64Value })
        NSApp.stopModal()
    }

    @objc private func cancelClicked() {
        result = nil
        NSApp.stopModal()
    }

    /// Shows the dialog; nil when the user cancelled.
    static func run(filePath: String, path: String, parent: NSWindow? = nil) -> Result? {
        let dialog = SplitDialog(filePath: filePath, path: path, parent: parent)
        DialogKit.runModal(for: dialog.window, asSheet: true)   // native-look: a sheet
        dialog.window.orderOut(nil)
        return dialog.result
    }
}
