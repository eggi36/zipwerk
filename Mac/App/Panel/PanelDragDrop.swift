// PanelDragDrop.swift -- drag & drop (PanelDrag.cpp) and the clipboard (PanelMenu.cpp:427-489).
//
// The Windows mechanism is two-phase: the source offers an HDROP of names that will exist and the
// files are extracted only when the target asks for them. macOS has the same shape:
// `NSFilePromiseProvider` for items inside an archive (extraction runs on the drop, into the
// receiver's directory or a 7zE temp folder) and plain file URLs for file-system items.
//
// Parity: 01-fm-feature-inventory.md §3.15, §3.16, §9 #12, #13; 03 §4.1, §4.2.

import Cocoa
import UniformTypeIdentifiers
import SevenZipKit

/// The answer of the Control-drag menu (NDragMenu's g_Pairs).
enum PanelDropChoice {
    case copy, move, addToArchive, cancel

    var tag: Int {
        switch self {
        case .copy: return 1
        case .move: return 2
        case .addToArchive: return 3
        case .cancel: return 4
        }
    }

    init(tag: Int) {
        switch tag {
        case 1: self = .copy
        case 2: self = .move
        case 3: self = .addToArchive
        default: self = .cancel
        }
    }
}

enum PanelDragDrop {

    /// Private type that identifies a drag started in one of our own panels
    /// ("7-Zip::SetTransfer" equivalent). `PanelItemPromise` writes it: an item inside an archive has
    /// no file URL, so without it AppKit offers the drag to no panel.
    ///
    /// Named after the **running** bundle identifier, not a literal: the general pasteboard is
    /// system-wide, so two copies of the app built with different identifiers would otherwise
    /// treat each other's copy and cut as their own (`ai/test-support-contract.md`, "Running
    /// several instances at once"). For the shipped identifier the strings are unchanged.
    static let internalType =
        NSPasteboard.PasteboardType("\(SevenZipBundle.runningAppIdentifier).panel-items")
    /// Marks a clipboard set by Cut (Windows 7zFM has no Cut; macOS expects one, 01 §9 #13).
    static let cutMarkerType =
        NSPasteboard.PasteboardType("\(SevenZipBundle.runningAppIdentifier).cut")

    static var acceptedTypes: [NSPasteboard.PasteboardType] { [.fileURL, internalType] }

    /// The drag in flight, so a drop into another panel knows who the source is.
    final class Session {
        weak var panel: PanelViewController?
        /// The rows dragged, as they were when the drag began: the list may be loaded again before the drop.
        let items: PickedItems
        let isArchiveSource: Bool
        let tempDirectory: String?
        /// One of our own panels got the drop. It uses `items`, never the file promises.
        var wasDroppedOnPanel = false
        init(panel: PanelViewController, items: PickedItems, isArchiveSource: Bool, tempDirectory: String?) {
            self.panel = panel
            self.items = items
            self.isArchiveSource = isArchiveSource
            self.tempDirectory = tempDirectory
        }
    }

    static var current: Session?

    /// The session a drop now belongs to. Not `current` once it was dropped: its operation may still
    /// run, in a modal loop inside the drop, while files from Finder are dropped on another window.
    static var inFlight: Session? { current?.wasDroppedOnPanel == true ? nil : current }

    /// Whether a panel can take this drag: one of our own panels started it, or it brings files. An
    /// item from an archive in another running copy of the app has `internalType` but neither.
    static func canTake(_ info: NSDraggingInfo) -> Bool {
        inFlight != nil || info.draggingPasteboard.availableType(from: [.fileURL]) != nil
    }

    static func pasteboardHasFileURLs() -> Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self],
                                          options: [.urlReadingFileURLsOnly: true])
    }

    /// <Temp>/7zE<8 hex>/ -- the drag & drop / copy temp folder (kTempDirPrefix "7zE").
    static func makeTempDirectory(prefix: String = "7zE") -> String? {
        let name = prefix + String(format: "%08X", UInt32.random(in: 0...UInt32.max))
        // Per-instance temp root, so two instances cannot see each other's 7zE folders
        // (ai/api/resetcmd.md section 3).
        let path = (TestSupport.temporaryDirectory as NSString).appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            return path
        } catch {
            return nil
        }
    }
}

