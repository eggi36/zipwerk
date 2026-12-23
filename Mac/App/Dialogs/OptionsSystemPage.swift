// OptionsSystemPage.swift -- Options > System (IDD_SYSTEM 2200, "System"): the file-association
// editor. 01b-fm-dialogs-settings.md section 4.21, 03-shell-integration-inventory.md sections
// 3.1 / 3.4 / 6.2, 01-fm-feature-inventory.md section 9 #3.
//
// Windows writes HKCU|HKLM\Software\Classes entries (two state columns: current user / all
// users). macOS has no machine-wide association store, so the page is the NUM_EXT_GROUPS == 1
// build of SystemPage.cpp: the Type column and one state column, headed with the user's name.
// The page is laid out the Mac way (MacForm): no Description or Default
// application column, no extra buttons, no note. Associating calls
// NSWorkspace.setDefaultApplication(at:toOpen:),
// which shows the system's own confirmation and answers asynchronously; releasing a type hands it
// back to the application that owned it before (`Settings.previousTypeOwners`), else to another one
// that opens it, because macOS has no API to remove a default handler (`AssociationRelease`).

import Cocoa
import UniformTypeIdentifiers
import SevenZipKit

/// The list view (IDL_SYSTEM_ASSOCIATE 100) must see the raw keys Windows binds
/// (Space / + / - / * and Return), which NSTableView would otherwise consume for type-select.
final class OptionsAssociationTableView: NSTableView {
    var onKey: ((String) -> Bool)?
    override func keyDown(with event: NSEvent) {
        // Alt+key is left to the system, as OnListKeyDown returns false for VK_MENU.
        if !event.modifierFlags.contains(.option),
           let chars = event.charactersIgnoringModifiers, onKey?(chars) == true { return }
        super.keyDown(with: event)
    }
}

final class OptionsSystemPage: OptionsPageBase, NSTableViewDataSource, NSTableViewDelegate {

    override var pageID: UInt32 { 2200 }                      // IDD_SYSTEM
    override var fallbackTitle: String { "System" }
    override var helpTopic: String { "FM/options.htm#system" }

    /// One row: an extension of FileTypes.all (7z.dll string resource 100).
    private final class Row {
        let type: SevenZipFileType
        var utType: UTType?
        /// The key of the row's state in `associations`; "" for a type macOS cannot name.
        var typeID: String { utType?.identifier ?? "" }
        init(_ type: SevenZipFileType) { self.type = type }
    }

    private var rows: [Row] = []
    /// The owner and kExtState_7Zip or not per type: read, wanted and requested. Rows of one type
    /// share it.
    private var associations = AssociationStates()
    private let table = OptionsAssociationTableView()                               // IDL_SYSTEM_ASSOCIATE 100
    private let associateLabel = OptionsUI.label(2201, "Associate 7-Zip with:")     // IDT_SYSTEM_ASSOCIATE 2201
    private var typeColumn: NSTableColumn?
    private var userColumn: NSTableColumn?
    private let setButton = NSButton()         // IDB_SYSTEM_CURRENT 101 ("+")
    private static let ourBundleID = Bundle.main.bundleIdentifier ?? "io.github.eggi36.zipwerk"

