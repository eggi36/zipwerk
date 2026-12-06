// OverwriteDialog.swift -- COverwriteDialog / IDD_OVERWRITE 3500 "Confirm File Replace"
// (OverwriteDialog.cpp/.rc), built in code. Parity: 01b-fm-dialogs-settings.md 4.15.
//
// Answers map one-to-one onto NOverwriteAnswer (SZOverwriteAnswer):
//   IDYES -> .yes, IDB_YES_TO_ALL 440 -> .yesToAll, IDNO -> .no, IDB_NO_TO_ALL 441 ->
//   .noToAll, IDB_AUTO_RENAME 3505 -> .autoRename, IDCANCEL -> .cancel.
// 7zFM has no "Auto Rename Existing" button: that is an *overwrite mode* of the Extract
// dialog (IDS_EXTRACT_OVERWRITE_RENAME_EXISTING 3425) and there is no NOverwriteAnswer for
// it, so the six buttons above are the complete set.

import AppKit
import SevenZipKit
import UniformTypeIdentifiers

final class OverwriteDialog: NSObject {

    /// COverwriteDialog::CFileInfo (OverwriteDialog.h:13-40).
    struct FileInfo {
        var path: String
        var size: UInt64?
        var time: Date?
        /// Is_FileSystemFile: use the file's own icon instead of the extension's.
        var isFileSystemFile: Bool = true

        init(path: String, size: UInt64? = nil, time: Date? = nil, isFileSystemFile: Bool = true) {
            self.path = path
            self.size = size
            self.time = time
            self.isFileSystemFile = isFileSystemFile
        }
    }

    struct Result {
        var answer: SZOverwriteAnswer
        /// The name the dialog suggests for .autoRename (AutoRenamePath equivalent).
        var suggestedName: String?
    }

    /// kCurrentFileNameSizeLimit (OverwriteDialog.cpp:34)
    private static let nameSizeLimit = 72

    private let window: NSWindow
    private var result = Result(answer: .cancel, suggestedName: nil)
    private let oldInfo: FileInfo
    private let newInfo: FileInfo