/// The promise of an archive item: Finder and other apps see the file promise, our own panels
/// `PanelDragDrop.internalType`, the type they are registered for. They do not take promises in
/// general: one of another app (a Mail attachment) is nothing `performDrop` could use.
final class PanelItemPromise: NSFilePromiseProvider {

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + [PanelDragDrop.internalType]
    }

    override func writingOptions(forType type: NSPasteboard.PasteboardType,
                                 pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        type == PanelDragDrop.internalType ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
    }

    /// The type says it all: the items are in `PanelDragDrop.current`.
    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == PanelDragDrop.internalType ? "" : super.pasteboardPropertyList(forType: type)
    }
}

// MARK: - Drag source and drop target

extension PanelViewController {

    /// LVN_BEGINDRAG -> OnDrag: FS items go as file URLs, archive items as file promises whose
    /// extraction is deferred to the drop (01 §3.15).
    @objc func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        dragPasteboardWriter(forRow: row)
    }

    @objc func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                         willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        dragSessionWillBegin(session, rowIndexes: rowIndexes)
    }

    @objc func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                         endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragSessionEnded(session, operation: operation)
    }

    /// CDropTarget::DragOver + GetEffect (PanelDrag.cpp:1927, :2066): a folder row under the
    /// cursor is the target sub-folder, otherwise the panel's folder; ".." and the source panel's
    /// own folder are refused. Option = copy, Command = move, otherwise move on the same volume.
    @objc func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                         proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation)
    -> NSDragOperation {
        let (targetRow, effect) = validateListDrop(info: info, proposedRow: dropOperation == .above ? -1 : row)
        tableView.setDropRow(targetRow, dropOperation: .on)
        return effect
    }

    @objc func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                         dropOperation: NSTableView.DropOperation) -> Bool {
        acceptListDrop(info: info, proposedRow: dropOperation == .above ? -1 : row)
    }

    // MARK: The list-widget-independent half (Details table and the icon / list modes alike)

    /// The pasteboard item for one dragged row, nil for ".." or a folder without IFolderOperations.
    func dragPasteboardWriter(forRow row: Int) -> NSPasteboardWriting? {
        guard let snap = snapshot, snap.supportsOperations, row >= 0, row < rows.count else { return nil }
        let item = rows[row]
        guard !item.isParentRow else { return nil }
        if !item.fullPath.isEmpty {
            return NSURL(fileURLWithPath: item.fullPath)
        }
        // Every row stays in the drag (a drop on another archive panel takes every item across).
        // "Leave out Mac files when extracting" applies only when a promise is written, i.e. on
        // a drop in Finder, and only inside the promised item: a promised file is always
        // written, so a `__MACOSX` row dragged next to other items arrives whole.
        let type: UTType = item.isDirectory
            ? .folder
            : (UTType(filenameExtension: item.pathExtension) ?? .data)
        let provider = PanelItemPromise(fileType: type.identifier, delegate: self)
        if let promise = promisedItem(row: row) {
            provider.userInfo = promise
            promisedItems.add(promise)
        }
        return provider
    }

    func dragSessionWillBegin(_ session: NSDraggingSession, rowIndexes: IndexSet) {
        let indices = rowIndexes.filter { $0 < rows.count && !rows[$0].isParentRow }
        let started = PanelDragDrop.Session(panel: self, items: pick(Array(indices)),
                                            isArchiveSource: snapshot?.isArchive ?? false,
                                            tempDirectory: nil)
        dragSessions[session.draggingSequenceNumber] = started
        promisedItems.dragBegan(session.draggingSequenceNumber)
        PanelDragDrop.current = started
        session.draggingFormation = .list
    }

    func dragSessionEnded(_ session: NSDraggingSession, operation: NSDragOperation) {
        let ended = dragSessions.removeValue(forKey: session.draggingSequenceNumber)
        assert(ended != nil, "a drag ended under another number than it began with")
        promisedItems.dragEnded(session.draggingSequenceNumber,
                                mayBeAskedFor: !operation.isEmpty && ended?.wasDroppedOnPanel != true)
        if PanelDragDrop.current === ended { PanelDragDrop.current = nil }
        if operation == .move { refreshAfterOperation() }
    }

    /// The row a drop would go into (-1 = the panel's folder) and the effect. `proposedRow` is the
    /// row under the cursor, or -1 when the cursor is between rows / over the background.
    func validateListDrop(info: NSDraggingInfo, proposedRow: Int) -> (row: Int, effect: NSDragOperation) {
        // A window a running operation blocks takes no drop: it would start a second operation in
        // it (OperationRunner.isBlocked; the window-modal loop filters events, not drags).
        guard !OperationRunner.isBlocked(view.window), !isOperating else { return (-1, []) }
        guard let snap = snapshot, snap.supportsOperations, !snap.chainIsReadOnly else { return (-1, []) }
        guard PanelDragDrop.canTake(info) else { return (-1, []) }
        let targetRow = dropTargetRow(proposedRow)
        let session = PanelDragDrop.inFlight
        if targetRow < 0, let session, session.panel === self { return (-1, []) }
        return (targetRow, dropEffect(info: info, session: session, targetPath: dropTargetPath(row: targetRow)))
    }

    /// CDropTarget::Drop for a drop on the list.
    func acceptListDrop(info: NSDraggingInfo, proposedRow: Int) -> Bool {
        let session = PanelDragDrop.inFlight
        session?.wasDroppedOnPanel = true
        guard !OperationRunner.isBlocked(view.window) else { return false }   // see validateListDrop
        let targetRow = dropTargetRow(proposedRow)
        let target = dropTargetPath(row: targetRow)
        let effect = dropEffect(info: info, session: session, targetPath: target)
        let move = effect.contains(.move) && !(snapshot?.isArchive ?? false)
        return performDrop(info: info, session: session, targetRow: targetRow, targetPath: target, move: move)
    }

    private func dropTargetRow(_ row: Int) -> Int {
        PanelRules.dropTarget(row: row, rows: rows, isArchive: snapshot?.isArchive ?? false)
    }

    /// Destination of a drop: the folder of the highlighted row, else this panel's folder.
    private func dropTargetPath(row: Int) -> String {
        guard let snap = snapshot else { return "" }
        if row >= 0, row < rows.count, rows[row].isDirectory, !rows[row].isParentRow {
            let item = rows[row]
            return item.fullPath.isEmpty ? snap.fullPath + item.name + "/" : item.fullPath + "/"
        }
        return snap.fullPath
    }

    private func dropEffect(info: NSDraggingInfo, session: PanelDragDrop.Session?,
                            targetPath: String) -> NSDragOperation {
        guard let snap = snapshot else { return [] }
        let mods = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if snap.isArchive { return .copy }                      // forced copy into an archive
        if mods.contains(.option) { return .copy }
        if !canMoveDrop(of: session) { return .copy }
        if mods.contains(.command) { return .move }
        // default: move inside one volume, copy across volumes (IsItSameDrive)
        if let source = session?.panel {
            if source === self { return .move }
            if let a = source.snapshot, a.isFileSystem, snap.isFileSystem,
               volumeIdentifier(of: a.fullPath) == volumeIdentifier(of: targetPath) {
                return .move
            }
            return .copy
        }
        let sources = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if let first = sources.first, snap.isFileSystem,
           volumeIdentifier(of: first.path) == volumeIdentifier(of: targetPath) {
            return .move
        }
        return .copy
    }

    private func canMoveDrop(of session: PanelDragDrop.Session?) -> Bool {
        guard let from = session?.panel?.snapshot, let to = snapshot else { return true }
        return PanelRules.canMoveDrop(fromArchive: from.isArchive, sourceIsReadOnly: from.chainIsReadOnly,
                                      toArchive: to.isArchive,
                                      sameArchive: MainWindowController.samePath(from.archivePath, to.archivePath))
    }

    private func volumeIdentifier(of path: String) -> String {
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.volumeIdentifierKey]),
           let identifier = values.volumeIdentifier as? NSObject {
            return identifier.description
        }
        return "?"
    }

    /// NDragMenu (PanelDrag.cpp:340-385): the right-button drag menu. macOS drags have no right
    /// button, so it is offered on a Control-drag (01 §9 #12). It has only what the dragged items
    /// allow: those of an archive are no files to be added to a new one.
    private func askDragMenu(isArchiveTarget: Bool, canMove: Bool, areFiles: Bool) -> PanelDropChoice {
        let menu = NSMenu()
        func add(_ title: String, _ choice: PanelDropChoice) {
            let item = NSMenuItem(title: title, action: #selector(dragMenuChoice(_:)), keyEquivalent: "")
            item.target = self
            item.tag = choice.tag
            menu.addItem(item)
        }
        add(Lang.text(6000, "Copy"), .copy)                              // k_Copy_Base
        if canMove { add(Lang.text(6001, "Move"), .move) }
        if isArchiveTarget { add(Lang.text(6002, "Copy to"), .copy) }    // k_Copy_ToArc
        if areFiles { add(Lang.text(2324, "Add to archive..."), .addToArchive) }    // IDS_CONTEXT_COMPRESS
        menu.addItem(.separator())
        add(Lang.text(402, "Cancel"), .cancel)                           // k_Cancel
        dragMenuTag = PanelDropChoice.cancel.tag
        let location = view.window?.mouseLocationOutsideOfEventStream ?? .zero
        menu.popUp(positioning: nil, at: view.convert(location, from: nil), in: view)
        return PanelDropChoice(tag: dragMenuTag)
    }

    @objc private func dragMenuChoice(_ sender: Any?) {
        dragMenuTag = (sender as? NSMenuItem)?.tag ?? -1
    }

    /// CDropTarget::Drop (PanelDrag.cpp:2400+).
    private func performDrop(info: NSDraggingInfo, session: PanelDragDrop.Session?, targetRow: Int,
                             targetPath: String, move: Bool) -> Bool {
        guard let snap = snapshot else { return false }
        var move = move
        if NSEvent.modifierFlags.contains(.control) {
            switch askDragMenu(isArchiveTarget: snap.isArchive, canMove: canMoveDrop(of: session),
                               areFiles: info.draggingPasteboard.availableType(from: [.fileURL]) != nil) {
            case .copy: move = false
            case .move: move = true
            case .addToArchive:
                return compressDroppedFiles(info: info)
            case .cancel: return false
            }
        }
        // A drop from one of our panels: the source does the work, because only it can extract
        // from its archive and show the progress (SendToSource_TargetPath_enable).
        if let session, let source = session.panel, source !== self || targetRow >= 0 {
            if snap.isArchive {
                // into an archive: confirm, then CopyFrom on this panel
                guard confirmCopyToArchive(move: move) else { return false }
                let paths = session.items.rows.compactMap { $0.fullPath.isEmpty ? nil : $0.fullPath }
                if paths.isEmpty {
                    // archive -> archive (PROGRESS §4.7): the source extracts into a 7zE temp
                    // folder and this panel adds what landed there, as F5 does
                    // (CApp::OnCopy's two-archive case, 01 §3.10).
                    return source.transferItems(session.items, to: self, move: move)
                }
                return copyItemsIn(paths: paths, move: move)
            }
            let ok = source.copyItemsOut(session.items, to: targetPath, move: move,
                                         leavingOutMacFiles: true) != .failed
            if ok { refreshAfterOperation() }
            return ok
        }
        // A drop from Finder (or any other app): plain file URLs.
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                      options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let paths = urls.map { $0.path }
        guard !paths.isEmpty else { return false }
        if snap.isArchive {
            guard confirmCopyToArchive(move: move) else { return false }
            return copyItemsIn(paths: paths, move: move)
        }
        return copyFileSystemItems(paths: paths, toDirectory: targetPath, move: move)
    }

    /// PanelDrag.cpp:2611-2625: caption IDS_CONFIRM_FILE_COPY 6010, the text "Copy to:" (6002) or
    /// "Move to:" (6003), the folder, IDS_WANT_TO_COPY_FILES 6011 + " ?", MB_YESNOCANCEL |
    /// MB_ICONQUESTION; only Yes copies.
    private func confirmCopyToArchive(move: Bool) -> Bool {
        var prefix = currentPath
        if !prefix.isEmpty, !prefix.hasSuffix("/") { prefix += "/" }
        let text = (move ? Lang.text(6003, "Move to:") : Lang.text(6002, "Copy to:")) + "\n" + prefix + "\n"
            + Lang.text(6011, "Are you sure you want to copy files to archive") + " ?"
        return WinMessageBox.run(text, caption: Lang.text(6010, "Confirm File Copy"), buttons: .yesNoCancel,
                                 icon: .question, owner: hostWindow) == .yes
    }
}

