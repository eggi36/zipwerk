// TempOpen.swift -- opening, viewing, editing and diffing an item, including the temp-folder
// round trip for items that live inside an archive.
//
// Windows equivalents (01-fm-feature-inventory.md §3.9, §3.11, §9 #10, #11, #27;
// PROGRESS.md §4.6):
//
//   CPanel::OpenItemInArchive(index, tryInternal, tryExternal, editMode, type)
//       PanelItemOpen.cpp:1484-1803 -- extract to <Temp>/7zO<hex>/, warn when the archive is
//       read-only and editMode is on, IsVirus_Message, then StartEditApplication /
//       StartApplication, then the watcher.
//   MyThreadFunction (PanelItemOpen.cpp ~1110-1330) -- waits for the launched process, compares
//       size + mtime with CTempFileInfo, asks IDS_WANT_UPDATE_MODIFIED_FILE 3009 and calls
//       IFolderOperations::CopyFromFile on Yes, IDS_CANNOT_UPDATE_FILE 3010 on failure, then
//       deletes the temp folder.
//   CApp::DiffFiles (PanelItemOpen.cpp:747-815).
//
// On macOS the process wait is replaced by NSRunningApplication termination observation **plus**
// a DispatchSource write/rename watcher on the temp file (01 §9 #11), so a save is noticed even
// when the editor keeps running or was already open.

import AppKit
import SevenZipKit

// MARK: - the external tools (Options > Editor page: FM.Viewer / FM.Editor / FM.Diff)

/// StartEditApplication / StartApplication (PanelItemOpen.cpp:719, :867). A setting may be an
/// `.app` bundle, an executable, or a command line; empty falls back to Quick Look (viewer) or
/// TextEdit (editor), per 01 §9 #10.
enum ExternalTool {

    enum Kind {
        case viewer, editor, diff

        var configuredPath: String {
            switch self {
            case .viewer: return Settings.viewerPath
            case .editor: return Settings.editorPath
            case .diff: return Settings.diffPath
            }
        }
    }

    /// Main thread, once the application has been asked to open: the application, when it is known,
    /// or why it did not start.
    typealias Completion = (NSRunningApplication?, Error?) -> Void

    /// Runs `kind` on `paths`. The caller reports with IDS_CANNOT_START_EDITOR 3011 that nothing
    /// could be started: false, or an error in `completion` (not one the user caused by cancelling
    /// a system question, `isCancel`).
    @discardableResult
    static func open(_ paths: [String], with kind: Kind, completion: @escaping Completion) -> Bool {
        let configured = kind.configuredPath
        let urls = paths.map { URL(fileURLWithPath: $0) }

        if configured.isEmpty {
            switch kind {
            case .viewer:
                // Default viewer = Quick Look (01 §9 #10). `qlmanage -p` is the scriptable
                // equivalent of QLPreviewPanel and works from a non-document app.
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
                process.arguments = ["-p"] + paths
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return openWithSystemDefault(urls, completion: completion) }
                completion(nil, nil)
                return true
            case .editor:
                return open(urls, withApplicationNamed: "TextEdit", completion: completion)
            case .diff:
                return false                 // IDM_DIFF is hidden without a configured tool
            }
        }

