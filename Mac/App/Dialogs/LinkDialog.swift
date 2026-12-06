// LinkDialog.swift -- File > Link... (IDM_LINK 558), CLinkDialog / IDD_LINK 7700 "Link",
// resizable. Parity: 01b-fm-dialogs-settings.md 4.10, 01 3.11, 01 9 #8.
//
// macOS has only two of the five Windows link types:
//   * "Hard Link"              -> link(2)            (IDR_LINK_TYPE_HARD 7711)
//   * "File Symbolic Link"     -> symlink(2)         (IDR_LINK_TYPE_SYM_FILE 7712)
//   * "Directory Symbolic Link"-> symlink(2)         (IDR_LINK_TYPE_SYM_DIR 7713)
// A POSIX symlink does not distinguish file from directory, so the two symbolic types differ
// only in the kind check they enforce, exactly like the Windows "Incorrect link type" test.
// "Directory Junction" (7714) and "WSL" (7715) are NTFS reparse-point flavours that do not
// exist here: their radio buttons are shown, as on Windows, but disabled (dlgfeel).

import AppKit

final class LinkDialog: NSObject {

    enum LinkType: Int {
        case hard = 7711        // IDR_LINK_TYPE_HARD
        case symbolicFile = 7712 // IDR_LINK_TYPE_SYM_FILE
        case symbolicDir = 7713  // IDR_LINK_TYPE_SYM_DIR
    }

    private let window: NSWindow
    private let fromCombo = WinComboBox()        // IDC_LINK_PATH_FROM 100
    private let toCombo = WinComboBox()          // IDC_LINK_PATH_TO 101
    private let currentTarget = DialogKit.label("")  // IDT_LINK_PATH_TO_CUR 102
    private let hardRadio: NSButton
    private let symFileRadio: NSButton
    private let symDirRadio: NSButton
    private let currentDirPrefix: String
    private var didCreateLink = false