    private init(oldInfo: FileInfo, newInfo: FileInfo, showExtraButtons: Bool, defaultIsNo: Bool, parent: NSWindow?) {
        self.oldInfo = oldInfo
        self.newInfo = newInfo
        // IDD_OVERWRITE 3500, caption "Confirm File Replace", MY_MODAL_DIALOG_STYLE
        window = DialogKit.window(title: Lang.text(3500, "Confirm File Replace"), resizable: false)
        super.init()

        // IDD_OVERWRITE 3500 the Mac way, as Finder asks: the question as a heading, the existing
        // and the new item with icon, size and date, "Apply to all", and Replace / Skip / Keep
        // Both. The six answers stay: Replace = IDYES, Skip = IDNO, Keep Both = IDB_AUTO_RENAME
        // 3505, and with "Apply to all" Replace / Skip answer IDB_YES_TO_ALL 440 / IDB_NO_TO_ALL
        // 441; Cancel = IDCANCEL.
        let name = (newInfo.path as NSString).lastPathComponent
        let question = MacTerm.alreadyExists.title(windows: Lang.text(3501, "Destination folder already contains processed file."))
            .replacingOccurrences(of: "%1", with: name)
        let heading = MacForm.section(question)                                                   // IDT_OVERWRITE_HEADER 3501
        heading.lineBreakMode = .byWordWrapping
        heading.maximumNumberOfLines = 3
        heading.preferredMaxLayoutWidth = 440
        func item(_ caption: String, _ info: FileInfo) -> NSView {
            let icon = Self.iconView(info)
            icon.translatesAutoresizingMaskIntoConstraints = false
            icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
            let title = NSTextField(labelWithString: caption)
            title.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            title.textColor = .secondaryLabelColor
            let details = MacForm.note(Self.infoText(info))
            details.textColor = .labelColor
            details.preferredMaxLayoutWidth = 380
            return MacForm.row([icon, MacForm.column([title, details], spacing: 2)], spacing: 12, alignment: .top)
        }
        let old = item(MacTerm.existingItem.title(windows: Lang.text(3502, "Would you like to replace the existing file")), oldInfo) // 100 / 102
        let new = item(MacTerm.newItem.title(windows: Lang.text(3503, "with this one?")), newInfo)                                   // 110 / 112
        applyToAllBox = DialogKit.checkbox(MacTerm.applyToAll.title, target: nil, action: nil)
        applyToAllBox.isHidden = !showExtraButtons     // ShowItem_Bool(false) for a single item (:248)

        let replace = DialogKit.button(MacTerm.replace.title(windows: Lang.text(406, "Yes")), target: self, action: #selector(answerReplace))
        let skip = DialogKit.button(MacTerm.skip.title(windows: Lang.text(407, "No")), target: self, action: #selector(answerSkip))
        let keepBoth = DialogKit.button(MacTerm.keepBoth.title(windows: Lang.text(3505, "Auto Rename")), target: self,
                                        action: #selector(answerAutoRename))
        keepBoth.isHidden = !showExtraButtons
        // Auto Rename (IDB_AUTO_RENAME 3505) is an answer for every later conflict too
        // (NOverwriteAnswer::kAutoRename): say so, as the box under the items does not apply to it.
        keepBoth.toolTip = MacTerm.keepBothAll.title(windows: Lang.text(3505, "Auto Rename"))
        let cancel = MacForm.cancelButton(target: self, action: #selector(answerCancel))
        replace.setAccessibilityIdentifier("overwriteReplace")
        skip.setAccessibilityIdentifier("overwriteSkip")
        keepBoth.setAccessibilityIdentifier("overwriteKeepBoth")
        let buttons = MacForm.buttonRow(leading: [cancel], trailing: [skip, keepBoth, replace])
        let body = MacForm.body([heading, old, new, applyToAllBox], buttons: buttons)
        body.setCustomSpacing(20, after: heading)
        DialogKit.install(body, in: window, parent: parent, minimumWidth: 520)
        // DefaultButton_is_NO (:255-261)
        window.initialFirstResponder = defaultIsNo ? skip : replace
        (defaultIsNo ? skip : replace).keyEquivalent = "\r"
    }

    private var applyToAllBox = NSButton()

    /// The 32 x 32 file icon (SHGetFileInfo SHGFI_ICON), at the static's top left.
    private static func iconView(_ info: FileInfo) -> NSImageView {
        let icon = NSImageView()
        icon.image = OverwriteDialog.icon(for: info)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.imageAlignment = .alignTopLeft
        return icon
    }

    /// SetFileInfoControl (OverwriteDialog.cpp:90-118): the folder part (up to the last separator)
    /// and the name on two lines, each ReduceString-ed, then AddSizeValue and "Modified: <time>"
    /// (:96-117). An undefined size or time leaves its line empty, as on Windows.
    private static func infoText(_ info: FileInfo) -> String {
        let slash = info.path.range(of: "/", options: .backwards)
        let folderPart = slash.map { String(info.path[..<$0.upperBound]) } ?? ""
        let namePart = slash.map { String(info.path[$0.upperBound...]) } ?? info.path
        var lines: [String] = [ProgressFormatting.reduce(folderPart, limit: nameSizeLimit),
                               ProgressFormatting.reduce(namePart, limit: nameSizeLimit)]
        lines.append(info.size.map { Formatting.sizeValue($0) } ?? "")
        if let time = info.time {
            // IDS_PROP_MTIME (lang 1000 + kpidMTime = 1012) + ConvertUtcFileTimeToString
            lines.append(Lang.text(1012, "Modified") + ": " + TimeMenuDelegate.format(time, level: 0, utc: SZFolder.timestampShowUTC))
        }
        return lines.joined(separator: "\n")
    }

    /// AddSizeValue (:68-88): " (N K)" / " (N M)" / " (N G)".
    private static func icon(for info: FileInfo) -> NSImage {
        if info.isFileSystemFile, FileManager.default.fileExists(atPath: info.path) {
            return NSWorkspace.shared.icon(forFile: info.path)
        }
        let ext = (info.path as NSString).pathExtension
        if !ext.isEmpty {
            return NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
        }
        return NSWorkspace.shared.icon(for: .data)
    }

    // MARK: running

    /// Shows the dialog modally on the main thread and returns the answer.
    /// `showExtraButtons` = CExtractCallbackImp's "more than one item" flag.
    @discardableResult
    static func run(oldFile: FileInfo, newFile: FileInfo, showExtraButtons: Bool = true,
                    defaultIsNo: Bool = false, parent: NSWindow? = nil) -> Result {
        let dialog = OverwriteDialog(oldInfo: oldFile, newInfo: newFile,
                                    showExtraButtons: showExtraButtons, defaultIsNo: defaultIsNo, parent: parent)
        DialogKit.runModal(for: dialog.window, asSheet: true)   // native-look: a sheet
        dialog.window.orderOut(nil)
        return dialog.result
    }

    private func finish(_ answer: SZOverwriteAnswer, suggestedName: String? = nil) {
        result = Result(answer: answer, suggestedName: suggestedName)
        NSApp.stopModal()
    }

    private var appliesToAll: Bool { !applyToAllBox.isHidden && applyToAllBox.state == .on }
    @objc private func answerReplace() { finish(appliesToAll ? .yesToAll : .yes) }     // IDB_YES_TO_ALL 440 / IDYES
    @objc private func answerSkip() { finish(appliesToAll ? .noToAll : .no) }          // IDB_NO_TO_ALL 441 / IDNO
    @objc private func answerCancel() { finish(.cancel) }

    /// The engine names the copy itself (AutoRenamePath, FilePathAutoRename.cpp: "name_1.ext"), for
    /// this file and every later conflict of the operation alike; the dialog only reports the answer.
    @objc private func answerAutoRename() { finish(.autoRename) }
}
