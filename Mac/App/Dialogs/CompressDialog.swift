// CompressDialog.swift -- "Add to Archive" (IDD_COMPRESS 4000), the port of
// CPP/7zip/UI/GUI/CompressDialog.cpp's UI half. Every control keeps its Windows resource ID
// in a comment and takes its label from the lang table by ID (`kLangIDs`,
// CompressDialog.cpp:45-84). The computation half lives in CompressModel.swift.
//
// Parity: 01b-fm-dialogs-settings.md section 4.23 (controls, combo cascades, OnOK
// validation), 01-fm-feature-inventory.md section 8.5 (what the result becomes).

import AppKit
import SevenZipKit

/// What `UpdateGUI.cpp`'s `ShowDialog` hands the dialog (`NCompressDialog::CInfo` in).
struct CompressDialogInput {
    /// `DirPrefix`: the folder the archive goes into, shown in IDT_COMPRESS_ARCHIVE_FOLDER 130.
    var directoryPrefix: String = ""
    /// `Info.ArcPath`: the archive path **without** extension (the dialog adds the format's).
    var archiveBaseName: String = ""
    /// The items being added. One regular file enables the `Flags_KeepName` formats.
    var itemPaths: [String] = []
    /// `-t<type>`: forces the format and lets hash handlers into the list.
    var forcedFormatName: String?
    /// `-p`.
    var password: String?
    var updateMode: SZUpdateMode = .add
    var pathMode: SZCompressPathMode = .relative
    var sfxMode = false
    /// `-sfx<module>` resolved by the caller (`SZUpdater.resolvedSFXModulePath`); nil = the
    /// bundled `7z.sfx`. Carried to `CompressDialogResult.sfxModulePath` unchanged, so a module
    /// named on the command line survives an `-ad` round trip (03 section 2.6, 01b section 4.23).
    var sfxModulePath: String?
    var openShareForWrite = false
    var deleteAfterCompressing = false
    /// Adding to an archive that already exists: volumes are refused
    /// ("Splitting to volumes is not supported", UpdateGUI.cpp:480).
    var isUpdatingExistingArchive = false
    var parentWindow: NSWindow?

    /// `oneFile`: exactly one item and it is a regular file.
    var isOneFile: Bool {
        guard itemPaths.count == 1 else { return false }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: itemPaths[0], isDirectory: &isDir) else { return false }
        return !isDir.boolValue
    }

    /// `OriginalFileName`: used unchanged by the `Flags_KeepName` formats.
    var originalFileName: String { (itemPaths.first as NSString?)?.lastPathComponent ?? "" }
}

// ---------------------------------------------------------------------------

final class CompressDialogController: NSObject, NSTextFieldDelegate, NSComboBoxDelegate {

    // MARK: presentation

    /// Runs the dialog modally. nil = Cancel (`E_ABORT`).
    static func run(_ input: CompressDialogInput) -> CompressDialogResult? {
        guard (try? SZCodecs.loadCodecs()) != nil else { return nil }
        let controller = CompressDialogController(input: input)
        guard controller.buildFormatList() else {
            WinMessageBox.run("No Update Engines", icon: .error, owner: input.parentWindow)   // MB_ICONERROR
            return nil
        }
        controller.buildWindow()
        controller.loadInitialState()
        DialogKit.runModal(for: controller.window, asSheet: true)   // native-look: a sheet
        controller.window.orderOut(nil)
        return controller.result
    }

    private let input: CompressDialogInput
    private var result: CompressDialogResult?
    private var model: CompressModel!

    /// `dialog.ArcIndices`: the engine format indices offered, sorted by name (CBS_SORT).
    private var formats: [SZFormatInfo] = []
    private var formatIndexInList = 0

    /// Set while the code is filling controls, so the action handlers do not re-cascade.
    private var isUpdatingControls = false
    /// `ArcPath_WasChanged`: the user edited the name, so the folder line is authoritative.
    private var directoryPrefix = ""

    private init(input: CompressDialogInput) {
        self.input = input
        self.directoryPrefix = input.directoryPrefix
        super.init()
    }

    // MARK: controls (Windows IDs in comments)

    private var window: NSWindow!
    private let folderLabel = DialogKit.label("")                     // IDT_COMPRESS_ARCHIVE_FOLDER 130
    private let archiveCombo = WinComboBox()                         // IDC_COMPRESS_ARCHIVE 100
    private weak var confirmButton: NSButton?                         // IDOK 1 (`updateConfirmTitle`)
    private let browseButton = NSButton()                             // IDB_COMPRESS_SET_ARCHIVE 101
    private let formatCombo = NSPopUpButton()                         // IDC_COMPRESS_FORMAT 104
    private let levelCombo = NSPopUpButton()                          // IDC_COMPRESS_LEVEL 102
    private let methodCombo = NSPopUpButton()                         // IDC_COMPRESS_METHOD 106
    private let dictionaryCombo = NSPopUpButton()                     // IDC_COMPRESS_DICTIONARY 107
    private let orderCombo = NSPopUpButton()                          // IDC_COMPRESS_ORDER 108
    private let solidCombo = NSPopUpButton()                          // IDC_COMPRESS_SOLID 109
    private let threadsCombo = NSPopUpButton()                        // IDC_COMPRESS_THREADS 110
    private let hardwareThreadsLabel = DialogKit.label("", alignment: .right) // IDT_COMPRESS_HARDWARE_THREADS 112
    private let memUseCombo = NSPopUpButton()                         // IDC_COMPRESS_MEM_USE 117
    private let memoryValueLabel = DialogKit.label("")                // IDT_COMPRESS_MEMORY_VALUE 113
    private let memoryDeValueLabel = DialogKit.label("", alignment: .right) // IDT_COMPRESS_MEMORY_DE_VALUE 114
    private let volumeCombo = WinComboBox()                          // IDC_COMPRESS_VOLUME 105
    private let parametersField = NSTextField()                       // IDE_COMPRESS_PARAMETERS 111
    private let optionsButton = NSButton()                            // IDB_COMPRESS_OPTIONS 2100
    private let optionsSummary = DialogKit.label("")                  // IDT_COMPRESS_OPTIONS 141
    private let updateModeCombo = NSPopUpButton()                     // IDC_COMPRESS_UPDATE_MODE 103
    private let pathModeCombo = NSPopUpButton()                       // IDC_COMPRESS_PATH_MODE 116
    private let sfxBox = NSButton()                                   // IDX_COMPRESS_SFX 4012
    private let sharedBox = NSButton()                                // IDX_COMPRESS_SHARED 4013
    private let deleteBox = NSButton()                                // IDX_COMPRESS_DEL 4019
    private let password1Field = NSSecureTextField()                  // IDE_COMPRESS_PASSWORD1 120
    private let password1Plain = NSTextField()                        // shown instead when "Show Password"
    private let password2Field = NSSecureTextField()                  // IDE_COMPRESS_PASSWORD2 121
    private let password2Label = DialogKit.label("")                  // IDT_PASSWORD_REENTER 3802
    private let showPasswordBox = NSButton()                          // IDX_PASSWORD_SHOW 3803
    private let encryptionMethodCombo = NSPopUpButton()               // IDC_COMPRESS_ENCRYPTION_METHOD 122
    private let encryptNamesBox = NSButton()                          // IDX_COMPRESS_ENCRYPT_FILE_NAMES 4016
    /// macOS addition the user asked for (dlgfeel finding 28): in the Options group, under
    /// IDX_COMPRESS_DEL. Off by default; on, the archive gets no AppleDouble `._*` files, no
    /// `.DS_Store` / `__MACOSX` and no resource-fork or extended-attribute streams.
    private let excludeMacBox = NSButton()
    private var encryptionGroupViews: [NSView] = []
    private let enterLabel = DialogKit.label("")                      // IDT_PASSWORD_ENTER 3801