    private init(currentDirPrefix: String, filePath: String, anotherPath: String, parent: NSWindow?) {
        self.currentDirPrefix = currentDirPrefix
        window = DialogKit.window(title: Lang.text(7700, "Link"), resizable: true)
        // AppKit groups radio buttons that share a superview AND an action; without an
        // action they would all stay selectable at once (WS_GROUP equivalent).
        hardRadio = DialogKit.radio(Lang.text(7711, "Hard Link"), target: nil,
                                    action: #selector(linkTypeChanged))
        symFileRadio = DialogKit.radio(Lang.text(7712, "File Symbolic Link"), target: nil,
                                       action: #selector(linkTypeChanged))
        symDirRadio = DialogKit.radio(Lang.text(7713, "Directory Symbolic Link"), target: nil,
                                      action: #selector(linkTypeChanged))
        super.init()
        for radio in [hardRadio, symFileRadio, symDirRadio] { radio.target = self }

        let fm = FileManager.default
        var isDirectory = false
        var exists = false
        var isLink = false
        var linkTarget: String?
        if let attributes = try? fm.attributesOfItem(atPath: filePath) {
            exists = true
            isLink = (attributes[.type] as? FileAttributeType) == .typeSymbolicLink
            if isLink {
                linkTarget = try? fm.destinationOfSymbolicLink(atPath: filePath)
                var resolved = ObjCBool(false)
                _ = fm.fileExists(atPath: filePath, isDirectory: &resolved)
                isDirectory = resolved.boolValue
            } else {
                isDirectory = (attributes[.type] as? FileAttributeType) == .typeDirectory
            }
        }

        // OnInit (:87-179): an existing symlink edits itself, otherwise the other panel's
        // folder is the link to create and FilePath is the target.
        if isLink {
            fromCombo.stringValue = filePath
            toCombo.stringValue = linkTarget ?? filePath
            currentTarget.stringValue = linkTarget ?? ""
            currentTarget.toolTip = linkTarget
        } else {
            fromCombo.stringValue = anotherPath
            toCombo.stringValue = filePath
            currentTarget.stringValue = ""
        }
        for radio in [hardRadio, symFileRadio, symDirRadio] { radio.state = .off }
        if exists, !isLink, !isDirectory {
            hardRadio.state = .on                 // default for a plain file (:171)
        } else if isDirectory {
            symDirRadio.state = .on               // default for a folder / dir symlink (:164)
        } else {
            symFileRadio.state = .on              // default when FilePath is missing (:102)
        }

        for combo in [fromCombo, toCombo] {
            combo.usesDataSource = false
            combo.completes = false
        }
        // IDR_LINK_TYPE_JUNCTION 7714 / IDR_LINK_TYPE_WSL 7715: NTFS-only, so never selectable.
        let junctionRadio = DialogKit.radio(Lang.text(7714, "Directory Junction"), target: self,
                                            action: #selector(linkTypeChanged))
        let wslRadio = DialogKit.radio(Lang.text(7715, "WSL"), target: self, action: #selector(linkTypeChanged))
        for radio in [junctionRadio, wslRadio] {
            radio.state = .off
            radio.isEnabled = false
        }

        // IDD_LINK 7700 the Mac way (MacForm): labels left of the two paths with "Choose…"
        // (IDB_LINK_PATH_FROM 103 / IDB_LINK_PATH_TO 104), the link type as a radio column without
        // IDG_LINK_TYPE 7710's box. Junction and WSL (7714 / 7715) are NTFS-only and never
        // selectable, so they are not shown.
        for combo in [fromCombo, toCombo] { MacForm.width(combo, 360, minimum: true) }
        let browseFrom = MacForm.chooseButton(target: self, action: #selector(browseFromClicked))
        let browseTo = MacForm.chooseButton(target: self, action: #selector(browseToClicked))
        junctionRadio.isHidden = true
        wslRadio.isHidden = true
        currentTarget.textColor = .secondaryLabelColor
        MacForm.shrinkable(currentTarget, width: 440)
        let types = MacForm.column([hardRadio, symFileRadio, symDirRadio, junctionRadio, wslRadio], spacing: 6)
        let grid = MacForm.grid([
            [MacForm.label(Lang.text(7702, "Link from:")), MacForm.row([fromCombo, browseFrom], alignment: .centerY)], // IDT_LINK_PATH_FROM 7702 / IDC 100
            [MacForm.label(Lang.text(7703, "Link to:")), MacForm.row([toCombo, browseTo], alignment: .centerY)],       // IDT_LINK_PATH_TO 7703 / IDC 101
            [NSGridCell.emptyContentView, currentTarget],                                                               // IDT_LINK_PATH_TO_CUR 102
            [MacForm.label(Lang.text(7710, "Link Type") + ":"), types],                                                 // IDG_LINK_TYPE 7710, 7711-7715
        ])
        MacForm.centre(grid.row(at: 0))
        MacForm.centre(grid.row(at: 1))
        grid.row(at: 2).isHidden = currentTarget.stringValue.isEmpty
        grid.row(at: 3).topPadding = 8
        let buttons = MacForm.buttonRow(trailing: [
            MacForm.cancelButton(target: self, action: #selector(cancelClicked)),                                     // IDCANCEL
            MacForm.confirmButton(Lang.text(7701, "Link"), target: self, action: #selector(linkClicked)),            // IDB_LINK_LINK 7701
        ])
        let body = MacForm.body([grid], buttons: buttons)
        MacForm.stretch(grid, in: body, fixedRows: [2, 3])
        DialogKit.install(body, in: window, parent: parent, minimumWidth: 600)
        // The radio group is one Tab stop (the arrow keys move inside it): Tab from whichever
        // radio has the focus goes to what follows the group, and Tab or Shift-Tab into the
        // group lands on the chosen radio (`chainRadios`).
        beforeRadios = hardRadio.previousKeyView
        afterRadios = symDirRadio.nextKeyView
        chainRadios()
        window.initialFirstResponder = fromCombo
    }

    private weak var beforeRadios: NSView?
    private weak var afterRadios: NSView?

    /// Links the chosen radio between the views around the group; the other two lead on to the
    /// view after it. The chosen one is linked last, so it is the next view's previous key view.
    private func chainRadios() {
        let radios = [hardRadio, symFileRadio, symDirRadio]
        let chosen = radios.first { $0.state == .on } ?? hardRadio
        for radio in radios where radio !== chosen { radio.nextKeyView = afterRadios }
        beforeRadios?.nextKeyView = chosen
        chosen.nextKeyView = afterRadios
    }

    @objc private func linkTypeChanged(_ sender: Any?) {
        chainRadios()
    }

    private var selectedType: LinkType {
        if hardRadio.state == .on { return .hard }
        if symDirRadio.state == .on { return .symbolicDir }
        return .symbolicFile
    }

    @objc private func browseFromClicked() { browse(into: fromCombo) }
    @objc private func browseToClicked() { browse(into: toCombo) }

    private func browse(into combo: NSComboBox) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = Lang.text(6007, "Select destination folder.")     // IDS_SET_FOLDER
        if !combo.stringValue.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: combo.stringValue)
        }
        if panel.runModal() == .OK, let url = panel.url {
            combo.stringValue = url.path + "/"
        }
    }

    /// OnButton_Link (:262-350).
    @objc private func linkClicked() {
        var from = fromCombo.stringValue
        let to = toCombo.stringValue
        if from.isEmpty {
            showError("Incorrect link")
            return
        }
        if !from.hasPrefix("/") {
            from = currentDirPrefix + from      // a relative "from" gets CurDirPrefix
        }
        let fm = FileManager.default
        let type = selectedType

        // A directory as "from" means "create the link inside it", like the Windows dialog
        // where the other panel's folder is offered as the link location.
        var fromIsDir = ObjCBool(false)
        if fm.fileExists(atPath: from, isDirectory: &fromIsDir), fromIsDir.boolValue,
           !isSymbolicLink(from) {
            from = (from as NSString).appendingPathComponent((to as NSString).lastPathComponent)
        }

        // A relative target is relative to the link's own folder -- what a symlink stores and
        // what the kernel resolves it against. The kind check and link(2) take it resolved; the
        // process's working directory ("/") means nothing here.
        let resolvedTo = to.hasPrefix("/") ? to
            : (((from as NSString).deletingLastPathComponent as NSString).appendingPathComponent(to) as NSString)
                .standardizingPath

        // The existing paths must match the dir/file kind of the chosen type.
        var toIsDir = ObjCBool(false)
        let toExists = fm.fileExists(atPath: resolvedTo, isDirectory: &toIsDir)
        if toExists {
            if type == .symbolicDir && !toIsDir.boolValue {
                showError("Incorrect link type")
                return
            }
            if type != .symbolicDir && toIsDir.boolValue {
                showError("Incorrect link type")
                return
            }
        }

        if to.isEmpty {
            // Empty target removes an existing link (NIO::DeleteReparseData).
            if isSymbolicLink(from) {
                do { try fm.removeItem(atPath: from) } catch { showError(error.localizedDescription); return }
                didCreateLink = true
                NSApp.stopModal()
                return
            }
            showError("Incorrect link")
            return
        }

        // Refuse to hide the data of an existing non-empty regular file.
        if let attributes = try? fm.attributesOfItem(atPath: from),
           (attributes[.type] as? FileAttributeType) == .typeRegular,
           (attributes[.size] as? NSNumber)?.int64Value ?? 0 > 0 {
            showError("WARNING: reparse point will hide the data of existing file")
            return
        }
        // Only a link, an empty file or an empty folder is replaced; anything else at `from` stays
        // and the link is not made (CreateSymbolicLink / CreateHardLink fail on an existing name).
        // removeItem on a folder would delete its whole tree.
        if isSymbolicLink(from) {
            try? fm.removeItem(atPath: from)
        } else if let attributes = try? fm.attributesOfItem(atPath: from) {
            let type = attributes[.type] as? FileAttributeType
            let isEmptyFolder = type == .typeDirectory && ((try? fm.contentsOfDirectory(atPath: from))?.isEmpty ?? false)
            guard type == .typeRegular || isEmptyFolder else {
                showError(String(cString: strerror(EEXIST)) + ":\n" + from)
                return
            }
            if rmdir(from) != 0 && unlink(from) != 0 {
                showError(String(cString: strerror(errno)) + ":\n" + from)
                return
            }
        }

        do {
            if type == .hard {
                // link(2): both pointers must stay valid for the whole call.
                let status = resolvedTo.withCString { target in from.withCString { newPath in link(target, newPath) } }
                if status != 0 {
                    let code = errno
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(code),
                                  userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(code))])
                }
            } else {
                try fm.createSymbolicLink(atPath: from, withDestinationPath: to)
            }
        } catch {
            showError(error.localizedDescription)
            return
        }
        didCreateLink = true
        NSApp.stopModal()
    }

    private func isSymbolicLink(_ path: String) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return false }
        return (attributes[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    @objc private func cancelClicked() {
        didCreateLink = false
        NSApp.stopModal()
    }

    /// MessageBoxW(MyFormatMessage(GetLastError()), "7-Zip", MB_ICONERROR)
    private func showError(_ text: String) {
        WinMessageBox.run(text, icon: .error, owner: window)
    }

    /// Returns true when a link was created (the caller then refreshes the panel).
    @discardableResult
    static func run(currentDirPrefix: String, filePath: String, anotherPath: String,
                    parent: NSWindow? = nil) -> Bool {
        let dialog = LinkDialog(currentDirPrefix: currentDirPrefix, filePath: filePath,
                                anotherPath: anotherPath, parent: parent)
        DialogKit.runModal(for: dialog.window, asSheet: true)   // native-look: a sheet
        dialog.window.orderOut(nil)
        return dialog.didCreateLink
    }
}
