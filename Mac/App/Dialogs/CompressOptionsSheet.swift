// CompressOptionsSheet.swift -- the Compress dialog's "Options" sheet
// (IDD_COMPRESS_OPTIONS 14001, `COptionsDialog` in CompressDialog.cpp:3350-3830).
//
// Every value is a tri-state: a ":" set-box next to the real checkbox. Unchecked means
// "leave the handler default": the value box shows `DefaultVal`, is disabled, and nothing is
// emitted (`CBoolPair{Def, Val}`). Parity: 01b-fm-dialogs-settings.md section 4.24.
//
// The layout is IDD_COMPRESS_OPTIONS's template (CompressOptionsDialog.rc, 256 x 248 DLU =
// 384 x 403 px, fixed): every control on its rect, and a control Windows hides with
// ShowItem_Bool leaves its place empty, as on Windows (dlgfeel finding 25).

import AppKit
import SevenZipKit

final class CompressOptionsSheet: NSObject {

    /// Everything exchanged with the parent `CCompressDialog`.
    struct State {
        // Format facts (`CArcInfoEx`) the sheet needs.
        var formatName: String
        var formatTimeFlags: UInt32
        var formatFlags: UInt32
        var supportsMTime: Bool
        var supportsCTime: Bool
        var supportsATime: Bool
        var supportsSymLinks: Bool
        var supportsHardLinks: Bool
        var supportsAltStreams: Bool
        var supportsNtSecurity: Bool
        var isTar: Bool
        var isZip: Bool
        var isGZip: Bool
        /// `Flags_KeepName()`: a single-stream format, where mtime really is optional.
        var isKeepName: Bool
        /// "GNU" / "POSIX" for tar, shown in IDT_COMPRESS_TIME_INFO 191.
        var tarMethodName: String

        // Values (in and out).
        var timePrecision: Int?
        var mTime: Bool?
        var cTime: Bool?
        var aTime: Bool?
        var setArcMTime: Bool?
        var preserveATime: Bool?
        var symLinks: Bool?
        var hardLinks: Bool?
        var altStreams: Bool?
        var ntSecurity: Bool?

        /// `Flags_MTime_Default()` etc. (NArcInfoFlags bits 15 / 17 / 19).
        var mTimeDefault: Bool { formatFlags & (1 << 19) != 0 }
        var cTimeDefault: Bool { formatFlags & (1 << 15) != 0 }
        var aTimeDefault: Bool { formatFlags & (1 << 17) != 0 }
    }

    /// Runs the sheet modally. Returns true on OK, with `state` updated.
    static func run(_ state: inout State, parent: NSWindow?) -> Bool {
        let sheet = CompressOptionsSheet(state: state)
        sheet.build()
        sheet.reload()
        // A modal dialog of its own over the Add to Archive dialog (DoModal with the dialog as
        // owner), with its own caption -- not a sheet.
        DialogKit.center(sheet.window, over: parent)
        DialogKit.runModal(for: sheet.window, asSheet: true)   // native-look: a sheet of the Add sheet
        sheet.window.orderOut(nil)
        guard sheet.accepted else { return false }
        state = sheet.state
        return true
    }

    private var state: State
    private var accepted = false
    private var window: NSWindow!

    private init(state: State) {
        self.state = state
        super.init()
    }

    // MARK: controls (Windows IDs in comments)

    private let symLinksBox = NSButton()          // IDX_COMPRESS_NT_SYM_LINKS 4040
    private let hardLinksBox = NSButton()         // IDX_COMPRESS_NT_HARD_LINKS 4041
    private let altStreamsBox = NSButton()        // IDX_COMPRESS_NT_ALT_STREAMS 4042
    private let ntSecurityBox = NSButton()        // IDX_COMPRESS_NT_SECUR 4043
    private let ntfsGroup = WinGroupBox(title: "") // IDG_COMPRESS_NTFS 115
    private let typeInfoLabel = DialogKit.label("")            // IDT_COMPRESS_TIME_INFO 191
    private let precSetBox = NSButton()           // IDX_COMPRESS_PREC_SET 201
    private let precLabel = DialogKit.label("")   // IDT_COMPRESS_TIME_PREC 4081
    private let precCombo = NSPopUpButton()       // IDC_COMPRESS_TIME_PREC 190
    private let mTimeSetBox = NSButton()          // IDX_COMPRESS_MTIME_SET 202
    private let mTimeBox = NSButton()             // IDX_COMPRESS_MTIME 4082
    private let cTimeSetBox = NSButton()          // IDX_COMPRESS_CTIME_SET 203
    private let cTimeBox = NSButton()             // IDX_COMPRESS_CTIME 4083
    private let aTimeSetBox = NSButton()          // IDX_COMPRESS_ATIME_SET 204
    private let aTimeBox = NSButton()             // IDX_COMPRESS_ATIME 4084
    private let zTimeSetBox = NSButton()          // IDX_COMPRESS_ZTIME_SET 205
    private let zTimeBox = NSButton()             // IDX_COMPRESS_ZTIME 4085
    private let preserveATimeBox = NSButton()     // IDX_COMPRESS_PRESERVE_ATIME 4086
    private let timeGroup = WinGroupBox(title: "") // IDG_COMPRESS_TIME 4080