        let (program, leadingArguments) = ToolCommandLine.split(configured)
        if program.hasSuffix(".app") || program.hasSuffix(".app/") {
            guard FileManager.default.fileExists(atPath: program) else { return false }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = leadingArguments
            NSWorkspace.shared.open(urls, withApplicationAt: URL(fileURLWithPath: program),
                                    configuration: configuration) { app, error in
                MainRunLoop.perform { completion(app, error) }
            }
            return true
        }
        if FileManager.default.isExecutableFile(atPath: program) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: program)
            process.arguments = leadingArguments + paths
            do { try process.run() } catch { return false }
            completion(nil, nil)
            return true
        }
        guard !program.hasPrefix("/") else { return false }         // a program that is gone
        // Not a path: treat it as an application name ("TextEdit", "BBEdit").
        return open(urls, withApplicationNamed: program, completion: completion)
    }

    private static func open(_ urls: [URL], withApplicationNamed name: String,
                             completion: @escaping Completion) -> Bool {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name)
                ?? applicationURL(named: name) else {
            return openWithSystemDefault(urls, completion: completion)
        }
        NSWorkspace.shared.open(urls, withApplicationAt: appURL,
                                configuration: NSWorkspace.OpenConfiguration()) { app, error in
            MainRunLoop.perform { completion(app, error) }
        }
        return true
    }

    /// The user said no to a question of the system's (a first launch, a password).
    static func isCancel(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        while let e = current {
            if e.domain == NSCocoaErrorDomain, e.code == NSUserCancelledError { return true }
            if e.domain == NSOSStatusErrorDomain, e.code == userCanceledErr { return true }
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    private static func applicationURL(named name: String) -> URL? {
        let candidates = ["/System/Applications/\(name).app", "/Applications/\(name).app"]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// StartApplication: the shell "open" verb (NSWorkspace.open). The system itself tells the user
    /// when there is no application for the file, and offers to choose one: no error is passed on.
    @discardableResult
    static func openWithSystemDefault(_ urls: [URL], completion: Completion? = nil) -> Bool {
        guard let first = urls.first else { return false }
        if urls.count == 1 {
            NSWorkspace.shared.open(first, configuration: NSWorkspace.OpenConfiguration()) { app, _ in
                MainRunLoop.perform { completion?(app, nil) }
            }
            return true
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: first) else { return false }
        NSWorkspace.shared.open(urls, withApplicationAt: appURL,
                                configuration: NSWorkspace.OpenConfiguration()) { app, _ in
            MainRunLoop.perform { completion?(app, nil) }
        }
        return true
    }
}

// MARK: - the virus-name check (IsVirus_Message, PanelItemOpen.cpp:867)

enum SuspiciousName {

    /// kExeExtensions (PanelItemOpen.cpp:629) plus the macOS executables of 01 §9 #27.
    static let executableExtensions = ["exe", "bat", "ps1", "com", "lnk",
                                       "app", "command", "sh", "pkg", "dmg"]

    /// The characters IsVirus_Message counts as spaces (7-Zip 26.07): everything that shows as
    /// blank or as nothing, so that five in a row can push the real extension out of sight.
    private static let blankScalars: Set<UInt32> = Set(
        [0x0009, 0x0020, 0x00A0, 0x115F, 0x1160, 0x202F, 0x205F, 0x2800, 0x3000, 0x3164, 0xFFA0,  // visible blanks
         0x0085, 0x2028, 0x2029,                                                                  // line breaks
         0xFEFF, 0x061C, 0x00AD, 0x034F, 0x180E]                                                  // invisible ones
        + Array(0x000A...0x000D)        // LF, VT, FF, CR
        + Array(0x2000...0x200A)        // En Quad ... Hair Space
        + Array(0x200B...0x200F)        // zero-width space and joiners, LRM, RLM
        + Array(0x202A...0x202E)        // bidirectional embeddings and overrides
        + Array(0x2060...0x2064)        // word joiner, invisible operators
        + Array(0x2066...0x2069))       // bidirectional isolates

    /// IsVirus_Message's loop: `name` with "[RLO]" for each right-to-left override and with only the
    /// first of the blanks in a row, and whether five or more stood in a row. It goes by scalar: a
    /// joiner after a space is one Character with it.
    private static func collapsingBlanks(_ name: String) -> (text: String, isSpaceError: Bool) {
        var out = String.UnicodeScalarView()
        var blanks = 0
        var isSpaceError = false
        for scalar in name.replacingOccurrences(of: "\u{202E}", with: "[RLO]").unicodeScalars {
            blanks = blankScalars.contains(scalar.value) ? blanks + 1 : 0
            if blanks <= 1 { out.append(scalar) }
            if blanks >= 5 { isSpaceError = true }
        }
        return (String(out), isSpaceError)
    }

    /// True when the name hides its real extension behind many spaces, a right-to-left override,
    /// or trailing dots/spaces. The caller then shows IDS_VIRUS 3012 and does not open the file.
    static func looksDangerous(_ name: String) -> Bool {
        // By scalar: such a character can be part of a Character with its neighbour.
        if name.unicodeScalars.contains(where: { [0x202A, 0x202B, 0x202D, 0x202E].contains($0.value) }) { return true }
        let (collapsed, isSpaceError) = collapsingBlanks(name)
        if isSpaceError { return true }
        var trimmed = collapsed
        while let last = trimmed.last, last == "." || last == " " { trimmed.removeLast() }
        if trimmed != collapsed {
            let ext = (trimmed as NSString).pathExtension.lowercased()
            if executableExtensions.contains(ext) { return true }
        }
        return false
    }

    /// IsVirus_Message (PanelItemOpen.cpp:991-1021): 7zFM does not ask -- it shows IDS_VIRUS
    /// 3012 with MessageBox_Error ("7-Zip", MB_ICONSTOP), the cleaned-up name and the name, and
    /// does not open the file. Always false (the caller stops); kept as "confirm" for its callers.
    static func confirm(_ name: String, parent: NSWindow?) -> Bool {
        WinMessageBox.run(message(for: name), icon: .error, owner: parent)
        return false
    }

    /// The text of that box: without the "(...)" reason unless the name has 5+ spaces in a row,
    /// then name2 (runs of blanks cut to one, RLO shown as "[RLO]", trailing dots and spaces as
    /// "_") and the name itself.
    static func message(for name: String) -> String {
        var s = Lang.text(3012, "The file looks like a virus (the file name contains long spaces in name).")
        let (collapsed, isSpaceError) = collapsingBlanks(name)
        if !isSpaceError, let open = s.firstIndex(of: "("), let close = s[open...].firstIndex(of: ")") {
            var start = open
            if start > s.startIndex, s[s.index(before: start)] == " " { start = s.index(before: start) }
            s.removeSubrange(start...close)
        }
        var chars = Array(collapsed)
        var i = chars.count
        while i > 0, chars[i - 1] == "." || chars[i - 1] == " " { i -= 1; chars[i] = "_" }
        let name2 = String(chars)
        let name3 = name.replacingOccurrences(of: "\n", with: "_")
        return s + "\n" + name2.replacingOccurrences(of: "\n", with: "_") + "\n" + name3
    }
}

// MARK: - edits that could not go back

/// Where an edit that could not go back into its archive is kept (read-only archive, failed or
/// cancelled update, archive in use at quit). Not Windows parity: 7zFM leaves the file in its
/// `7zO*` temp folder, which our launch sweep (`TempOpenJanitor`) removes after an hour, so the
/// file is moved to a folder of its own that nothing sweeps.
enum EditRecovery {

    /// The marker a temp folder gets when the move failed and the file stayed there.
    static let keptMarkerName = ".kept-edit"

    /// Tests point this elsewhere.
    static var directoryOverride: String?

    /// `~/Library/Application Support/<product>/Recovered Edits`; the instance's state directory
    /// under the test-support contract.
    static var directory: String {
        if let directoryOverride { return directoryOverride }
        if let state = TestSupport.stateSubdirectory("Recovered Edits") { return state }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.path ?? (NSHomeDirectory() + "/Library/Application Support")
        return support + "/" + SevenZipBundle.productName + "/Recovered Edits"
    }

    /// Moves `path` into `directory` under its own name, numbered when the name is taken ("a 2.txt").
    /// Returns the new path, nil when nothing could be placed there (the file is then where it was).
    ///
    /// A rename first: atomic, and it never copies. Across volumes (or when the temp folder takes
    /// no change) the file is copied under a hidden temporary name, the copy's size checked against
    /// the original's, and only then renamed into place, so a copy cut short (the app killed at a
    /// logout) never stands under the real name. The original may stay behind: the caller removes
    /// its temp folder.
    static func keep(_ path: String) -> String? {
        let fileManager = FileManager.default
        let target = directory
        guard (try? fileManager.createDirectory(atPath: target, withIntermediateDirectories: true)) != nil
        else { return nil }
        let name = (path as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        // Into the first free name, never over anything: RENAME_EXCL fails with EEXIST when the
        // name exists in any form (a dangling symlink too), and the next number is tried.
        func renameIntoPlace(_ source: String) -> String? {
            for number in 1...10_000 {
                let candidate = number == 1 ? name
                    : ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
                let destination = (target as NSString).appendingPathComponent(candidate)
                if renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 { return destination }
                if errno != EEXIST { return nil }
            }
            return nil
        }
        if let destination = renameIntoPlace(path) {
            syncCopiedItem(destination)             // the editor's bytes may not be on disk yet
            syncEntry(target)                       // the new entry; not the edits kept before
            return destination
        }
        // The copy goes into a hidden folder of its own: the folder's date is when the copy began
        // (copyItem gives the copy the original's dates), which is what the launch sweep ages.
        let partialFolder = (target as NSString).appendingPathComponent(partialPrefix + UUID().uuidString)
        let partial = (partialFolder as NSString).appendingPathComponent(name)
        defer { try? fileManager.removeItem(atPath: partialFolder) }
        guard (try? fileManager.createDirectory(atPath: partialFolder, withIntermediateDirectories: false)) != nil,
              (try? fileManager.copyItem(atPath: path, toPath: partial)) != nil,
              let originalSize = totalSize(of: path), totalSize(of: partial) == originalSize
        else { return nil }
        // On disk before it takes the real name, and before the caller drops the marker and the
        // original: a power loss never leaves a truncated copy and no original.
        syncCopiedItem(partial)
        guard let destination = renameIntoPlace(partial) else { return nil }
        syncEntry(target)
        return destination
    }

    /// F_FULLFSYNC of one file or of one folder's entries (not what is inside them). Anything that
    /// is not a regular file or a folder -- a symlink, a FIFO, a device -- is skipped: opening it
    /// could follow the link or block. False when `path` is neither.
    @discardableResult
    static func syncEntry(_ path: String) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        let type = info.st_mode & S_IFMT
        guard type == S_IFREG || type == S_IFDIR else { return false }
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return false }
        if fcntl(fd, F_FULLFSYNC) != 0 { fsync(fd) }
        close(fd)
        return true
    }

    /// `syncEntry` of a newly copied item and, for a folder, of everything in it, never through a
    /// symlink (the enumerator does not descend into one, and `syncEntry` skips it).
    static func syncCopiedItem(_ path: String) {
        var info = stat()
        if lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
           let items = FileManager.default.enumerator(atPath: path) {
            for case let item as String in items { syncEntry((path as NSString).appendingPathComponent(item)) }
        }
        syncEntry(path)
    }

    /// The hidden folder (+ a UUID) a copy is made in until it is checked (`keep`). One left
    /// behind by an app killed mid-copy is removed at a later launch (`TempOpenJanitor`).
    static let partialPrefix = ".partial-"

    /// The size of a file, or the summed sizes of the files in a folder (an opened folder item).
    /// Metadata only: no content is read.
    static func totalSize(of path: String) -> UInt64? {
        let fileManager = FileManager.default
        guard let attributes = try? fileManager.attributesOfItem(atPath: path) else { return nil }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            return (attributes[.size] as? NSNumber)?.uint64Value
        }
        var total: UInt64 = 0
        guard let items = fileManager.enumerator(atPath: path) else { return nil }
        for case let item as String in items {
            let attributes = try? fileManager.attributesOfItem(atPath: (path as NSString).appendingPathComponent(item))
            if attributes?[.type] as? FileAttributeType == .typeRegular {
                total += (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
            }
        }
        return total
    }

    /// Marks a temp folder that holds an edit, so the launch sweep leaves it alone. False when the
    /// marker could not be written (the folder takes no change).
    @discardableResult
    static func markKept(directory: String) -> Bool {
        FileManager.default.createFile(atPath: (directory as NSString).appendingPathComponent(keptMarkerName),
                                       contents: Data())
    }

    /// The edit is safe in Recovered Edits: the folder it left is swept like any other again,
    /// should removing it now fail.
    static func unmarkKept(directory: String) {
        try? FileManager.default.removeItem(atPath: (directory as NSString).appendingPathComponent(keptMarkerName))
    }

    static func isKept(_ directory: String) -> Bool {
        FileManager.default.fileExists(atPath: (directory as NSString).appendingPathComponent(keptMarkerName))
    }
}

// MARK: - one open item and its watcher

/// CTempFileInfo + the watcher thread of PanelItemOpen.cpp, as one object.
final class TempOpenSession: NSObject {

    /// What happens to a save of the item.
    enum WriteBack {
        /// IDS_WANT_UPDATE_MODIFIED_FILE 3009: the user is asked, Yes updates the archive.
        case offered
        /// The archive cannot take the change (step 3 of OpenItemInArchive). IDS_CANNOT_UPDATE_FILE
        /// 3010 is shown once per session -- `warned` when the open already showed it -- and once
        /// more with the path of the kept file when the session ends.
        case readOnly(warned: Bool)
        /// Diff (IDM_DIFF): the tool only reads the copies. Saves are ignored and the session ends
        /// silently, its folder removed.
        case ignored
        /// A folder opened in Finder: the engine updates one file at a time, so nothing is offered.
        /// At the session's end a folder the user changed is kept (3010 with its path).
        case folder
    }

    let tempFile: SZTempFile
    private let folder: SZFolder
    private let writeBack: WriteBack
    /// `.readOnly`: 3010 was shown in this session (at open or at a save).
    private var readOnlyWarned = false
    private let displayPath: String
    private weak var window: NSWindow?

    /// `.folder`: what it held when it was opened.
    private var openedContents: FolderContents?
    private var watcher: EditedFileWatcher?
    private var applicationObserver: NSObjectProtocol?
    private var launched: NSRunningApplication?
    private var finished = false
    private var changeSeen = false
    /// Set while the update waits for an operation that is using the archive (`offerLater`).
    private var retryTimer: Timer?
    private var retryFinishes = false
    /// True while one of this session's boxes (question, progress, message) is up.
    private(set) var isAsking = false
    /// The panel left the (nested) archive this item came from while a box of this session was
    /// up: the edit can no longer go in, so whatever comes next keeps the file.
    private var archiveClosed = false
    /// Tests: runs on the worker just before the update reads the file.
    static var willUpdateForTesting: ((TempOpenSession) -> Void)?
    /// An event that came while `isAsking`, handled when the box has closed.
    private struct Deferred { var finishAfterwards: Bool; var atShutdown: Bool }
    private var deferred: Deferred?

    init(tempFile: SZTempFile, folder: SZFolder, writeBack: WriteBack,
         displayPath: String, window: NSWindow?) {
        // NSObject so the change-coalescing perform(_:with:afterDelay:) is available.
        self.tempFile = tempFile
        self.folder = folder
        self.writeBack = writeBack
        if case .readOnly(let warned) = writeBack { readOnlyWarned = warned }
        if case .folder = writeBack { openedContents = FolderContents(of: tempFile.filePath) }
        self.displayPath = displayPath
        self.window = window
        super.init()
    }

    /// A folder's own date says nothing about what is in it, and Finder changes it.
    private var isModified: Bool {
        guard let openedContents else { return tempFile.wasModified }
        return FileManager.default.fileExists(atPath: tempFile.filePath)
            && FolderContents(of: tempFile.filePath) != openedContents
    }

    /// Starts the watcher: of the file (`EditedFileWatcher`; not of a folder, whose changes are only
    /// looked at when the session ends) plus, when we know which application was launched, its
    /// termination.
    func startWatching(launchedApplication: NSRunningApplication?) {
        launched = launchedApplication
        if openedContents == nil {
            watcher = EditedFileWatcher(path: tempFile.filePath) { [weak self] in self?.fileDidChange() }
        }
        if let app = launchedApplication {
            applicationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                queue: .main) { [weak self] note in
                    guard let self,
                          let terminated = note.userInfo?[NSWorkspace.applicationUserInfoKey]
                            as? NSRunningApplication,
                          terminated.processIdentifier == app.processIdentifier else { return }
                    // It asks about the edit, and this block may be one of the main queue's.
                    MainRunLoop.perform { [weak self] in self?.applicationDidTerminate() }
                }
        }
    }

    /// A save arrived while the application is still running: offer the update right away, the
    /// way Windows does when the process exits.
    private func fileDidChange() {
        guard !finished else { return }
        changeSeen = true
        // Coalesce the burst of write events an editor produces.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(settle), object: nil)
        perform(#selector(settle), with: nil, afterDelay: 0.6)
    }

    @objc private func settle() {
        guard !finished, isModified else { return }
        offerUpdate(finishAfterwards: false)
    }

    private func applicationDidTerminate() {
        sessionEnds(atShutdown: false)
    }

    /// The editor quit, the app quits, or the panel leaves the archive. While one of this
    /// session's boxes is up the end waits for it (`isAsking`).
    private func sessionEnds(atShutdown: Bool) {
        guard !finished else { return }
        if isAsking {
            deferEvent(finishAfterwards: true, atShutdown: atShutdown)
        } else if isModified {
            offerUpdate(finishAfterwards: true, atShutdown: atShutdown)
        } else {
            finish()
        }
    }

    private func deferEvent(finishAfterwards: Bool, atShutdown: Bool) {
        deferred = Deferred(finishAfterwards: (deferred?.finishAfterwards ?? false) || finishAfterwards,
                            atShutdown: (deferred?.atShutdown ?? false) || atShutdown)
    }

    /// IDS_WANT_UPDATE_MODIFIED_FILE 3009 -> CopyFromFile under the Progress dialog.
    ///
    /// While another operation is using the archive the update cannot go in (parkPanels refuses).
    /// The edited file is never deleted then: the question waits until that operation has ended
    /// (`offerLater`), and at shutdown -- or when the panel leaves a nested archive -- the file
    /// is kept and the user is told where it is (`keepFileAndTell`). The same whenever the session
    /// ends (`finishAfterwards`) without the edit having gone in: a read-only archive, a failed
    /// or cancelled update.
    ///
    /// One box at a time: a save, an editor quit or a retry that arrives while this session's
    /// question, progress window or message is up waits for it (`deferred`) instead of opening a
    /// second one on top, and is handled once the first has been answered.
    func offerUpdate(finishAfterwards: Bool, atShutdown: Bool = false) {
        guard !finished else { return }
        if isAsking {
            deferEvent(finishAfterwards: finishAfterwards, atShutdown: atShutdown)
            return
        }
        isAsking = true
        offerUpdateNow(finishAfterwards: finishAfterwards, atShutdown: atShutdown)
        isAsking = false
        guard let event = deferred else { return }
        deferred = nil
        guard !finished else { return }
        if isModified {
            offerUpdate(finishAfterwards: event.finishAfterwards, atShutdown: event.atShutdown)
        } else if event.finishAfterwards {
            finish()                                // the edit went in meanwhile
        }
    }

    private func offerUpdateNow(finishAfterwards: Bool, atShutdown: Bool) {
        if archiveClosed {
            // Never an update into a copy that is gone.
            if isModified { keepFileAndTell() } else { finish() }
            return
        }
        switch writeBack {
        case .offered:
            break
        case .ignored:
            if finishAfterwards { finish() }
            return
        case .folder:
            if finishAfterwards { keepFileAndTell() }
            return
        case .readOnly:
            // Step 3 of OpenItemInArchive: a read-only archive cannot take the change back. Said
            // once per session; the end of the session says where the edit was kept.
            if finishAfterwards {
                keepFileAndTell()
            } else if !readOnlyWarned {
                readOnlyWarned = true
                showError(Lang.format(Lang.text(3010, "Cannot update file '{0}'"), tempFile.itemName))
            }
            return
        }
        if PanelViewController.operationIsUsingArchive(of: folder) {
            if atShutdown { keepFileAndTell() } else { offerLater(finishAfterwards: finishAfterwards) }
            return
        }
        // The question is asked now: a retry waiting for the archive (`offerLater`) is answered by
        // it and must not ask a second time.
        let finishAfterwards = finishAfterwards || retryFinishes
        retryTimer?.invalidate()
        retryTimer = nil
        retryFinishes = false
        // PanelItemOpen.cpp:1282: "7-Zip", MB_YESNOCANCEL | MB_ICONQUESTION; only Yes updates.
        let question = Lang.format(
            Lang.text(3009, "File '{0}' was modified.\nDo you want to update it in the archive?"),
            tempFile.itemName)
        let answer = WinMessageBox.run(question, buttons: .yesNoCancel, icon: .question, owner: window)
        guard !finished else { return }
        guard answer == .yes else {
            // No / Cancel at the editor's exit ends the session, as in 7zFM. At a save while the
            // editor still runs, after the panel left the archive: later saves can go nowhere,
            // so the file is kept and the user told where, not removed under the open document.
            if finishAfterwards {
                finish()
            } else if archiveClosed {
                keepFileAndTell()
            }
            return
        }
        if archiveClosed {                          // the panel left the archive meanwhile
            keepFileAndTell()
            return
        }

        var runnerOptions = OperationRunner.Options(title: Lang.text(3301, "Compressing"))
        runnerOptions.initialStatus = .update
        runnerOptions.parentWindow = window
        runnerOptions.titleFileName = displayPath
        runnerOptions.isStartedByUser = false               // the write-back of an edited item
        let folder = self.folder
        let tempFile = self.tempFile
        let path = tempFile.filePath
        // The panels inside this archive chain are parked: the folder captured when the item was
        // opened belongs to the same archive objects the panel may be using right now.
        guard let parking = PanelViewController.parkPanels(showing: folder) else {
            // An operation took the archive while the question was up: keep the file and wait.
            if atShutdown { keepFileAndTell() } else { offerLater(finishAfterwards: finishAfterwards) }
            return
        }
        // What the update reads: recorded afterwards, so a save made while the progress window
        // is up still counts as a modification (and is offered again, never deleted).
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let readSize = (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
        let readDate = attributes?[.modificationDate] as? Date
        let hook = Self.willUpdateForTesting
        let result = OperationRunner.run(runnerOptions) { [self] runner -> Void in
            parking.waitUntilParked()
            defer { parking.release() }       // the work is over: the queues are free
            hook?(self)
            try SZTempOpen.updateItem(of: tempFile, in: folder, progress: runner)
        }
        parking.release()
        guard !finished else { return }
        switch result {
        case .success:
            tempFile.recordSize(readSize, modificationDate: readDate)
            ActiveContext.refresh()
            if finishAfterwards {
                if isModified {
                    // Saved again during the update: offered once this box is gone.
                    deferEvent(finishAfterwards: true, atShutdown: atShutdown)
                } else {
                    finish()
                }
            }
        case .failure(let error as NSError) where error.code == SZError.Code.cancelled.rawValue:
            // Cancelled in the progress window: the edit did not go in.
            if finishAfterwards { keepFileAndTell() }
        case .failure:
            // The runner already showed the alert; add the Windows-specific text (with the path
            // of the kept file when the session ends).
            if finishAfterwards {
                keepFileAndTell()
            } else {
                showError(Lang.format(Lang.text(3010, "Cannot update file '{0}'"), tempFile.itemName))
            }
        }
    }

    /// Asks again once no operation runs and no dialog is up. The session and its file stay.
    private func offerLater(finishAfterwards: Bool) {
        retryFinishes = retryFinishes || finishAfterwards
        guard retryTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self, !self.finished else { timer.invalidate(); return }
            guard !OperationRunner.hasActiveOperation, NSApp.modalWindow == nil, DialogKit.modalDepth == 0,
                  !PanelViewController.operationIsUsingArchive(of: self.folder) else { return }
            timer.invalidate()
            self.retryTimer = nil
            let finishes = self.retryFinishes
            self.retryFinishes = false
            if self.isModified {
                self.offerUpdate(finishAfterwards: finishes)
            } else if finishes {
                self.finish()                       // updated meanwhile (a later save was offered)
            }
        }
        RunLoop.main.add(timer, forMode: .default)
        retryTimer = timer
    }

    /// The update cannot go in and the session must end now: the edited file stays on disk, and
    /// the user is told where (IDS_CANNOT_UPDATE_FILE 3010 + the path).
    ///
    /// The file is moved out of the temp folder into `EditRecovery.directory`, which nothing
    /// sweeps; the launch sweep (`TempOpenJanitor`) would remove a `7zO*` folder an hour later. If
    /// the move fails the file stays where it is and its folder is marked so the sweep skips it.
    private func keepFileAndTell() {
        let (kept, marked) = keepFile()
        var text = Lang.format(Lang.text(3010, "Cannot update file '{0}'"), tempFile.itemName)
            + "\n\n" + (kept ?? tempFile.filePath)
        if kept == nil {
            // Unmarked, the launch sweep may take the folder an hour from now: say so plainly.
            text += "\n\n" + (marked ? MacTerm.keptInTemporaryFolder : MacTerm.keptInTemporaryFolderMoveNow).title
        }
        showError(text)
        finish(removingFile: kept != nil)
    }

    /// Moves the edit to `EditRecovery.directory`; when that fails, marks its temp folder so the
    /// launch sweep keeps it. Returns the new path, nil when the file stayed.
    ///
    /// The temp folder is marked first: if the app is killed while the file is copied, the
    /// original is still there and the sweep leaves it. Once the file is in place the marker is
    /// removed first, so a folder that `finish(removingFile: true)` cannot remove is swept later.
    private func keepFile() -> (path: String?, marked: Bool) {
        let marked = EditRecovery.markKept(directory: tempFile.directoryPath)
        let kept = EditRecovery.keep(tempFile.filePath)
        if kept != nil { EditRecovery.unmarkKept(directory: tempFile.directoryPath) }
        return (kept, marked)
    }

    /// Stops watching and removes the temp folder (the last step of OpenItemInArchive), unless
    /// `removingFile` is false (an edit that could not go back into the archive).
    func finish(removingFile: Bool = true) {
        guard !finished else { return }
        finished = true
        retryTimer?.invalidate()
        retryTimer = nil
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(settle), object: nil)
        watcher?.cancel()
        watcher = nil
        if let observer = applicationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            applicationObserver = nil
        }
        if removingFile { SZTempOpen.removeTemporaryDirectory(atPath: tempFile.directoryPath) }
        TempOpenManager.shared.forget(self)
    }

    /// True when the edited item lives in `archive` (any folder of it).
    func belongs(to archive: SZArchive) -> Bool { folder.archive === archive }

    /// The app is terminating (willTerminate). A session whose box is still up cannot ask
    /// anything more and its held event would never run: a modified file is kept without a
    /// message (moved to `EditRecovery.directory`, or its folder marked) instead of being lost.
    /// `AppDelegate.terminateReply` refuses a quit while such a box is up, so this is the
    /// fallback.
    func finishAtTermination() {
        guard !finished else { return }
        if isAsking, case .ignored = writeBack {
            finish()
        } else if isAsking {
            if isModified {
                let kept = keepFile().path
                NSLog("Zipwerk: the edit of %@ was kept at %@", tempFile.itemName, kept ?? tempFile.filePath)
                finish(removingFile: kept != nil)
            } else {
                finish()
            }
        } else {
            finishAtShutdown()
        }
    }

    /// The panel leaves the nested archive this item belongs to; its copy is written back and
    /// removed. While a box of this session is up the end waits for it, and since the edit can
    /// no longer go in, it is then kept (`archiveClosed`).
    func archiveWillClose() {
        guard !finished else { return }
        if isAsking {
            archiveClosed = true
            deferEvent(finishAfterwards: true, atShutdown: true)
        } else {
            finishAtShutdown()
        }
    }

    /// Called at quit: 7zFM waits for every watcher before the window closes (01 §1.1).
    func finishAtShutdown() {
        if case .ignored = writeBack {
            finish()
        } else {
            sessionEnds(atShutdown: true)           // read-only too: the file is kept (offerUpdate)
        }
    }

    /// "7-Zip", MB_OK | MB_ICONSTOP (PanelItemOpen.cpp:1277).
    private func showError(_ text: String) {
        WinMessageBox.run(text, icon: .error, owner: window)
    }
}