    override func loadView() {
        super.loadView()
        // Sorted by extension (the maintainer's choice): Windows lists them in 7z.dll resource
        // order (CExtDatabase::Read), which puts 7z, zip and rar first and the rest unordered.
        rows = FileTypes.all.sorted { $0.ext < $1.ext }.map { type in
            let row = Row(type)
            row.utType = type.utType
            return row
        }

        let userName = NSUserName().isEmpty ? "Current User" : NSUserName()     // GetUserNameW fallback
        // SystemPage.cpp:166-211: Type 80 px (LVCFMT_LEFT), the user's column 152 px LVCFMT_CENTER.
        typeColumn = OptionsUI.column("type", Lang.text(1020, "Type"), width: 80)    // IDS_PROP_FILE_TYPE 1020
        userColumn = OptionsUI.column("user", userName, width: 152, alignment: .center)
        table.addTableColumn(typeColumn!)
        table.addTableColumn(userColumn!)
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        // NM_CLICK (SystemPage.cpp:375-396): a plain click on the state column toggles that row.
        table.action = #selector(rowClicked(_:))
        table.onKey = { [weak self] chars in
            guard let self else { return false }
            switch chars {
            // NM_RETURN (SystemPage.cpp:369-373): ChangeState(0) on the selection.
            case "\r", "\u{3}": self.toggleSelectedRows(nil)
            case " ": self.toggleSelectedRows(nil)
            case "+", "=": self.setSelected(nil)
            case "-", "\u{2212}": self.clearSelected(nil)
            case "*": self.selectAllRows(nil)
            default: return false
            }
            return true
        }

        setButton.title = "+"
        setButton.bezelStyle = .rounded
        setButton.target = self
        setButton.action = #selector(setSelected(_:))

        // IDD_SYSTEM the Mac way (MacForm): the label, the list across the page, and
        // IDB_SYSTEM_CURRENT 101 "+" as the list's add button under it (the All-users button
        // IDB_SYSTEM_ALL 102 has no store to write on macOS).
        setButton.setAccessibilityLabel(Lang.text(2201, "Associate 7-Zip with:"))
        let scroll = OptionsUI.listTable(table, header: true)              // IDL_SYSTEM_ASSOCIATE 100
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 380).isActive = true
        let content = MacForm.column([associateLabel, scroll, setButton], spacing: 6)   // IDT 2201
        content.setCustomSpacing(8, after: scroll)
        scroll.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        installMac(content)
    }

    // MARK: OnInit (CExtDatabase::Read + CShellExtInfo::ReadFromRegistry)

    override func pageDidLoad() {
        if let window = owner?.window, window.isVisible || window.isMiniaturized {
            // Options chosen again while it is open: open requests and the clicks waiting for them stay.
            for (type, reading) in readOwners() { associations.refresh(type, reading: reading) }
        } else {
            associations.load(readOwners())
        }
        relabelPage()
    }

    /// Who opens each type right now.
    private func readOwners() -> [String: AssociationStates.Reading] {
        var readings: [String: AssociationStates.Reading] = [:]
        for type in Set(rows.compactMap(\.utType)) {
            let owner = NSWorkspace.shared.urlForApplication(toOpen: type)
            readings[type.identifier] = .init(owner: owner, isOurs: Self.isOurs(owner, ourURL: Bundle.main.bundleURL))
        }
        return readings
    }

    override func relabelPage() {
        associateLabel.stringValue = Lang.text(2201, "Associate 7-Zip with:")
        typeColumn?.title = Lang.text(1020, "Type")
        table.reloadData()
    }

    // MARK: Format icons (7z.dll's icon resources, 01b section 4.21)

    private static var iconCache: [String: NSImage] = [:]

    /// The 7-Zip icon of the row's format (Windows draws `assoc.GetIconIndex()` from 7z.dll,
    /// SystemPage.cpp:95): the bundled `doc-<name>.icns` that Finder shows too, else the system's
    /// icon for the type.
    static func formatIcon(for type: SevenZipFileType) -> NSImage? {
        let name = "doc-" + type.iconFileName
        // The bundled macOS-style document icon (what Finder shows).
        let key = name
        if let cached = iconCache[key] { return cached }
        let image = Bundle.main.url(forResource: name, withExtension: "icns").flatMap(NSImage.init(contentsOf:))
            ?? type.utType.map { NSWorkspace.shared.icon(for: $0) }
        if let image { iconCache[key] = image }
        return image
    }

    /// Who gets the type when it is released. Never this app, nor another copy of it.
    private func releaseOwner(_ row: Row) -> URL? {
        guard let type = row.utType else { return nil }
        let workspace = NSWorkspace.shared
        // Stored by extension: the row's own, else that of another extension of the same type.
        let stored = Settings.previousTypeOwners
        let remembered = ([row] + rows.filter { $0.utType == type }).lazy.compactMap { stored[$0.type.ext] }.first
            .flatMap { workspace.urlForApplication(withBundleIdentifier: $0) }
        return AssociationRelease.newOwner(remembered: remembered,
                                           candidates: workspace.urlsForApplications(toOpen: type),
                                           isOurs: Self.isAnyCopyOfUs)
    }

    private static func isAnyCopyOfUs(_ url: URL) -> Bool {
        isOurs(url, ourURL: Bundle.main.bundleURL) || Bundle(url: url)?.bundleIdentifier == ourBundleID
    }

    private static func isOurs(_ url: URL?, ourURL: URL) -> Bool {
        guard let url else { return false }
        return url.standardizedFileURL == ourURL.standardizedFileURL
    }

    /// The application's name without the ".app" extension.
    private static func displayName(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private static func isOther7Zip(_ url: URL?) -> Bool {
        guard let url else { return false }
        if let bundle = Bundle(url: url), bundle.bundleIdentifier == ourBundleID { return true }
        return url.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveContains("7-zip")
    }

    /// Cell text per state (SystemPage.cpp:41-53, 03 section 3.4): empty = no association,
    /// "7-Zip" = this install, "[7-Zip]" = another 7-Zip install, else the handler's name.
    private func stateText(_ row: Row) -> String {
        if associations.wantsOurs(row.typeID) { return SevenZipBundle.productName }
        guard let url = pendingOwner(row) else { return "" }
        if Self.isOurs(url, ourURL: Bundle.main.bundleURL) { return SevenZipBundle.productName }
        if Self.isOther7Zip(url) { return "[7-Zip]" }
        return Self.displayName(url)
    }

    /// Who owns the type once the row's change is applied.
    private func pendingOwner(_ row: Row) -> URL? {
        if associations.wantsOurs(row.typeID) { return Bundle.main.bundleURL }
        return associations.isOurs(row.typeID) ? releaseOwner(row) : associations.owner(row.typeID)
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row rowIndex: Int) -> NSView? {
        let row = rows[rowIndex]
        switch tableColumn?.identifier.rawValue ?? "" {
        case "type":
            // The format icon at the item's left, as Windows draws it from 7z.dll (SystemPage.cpp:95),
            // then the extension.
            let cell = NSTableCellView()
            let image = NSImageView(frame: NSRect(x: 4, y: 0, width: 16, height: 16))
            image.image = Self.formatIcon(for: row.type)
            image.imageScaling = .scaleProportionallyDown
            image.autoresizingMask = [.minYMargin, .maxYMargin]
            cell.addSubview(image)
            cell.imageView = image
            let text = NSTextField(labelWithString: row.type.ext)
            text.font = PanelMetrics.listFont
            text.lineBreakMode = .byTruncatingTail
            text.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(text)
            cell.textField = text
            NSLayoutConstraint.activate([
                text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 20),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        default:
            let cell = OptionsUI.cellText(stateText(row), alignment: .center)
            if row.utType == nil { cell.textField?.stringValue = "" }
            return cell
        }
    }

    /// Windows takes every row when none is selected; here that is none (docs/DECISIONS.md), as `*`
    /// selects them all.
    private var targetRowIndices: [Int] { Array(table.selectedRowIndexes) }

    /// NM_CLICK (SystemPage.cpp:375-396): with no modifier key (`uKeyFlags == 0`), a click on a
    /// state column (`iSubItem` 1-2; here the one "user" column) toggles that row alone.
    @objc private func rowClicked(_ sender: Any?) {
        let modifiers = NSApp.currentEvent?.modifierFlags.intersection([.shift, .command, .option, .control]) ?? []
        guard modifiers.isEmpty else { return }
        toggleRow(table.clickedRow, column: table.clickedColumn)
    }

    /// The body of NM_CLICK, separated from the event so a test can drive it.
    func toggleRow(_ rowIndex: Int, column: Int) {
        guard rows.indices.contains(rowIndex), table.tableColumns.indices.contains(column),
              table.tableColumns[column] === userColumn else { return }
        setRows([rowIndex], ours: !associations.wantsOurs(rows[rowIndex].typeID))
    }

    /// ChangeState: kExtState_Clear <-> kExtState_7Zip (SystemPage.cpp:100-153).
    @objc private func toggleSelectedRows(_ sender: Any?) {
        let indices = targetRowIndices
        setRows(indices, ours: indices.contains { !associations.wantsOurs(rows[$0].typeID) })
    }

    @objc private func setSelected(_ sender: Any?) { setRows(targetRowIndices, ours: true) }

    @objc private func clearSelected(_ sender: Any?) { setRows(targetRowIndices, ours: false) }

    @objc private func selectAllRows(_ sender: Any?) { table.selectAll(nil) }

    private func setRows(_ indices: [Int], ours: Bool) {
        var touched: Set<String> = []
        var refused = false
        for i in indices where associations.wantsOurs(rows[i].typeID) != ours {
            // A type macOS cannot name is not associable.
            guard rows[i].utType != nil else { continue }
            // Nobody else opens the type, so it stays ours.
            if !ours && associations.isOurs(rows[i].typeID) && releaseOwner(rows[i]) == nil {
                refused = true
                continue
            }
            associations.click(rows[i].typeID, wantsOurs: ours)
            touched.insert(rows[i].typeID)
        }
        if refused { NSSound.beep() }
        guard !touched.isEmpty else { return }
        // The other extensions of a clicked type change with it.
        table.reloadData(forRowIndexes: IndexSet(rows.indices.filter { touched.contains(rows[$0].typeID) }),
                         columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        changed()
    }

    // MARK: OnApply (SystemPage.cpp:278-337)

    /// How many times `associationsDidChange` ran (for tests).
    private(set) static var launchServicesRefreshCount = 0

    /// SHChangeNotify(SHCNE_ASSOCCHANGED) (SystemPage.cpp:325): tell the system that file
    /// associations changed so Finder redraws the documents with their new icons. On macOS that is
    /// re-registering the bundle with Launch Services (`lsregister -f`, which also refreshes the
    /// document-type icons) plus `NSUpdateDynamicServices()`. A test instance only refreshes the
    /// Services list: `lsregister` on a throwaway build is a per-user mutation
    /// (`LaunchServicesRegistration.registerIfNeeded`).
    static func associationsDidChange() {
        launchServicesRefreshCount += 1
        if TestSupport.isEnabled {
            NSUpdateDynamicServices()
        } else {
            LaunchServicesRegistration.register()
        }
    }

    override func applyPage() -> Bool {
        // Every click applies at once, so an earlier request may still be open: its type is not
        // asked for again, and what the user clicked meanwhile is applied when it is answered.
        let types = Set(associations.typesToRequest)
        guard !types.isEmpty else { return true }
        let changedRows = rows.filter { types.contains($0.typeID) }
        let workspace = NSWorkspace.shared
        let group = DispatchGroup()
        var firstError: Error?
        let lock = NSLock()

        // Remembered before the first request: its answer replaces the owner that was read.
        var previousOwners = Settings.previousTypeOwners
        for row in changedRows where associations.wantsOurs(row.typeID) {
            guard let owner = associations.owner(row.typeID), !Self.isAnyCopyOfUs(owner),
                  let id = Bundle(url: owner)?.bundleIdentifier else { continue }
            previousOwners[row.type.ext] = id
        }
        if previousOwners != Settings.previousTypeOwners { Settings.previousTypeOwners = previousOwners }

        var requests: [String: Int] = [:]
        for row in changedRows where requests[row.typeID] == nil {       // one request per type
            guard let ut = row.utType else { continue }
            let target = pendingOwner(row)
            requests[row.typeID] = associations.startRequest(row.typeID)
            guard let target else { continue }          // nobody to release it to: it stays ours
            group.enter()
            workspace.setDefaultApplication(at: target, toOpen: ut) { error in
                if let error {
                    lock.lock()
                    if firstError == nil { firstError = error }
                    lock.unlock()
                }
                group.leave()
            }
        }

        // The system confirmation is asynchronous: refresh the rows when every request answered
        // and report only the first error, as SystemPage::OnApply reports only the first HRESULT.
        group.notify(queue: .main) { [weak self] in
            Self.associationsDidChange()
            guard let self else { return }
            // Every type is read again; one with a click made meanwhile is applied once more.
            for (type, reading) in self.readOwners() {
                if let request = requests[type] {
                    self.associations.finishRequest(request, for: type, reading: reading)
                }
                self.associations.refresh(type, reading: reading)
            }
            self.table.reloadData()
            if requests.keys.contains(where: self.associations.typesToRequest.contains) { _ = self.applyPage() }
            guard let error = firstError else { return }
            // The requests are asynchronous, so the Options window may have been closed while they
            // were in flight: present on the app's main window then, never app-modal with no owner
            // (`ErrorAlert`, `ai/reports/fastui.md` section 6.10).
            // SystemPage.cpp:333: "7-Zip", MB_ICONERROR.
            ErrorAlert.present(error.localizedDescription, on: self.view.window ?? NSApp.mainWindow)
        }
        return true
    }
}