// MARK: - File promises (lazy extraction on drop, 01 §3.15 / §4.7)

extension PanelViewController: NSFilePromiseProviderDelegate {

    /// The name Finder shows while the drag is in flight. `ArchiveDragOut.promisedNames`
    /// (extract api §5) is the same string read straight off the folder; the row's cached name
    /// is used instead because it was captured on the panel queue and the folder must not be
    /// touched from the main thread (panel api §1).
    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider,
                             fileNameForType fileType: String) -> String {
        (filePromiseProvider.userInfo as? PromisedItem)?.row.name ?? "item"
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping (Error?) -> Void) {
        guard let item = filePromiseProvider.userInfo as? PromisedItem else {
            completionHandler(SZErrors.error(with: .invalidArgument, message: "no item"))
            return
        }
        // This runs on `promiseQueue`, off the main thread. Wait for the panel queue's park *here*
        // (never on the main thread, which the extraction itself needs) so exactly one thread
        // touches the folder while ArchiveDragOut runs -- the ownership rule of
        // runFolderOperation / opsinfra api §1. A registered park (`isOperating`): another
        // operation on the archive is refused meanwhile, or waits.
        var ok = false
        if Thread.isMainThread {
            ok = extractForPromise(item, to: url)            // cannot park
        } else {
            let parking = parkForPromise()
            // Not `DispatchQueue.main.sync`: the extraction runs a modal session (the Progress
            // dialog, maybe a password question from its worker), and a main-queue block is not
            // re-entered by the nested run loop, so a worker question would wait for ever
            // (requests.md, navgaps -> every scope).
            MainRunLoop.performAndWait {
                ok = self.extractForPromise(item, to: url)
                parking.release()
            }
        }
        item.close()                                         // kept, or it failed: not asked for again
        completionHandler(ok ? nil : SZErrors.error(with: .engine, message: "extraction failed"))
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        PanelViewController.promiseQueue
    }

    static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "io.github.eggi36.zipwerk.filePromise"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    /// `ArchiveDragOut.extract` (extract api §5) is the one lazy-extraction path for a drag-out:
    /// `kCurPaths` relative to the folder being dragged from (what `CAgentFolder::CopyTo` does
    /// for a drag, so a dragged directory keeps its subtree), the shared Progress dialog in
    /// WaitMode and the error reporting included. Main thread, with the panel queue parked by the
    /// caller above.
    /// `rememberedPassword` is what the panel was given when it opened this archive chain
    /// (CFolderLink, PanelNavigation.passwordForArchive); passing it means a drag out of an
    /// archive that is already unlocked does not raise a second prompt (ai/requests.md,
    /// `cleanup` -> `extract`).
    /// "Leave out Mac files when extracting" applies inside the promised item (MacMetadataFiles).
    ///
    /// The item goes through a folder of its own to `url`, which the receiver chose: a name that is
    /// taken there is never overwritten (`PromisedFile`).
    func extractForPromise(_ item: PromisedItem, to url: URL) -> Bool {
        // Not after an update of the archive: which item was dragged is then only known by its name.
        guard let folder = item.folder,
              folder.fullPath == item.folderPath, folder.archive?.updateCount ?? 0 == item.updateCount,
              let index = PanelItemLookup.engineIndices(of: [item.row], in: folder,
                                                        updateCount: item.updateCount).first else {
            showError(message: String(cString: strerror(ENOENT)))
            return false
        }
        var staging: URL?
        defer { if let staging { try? FileManager.default.removeItem(at: staging) } }
        do {
            let directory = try PromisedFile.stagingDirectory(for: url)
            staging = directory
            guard ArchiveDragOut.extract(indices: [index], from: folder, to: directory.path + "/",
                                         archiveDisplayPath: item.folderPath,
                                         parentWindow: view.window,
                                         overwriteMode: .overwrite,
                                         password: folder.archive?.password,
                                         leavesOutMacFiles: true) != nil else { return false }
            try PromisedFile.deliver(from: directory.path, prefix: item.row.prefix, to: url)
            return true
        } catch {
            showError(error)
            return false
        }
    }

    func promisedItem(row: Int) -> PromisedItem? {
        guard let snapshot, let folder = currentFolderForContext() else { return nil }
        return PromisedItem(folder: folder, row: rows[row], folderPath: snapshot.fullPath,
                            updateCount: snapshot.archiveUpdateCount, queue: queue)
    }
}