    // Labels that need enabling/hiding with their control.
    private let methodLabel = DialogKit.label("")                     // IDT_COMPRESS_METHOD 4005
    private let dictionaryLabel = DialogKit.label("")                 // IDT_COMPRESS_DICTIONARY 4006
    private let orderLabel = DialogKit.label("")                      // IDT_COMPRESS_ORDER 4007
    private let solidLabel = DialogKit.label("")                      // IDT_COMPRESS_SOLID 4008
    private let threadsLabel = DialogKit.label("")                    // IDT_COMPRESS_THREADS 4009
    private let memoryLabel = DialogKit.label("")                     // IDT_COMPRESS_MEMORY 4017
    private let memoryDeLabel = DialogKit.label("")                   // IDT_COMPRESS_MEMORY_DE 4018

    // MARK: model state mirrored from the Options sheet

    private var timePrecision: Int?          // fo.TimePrec
    private var mTime: Bool?
    private var cTime: Bool?
    private var aTime: Bool?
    private var setArcMTime: Bool?
    private var preserveATime: Bool?
    private var symLinks: Bool?
    private var hardLinks: Bool?
    private var altStreams: Bool?
    private var ntSecurity: Bool?

    /// Per-format options in memory, as `m_RegistryInfo.Formats` is on Windows: the dialog
    /// keeps a working copy per format and writes them all at OK (`SaveOptionsInMem`).
    private var formatOptions: [String: Settings.FormatOptions] = [:]

    // MARK: - Format list (UpdateGUI.cpp:398-419)

    private func buildFormatList() -> Bool {
        let forced = input.forcedFormatName.flatMap { SZCodecs.format(named: $0) }
        let oneFile = input.isOneFile
        var list: [SZFormatInfo] = []
        for info in SZCodecs.formats {
            guard info.updateEnabled else { continue }
            if !oneFile && info.keepName { continue }
            if info.index != (forced?.index ?? -1) {
                if info.isHashHandler { continue }
                if info.name.caseInsensitiveCompare("swfc") == .orderedSame {
                    let name = input.originalFileName.lowercased()
                    if !oneFile || !name.hasSuffix(".swf") { continue }
                }
            }
            list.append(info)
        }
        // CBS_SORT sorts the combo alphabetically.
        formats = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !formats.isEmpty else { return false }

        // Selection: -t, then Compression.Archiver, then the first entry (:503-522).
        var selected = 0
        if let forced, let i = formats.firstIndex(where: { $0.index == forced.index }) {
            selected = i
        } else {
            let stored = Settings.archiverType
            if let i = formats.firstIndex(where: { $0.name.caseInsensitiveCompare(stored) == .orderedSame }) {
                selected = i
            }
        }
        formatIndexInList = selected
        model = CompressModel(arcInfo: formats[selected])
        model.sfxMode = input.sfxMode
        return true
    }

    private var currentFormat: SZFormatInfo { formats[formatIndexInList] }

    private func options(for formatName: String) -> Settings.FormatOptions {
        if let existing = formatOptions[formatName] { return existing }
        let loaded = Settings.formatOptions(formatName)
        formatOptions[formatName] = loaded
        return loaded
    }

    // MARK: - Window construction

    /// The caption of the macOS-only checkbox (no lang id: no language file has it).
    static let excludeMacResourceForksTitle = "Exclude Mac resource forks"

    private func buildWindow() {
        window = DialogKit.window(title: Lang.text(4000, "Add to Archive"), resizable: false)

        archiveCombo.isEditable = true
        archiveCombo.usesDataSource = false
        archiveCombo.completes = false
        archiveCombo.delegate = self
        archiveCombo.removeAllItems()
        archiveCombo.addItems(withObjectValues: Settings.archiveHistory)

        browseButton.title = "..."
        browseButton.bezelStyle = .rounded
        browseButton.target = self
        browseButton.action = #selector(browseForArchive(_:))

        for combo in [formatCombo, levelCombo, methodCombo, dictionaryCombo, orderCombo,
                      solidCombo, threadsCombo, memUseCombo, updateModeCombo, pathModeCombo,
                      encryptionMethodCombo] {
            combo.target = self
            combo.action = #selector(controlChanged(_:))
        }

        volumeCombo.isEditable = true
        volumeCombo.usesDataSource = false
        volumeCombo.completes = false
        volumeCombo.removeAllItems()
        volumeCombo.addItems(withObjectValues: CompressVolumes.presets)

        parametersField.placeholderString = ""
        optionsButton.title = Lang.text(2100, "Options")
        optionsButton.bezelStyle = .rounded
        optionsButton.target = self
        optionsButton.action = #selector(showOptionsSheet(_:))

        sfxBox.setButtonType(.switch)
        sfxBox.title = Lang.text(4012, "Create SFX archive")
        sfxBox.target = self
        sfxBox.action = #selector(sfxToggled(_:))
        sharedBox.setButtonType(.switch)
        sharedBox.title = Lang.text(4013, "Compress shared files")
        deleteBox.setButtonType(.switch)
        deleteBox.title = Lang.text(4019, "Delete files after compression")
        excludeMacBox.setButtonType(.switch)
        excludeMacBox.title = Self.excludeMacResourceForksTitle
        excludeMacBox.setAccessibilityIdentifier("compressExcludeMacResourceForks")

        showPasswordBox.setButtonType(.switch)
        showPasswordBox.title = Lang.dialogText(4000, 3803, "Show Password")
        showPasswordBox.target = self
        showPasswordBox.action = #selector(showPasswordToggled(_:))
        encryptNamesBox.setButtonType(.switch)
        encryptNamesBox.title = Lang.text(4016, "Encrypt file names")

        methodLabel.stringValue = Lang.text(4005, "Compression method:")
        dictionaryLabel.stringValue = Lang.text(4006, "Dictionary size:")
        orderLabel.stringValue = Lang.text(4007, "Word size:")
        solidLabel.stringValue = Lang.text(4008, "Solid Block size:")
        threadsLabel.stringValue = Lang.dialogText(4000, 4009, "Number of CPU threads:")
        memoryLabel.stringValue = Lang.text(4017, "Memory usage for Compressing:")
        memoryDeLabel.stringValue = Lang.text(4018, "Memory usage for Decompressing:")
        enterLabel.stringValue = Lang.dialogText(4000, 3801, "Enter password:")
        password2Label.stringValue = Lang.text(3802, "Reenter password:")
        // The secure field and the plain one share IDE_COMPRESS_PASSWORD1's rect; "Show Password"
        // swaps them (UpdatePasswordControl clears the password char on Windows).
        password1Plain.isHidden = true
        password1Field.setAccessibilityIdentifier("compressPassword")
        password1Plain.setAccessibilityIdentifier("compressPassword")

        // IDD_COMPRESS 4000 laid out the Mac way (the user's choice after the MacPacker
        // comparison): name, place, format, level, password and the Mac-files box in view; the
        // technical controls under "More Options", remembered. Every control of the .rc is there
        // with its ID and lang text (01b §4.19); IDG_COMPRESS_OPTIONS 4011 and
        // IDG_COMPRESS_ENCRYPTION 4014 are rows instead of boxes.
        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        func row(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.spacing = spacing
            stack.alignment = .firstBaseline
            return stack
        }
        func grid(_ rows: [[NSView]]) -> NSGridView {
            let grid = NSGridView(views: rows)
            grid.rowSpacing = 8
            grid.columnSpacing = 8
            grid.column(at: 0).xPlacement = .trailing
            grid.rowAlignment = .firstBaseline
            // as small as its content: a stack must not stretch a grid's columns or rows
            grid.setContentHuggingPriority(.init(740), for: .horizontal)
            grid.setContentHuggingPriority(.init(740), for: .vertical)
            return grid
        }
        func width(_ view: NSView, _ w: CGFloat) {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: w).isActive = true
        }