/// Keeps the open sessions alive and closes them at quit.
final class TempOpenManager {

    static let shared = TempOpenManager()

    private var sessions: [TempOpenSession] = []

    private init() {
        // 7zFM waits for every watcher before the window closes (01 §1.1 "Shutdown"). The
        // observer is installed here instead of in AppDelegate so this scope owns the whole
        // mechanism.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                              object: nil, queue: .main) { [weak self] _ in
            self?.finishAll()
        }
    }

    func track(_ session: TempOpenSession) {
        sessions.append(session)
    }

    func forget(_ session: TempOpenSession) {
        sessions.removeAll { $0 === session }
    }

    var openCount: Int { sessions.count }

    /// The panel is leaving `archive` (a nested archive about to be written back into its parent,
    /// `PanelNestedArchives.swift`): a pending edit of an item inside it is offered first, so the
    /// write-back carries it, and its watcher stops -- 7zFM deletes the nested copy at that point
    /// (CFolderLink::DeleteDirAndFile), so a later save could not reach the parent anyway.
    func finishSessions(inside archive: SZArchive) {
        for session in sessions where session.belongs(to: archive) { session.archiveWillClose() }
    }

    /// Called from applicationWillTerminate: ask about every modified temp file, then clean up.
    func finishAll() {
        for session in sessions { session.finishAtTermination() }
        sessions.removeAll()
    }

    /// True while a question or message of an edited item is up (`AppDelegate` holds a quit).
    var isAsking: Bool { sessions.contains { $0.isAsking } }

    /// A held quit shows what it waits for: the box that is up, with the window it belongs to
    /// brought back from the Dock.
    func bringQuestionForward() {
        guard let box = NSApp.windows.last(where: { $0 is WinMessageBoxWindow && $0.isVisible })
                as? WinMessageBoxWindow else { return }
        if let owner = box.sheetParent ?? box.ownerWindow {
            if owner.isMiniaturized { owner.deminiaturize(nil) }
            owner.orderFront(nil)
        }
        box.makeKeyAndOrderFront(nil)
    }
}