// MARK: - "Add to archive..." from a drop (CompressDropFiles, PanelDrag.cpp:2817-2981)

extension PanelViewController {

    /// The dropped names -- not the panel's selection -- are handed to the `compress` scope's
    /// "Add to archive..." with the dialog (`CompressFiles(destPath, CreateArchiveName(names), "",
    /// names, email = false, showDialog = true)`).
    func compressDroppedFiles(info: NSDraggingInfo) -> Bool {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                      options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard let context = dropCompressContext(paths: urls.map { $0.path }) else { return false }
        CompressCommands.addToArchive(context: context, email: false)
        return true
    }

    /// The `OperationContext` of a background drop: the dropped paths as the operated items and the
    /// archive's folder as `folderPath`. That folder is the dropped files' own folder, except that
    /// names living in a 7zE / 7zO temp folder must not be archived into temp, so the destination
    /// becomes this panel's folder (AreThereNamesFromTemp, PanelDrag.cpp:2794) -- or the home
    /// folder when the panel does not show a file-system folder.
    func dropCompressContext(paths: [String]) -> OperationContext? {
        guard !paths.isEmpty, let folder = currentFolderForContext() else { return nil }
        let temp = TestSupport.temporaryDirectory
        var destination: String
        if paths.contains(where: { $0.hasPrefix(temp) }) {
            destination = (snapshot?.isFileSystem ?? false) ? (snapshot?.fullPath ?? "") : NSHomeDirectory()
        } else {
            destination = (paths[0] as NSString).deletingLastPathComponent
        }
        if !destination.hasSuffix("/") { destination += "/" }
        return OperationContext(folder: folder,
                                displayPath: destination,
                                isArchive: false,
                                isFileSystem: true,
                                indices: [],
                                names: paths.map { ($0 as NSString).lastPathComponent },
                                paths: paths,
                                folderPath: destination,
                                otherPanelPath: nil,
                                window: hostWindow)
    }
}