        // IDC_COMPRESS_ARCHIVE 100 keeps its history and stays editable; IDB_COMPRESS_SET_ARCHIVE
        // 101 is "Choose…"; IDT_COMPRESS_ARCHIVE_FOLDER 130 is the "Where" row with a folder icon.
        browseButton.title = MacTerm.choose.title(windows: "...")
        width(archiveCombo, 330)
        let folderIcon = NSImageView(image: NSWorkspace.shared.icon(for: .folder))
        folderIcon.translatesAutoresizingMaskIntoConstraints = false
        folderIcon.widthAnchor.constraint(equalToConstant: 16).isActive = true
        folderIcon.heightAnchor.constraint(equalToConstant: 16).isActive = true
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.textColor = .secondaryLabelColor
        folderLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        folderLabel.translatesAutoresizingMaskIntoConstraints = false
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
        let whereRow = row([folderIcon, folderLabel], spacing: 4)
        whereRow.alignment = .centerY
        width(formatCombo, 160)
        width(levelCombo, 220)
        for field in [password1Field, password1Plain, password2Field] { width(field, 220) }
        let passwordRow = row([password1Field, password1Plain, showPasswordBox], spacing: 12)
        password2Label.stringValue = MacTerm.verifyLabel.title(windows: password2Label.stringValue)
        password2Label.alignment = .right
        enterLabel.stringValue = MacTerm.passwordLabel.title(windows: enterLabel.stringValue)
        enterLabel.alignment = .right
        let basics = grid([
            [label(MacTerm.saveAs.title(windows: Lang.text(4001, "Archive:"))), row([archiveCombo, browseButton])], // IDT_COMPRESS_ARCHIVE 4001
            [label(MacTerm.whereLabel.title), whereRow],
            [label(MacTerm.formatLabel.title(windows: Lang.text(4003, "Archive format:"))), formatCombo],   // IDT_COMPRESS_FORMAT 4003 / IDC 104
            [label(MacTerm.levelLabel.title(windows: Lang.text(4004, "Compression level:"))), levelCombo],  // IDT_COMPRESS_LEVEL 4004 / IDC 102
            [enterLabel, passwordRow],                                                                      // IDT_PASSWORD_ENTER 3801 / IDE 120
            [password2Label, password2Field],                                                               // IDT_PASSWORD_REENTER 3802 / IDE 121
            [NSGridCell.emptyContentView, encryptNamesBox],                                                 // IDX_COMPRESS_ENCRYPT_FILE_NAMES 4016
            [NSGridCell.emptyContentView, excludeMacBox],
        ])
        basics.row(at: 0).rowAlignment = .none
        basics.row(at: 0).yPlacement = .center
        basics.row(at: 1).rowAlignment = .none
        basics.row(at: 1).yPlacement = .center
        basics.row(at: 2).topPadding = 6
        basics.row(at: 4).topPadding = 6
        reenterRow = basics.row(at: 5)
        basicsGrid = basics

        // "More Options": the left column of IDD_COMPRESS, then its right column
        hardwareThreadsLabel.alignment = .left
        hardwareThreadsLabel.textColor = .secondaryLabelColor
        memoryValueLabel.textColor = .secondaryLabelColor
        memoryDeValueLabel.alignment = .left
        for combo in [methodCombo, dictionaryCombo, orderCombo, solidCombo, threadsCombo, memUseCombo,
                      updateModeCombo, pathModeCombo, encryptionMethodCombo] { width(combo, 170) }
        width(volumeCombo, 170)
        width(parametersField, 170)
        optionsSummary.textColor = .secondaryLabelColor
        optionsSummary.lineBreakMode = .byTruncatingTail
        width(optionsSummary, 200)
        let empty = NSGridCell.emptyContentView
        let more = grid([
            [methodLabel, methodCombo,                                                   // IDT_COMPRESS_METHOD 4005 / IDC 106
             label(Lang.text(4002, "Update mode:")), updateModeCombo],                   // IDT_COMPRESS_UPDATE_MODE 4002 / IDC 103
            [dictionaryLabel, dictionaryCombo,                                           // IDT_COMPRESS_DICTIONARY 4006 / IDC 107
             label(Lang.text(3410, "Path mode:")), pathModeCombo],                       // IDT_COMPRESS_PATH_MODE 3410 / IDC 116
            [orderLabel, orderCombo,                                                     // IDT_COMPRESS_ORDER 4007 / IDC 108
             label(Lang.text(4015, "Encryption method:")), encryptionMethodCombo],       // IDT_COMPRESS_ENCRYPTION_METHOD 4015 / IDC 122
            [solidLabel, solidCombo, empty, empty],                                      // IDT_COMPRESS_SOLID 4008 / IDC 109
            [threadsLabel, row([threadsCombo, hardwareThreadsLabel]),                    // IDT_COMPRESS_THREADS 4009 / IDC 110 / IDT 112
             empty, sfxBox],                                                             // IDX_COMPRESS_SFX 4012
            [memoryLabel, row([memUseCombo, memoryValueLabel]),                          // IDT_COMPRESS_MEMORY 4017 / IDC 117 / IDT 113
             empty, sharedBox],                                                          // IDX_COMPRESS_SHARED 4013
            [memoryDeLabel, memoryDeValueLabel, empty, deleteBox],                       // IDT_COMPRESS_MEMORY_DE 4018 / IDT 114, IDX_COMPRESS_DEL 4019
            [label(Lang.dialogText(4000, 7302, "Split to volumes, bytes:")), volumeCombo, // IDT_SPLIT_TO_VOLUMES 7302 / IDC 105
             empty, empty],
            [label(Lang.text(4010, "Parameters:")), parametersField,                     // IDT_COMPRESS_PARAMETERS 4010 / IDE 111
             empty, row([optionsButton, optionsSummary])],                               // IDB_COMPRESS_OPTIONS 2100 / IDT 141
        ])
        more.column(at: 2).xPlacement = .trailing
        more.column(at: 2).leadingPadding = 16
        for l in [methodLabel, dictionaryLabel, orderLabel, solidLabel, threadsLabel, memoryLabel, memoryDeLabel] {
            l.alignment = .right
        }
        moreView = more

