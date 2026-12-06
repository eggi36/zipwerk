// PasswordDialog.swift -- CPasswordDialog / IDD_PASSWORD 3800 "Enter password"
// (PasswordDialog.cpp/.rc), built in code. Parity: 01b-fm-dialogs-settings.md 4.16.
//
// One field and "Show password", for the extract / open side and for the compress side alike:
// CUpdateCallbackGUI2::CryptoGetTextPassword2 shows the very same CPasswordDialog
// (UpdateCallbackGUI2.cpp:54-60), with no verify field and no "Encrypt file names" -- those are
// the Add to Archive dialog's own controls. Every control is on IDD_PASSWORD's template rect
// (324 x 143 px, fixed; dlgfeel). `requiresVerification` / `showsEncryptFileNames` are kept in
// `Options` for source compatibility and no longer change the dialog.

import AppKit
import SevenZipKit

final class PasswordDialog: NSObject, NSTextFieldDelegate {

    struct Options {
        /// Shown under the title; the archive or file the password is for.
        var subject: String = ""
        /// Show the verify field and validate that both entries match (compress side).
        var requiresVerification = false
        /// Show the "Encrypt file names" checkbox (7z header encryption, -mhe).
        var showsEncryptFileNames = false
        var encryptFileNames = false
        /// NExtract::Read_ShowPassword(): the remembered state of the Show checkbox.
        var showPassword = SZSettings.bool(forKey: "Extraction.ShowPassword", defaultValue: false)
        var password = ""
    }

    struct Result {
        var password: String
        var showPassword: Bool
        var encryptFileNames: Bool
    }

    private let window: NSWindow
    private let options: Options
    private var result: Result?

    // Controls (Windows IDs in comments)
    private let passwordField = NSSecureTextField()     // IDE_PASSWORD_PASSWORD 120
    private let plainField = NSTextField()              // same control with PasswordChar = 0
    private let verifyField = NSSecureTextField()       // IDE_COMPRESS_PASSWORD2 121
    private let plainVerifyField = NSTextField()
    private let showBox: NSButton                       // IDX_PASSWORD_SHOW 3803
    private let encryptNamesBox: NSButton               // IDX_COMPRESS_ENCRYPT_FILE_NAMES 4016
    private let mismatchLabel = DialogKit.label("")     // IDS_PASSWORD_NOT_MATCH 3804
    private let okButton: NSButton                      // IDOK