// MARK: - Clipboard (EditCopy / EditCut / EditPaste, 01 §3.16)

extension PanelViewController {

    /// EditCopy: the selected item *names* as text lines, plus file URLs for file-system items so
    /// Finder can paste them (01 §3.16, §9 #13).
    @objc func copy(_ sender: Any?) {
        let items = operatedRowIndices().map { rows[$0] }
        guard !items.isEmpty else { return }
        putOnClipboard(paths: items.map { $0.fullPath }.filter { !$0.isEmpty }, names: items.map { $0.name })
    }

    private func putOnClipboard(paths: [String], names: [String]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !paths.isEmpty { pasteboard.writeObjects(paths.map { NSURL(fileURLWithPath: $0) }) }
        pasteboard.setString(names.joined(separator: "\n"), forType: .string)
    }

    private func markClipboardAsCut() {
        NSPasteboard.general.setString("1", forType: PanelDragDrop.cutMarkerType)
    }

    /// EditCut is a no-op on Windows; here it marks the clipboard so Paste moves.
    @objc func cut(_ sender: Any?) {
        copy(sender)
        markClipboardAsCut()
    }

    /// EditPaste = CopyFromNoAsk of the pasteboard's file URLs (01 §3.16 macOS variant).
    @objc func paste(_ sender: Any?) {
        guard let snap = snapshot, snap.supportsOperations, checkBeforeUpdate() else { return }
        let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                    options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let paths = urls.map { $0.path }
        guard !paths.isEmpty else { return }
        let move = NSPasteboard.general.string(forType: PanelDragDrop.cutMarkerType) == "1"
        let clipboard = NSPasteboard.general.changeCount
        let sources = CutItems(paths: paths)
        if snap.isArchive {
            guard confirmCopyToArchive(move: move) else { return }
            copyItemsIn(paths: paths, move: move)
        } else {
            copyFileSystemItems(paths: paths, toDirectory: snap.fullPath, move: move)
        }
        // Cancelled, failed, skipped ("No" to a replace question) or missing: those items stay on
        // the clipboard for another try. So does what was copied elsewhere during a long move.
        guard move, NSPasteboard.general.changeCount == clipboard else { return }
        let remaining = sources.remaining
        if remaining.isEmpty {
            NSPasteboard.general.clearContents()
        } else if remaining.count < paths.count {
            putOnClipboard(paths: remaining, names: remaining.map { ($0 as NSString).lastPathComponent })
            markClipboardAsCut()
        }
    }
}