        moreDisclosure.bezelStyle = .disclosure
        moreDisclosure.setButtonType(.pushOnPushOff)
        moreDisclosure.title = ""
        moreDisclosure.target = self
        moreDisclosure.action = #selector(toggleMoreOptions(_:))
        moreDisclosure.setAccessibilityIdentifier("compressMoreOptions")
        let moreTitle = NSButton(title: MacTerm.moreOptions.title(windows: Lang.text(2100, "Options")),
                                 target: self, action: #selector(toggleMoreOptionsFromTitle(_:)))
        moreTitle.isBordered = false
        moreDisclosure.setAccessibilityLabel(moreTitle.title)
        let moreRow = row([moreDisclosure, moreTitle], spacing: 2)
        moreRow.alignment = .centerY

        // IDHELP 9 as the round "?"; Cancel and IDOK 1, named after what it does (HIG)
        let help = DialogKit.button(Lang.text(409, "Help"), target: self, action: #selector(helpPressed(_:)))
        help.setAccessibilityLabel(help.title)
        help.toolTip = help.title
        help.title = ""
        help.bezelStyle = .helpButton
        let cancel = DialogKit.button(Lang.text(402, "Cancel"), target: self, action: #selector(cancelPressed(_:)), key: "\u{1b}")
        let ok = DialogKit.button(MacTerm.create.title(windows: Lang.text(401, "OK")), target: self,
                                  action: #selector(okPressed(_:)), key: "\r")
        ok.setAccessibilityIdentifier("compressOK")
        confirmButton = ok
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [help, spacer, cancel, ok])
        buttons.spacing = 12

        let content = NSStackView(views: [basics, moreRow, more, buttons])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 16
        buttons.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        contentStack = content
        more.isHidden = !Settings.bool(Self.moreOptionsKey)
        moreDisclosure.state = more.isHidden ? .off : .on

        encryptionGroupViews = [enterLabel, password1Field, password1Plain, password2Label,
                                password2Field, showPasswordBox, encryptionMethodCombo]
        updateConfirmTitle(waitBriefly: true)
        DialogKit.install(content, in: window, parent: input.parentWindow, minimumWidth: 560)
        window.initialFirstResponder = archiveCombo
    }

    /// "More Options" open or closed, remembered between dialogs.
    static let moreOptionsKey = "FM.CompressMoreOptions"
    private let moreDisclosure = NSButton(title: "", target: nil, action: nil)
    private var moreView: NSView?
    private var contentStack: NSStackView?
    private var basicsGrid: NSGridView?
    private var reenterRow: NSGridRow?

    var isShowingMoreOptions: Bool { !(moreView?.isHidden ?? true) }

    @objc private func toggleMoreOptionsFromTitle(_ sender: Any?) {
        moreDisclosure.state = moreDisclosure.state == .on ? .off : .on
        toggleMoreOptions(moreDisclosure)
    }

    @objc private func toggleMoreOptions(_ sender: Any?) {
        moreView?.isHidden = moreDisclosure.state != .on
        Settings.setBool(moreDisclosure.state == .on, Self.moreOptionsKey)
        fitWindow()
        DialogKit.refreshKeyViewLoop(window)
    }

    /// The window takes the content's size, its top edge staying where it is.
    private func fitWindow() {
        guard let content = contentStack, let host = window.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        let size = NSSize(width: max(560, fitting.width + 2 * DialogKit.margin), height: fitting.height + 2 * DialogKit.margin)
        window.contentMinSize = size
        var frame = window.frame
        let newFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.y += frame.height - newFrame.height
        frame.origin.x += (frame.width - newFrame.width) / 2
        frame.size = newFrame.size
        window.setFrame(frame, display: true, animate: false)
    }

    // MARK: - Initial state (OnInit)

    private func loadInitialState() {
        isUpdatingControls = true

        // Update mode combo: k_UpdateMode_IDs (CompressDialog.cpp:378-384)
        updateModeCombo.removeAllItems()
        for (id, fallback) in [(UInt32(4060), "Add and replace files"), (4061, "Update and add files"),
                               (4062, "Freshen existing files"), (4063, "Synchronize files")] {
            updateModeCombo.addItem(withTitle: Lang.text(id, fallback))
        }
        updateModeCombo.selectItem(at: min(max(input.updateMode.rawValue, 0), 3))

        // Path mode combo: k_PathMode_IDs (:396-401)
        pathModeCombo.removeAllItems()
        for (id, fallback) in [(UInt32(3414), "Relative pathnames"),   // IDS_PATH_MODE_RELAT
                               (3411, "Full pathnames"),               // IDS_EXTRACT_PATHS_FULL
                               (3413, "Absolute pathnames")] {         // IDS_EXTRACT_PATHS_ABS
            pathModeCombo.addItem(withTitle: Lang.text(id, fallback))
        }
        pathModeCombo.selectItem(at: min(max(input.pathMode.rawValue, 0), 2))

        sharedBox.state = input.openShareForWrite ? .on : .off
        deleteBox.state = input.deleteAfterCompressing ? .on : .off
        sfxBox.state = input.sfxMode ? .on : .off
        excludeMacBox.state = Settings.compressExcludeMacResourceForks ? .on : .off
        showPasswordBox.state = Settings.compressShowPassword ? .on : .off
        encryptNamesBox.state = Settings.compressEncryptHeaders ? .on : .off
        password1Field.stringValue = input.password ?? ""
        password1Plain.stringValue = input.password ?? ""
        volumeCombo.stringValue = ""
        volumeCombo.isEnabled = !input.isUpdatingExistingArchive

        // The tri-state link/stream options: the command line wins, else the settings
        // (`SET_GUI_BOOL` / `Combine_Two_BoolPairs`).
        symLinks = Settings.compressSymLinks
        hardLinks = Settings.compressHardLinks
        altStreams = Settings.compressAltStreams
        ntSecurity = Settings.compressNtSecurity
        preserveATime = Settings.compressPreserveATime

        formatCombo.removeAllItems()
        for f in formats { formatCombo.addItem(withTitle: f.name) }
        formatCombo.selectItem(at: formatIndexInList)

        hardwareThreadsLabel.stringValue = model.hardwareThreadsText
        isUpdatingControls = false

        formatChanged(isChanged: false)
        setArchiveName(input.archiveBaseName)
        updateFolderLabel()
    }

    // MARK: - The cascade

    /// `FormatChanged` (CompressDialog.cpp:698-765).
    private func formatChanged(isChanged: Bool) {
        let previous = isUpdatingControls
        isUpdatingControls = true
        defer { isUpdatingControls = previous }

        model.setFormat(currentFormat)
        let fo = options(for: currentFormat.name)

        // Level: per-format `Level` (-1 -> 5, > 9 -> 9), default 5.
        var level = 5
        if fo.level >= 0 && fo.level <= 9 { level = fo.level }
        else if fo.level > 9 { level = 9 }
        setLevelCombo(preferred: level)

        // Method depends on the level, everything else on the method.
        setMethodCombo(storedMethod: fo.method)
        setDependentCombos()

        // Parameters (SetParams :3244-3254)
        parametersField.stringValue = fo.options

        timePrecision = fo.timePrec >= 0 ? fo.timePrec : nil
        mTime = fo.mTime
        cTime = fo.cTime
        aTime = fo.aTime
        setArcMTime = fo.setArcMTime

        checkSFXControlsEnable()
        updateEncryptionControls(storedMethod: fo.encryptionMethod)
        updateOptionsSummary()
        updateMemoryUsage()
    }

    private func setLevelCombo(preferred: Int) {
        let items = model.levelItems { Lang.text($0, $1) }
        levelCombo.removeAllItems()
        for item in items { levelCombo.addItem(withTitle: item.title) }
        levelCombo.isEnabled = items.count > 1
        // SetNearestSelectComboBox: the last item whose value is <= preferred.
        var selection = items.isEmpty ? -1 : 0
        for (i, item) in items.enumerated() where item.data <= Int64(preferred) { selection = i }
        if selection >= 0 {
            levelCombo.selectItem(at: selection)
            model.level = Int(items[selection].data)
        } else {
            model.level = -1
        }
    }

    /// `SetMethod2` (:1627-1709). `keepMethod` re-selects the same method after a level change.
    private func setMethodCombo(storedMethod: String, keepMethod: Int? = nil) {
        let items = model.methodItems
        methodCombo.removeAllItems()
        for item in items { methodCombo.addItem(withTitle: item.title) }
        // EnableMultiCombo(IDC_COMPRESS_METHOD) (CompressDialog.h:228): a one-method format
        // (bzip2, gzip, xz) shows its method grayed, as 7zG 25.01 does (wincompare.md).
        methodCombo.isEnabled = items.count > 1
        methodLabel.textColor = items.isEmpty ? .disabledControlTextColor : .labelColor
        guard !items.isEmpty else {
            model.selectedMethodRaw = nil
            return
        }
        var selection = 0
        if let keep = keepMethod, let i = items.firstIndex(where: { $0.data == Int64(keep) }) {
            selection = i
        } else if !storedMethod.isEmpty {
            for (i, item) in items.enumerated() where i > 0 {
                let name = CompressMethodID(rawValue: Int(item.data))?.name ?? item.title
                if name.caseInsensitiveCompare(storedMethod) == .orderedSame { selection = i; break }
            }
        }
        methodCombo.selectItem(at: selection)
        model.selectedMethodRaw = items[selection].isAuto ? nil : Int(items[selection].data)
    }

    /// Dictionary + word size + solid + threads + memory (the `MethodChanged` cascade).
    private func setDependentCombos() {
        let fo = options(for: currentFormat.name)
        let methodMatches = model.isMethodEqual(to: fo.method)

        let dict = model.dictionaryItems(storedDictionary: methodMatches ? Int64(fo.dictionary) : nil)
        fill(dictionaryCombo, dict.items, selection: dict.selection, label: dictionaryLabel)
        model.dictionary = dict.selection >= 0 ? dict.items[dict.selection].data : CompressModel.autoValue

        let order = model.orderItems(storedOrder: methodMatches ? Int64(fo.order) : nil)
        fill(orderCombo, order.items, selection: order.selection, label: orderLabel)
        model.order = order.selection >= 0 ? order.items[order.selection].data : CompressModel.autoValue

        setSolidCombo()
        setMemUseCombo()
        setThreadsCombo()
    }

    private func setSolidCombo() {
        let fo = options(for: currentFormat.name)
        let methodMatches = model.isMethodEqual(to: fo.method)
        let solid = model.solidItems(storedBlockLogSize: methodMatches ? Int64(fo.blockLogSize) : nil) {
            Lang.text($0, $1)
        }
        fill(solidCombo, solid.items, selection: solid.selection, label: solidLabel)
        model.blockLogSize = solid.selection >= 0 ? solid.items[solid.selection].data : CompressModel.autoValue
    }

    private func setThreadsCombo() {
        let fo = options(for: currentFormat.name)
        let methodMatches = model.isMethodEqual(to: fo.method)
        let threads = model.threadItems(storedNumThreads: methodMatches ? Int64(fo.numThreads) : nil)
        fill(threadsCombo, threads.items, selection: threads.selection, label: threadsLabel)
        model.numThreads = threads.selection >= 0 ? threads.items[threads.selection].data : CompressModel.autoValue
        hardwareThreadsLabel.stringValue = threads.items.isEmpty ? "" : model.hardwareThreadsText
    }

    private var memUseItems: [CompressModel.MemUseItem] = []

    private func setMemUseCombo() {
        let fo = options(for: currentFormat.name)
        let result = model.memUseItems(stored: fo.memUse)
        memUseItems = result.items
        memUseCombo.removeAllItems()
        for item in result.items { memUseCombo.addItem(withTitle: item.title) }
        let show = !result.items.isEmpty
        // ShowItem_Bool on the five memory controls (CompressDialog.cpp:2775-2780).
        for view in [memoryLabel, memoryValueLabel, memoryDeLabel, memoryDeValueLabel, memUseCombo] as [NSView] {
            view.isHidden = !show
        }
        memUseCombo.isEnabled = show
        if show, result.selection >= 0 {
            memUseCombo.selectItem(at: result.selection)
            model.memUseSpec = result.items[result.selection].spec
        } else {
            model.memUseSpec = ""
        }
    }

    private func fill(_ combo: NSPopUpButton, _ items: [CompressComboItem], selection: Int, label: NSTextField) {
        combo.removeAllItems()
        for item in items { combo.addItem(withTitle: item.title) }
        // EnableMultiCombo: <= 1 item means nothing to choose.
        combo.isEnabled = items.count > 1
        label.textColor = items.count > 1 ? .labelColor : .disabledControlTextColor
        if selection >= 0 && selection < items.count { combo.selectItem(at: selection) }
    }

    /// `CheckSFXControlsEnable` (:618-631).
    private func checkSFXControlsEnable() {
        var enable = model.staticFormat.flags.contains(.sfx)
        if enable {
            if let m = model.method { enable = m.isSupportedBySFX }
        }
        if !enable { sfxBox.state = .off }
        sfxBox.isEnabled = enable
        model.sfxMode = sfxBox.state == .on && enable
    }

    /// The encryption group (`FormatChanged` :747-762 + `SetEncryptionMethod`).
    private func updateEncryptionControls(storedMethod: String) {
        let encrypt = model.staticFormat.flags.contains(.encrypt)
        for v in encryptionGroupViews { (v as? NSControl)?.isEnabled = encrypt }
        enterLabel.textColor = encrypt ? .labelColor : .disabledControlTextColor
        password2Label.textColor = encrypt ? .labelColor : .disabledControlTextColor
        let namesAllowed = model.staticFormat.flags.contains(.encryptFileNames)
        encryptNamesBox.isEnabled = namesAllowed
        encryptNamesBox.isHidden = !namesAllowed          // ShowItem_Bool (:760)

        let e = model.encryptionMethodItems(stored: storedMethod)
        encryptionMethodCombo.removeAllItems()
        for item in e.items { encryptionMethodCombo.addItem(withTitle: item) }
        encryptionMethodCombo.isEnabled = encrypt        // EnableItem(..., encrypt) on Windows
        if e.selection >= 0 { encryptionMethodCombo.selectItem(at: e.selection) }
        encryptionDefaultIndex = e.defaultIndex
        updatePasswordControl()
    }

    private var encryptionDefaultIndex = -1

    /// `UpdatePasswordControl` (:570-584): "Show Password" swaps the secure field for a plain
    /// one and hides the re-enter row.
    ///
    /// It only shows and hides: a format change comes through here too, and the hidden field is
    /// stale then. The text moves over in `showPasswordToggled`.
    private func updatePasswordControl() {
        let show = showPasswordBox.state == .on
        password1Field.isHidden = show
        password1Plain.isHidden = !show
        password2Label.isHidden = show                    // ShowItem_Bool(IDT_PASSWORD_REENTER)
        password2Field.isHidden = show
        reenterRow?.isHidden = show
        DialogKit.refreshKeyViewLoop(window)
    }

    private var currentPassword: String {
        showPasswordBox.state == .on ? password1Plain.stringValue : password1Field.stringValue
    }

    /// `ShowOptionsString` (:3353-3371).
    private func updateOptionsSummary() {
        var parts: [String] = []
        if let tp = timePrecision { parts.append("tp\(tp)") }
        func boolPair(_ name: String, _ value: Bool?) {
            guard let value else { return }
            parts.append(value ? name : name + "-")
        }
        boolPair("tm", mTime)
        boolPair("tc", cTime)
        boolPair("ta", aTime)
        boolPair("-stl", setArcMTime)
        if currentFormat.supportsSymLinks, symLinks == true { parts.append("SL") }
        if currentFormat.supportsHardLinks, hardLinks == true { parts.append("HL") }
        if currentFormat.supportsAltStreams, altStreams == true { parts.append("AS") }
        if currentFormat.supportsNtSecurity, ntSecurity == true { parts.append("Sec") }
        optionsSummary.stringValue = parts.joined(separator: " ")
    }

    private func updateMemoryUsage() {
        memoryValueLabel.stringValue = model.memoryUsageText
        memoryDeValueLabel.stringValue = model.decompressionMemoryText
    }

    // MARK: - Archive name (SetArchiveName / SetArchiveName2)

    private var previousFormatIndexInList = 0
    private var previousWasSFX = false

    /// `SetArchiveName` (:1477-1517).
    private func setArchiveName(_ name: String) {
        var fileName = name
        let info = currentFormat
        if info.keepName {
            fileName = input.originalFileName
        } else if !keepNameForSelection {
            if let dot = CompressArchiveName.extensionDotIndex(fileName) {
                fileName = String(fileName[fileName.startIndex..<dot])
            }
        }
        if model.sfxMode {
            fileName += ".exe"
        } else {
            var ext = info.mainExtension
            if info.isHashHandler {
                let estimated = model.estimatedMethodName
                if !estimated.isEmpty { ext = estimated.lowercased() }
            }
            fileName += "." + ext
        }
        archiveCombo.stringValue = fileName
        previousFormatIndexInList = formatIndexInList
        previousWasSFX = model.sfxMode
        updateConfirmTitle()
    }

    /// `Info.KeepName` = `!oneFile`: with several items the name is not stripped.
    private var keepNameForSelection: Bool { !input.isOneFile }

    /// `SetArchiveName2` (:1450-1475): strip the previous format's extension first.
    private func setArchiveName2(previousWasSFX: Bool) {
        var fileName = archiveCombo.stringValue
        let previous = formats[previousFormatIndexInList]
        if previous.keepName || keepNameForSelection {
            let previousExtension = previousWasSFX ? ".exe" : "." + previous.mainExtension
            if fileName.count >= previousExtension.count,
               fileName.lowercased().hasSuffix(previousExtension.lowercased()) {
                fileName.removeLast(previousExtension.count)
            }
        }
        setArchiveName(fileName)
    }

    /// `SetArcPathFields` (:830-858) / `ArcPath_WasChanged`.
    private func updateFolderLabel() {
        let typed = CompressArchiveName.expandingTilde(archiveCombo.stringValue)
        if CompressArchiveName.isAbsolute(typed) {
            let dir = (typed as NSString).deletingLastPathComponent
            directoryPrefix = dir.hasSuffix("/") ? dir : dir + "/"
            archiveCombo.stringValue = (typed as NSString).lastPathComponent
        }
        folderLabel.stringValue = directoryPrefix
        updateConfirmTitle()
    }

    /// IDOK 1 named after what it does (HIG): Create for a new archive, Add when the name is an
    /// archive that is there already (UpdateCallback adds to it; Windows says OK for both).
    /// A folder of that name is not an archive to add to. The lookup runs off the main thread
    /// (any path can lead to a hung network volume, through a symlink or a mount anywhere), at
    /// most `maxConfirmLookups` at a time, so a hung volume neither stalls typing nor piles up
    /// blocked threads nor holds up the lookup of a healthy path; the newest result wins. When
    /// the dialog is built it waits up to 0.1 s for the answer, so the button does not open as
    /// Create and then turn into Add.
    private func updateConfirmTitle(waitBriefly: Bool = false) {
        guard confirmButton != nil else { return }
        confirmTitleGeneration &+= 1
        let generation = confirmTitleGeneration
        guard let path = finalArchivePath() else { return setConfirmTitle(exists: false) }
        guard confirmLookups < Self.maxConfirmLookups else {
            // Every slot waits on a hung volume: no answer may come, so the button falls back to
            // Create (what IDOK does for a name that is not an archive yet) instead of keeping the
            // answer for an earlier name; a slot that frees looks the current name up.
            confirmLookupPending = true
            return setConfirmTitle(exists: false)
        }
        confirmLookups += 1
        let answer = ConfirmLookupAnswer()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let exists = Self.isArchiveFile(path)
            answer.set(exists)
            DispatchQueue.main.async {
                guard let self else { return }
                self.confirmLookups -= 1
                if self.confirmTitleGeneration == generation { self.setConfirmTitle(exists: exists) }
                if self.confirmLookupPending {
                    self.confirmLookupPending = false
                    self.updateConfirmTitle()
                }
            }
        }
        if waitBriefly, answer.wait(seconds: 0.1), let exists = answer.value { setConfirmTitle(exists: exists) }
    }

    private static let maxConfirmLookups = 4
    private var confirmTitleGeneration = 0
    private var confirmLookups = 0
    private var confirmLookupPending = false

    /// One lookup's answer, handed from the worker to a main thread that waits briefly for it.
    private final class ConfirmLookupAnswer: @unchecked Sendable {
        private let lock = NSLock()
        private let done = DispatchSemaphore(value: 0)
        private var stored: Bool?
        func set(_ value: Bool) {
            lock.lock(); stored = value; lock.unlock()
            done.signal()
        }
        func wait(seconds: Double) -> Bool { done.wait(timeout: .now() + seconds) == .success }
        var value: Bool? { lock.lock(); defer { lock.unlock() }; return stored }
    }

    private static func isArchiveFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }

    private func setConfirmTitle(exists: Bool) {
        guard let confirmButton else { return }
        let title = (exists ? MacTerm.addAction : MacTerm.create).title(windows: Lang.text(401, "OK"))
        if confirmButton.title != title { confirmButton.title = title }
    }

    /// `GetFinalPath_Smart` (:811-828): resolve the typed name against the folder prefix.
    private func finalArchivePath() -> String? {
        CompressArchiveName.finalPath(typed: archiveCombo.stringValue, directoryPrefix: directoryPrefix)
    }

    // MARK: - Actions

    @objc private func controlChanged(_ sender: NSPopUpButton) {
        guard !isUpdatingControls else { return }
        switch sender {
        case formatCombo:
            // SaveOptionsInMem for the *previous* format, then FormatChanged + SetArchiveName2.
            saveOptionsInMemory()
            let wasSFX = model.sfxMode
            formatIndexInList = formatCombo.indexOfSelectedItem
            formatChanged(isChanged: true)
            setArchiveName2(previousWasSFX: wasSFX)
        case levelCombo:
            // ResetForLevelChange, SetMethod, SetSolidBlockSize, SetNumThreads, SetMemoryUsage.
            model.level = Int(model.levelItems { Lang.text($0, $1) }[levelCombo.indexOfSelectedItem].data)
            resetForLevelChange()
            let keep = model.selectedMethodRaw
            isUpdatingControls = true
            setMethodCombo(storedMethod: options(for: currentFormat.name).method, keepMethod: keep)
            setDependentCombos()
            checkSFXControlsEnable()
            isUpdatingControls = false
            updateMemoryUsage()
        case methodCombo:
            let items = model.methodItems
            let i = methodCombo.indexOfSelectedItem
            if i >= 0 && i < items.count {
                model.selectedMethodRaw = items[i].isAuto ? nil : Int(items[i].data)
            }
            isUpdatingControls = true
            setDependentCombos()
            checkSFXControlsEnable()
            isUpdatingControls = false
            // For hash handlers the extension follows the method.
            if currentFormat.isHashHandler { setArchiveName2(previousWasSFX: model.sfxMode) }
            updateMemoryUsage()
        case dictionaryCombo:
            let items = model.dictionaryItems(storedDictionary: nil).items
            let i = dictionaryCombo.indexOfSelectedItem
            if i >= 0 && i < items.count { model.dictionary = items[i].data }
            // SaveOptionsInMem (:1383-1404) keeps the thread count and the block size chosen so far;
            // the lists are filled again only because their Auto lines change. A block size other
            // than Non-solid / Solid depends on the dictionary and goes back to Auto.
            saveOptionsInMemory()
            if model.blockLogSize != CompressModel.solidLogNonSolid,
               model.blockLogSize != CompressModel.solidLogFullSolid {
                formatOptions[currentFormat.name]?.blockLogSize = -1
            }
            isUpdatingControls = true
            setSolidCombo()
            setThreadsCombo()
            isUpdatingControls = false
            updateMemoryUsage()
        case orderCombo:
            let items = model.orderItems(storedOrder: nil).items
            let i = orderCombo.indexOfSelectedItem
            if i >= 0 && i < items.count { model.order = items[i].data }
            updateMemoryUsage()
        case solidCombo:
            let items = model.solidItems(storedBlockLogSize: nil) { Lang.text($0, $1) }.items
            let i = solidCombo.indexOfSelectedItem
            if i >= 0 && i < items.count { model.blockLogSize = items[i].data }
            updateMemoryUsage()
        case threadsCombo:
            let items = model.threadItems(storedNumThreads: nil).items
            let i = threadsCombo.indexOfSelectedItem
            if i >= 0 && i < items.count { model.numThreads = items[i].data }
            updateMemoryUsage()
        case memUseCombo:
            let i = memUseCombo.indexOfSelectedItem
            if i >= 0 && i < memUseItems.count { model.memUseSpec = memUseItems[i].spec }
            saveOptionsInMemory()                 // keeps the chosen thread count (:1426-1436)
            isUpdatingControls = true
            setThreadsCombo()
            isUpdatingControls = false
            updateMemoryUsage()
        default:
            updateMemoryUsage()
        }
    }