    private init(options: Options, parent: NSWindow?) {
        self.options = options
        window = DialogKit.window(title: Lang.text(3800, "Enter password"), resizable: false)
        showBox = DialogKit.checkbox(Lang.dialogText(3800, 3803, "Show password"), target: nil, action: nil)
        encryptNamesBox = DialogKit.checkbox(Lang.text(4016, "Encrypt file names"), target: nil, action: nil)
        okButton = DialogKit.button(Lang.text(401, "OK"), target: nil, action: #selector(NSObject.doesNotRecognizeSelector(_:)), key: "\r")
        super.init()

        okButton.target = self
        okButton.action = #selector(accept)
        let cancel = DialogKit.button(Lang.text(402, "Cancel"), target: self, action: #selector(cancel), key: "\u{1b}")
        showBox.target = self
        showBox.action = #selector(toggleShowPassword)
        showBox.state = options.showPassword ? .on : .off
        encryptNamesBox.state = options.encryptFileNames ? .on : .off
        encryptNamesBox.isHidden = !options.showsEncryptFileNames

        for field in [passwordField, plainField, verifyField, plainVerifyField] {
            field.stringValue = options.password
            field.delegate = self
        }

        // IDD_PASSWORD 3800 the Mac way (MacForm), as macOS asks for a password: the app icon
        // at the left, the question as a heading with the archive's name, the field
        // with "Show password" under it, Cancel and OK.
        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true
        let heading = MacForm.section(Lang.text(3800, "Enter password"))
        // The archive's path on one line, shortened in the middle to the field's width.
        let subject = MacForm.note(options.subject)
        subject.isHidden = options.subject.isEmpty
        subject.maximumNumberOfLines = 1
        subject.lineBreakMode = .byTruncatingMiddle
        subject.cell?.truncatesLastVisibleLine = true
        subject.toolTip = options.subject
        subject.widthAnchor.constraint(lessThanOrEqualToConstant: 360).isActive = true
        for field in [passwordField, plainField] { MacForm.width(field, 260) }
        let enter = MacForm.label(MacTerm.passwordLabel.title(windows: Lang.dialogText(3800, 3801, "Enter password:")))     // IDT_PASSWORD_ENTER 3801
        let grid = MacForm.grid([
            [enter, MacForm.row([passwordField, plainField])],                          // IDE_PASSWORD_PASSWORD 120
            [NSGridCell.emptyContentView, showBox],                                     // IDX_PASSWORD_SHOW 3803
        ])
        let text = MacForm.column([heading, subject, grid], spacing: 6)
        text.setCustomSpacing(14, after: subject)
        let top = MacForm.row([icon, text], spacing: 16, alignment: .top)
        let buttons = MacForm.buttonRow(trailing: [cancel, okButton])
        let body = MacForm.body([top], buttons: buttons)
        // Before install: one of the two fields is hidden, or the window is sized for both side
        // by side (as wide as two password fields, empty on the right).
        applyShowPassword()
        DialogKit.install(body, in: window, parent: parent, minimumWidth: 460)
        window.initialFirstResponder = options.showPassword ? plainField : passwordField
    }

    /// SetTextSpec (PasswordDialog.cpp:43-52): SetPasswordChar(show ? 0 : '*') and re-set
    /// the text — implemented on macOS by swapping the secure and the plain field.
    private func applyShowPassword() {
        let show = showBox.state == .on
        plainField.isHidden = !show
        passwordField.isHidden = show
        plainVerifyField.isHidden = !show
        verifyField.isHidden = show
        if show {
            plainField.stringValue = passwordField.stringValue
            plainVerifyField.stringValue = verifyField.stringValue
        } else {
            passwordField.stringValue = plainField.stringValue
            verifyField.stringValue = plainVerifyField.stringValue
        }
        DialogKit.refreshKeyViewLoop(window)
    }

    private var enteredPassword: String {
        showBox.state == .on ? plainField.stringValue : passwordField.stringValue
    }

    private var enteredVerification: String {
        showBox.state == .on ? plainVerifyField.stringValue : verifyField.stringValue
    }

    /// IDX_PASSWORD_SHOW 3803 clicked: swap the fields and keep typing in the visible one.
    @objc private func toggleShowPassword() {
        applyShowPassword()
        window.makeFirstResponder(showBox.state == .on ? plainField : passwordField)
    }

    @objc private func accept() {
        // OnOK (:54-58) -> ReadControls.
        result = Result(password: enteredPassword,
                        showPassword: showBox.state == .on,
                        encryptFileNames: encryptNamesBox.state == .on)
        NSApp.stopModal()
    }

    @objc private func cancel() {
        result = nil
        NSApp.stopModal()
    }

    // MARK: running

    /// Runs the dialog modally on the main thread. nil = Cancel (the caller returns E_ABORT).
    /// Saves the Show-password state like CExtractCallbackImp does (Save_ShowPassword).
    static func run(_ options: Options = Options(), parent: NSWindow? = nil) -> Result? {
        let dialog = PasswordDialog(options: options, parent: parent)
        DialogKit.runModal(for: dialog.window, asSheet: true)   // native-look: a sheet
        dialog.window.orderOut(nil)
        if let result = dialog.result, result.showPassword != options.showPassword {
            Settings.extractShowPassword = result.showPassword   // through Settings, so observers hear it
        }
        return dialog.result
    }

    /// Convenience for the extract side: just the password for `path`, nil on Cancel.
    static func askPassword(forPath path: String, parent: NSWindow? = nil) -> String? {
        var options = Options()
        options.subject = (path as NSString).lastPathComponent
        return run(options, parent: parent)?.password
    }
}