    /// The precisions currently offered, parallel to `precCombo`'s items.
    private var precisions: [Int] = []
    /// `_auto_Prec`: `Get_DefaultTimePrec()` (gzip forced to Unix).
    private var autoPrecision = 0

    // MARK: build

    private func build() {
        // The caption is localized from IDB_COMPRESS_OPTIONS (CompressDialog.cpp:3701).
        window = DialogKit.window(title: Lang.text(2100, "Options"), resizable: false)

        for (box, id, fallback) in [(symLinksBox, UInt32(4040), "Store symbolic links"),
                                    (hardLinksBox, 4041, "Store hard links"),
                                    (altStreamsBox, 4042, "Store alternate data streams"),
                                    (ntSecurityBox, 4043, "Store file security")] {
            box.setButtonType(.switch)
            box.title = Lang.text(id, fallback)
            box.target = self
            box.action = #selector(valueChanged(_:))
        }
        ntfsGroup.title = Lang.text(115, "NTFS")
        timeGroup.title = Lang.text(4080, "Time")

        precLabel.stringValue = Lang.text(4081, "Timestamp precision:")
        precSetBox.setButtonType(.switch)
        precSetBox.title = ":"
        precSetBox.target = self
        precSetBox.action = #selector(precSetToggled(_:))
        precCombo.target = self
        precCombo.action = #selector(precChanged(_:))

        func timeRow(_ setBox: NSButton, _ box: NSButton, _ id: UInt32, _ fallback: String) {
            setBox.setButtonType(.switch)
            setBox.title = ":"
            setBox.target = self
            setBox.action = #selector(setBoxToggled(_:))
            box.setButtonType(.switch)
            box.title = Lang.text(id, fallback)
            box.target = self
            box.action = #selector(valueChanged(_:))
        }
        timeRow(mTimeSetBox, mTimeBox, 4082, "Store modification time")
        timeRow(cTimeSetBox, cTimeBox, 4083, "Store creation time")
        timeRow(aTimeSetBox, aTimeBox, 4084, "Store last access time")
        timeRow(zTimeSetBox, zTimeBox, 4085, "Set archive time to latest file time")

        preserveATimeBox.setButtonType(.switch)
        preserveATimeBox.title = Lang.text(4086, "Do not change source files last access time")
        preserveATimeBox.target = self
        preserveATimeBox.action = #selector(valueChanged(_:))

        // IDD_COMPRESS_OPTIONS 14001 the Mac way (MacForm): no group boxes, and each tri-state
        // pair -- the ":" set-box next to its checkbox (CheckButton_BoolBox) -- is one pop-up
        // "Default (Yes)" / "Yes" / "No" beside the checkbox's text. The pairs stay the model:
        // the pop-ups set them and call the same handlers, so the CBoolPair logic is unchanged.
        let prec = timePopup(precPopup)
        precLabel.alignment = .right
        rows = [(mTimeSetBox, mTimeBox, timePopup(mTimePopup)), (cTimeSetBox, cTimeBox, timePopup(cTimePopup)),
                (aTimeSetBox, aTimeBox, timePopup(aTimePopup)), (zTimeSetBox, zTimeBox, timePopup(zTimePopup))]
        typeInfoLabel.textColor = .secondaryLabelColor
        let links = MacForm.column([symLinksBox, hardLinksBox, altStreamsBox, ntSecurityBox], spacing: 6) // 4040-4043
        linksLabel.stringValue = MacTerm.links.title(windows: Lang.text(115, "NTFS") + ":")             // IDG_COMPRESS_NTFS 115
        linksLabel.alignment = .right
        var gridRows: [[NSView]] = [[NSGridCell.emptyContentView, typeInfoLabel],                       // IDT_COMPRESS_TIME_INFO 191
                                    [linksLabel, links],
                                    [precLabel, prec]]                                                  // IDT 4081 / IDC 190 / IDX 201
        for (_, box, popup) in rows {                                                                    // IDX 4082-4085 with 202-205
            gridRows.append([MacForm.label(box.title + ":"), popup])
        }
        gridRows.append([NSGridCell.emptyContentView, preserveATimeBox])                                 // IDX_COMPRESS_PRESERVE_ATIME 4086
        let grid = MacForm.grid(gridRows)
        linksRow = grid.row(at: 1)
        precRow = grid.row(at: 2)
        grid.row(at: 2).topPadding = 8
        timeRows = (3..<7).map { grid.row(at: $0) }
        let buttons = MacForm.buttonRow(leading: [MacForm.helpButton(target: self, action: #selector(helpPressed(_:)))], // IDHELP
                                        trailing: [MacForm.cancelButton(target: self, action: #selector(cancelPressed(_:))),
                                                   MacForm.confirmButton(Lang.text(401, "OK"), target: self, action: #selector(okPressed(_:)))])
        body = MacForm.body([grid], buttons: buttons)
        DialogKit.install(body!, in: window, parent: nil, minimumWidth: 460)
    }

    // MARK: the Mac pop-ups over the tri-state pairs

    private let precPopup = NSPopUpButton()
    private let mTimePopup = NSPopUpButton()
    private let cTimePopup = NSPopUpButton()
    private let aTimePopup = NSPopUpButton()
    private let zTimePopup = NSPopUpButton()
    private let linksLabel = NSTextField(labelWithString: "")
    private var rows: [(set: NSButton, box: NSButton, popup: NSPopUpButton)] = []
    private var linksRow: NSGridRow?
    private var precRow: NSGridRow?
    private var timeRows: [NSGridRow] = []
    private var body: NSStackView?

    private func timePopup(_ popup: NSPopUpButton) -> NSPopUpButton {
        popup.target = self
        popup.action = #selector(popupChanged(_:))
        MacForm.width(popup, 200, minimum: true)
        return popup
    }

    private static func defaultTitle(_ value: String) -> String {
        MacTerm.defaultValue.title(windows: "* %1").replacingOccurrences(of: "%1", with: value)
    }

    /// Shows the pairs' state in the pop-ups (after every SetPrec / SetTimeMAC).
    private func syncPopups() {
        let yes = Lang.text(406, "Yes"), no = Lang.text(407, "No")
        for (set, box, popup) in rows {
            popup.removeAllItems()
            // box.state is DefaultVal while the pair is not set (configure)
            let defaultOn = set.state == .off ? box.state == .on
                : (box === mTimeBox ? state.mTimeDefault : box === cTimeBox ? state.cTimeDefault
                   : box === aTimeBox ? state.aTimeDefault : false)
            popup.addItems(withTitles: [Self.defaultTitle(defaultOn ? yes : no), yes, no])
            popup.selectItem(at: set.state == .off ? 0 : (box.state == .on ? 1 : 2))
            popup.isEnabled = !set.isHidden && set.isEnabled
        }
        for (row, (_, box, _)) in zip(timeRows, rows) { row.isHidden = box.isHidden }
        linksRow?.isHidden = symLinksBox.isHidden && hardLinksBox.isHidden
        precPopup.removeAllItems()
        let titles = precCombo.itemTitles
        let auto = precisions.firstIndex(of: autoPrecision).map { titles[$0] } ?? ""
        precPopup.addItems(withTitles: [Self.defaultTitle(auto)] + titles)
        precPopup.selectItem(at: precSetBox.state == .off ? 0 : precCombo.indexOfSelectedItem + 1)
        precPopup.isEnabled = !precSetBox.isHidden && precSetBox.isEnabled
        precRow?.isHidden = precCombo.isHidden
        if let body { MacForm.refit(window, content: body, minimumWidth: 460) }   // also before it shows: rows were hidden
    }

    @objc private func popupChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        if sender === precPopup {
            if index == 0 {
                precSetBox.state = .off
                precSetToggled(precSetBox)
            } else {
                precCombo.selectItem(at: index - 1)
                if precSetBox.state == .off {
                    precSetBox.state = .on
                    precSetToggled(precSetBox)            // takes the selected precision
                } else {
                    precChanged(precCombo)
                }
            }
            syncPopups()
            return
        }
        guard let (set, box, _) = rows.first(where: { $0.popup === sender }) else { return }
        if index == 0 {
            set.state = .off
            setBoxToggled(set)
        } else {
            if set.state == .off {
                set.state = .on
                setBoxToggled(set)
            }
            box.state = index == 1 ? .on : .off
            valueChanged(box)
            setTimeMAC()
        }
        syncPopups()
    }

    // MARK: - OnInit / SetPrec / SetTimeMAC

    private func reload() {
        // NTFS group: hidden with all four boxes when nothing is supported (:3709-3719).
        symLinksBox.isHidden = !state.supportsSymLinks
        hardLinksBox.isHidden = !state.supportsHardLinks
        // Alt streams and file security are Windows-only concepts; hidden on macOS
        // (01 section 9 #6, #7) but kept so the settings round-trip.
        altStreamsBox.isHidden = true
        ntSecurityBox.isHidden = true
        ntfsGroup.isHidden = !(state.supportsSymLinks || state.supportsHardLinks)   // IDG_COMPRESS_NTFS
        symLinksBox.state = (state.symLinks ?? false) ? .on : .off
        hardLinksBox.state = (state.hardLinks ?? false) ? .on : .off
        altStreamsBox.state = (state.altStreams ?? false) ? .on : .off
        ntSecurityBox.state = (state.ntSecurity ?? false) ? .on : .off
        preserveATimeBox.state = (state.preserveATime ?? false) ? .on : .off

        setPrec()
    }

    /// `SetPrec` (:3482-3582).
    private func setPrec() {
        // IDT_COMPRESS_TIME_INFO 191: "Type: <format>" (+ ":GNU" / ":POSIX" for tar).
        // GetNameOfProperty(kpidType) = LangString(1000 + kpidType) (PropertyName.cpp:10-23)
        var info = Lang.text(1020, "Type") + ": " + state.formatName
        if state.isTar, !state.tarMethodName.isEmpty { info += ":" + state.tarMethodName }
        typeInfoLabel.stringValue = info

        autoPrecision = CompressTimePrecision.defaultPrecision(timeFlags: state.formatTimeFlags,
                                                               isGZip: state.isGZip)
        precisions = CompressTimePrecision.available(timeFlags: state.formatTimeFlags,
                                                     defaultPrecision: autoPrecision)
        let secText = Lang.text(4090, "sec")
        let nsText = Lang.text(4091, "ns")
        precCombo.removeAllItems()
        var selection = -1
        let selected = state.timePrecision ?? autoPrecision
        for (i, prec) in precisions.enumerated() {
            precCombo.addItem(withTitle: CompressTimePrecision.title(prec, secText: secText, nsText: nsText))
            if prec == selected { selection = i }
        }
        // An unknown stored precision above DOS is added as its own item.
        if selection < 0, selected > CompressTimePrecision.dos {
            precisions.append(selected)
            precCombo.addItem(withTitle: CompressTimePrecision.title(selected, secText: secText, nsText: nsText))
            selection = precisions.count - 1
        }
        if selection < 0, let i = precisions.firstIndex(of: autoPrecision) { selection = i }
        if selection >= 0 { precCombo.selectItem(at: selection) }

        let isSet = state.timePrecision != nil
        let count = precisions.count
        let showPrec = count != 0
        precCombo.isHidden = !showPrec
        precLabel.isHidden = !showPrec
        precCombo.isEnabled = isSet && count > 1
        precSetBox.state = isSet ? .on : .off
        let setIsSupported = isSet || count > 1
        precSetBox.isEnabled = setIsSupported
        precSetBox.isHidden = !setIsSupported

        setTimeMAC()
    }

    /// `SetTimeMAC` (:3584-3653).
    private func setTimeMAC() {
        var mAllow = state.supportsMTime
        var cAllow = state.supportsCTime
        var aAllow = state.supportsATime

        if state.isTar {
            cAllow = false
            aAllow = state.tarMethodName.caseInsensitiveCompare("POSIX") == .orderedSame
        }
        if state.isZip {
            let prec = state.timePrecision ?? autoPrecision
            if prec != CompressTimePrecision.win {
                cAllow = false
                aAllow = false
            }
        }
        // MTime is always stored for a multi-file format, so the set-box is hidden and the
        // value box disabled unless it was explicitly set.
        var mSetVisible = true
        if mAllow, state.mTime == nil, !state.isKeepName {
            mSetVisible = false
            mAllow = false
        }

        configure(setBox: mTimeSetBox, box: mTimeBox,
                  supported: state.supportsMTime, enabled: mAllow, setVisible: mSetVisible,
                  value: state.mTime, defaultValue: state.mTimeDefault)
        configure(setBox: cTimeSetBox, box: cTimeBox,
                  supported: state.supportsCTime, enabled: cAllow, setVisible: cAllow,
                  value: state.cTime, defaultValue: state.cTimeDefault)
        configure(setBox: aTimeSetBox, box: aTimeBox,
                  supported: state.supportsATime, enabled: aAllow, setVisible: aAllow,
                  value: state.aTime, defaultValue: state.aTimeDefault)
        // "Set archive time to latest file time" is always shown, default off.
        zTimeSetBox.state = state.setArcMTime != nil ? .on : .off
        zTimeBox.state = (state.setArcMTime ?? false) ? .on : .off
        zTimeBox.isEnabled = state.setArcMTime != nil
        syncPopups()
    }

    /// `CheckButton_BoolBox`: the tri-state pair.
    private func configure(setBox: NSButton, box: NSButton,
                           supported: Bool, enabled: Bool, setVisible: Bool,
                           value: Bool?, defaultValue: Bool) {
        // ShowItem_Bool(Set_Id / Id, supported): both boxes go, their places stay.
        box.isHidden = !supported
        setBox.isHidden = !(supported && setVisible)
        setBox.state = value != nil ? .on : .off
        box.state = (value ?? defaultValue) ? .on : .off
        box.isEnabled = enabled && value != nil
    }

    // MARK: actions

    @objc private func precSetToggled(_ sender: NSButton) {
        // On_CheckBoxSet_Prec_Clicked (:3652-3664): unchecking resets TimePrec to -1.
        if sender.state == .on {
            let i = precCombo.indexOfSelectedItem
            state.timePrecision = (i >= 0 && i < precisions.count) ? precisions[i] : autoPrecision
        } else {
            state.timePrecision = nil
        }
        setPrec()
    }

    @objc private func precChanged(_ sender: NSPopUpButton) {
        let i = sender.indexOfSelectedItem
        if i >= 0 && i < precisions.count { state.timePrecision = precisions[i] }
        // A precision change re-evaluates the zip C/A availability (:3765-3779).
        setTimeMAC()
    }

    @objc private func setBoxToggled(_ sender: NSButton) {
        let on = sender.state == .on
        switch sender {
        case mTimeSetBox: state.mTime = on ? (state.mTime ?? state.mTimeDefault) : nil
        case cTimeSetBox: state.cTime = on ? (state.cTime ?? state.cTimeDefault) : nil
        case aTimeSetBox: state.aTime = on ? (state.aTime ?? state.aTimeDefault) : nil
        case zTimeSetBox: state.setArcMTime = on ? (state.setArcMTime ?? false) : nil
        default: break
        }
        setTimeMAC()
    }

    @objc private func valueChanged(_ sender: NSButton) {
        let on = sender.state == .on
        switch sender {
        case mTimeBox: state.mTime = on
        case cTimeBox: state.cTime = on
        case aTimeBox: state.aTime = on
        case zTimeBox: state.setArcMTime = on
        // The link / stream boxes are plain `CBool1`s: they only mean something when supported.
        case symLinksBox: state.symLinks = on
        case hardLinksBox: state.hardLinks = on
        case altStreamsBox: state.altStreams = on
        case ntSecurityBox: state.ntSecurity = on
        case preserveATimeBox: state.preserveATime = on ? true : nil
        default: break
        }
    }

    @objc private func okPressed(_ sender: NSButton) {
        accepted = true
        NSApp.stopModal()
    }

    @objc private func cancelPressed(_ sender: NSButton) {
        accepted = false
        NSApp.stopModal()
    }

    @objc private func helpPressed(_ sender: NSButton) {
        // IDHELP: kHelpTopic_Options = "fm/plugins/7-zip/add.htm#options" (CompressDialog.cpp:1255, :3818-3820)
        Help.show(topic: Help.addOptions)
    }
}