    /// `CFormatOptions::ResetForLevelChange`.
    private func resetForLevelChange() {
        var fo = options(for: currentFormat.name)
        fo.blockLogSize = -1
        fo.numThreads = -1
        fo.level = -1
        fo.dictionary = -1
        fo.order = -1
        fo.method = ""
        formatOptions[currentFormat.name] = fo
    }

    @objc private func sfxToggled(_ sender: NSButton) {
        // OnButtonSFX (:781-809): swap the extension, then re-fill the method list.
        checkSFXControlsEnable()
        var fileName = archiveCombo.stringValue
        if model.sfxMode {
            if let dot = CompressArchiveName.extensionDotIndex(fileName) { fileName = String(fileName[fileName.startIndex..<dot]) }
            archiveCombo.stringValue = fileName + ".exe"
            updateConfirmTitle()
        } else {
            if let dot = CompressArchiveName.extensionDotIndex(fileName),
               String(fileName[dot...]).caseInsensitiveCompare(".exe") == .orderedSame {
                archiveCombo.stringValue = String(fileName[fileName.startIndex..<dot])
            }
            setArchiveName2(previousWasSFX: false)
        }
        isUpdatingControls = true
        setMethodCombo(storedMethod: options(for: currentFormat.name).method, keepMethod: model.selectedMethodRaw)
        setDependentCombos()
        isUpdatingControls = false
        updateMemoryUsage()
    }

    @objc private func showPasswordToggled(_ sender: NSButton) {
        if sender.state == .on {
            password1Plain.stringValue = password1Field.stringValue
        } else {
            password1Field.stringValue = password1Plain.stringValue
        }
        updatePasswordControl()
    }

    @objc private func browseForArchive(_ sender: NSButton) {
        // OnButtonSetArchive (:879-1016): a save panel with one filter per listed format, the
        // "Archive:" aggregate and "All Files"; "exe" only in SFX mode (01b section 4.23).
        let panel = NSSavePanel()
        panel.title = Lang.text(4070, "Browse")                  // IDS_COMPRESS_SET_ARCHIVE_BROWSE
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: directoryPrefix, isDirectory: true)
        panel.nameFieldStringValue = archiveCombo.stringValue
        let chooser = browseFilterChooser(for: panel)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let filter = chooser.selected
        let path = CompressBrowseFilter.resolvedPath(url.path, filter: filter, sfx: model.sfxMode) {
            self.formats[$0].mainExtension
        }
        directoryPrefix = (path as NSString).deletingLastPathComponent + "/"
        var name = (path as NSString).lastPathComponent
        if let index = filter.formatListIndex {
            // The format was confirmed by the filter: the combo follows it (:1008-1014).
            if index != formatIndexInList { switchFormat(to: index) }
        } else if !model.sfxMode, let info = SZCodecs.format(forArchiveName: name),
                  let i = formats.firstIndex(where: { $0.index == info.index }), i != formatIndexInList {
            // The aggregate / All Files filters: a typed extension that names another format
            // switches the combo (macOS addition, the Windows dialog keeps the format).
            switchFormat(to: i)
        } else if (name as NSString).pathExtension.isEmpty {
            name += "." + (model.sfxMode ? "exe" : currentFormat.mainExtension)
        }
        archiveCombo.stringValue = name
        folderLabel.stringValue = directoryPrefix
        // The name now carries this format's extension: the next format switch strips that one.
        previousFormatIndexInList = formatIndexInList
        previousWasSFX = model.sfxMode
        updateConfirmTitle()
    }

    /// The filter list of OnButtonSetArchive for the current format list and SFX state, installed
    /// on `panel` as an accessory pop-up. Internal so a test can inspect it without running the panel.
    func browseFilterChooser(for panel: NSSavePanel) -> CompressBrowseFilterChooser {
        let list = CompressBrowseFilter.filters(
            formats: formats.map { ($0.name, $0.extensions, $0.mainExtension) },
            selectedFormat: formatIndexInList, sfx: model.sfxMode,
            archiveLabel: Lang.text(4001, "Archive:"),               // IDT_COMPRESS_ARCHIVE
            allFilesLabel: Lang.text(4071, "All Files"))             // IDS_OPEN_TYPE_ALL_FILES
        return CompressBrowseFilterChooser(filters: list.filters, initial: list.initial, panel: panel)
    }

    @objc private func showOptionsSheet(_ sender: NSButton) {
        var state = CompressOptionsSheet.State(
            formatName: currentFormat.name,
            formatTimeFlags: currentFormat.timeFlags,
            formatFlags: currentFormat.flags,
            supportsMTime: currentFormat.supportsMTime,
            supportsCTime: currentFormat.supportsCTime,
            supportsATime: currentFormat.supportsATime,
            supportsSymLinks: currentFormat.supportsSymLinks,
            supportsHardLinks: currentFormat.supportsHardLinks,
            supportsAltStreams: currentFormat.supportsAltStreams,
            supportsNtSecurity: currentFormat.supportsNtSecurity,
            isTar: model.isTar,
            isZip: model.isZip,
            isGZip: model.isGZip,
            isKeepName: currentFormat.keepName,
            tarMethodName: model.isTar ? model.estimatedMethodName : "",
            timePrecision: timePrecision,
            mTime: mTime, cTime: cTime, aTime: aTime, setArcMTime: setArcMTime,
            preserveATime: preserveATime, symLinks: symLinks, hardLinks: hardLinks,
            altStreams: altStreams, ntSecurity: ntSecurity)
        guard CompressOptionsSheet.run(&state, parent: window) else { return }
        timePrecision = state.timePrecision
        mTime = state.mTime
        cTime = state.cTime
        aTime = state.aTime
        setArcMTime = state.setArcMTime
        preserveATime = state.preserveATime
        symLinks = state.symLinks
        hardLinks = state.hardLinks
        altStreams = state.altStreams
        ntSecurity = state.ntSecurity
        var fo = options(for: currentFormat.name)
        fo.timePrec = timePrecision ?? -1
        fo.mTime = mTime
        fo.cTime = cTime
        fo.aTime = aTime
        fo.setArcMTime = setArcMTime
        formatOptions[currentFormat.name] = fo
        updateOptionsSummary()
    }

    @objc private func helpPressed(_ sender: NSButton) {
        // IDHELP: kHelpTopic = "fm/plugins/7-zip/add.htm" (CompressDialog.cpp:1254-1259), bundled help
        Help.show(topic: Help.add)
    }

    @objc private func cancelPressed(_ sender: NSButton) {
        result = nil
        NSApp.stopModal()
    }

    // MARK: - OnOK (CompressDialog.cpp:1066-1252)

    @objc private func okPressed(_ sender: NSButton) {
        let password = currentPassword

        // 1. zip: ASCII only, and <= 99 characters with AES.
        if model.isZip {
            if password.unicodeScalars.contains(where: { $0.value > 127 }) {
                showError(Lang.text(3805, "Use only English letters, numbers and special characters "
                                          + "(!, #, $, ...) for password."))
                return
            }
            let method = encryptionMethodSpec()
            if method.lowercased().hasPrefix("aes") && password.count > 99 {
                showError(Lang.text(3806, "Password is too long"))
                return
            }
        }
        // 2. The two fields must match unless the password is shown.
        if showPasswordBox.state != .on, password2Field.stringValue != password {
            showError(Lang.text(3804, "Passwords do not match"))
            return
        }
        // 3. The estimate must fit the memory limit.
        if let usage = model.memoryEstimate.compressed {
            let limit = model.memUseLimitBytes
            if usage > limit {
                let blocked = Lang.text(7810, "The operation was blocked by 7-Zip.")
                let requires = Lang.text(7811, "The operation requires big amount of memory (RAM).")
                // SetErrorMessage_MemUsage (CompressDialog.cpp:1046-1063): "<size> : <what it is>".
                func line(_ size: UInt64, _ id: UInt32, _ fallback: String) -> String {
                    "\n\(CompressModel.memUsageText(size)) : \(Lang.text(id, fallback))"
                }
                showError("\(blocked)\n\(requires)\n"
                          + line(usage, 7812, "required memory usage size")              // IDS_MEM_REQUIRED_MEM_SIZE
                          + line(model.ramSize, 7815, "RAM size")                        // IDS_MEM_RAM_SIZE
                          + line(limit, 7814, "memory usage limit set by 7-Zip")         // IDS_MEM_USAGE_LIMIT_SET_BY_7ZIP
                          + "\n\n" + Lang.text(3000, "The system cannot allocate the required amount of memory"))  // IDS_MEM_ERROR
                return
            }
        }
        // 4. SaveOptionsInMem + GetFinalPath_Smart.
        saveOptionsInMemory()
        guard let archivePath = finalArchivePath() else {
            showError("Incorrect archive path")
            return
        }
        // 6. Volumes.
        let volumeText = volumeCombo.stringValue.trimmingCharacters(in: .whitespaces)
        var volumeSizes: [UInt64] = []
        if !volumeText.isEmpty {
            guard let parsed = CompressVolumes.parse(volumeText) else {
                showError(Lang.text(7307, "Incorrect volume size"))
                return
            }
            volumeSizes = parsed
            if let last = volumeSizes.last, last < (100 << 10) {
                let template = Lang.text(7308, "Specified volume size: {0} bytes.\n"
                                               + "Are you sure you want to split archive into such volumes?")
                // CompressDialog.cpp:1230-1231: "7-Zip", MB_YESNOCANCEL | MB_ICONQUESTION.
                if WinMessageBox.run(Lang.format(template, "\(last)"), buttons: .yesNoCancel, icon: .question,
                                     owner: window) != .yes { return }
            }
        }

        // 5. Fill the result.
        var r = CompressDialogResult()
        r.archivePath = archivePath
        r.formatIndex = currentFormat.index
        r.formatName = currentFormat.name
        r.level = model.level
        r.method = model.methodSpec
        r.dictionary = model.dictionarySpec
        r.order = model.orderSpec
        r.orderMode = model.orderMode
        r.numThreads = model.numThreadsSpec
        r.memUse = CompressMemUse(spec: model.memUseSpec)
        r.solidBlockSize = model.solidBlockSizeBytes
        r.encryptionMethod = encryptionMethodSpec()
        r.encryptHeadersIsAllowed = model.staticFormat.flags.contains(.encryptFileNames)
        r.encryptHeaders = encryptNamesBox.state == .on
        r.parameters = parametersField.stringValue.trimmingCharacters(in: .whitespaces)
        r.updateMode = SZUpdateMode(rawValue: updateModeCombo.indexOfSelectedItem) ?? .add
        r.pathMode = SZCompressPathMode(rawValue: pathModeCombo.indexOfSelectedItem) ?? .relative
        r.sfxMode = model.sfxMode
        r.sfxModulePath = input.sfxModulePath
        r.openShareForWrite = sharedBox.state == .on
        r.deleteAfterCompressing = deleteBox.state == .on
        r.excludeMacResourceForks = excludeMacBox.state == .on
        r.password = password.isEmpty ? nil : password
        r.volumeSizes = volumeSizes
        r.timePrecision = timePrecision
        r.mTime = mTime
        r.cTime = cTime
        r.aTime = aTime
        r.setArcMTime = setArcMTime
        // Unsupported link/stream options are cleared (`SET_FINAL_BOOL_PAIRS`).
        r.preserveATime = preserveATime
        r.symLinks = currentFormat.supportsSymLinks ? symLinks : nil
        r.hardLinks = currentFormat.supportsHardLinks ? hardLinks : nil
        r.altStreams = currentFormat.supportsAltStreams ? altStreams : nil
        r.ntSecurity = currentFormat.supportsNtSecurity ? ntSecurity : nil

        // 7. Settings.
        Settings.archiverType = currentFormat.name
        Settings.compressShowPassword = showPasswordBox.state == .on
        Settings.compressExcludeMacResourceForks = excludeMacBox.state == .on
        Settings.compressEncryptHeaders = r.encryptHeaders
        Settings.compressSymLinks = symLinks
        Settings.compressHardLinks = hardLinks
        Settings.compressAltStreams = altStreams
        Settings.compressNtSecurity = ntSecurity
        Settings.compressPreserveATime = preserveATime
        var history = [archivePath]
        for old in Settings.archiveHistory where history.count < 20 {
            if !history.contains(old) { history.append(old) }
        }
        Settings.archiveHistory = history
        for (_, fo) in formatOptions { Settings.setFormatOptions(fo) }
        Settings.synchronize()

        result = r
        NSApp.stopModal()
    }

    private func encryptionMethodSpec() -> String {
        let items = (0..<encryptionMethodCombo.numberOfItems).map { encryptionMethodCombo.item(at: $0)?.title ?? "" }
        return model.encryptionMethodSpec(selectedIndex: encryptionMethodCombo.indexOfSelectedItem,
                                         items: items, defaultIndex: encryptionDefaultIndex)
    }

    /// `SaveOptionsInMem` (:3256-3318): store the current combo values into the format's options.
    private func saveOptionsInMemory() {
        var fo = options(for: currentFormat.name)
        fo.options = parametersField.stringValue.trimmingCharacters(in: .whitespaces)
        fo.level = model.level
        if let dict = model.dictionarySpec {
            // A value that does not fit 32 bits is stored as the -2 "big value" marker.
            fo.dictionary = dict > UInt64(UInt32.max) ? -2 : Int(Int32(bitPattern: UInt32(truncatingIfNeeded: dict)))
        } else {
            fo.dictionary = -1
        }
        fo.order = Int(model.orderSpec ?? -1)
        fo.method = model.methodSpec
        fo.encryptionMethod = encryptionMethodSpec()
        fo.numThreads = Int(model.numThreadsSpec ?? -1)
        fo.blockLogSize = Int(model.blockLogSizeSpec ?? -1)
        fo.memUse = model.memUseSpec
        fo.timePrec = timePrecision ?? -1
        fo.mTime = mTime
        fo.cTime = cTime
        fo.aTime = aTime
        fo.setArcMTime = setArcMTime
        formatOptions[currentFormat.name] = fo
    }

    /// CompressDialog.h:367: "7-Zip", MB_ICONERROR.
    private func showError(_ text: String) {
        WinMessageBox.run(text, icon: .error, owner: window)
    }

    // MARK: NSComboBoxDelegate / NSTextFieldDelegate

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSComboBox) === archiveCombo else { return }
        updateFolderLabel()
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        guard (notification.object as? NSComboBox) === archiveCombo else { return }
        // k_Message_ArcChanged: AppKit puts the entry into the field after this notification. A
        // run-loop block, not the main queue: the dialog may run inside a main-queue block.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            guard let self, self.archiveCombo.indexOfSelectedItem >= 0 else { return }
            self.historyEntryChosen()
        }
    }

    /// A history entry was chosen: the format follows its extension (`ArcPath_WasChanged`,
    /// :1263-1287) and its folder moves to the folder line (`SetArcPathFields`).
    private func historyEntryChosen() {
        if let index = CompressArchiveName.formatToSwitchTo(path: archiveCombo.stringValue,
                                                            formats: formats.map(\.extensions),
                                                            current: formatIndexInList) {
            switchFormat(to: index)
            // The name carries this format's extension: the next format switch strips that one.
            previousFormatIndexInList = index
            previousWasSFX = model.sfxMode
        }
        updateFolderLabel()
    }

    /// Selects a format the way a change of the format combo does, without touching the name.
    private func switchFormat(to index: Int) {
        saveOptionsInMemory()
        formatIndexInList = index
        isUpdatingControls = true
        formatCombo.selectItem(at: index)
        isUpdatingControls = false
        formatChanged(isChanged: true)
    }
}
