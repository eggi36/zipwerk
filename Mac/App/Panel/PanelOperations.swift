// PanelOperations.swift -- the panel's file operations (PanelOperations.cpp, PanelCopy.cpp,
// PanelMenu.cpp Properties): delete to the Trash or permanently, in-place rename, create folder,
// create file, the comment editor, the Properties dialog, F3 on a folder (CalcItemFullSize) and
// the copy / move execution used by F5 / F6, the clipboard and drag & drop.
//
// Every engine call goes through the shared runner (ai/api/opsinfra.md): the panel queue is
// parked for the duration, so the folder is touched by exactly one thread.
//
// Parity: 01-fm-feature-inventory.md §3.10, §3.11; 01b §4.4, §4.11.

import Cocoa
import SevenZipKit

extension PanelViewController {

    // MARK: - Delete (PanelOperations.cpp:112-262)

    func deleteItems(toTrash: Bool) {
        deleteItems(rowIndices: operatedRowIndices(), toTrash: toTrash, confirm: true)
    }

    /// The same with the rows captured by the caller (a move that already killed the selection).
    func deleteItems(rowIndices: [Int], toTrash: Bool, confirm: Bool) {
        guard !refusesOperationWhileParked() else { return }   // before any dialog (parkPanels)
        cancelRenameEditing()
        guard let snap = snapshot else { return }
        guard snap.supportsOperations else { showUnsupportedOperation(); return }
        guard checkBeforeUpdate() else { return }
        let indices = rowIndices.filter { $0 >= 0 && $0 < rows.count && !rows[$0].isParentRow }
        guard !indices.isEmpty else { return }
        deleteItems(pick(indices), toTrash: toTrash, confirm: confirm)
    }

    /// False when the operation failed, was cancelled or was not started.
    @discardableResult
    func deleteItems(_ items: PickedItems, toTrash: Bool, confirm: Bool) -> Bool {
        guard let snap = snapshot else { return false }
        let targets = items.rows
        // A file-system delete to the Trash is undoable, so 7zFM asks nothing there
        // (SHFileOperation FOF_ALLOWUNDO); everything else is confirmed (01 §3.11).
        if confirm, !(snap.isFileSystem && toTrash), !confirmDelete(targets) { return false }

        var options = OperationRunner.Options(title: Lang.text(6106, "Deleting"))
        options.mainTitle = Lang.text(6107, "Error deleting file or folder")   // IDS_ERROR_DELETING
        options.initialStatus = .deleting
        // A move to the Trash can be undone (TrashUndo.swift).
        let recorder = snap.isFileSystem && toTrash
            ? TrashRecorder(paths: targets.map(\.fullPath).filter { !$0.isEmpty }) : nil
        // One that is gone already (a repeated key, another program) needs no deleting.
        let result = runFolderOperation(options, items: items, skippingMissing: true) { folder, engineIndices, runner in
            if let fs = folder as? SZFileSystemFolder {
                try fs.deleteItems(at: engineIndices, toTrash: toTrash, delegate: runner)
            } else {
                try folder.deleteItems(at: engineIndices, progress: runner)
            }
        }
        if let trashed = recorder?.stop() {
            let paths = Dictionary(targets.map { ($0.name, $0.relativePath) }, uniquingKeysWith: { first, _ in first })
            TrashUndo.register(trashed, undoManager: hostWindow?.undoManager,
                               refresh: { [weak self] names in
                                   self?.refreshAfterOperation(selectNames: names.map { paths[$0] ?? $0 })
                               },
                               report: { [weak self] error in self?.showError(error) })
        }
        refreshAfterOperation(focusRow: items.firstRow)
        if case .success = result { return true }
        return false
    }

    /// The confirmation of 01 §3.11: captions 6100 / 6101 / 6102, texts 6103 / 6104 / 6105.
    private func confirmDelete(_ targets: [PanelRow]) -> Bool {
        let caption: String
        let text: String
        if targets.count == 1 {
            let row = targets[0]
            caption = row.isDirectory ? Lang.text(6101, "Confirm Folder Delete")
                                      : Lang.text(6100, "Confirm File Delete")
            let template = row.isDirectory
                ? Lang.get(6104, "Are you sure you want to delete the folder '{0}' and all its contents?")
                : Lang.get(6103, "Are you sure you want to delete '{0}'?")
            text = Lang.format(template, row.name)
        } else {
            caption = Lang.text(6102, "Confirm Multiple File Delete")
            text = Lang.format(Lang.get(6105, "Are you sure you want to delete these {0} items?"), "\(targets.count)")
        }
        // PanelOperations.cpp:247-248: MB_YESNOCANCEL | MB_ICONQUESTION, only Yes deletes
        // (measured: recheck2-data/win/fm-delete.txt).
        return WinMessageBox.run(text, caption: caption, buttons: .yesNoCancel, icon: .question,
                                 owner: hostWindow) == .yes
    }

    // MARK: - Rename (PanelOperations.cpp:478, in-place label editing)

    func renameFocusedItem() {
        guard !refusesOperationWhileParked() else { return }   // before any dialog (parkPanels)
        guard let snap = snapshot, snap.supportsOperations else { showUnsupportedOperation(); return }
        guard checkBeforeUpdate() else { return }
        let index = focusedIndex
        guard index >= 0, index < rows.count, !rows[index].isParentRow else { return }
        guard listViewMode == 3 else {
            // The icon views edit the label in place too (LVS_EDITLABELS in every mode, feel3).
            iconView.scrollItemToVisible(index)
            guard let item = iconView.collectionView.item(at: IndexPath(item: index, section: 0)) as? PanelCollectionItem else {
                renameWithDialog(index)
                return
            }
            renamingRow = index
            let field = item.beginLabelEdit(name: rows[index].name)
            field.delegate = self
            view.window?.makeFirstResponder(field)
            return
        }
        let identifier = NSUserInterfaceItemIdentifier(String(SZPropID.name.rawValue))
        let column = tableView.column(withIdentifier: identifier)
        guard column >= 0 else { renameWithDialog(index); return }
        tableView.scrollRowToVisible(index)
        guard let cell = tableView.view(atColumn: column, row: index, makeIfNecessary: true) as? NSTableCellView,
              let field = cell.textField else { renameWithDialog(index); return }
        renamingRow = index
        (cell as? PanelCellView)?.editingConstraint?.isActive = true
        field.stringValue = rows[index].name
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = true
        field.backgroundColor = .textBackgroundColor
        field.drawsBackground = true
        field.delegate = self
        view.window?.makeFirstResponder(field)
    }

    /// LVN_ENDLABELEDIT with no text: an operation that changes the folder while a label is being
    /// edited (File > Delete after a slow click, recheck2) cancels the edit instead of letting it
    /// commit later against a row index that no longer names the same item.
    func cancelRenameEditing() {
        guard let index = renamingRow else { return }
        renamingRow = nil                                   // controlTextDidEndEditing now ignores it
        let identifier = NSUserInterfaceItemIdentifier(String(SZPropID.name.rawValue))
        let column = tableView.column(withIdentifier: identifier)
        if column >= 0, index < tableView.numberOfRows,
           let cell = tableView.view(atColumn: column, row: index, makeIfNecessary: false) as? NSTableCellView,
           let field = cell.textField {
            field.abortEditing()
            (cell as? PanelCellView)?.editingConstraint?.isActive = false
            field.isEditable = false
            field.isSelectable = false
            field.isBordered = false
            field.drawsBackground = false
            if index < rows.count { field.stringValue = rows[index].displayName }
        }
        if listViewMode != 3, index < rows.count,
           let item = iconView.collectionView.item(at: IndexPath(item: index, section: 0)) as? PanelCollectionItem {
            item.textField?.abortEditing()
            item.endLabelEdit(displayName: rows[index].displayName)
        }
        if view.window?.firstResponder is NSText {
            view.window?.makeFirstResponder(listViewMode == 3 ? tableView : iconView.collectionView)
        }
    }

    private func renameWithDialog(_ index: Int) {
        let items = pick([index])                            // the list may be loaded again behind the dialog
        guard let name = ComboDialog.run(title: Lang.text(545, "Rename"), label: Lang.text(1004, "Name"),
                                         value: items.rows[0].name, strings: [], parent: view.window,
                                         confirm: Lang.text(545, "Rename")) else { return }
        performRename(items, to: name)
    }

    /// OnEndLabelEdit (PanelListNotify.cpp:549+): empty or unchanged is ignored, a relative path
    /// moves the item into a sub-folder (CorrectFsPath), errors report IDS_ERROR_RENAMING 6009.
    func performRename(index: Int, to newName: String) {
        guard index >= 0, index < rows.count else { return }
        performRename(pick([index]), to: newName)
    }

    private func performRename(_ items: PickedItems, to newName: String) {
        let row = items.rows[0]
        guard let trimmed = PanelRules.newName(typed: newName, old: row.name) else { reload(); return }
        let last = (trimmed as NSString).lastPathComponent
        guard last != ".", last != ".." else {               // IsCorrectFsName
            showError(message: Lang.text(6009, "Error renaming file or folder"))
            reload()                                         // the timer left the list alone meanwhile
            return
        }
        var options = OperationRunner.Options(title: Lang.text(6006, "Renaming"))
        options.mainTitle = Lang.text(6009, "Error renaming file or folder")
        options.initialStatus = .renaming
        let result = runFolderOperation(options, items: items) { folder, engineIndices, runner in
            try folder.renameItem(at: engineIndices[0].intValue, to: trimmed, progress: runner)
        }
        if case .success = result {
            refreshAfterOperation(selectNames: [flatMode ? row.prefix + trimmed : last])
        } else {
            reload()
        }
    }

    // MARK: - Create folder / file (PanelOperations.cpp:363-476)

    func createFolder() {
        guard !refusesOperationWhileParked() else { return }   // before any dialog (parkPanels)
        guard let snap = snapshot, snap.supportsOperations else { showUnsupportedOperation(); return }
        guard checkBeforeUpdate() else { return }
        guard let name = ComboDialog.run(title: Lang.text(6300, "Create Folder"),
                                         label: Lang.text(6302, "Folder name:"),
                                         value: Lang.text(6304, "New Folder"),
                                         strings: [], parent: view.window,
                                         confirm: MacTerm.create.title(windows: Lang.text(401, "OK"))),
              !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        var options = OperationRunner.Options(title: Lang.text(6300, "Create Folder"))
        options.mainTitle = Lang.text(6306, "Cannot create folder")     // IDS_CREATE_FOLDER_ERROR
        let result = runFolderOperation(options) { folder, runner -> Bool in
            try folder.createFolder(named: name, progress: runner)
            return true
        }
        if case .success = result {
            refreshAfterOperation(selectNames: [flatMode ? name : (name as NSString).lastPathComponent])
        }
    }

    func createFile() {
        guard !refusesOperationWhileParked() else { return }   // before any dialog (parkPanels)
        guard let snap = snapshot, snap.supportsOperations else { showUnsupportedOperation(); return }
        guard checkBeforeUpdate() else { return }
        guard let name = ComboDialog.run(title: Lang.text(6301, "Create File"),
                                         label: Lang.text(6303, "File name:"),
                                         value: Lang.text(6305, "New File"),
                                         strings: [], parent: view.window,
                                         confirm: MacTerm.create.title(windows: Lang.text(401, "OK"))),
              !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        var options = OperationRunner.Options(title: Lang.text(6301, "Create File"))
        options.mainTitle = Lang.text(6307, "Cannot create file")       // IDS_CREATE_FILE_ERROR
        let result = runFolderOperation(options) { folder, runner -> Bool in
            try folder.createFile(named: name, progress: runner)
            return true
        }
        if case .success = result {
            refreshAfterOperation(selectNames: [flatMode ? name : (name as NSString).lastPathComponent])
        }
    }

    // MARK: - Comment (PanelOperations.cpp:487+, Ctrl+Z)

    func changeComment() {
        guard !refusesOperationWhileParked() else { return }   // before any dialog (parkPanels)
        guard let snap = snapshot, snap.supportsOperations, !snap.isHashFolder else {
            showUnsupportedOperation()
            return
        }
        guard checkBeforeUpdate() else { return }
        let index = focusedIndex
        guard index >= 0, index < rows.count, !rows[index].isParentRow else { return }
        let current = rows[index].cells[.comment] ?? ""
        // CComboDialog, not the multi-line IDD_COMMENT: Title = "<rel path> : Comment" (IDS_COMMENT
        // 6400), Static = IDS_COMMENT2 6401 "&Comment:" (PanelOperations.cpp ChangeComment;
        // 7zFM 25.01 shows "a.txt : Comment", ai/reports/wincompare.md).
        let row = rows[index]
        let items = pick([index])
        guard let comment = ComboDialog.run(title: row.prefix + row.name + " : " + Lang.text(6400, "Comment"),
                                            label: Lang.text(6401, "&Comment:"), value: current,
                                            parent: view.window) else { return }
        var options = OperationRunner.Options(title: Lang.text(6400, "Comment"))
        options.mainTitle = Lang.text(6008, "The operation is not supported.")
        let result = runFolderOperation(options, items: items) { folder, engineIndices, runner in
            try folder.setComment(comment, forItemAt: engineIndices[0].intValue, progress: runner)
        }
        if case .success = result { refreshAfterOperation() }
    }

    // MARK: - Calculate full size (F3 on a folder / Space, 01 §3.11)

    func calcFocusedItemSize() {
        guard !refusesOperationWhileParked() else { return }   // before any dialog (parkPanels)
        var indices = operatedRowIndices()
        // EditItem on a folder calculates the *focused* item, selected or not (PanelItemOpen.cpp).
        if indices.isEmpty, focusedIndex >= 0, focusedIndex < rows.count, !rows[focusedIndex].isParentRow {
            indices = [focusedIndex]
        }
        guard !indices.isEmpty else { return }
        let items = pick(indices)
        var options = OperationRunner.Options(title: Lang.text(7500, "Checksum"))
        options.initialStatus = .scanning
        options.mainTitle = SevenZipBundle.productName
        let result = runFolderOperation(options, items: items) { folder, engineIndices, runner in
            if let fs = folder as? SZFileSystemFolder {
                for index in engineIndices {
                    try fs.calculateFullSize(at: index.intValue, delegate: runner)
                }
            } else {
                _ = try folder.calcSize(at: engineIndices, progress: runner)
            }
        }
        guard case .success = result else { return }
        refreshAfterOperation(selectNames: items.rows.map(\.relativePath))
    }

    // MARK: - Properties (PanelMenu.cpp:172-423, Alt+Enter / toolbar Info): PanelFinderInfo.swift

    // MARK: - Copy / move (PanelCopy.cpp:182-450)

    /// CopyTo: copy or move the operated items out of this folder into `destination`: a folder, with a
    /// "/" at the end, or without one the new path of a single item (in an archive a folder as well).
    /// `leavingOutMacFiles`: the user extracts to disk (F5, Extract, a drop on a folder), so
    /// "Leave out Mac files when extracting" applies (`MacMetadataFiles`); false when the items
    /// only pass through a temp folder on their way into another archive.
    @discardableResult
    func copyItemsOut(rowIndices: [Int], to destination: String, move: Bool,
                      leavingOutMacFiles: Bool = false) -> Bool {
        copyItemsOut(pick(rowIndices), to: destination, move: move,
                     leavingOutMacFiles: leavingOutMacFiles) != .failed
    }

    enum CopyOutcome {
        /// Refused, failed as a whole, or cancelled.
        case failed
        /// It ran, but not everything the items hold is there as it was: an item could not be read
        /// or written, or two of them had one name.
        case incomplete
        case complete
    }

    /// The same with items picked before (a dialog, or the start of a drag).
    func copyItemsOut(_ items: PickedItems, to destination: String, move: Bool,
                      leavingOutMacFiles: Bool = false) -> CopyOutcome {
        guard let snap = snapshot, snap.supportsOperations else { showUnsupportedOperation(); return .failed }
        if move, !checkBeforeUpdate() { return .failed }
        guard !items.rows.isEmpty else { return .failed }
        // Never for a move: what is left out would be deleted with the source.
        let names = items.rows.map(\.name)
        let considersMacFiles = leavingOutMacFiles && !move && snap.isArchive
        var options = OperationRunner.Options(title: move ? Lang.text(6005, "Moving") : Lang.text(6004, "Copying"))
        options.initialStatus = move ? .moving : .copying
        options.titleFileName = snap.archivePath
        options.password = rememberedPassword
        // Get_ZoneId_Stream_from_ParentFolders (PanelCopy.cpp:156-180): the zone comes from the
        // outermost archive on disk, so an item copied out of a nested archive is quarantined like
        // its top-level parent even when the inner archive's temp file lost the attribute
        // (requests.md, `opsgaps` -> `panel`; 01 section 9 #23).
        let zoneSource: String? = snap.isArchive && !snap.archivePath.isEmpty ? snap.archivePath : nil
        var outcome = CopyOutcome.failed
        let result = runFolderOperation(options, items: items) { folder, engineIndices, runner in
            // CopyTo(..., usePassword, password) then fl.UsePassword / fl.Password = the answer
            // (PanelItemOpen.cpp:1650-1658): a password asked for here stays with this level.
            defer { Self.rememberPassword(of: runner, in: folder) }
            let leaveOut = considersMacFiles
                && MacMetadataFiles.leaveOutWhenExtracting(itemNames: names, folderPath: folder.path)
            if move {
                try folder.moveItems(at: engineIndices, toPath: destination, progress: runner)
            } else {
                // copyItems(at:toPath:progress:) is this with zoneSourcePath nil.
                try folder.copyItems(at: engineIndices, toPath: destination,
                                     zoneMode: SZFolder.registryZoneMode, zoneSourcePath: zoneSource,
                                     excludeMacMetadata: leaveOut, progress: runner)
            }
            // The engine answers S_OK for items it could not read or write; it only reports them.
            outcome = runner.collectedMessages.isEmpty && !runner.overwriteWasAsked ? .complete : .incomplete
        }
        guard case .success = result else { return .failed }
        killSelection()
        refreshAfterOperation()
        return outcome
    }

    /// Archive to archive: extract into a 7zE temp folder, add from there to `destination`'s folder,
    /// remove the temp folder (01 §3.10 step 6). A move then deletes the originals, but only when
    /// every one of them arrived whole; otherwise it stops with nothing deleted. (7zFM refuses the
    /// move: the Agent's CopyTo answers E_NOTIMPL.)
    ///
    /// Within one archive file a move is refused: the adding rewrites the file, and deleting through
    /// this panel's older view of it would write the archive again without what was just added.
    func transferItems(_ items: PickedItems, to destination: PanelViewController, move: Bool) -> Bool {
        // Before anything is added: the originals could not be deleted afterwards.
        if move, !checkBeforeUpdate() { return false }
        if move, let from = snapshot?.archivePath, let to = destination.snapshot?.archivePath,
           MainWindowController.samePath(from, to) {
            showUnsupportedOperation()
            return false
        }
        guard let temp = PanelDragDrop.makeTempDirectory() else { return false }
        defer { try? FileManager.default.removeItem(atPath: temp) }
        let outcome = copyItemsOut(items, to: temp + "/", move: false)
        guard outcome != .failed else { return false }
        let names = PromisedFile.withoutCompanions((try? PromisedFile.names(in: temp)) ?? [],
                                                   items: Set(items.rows.map { $0.name }))
        if move, outcome != .complete || names.count != items.rows.count {
            showUnsupportedOperation()                      // the progress window named the items that failed
            return false
        }
        let paths = names.map { (temp as NSString).appendingPathComponent($0) }
        // A transfer between archives, not compressing: every item goes across.
        let added = destination.addItems(paths: paths, move: false, leavingOutMacFiles: false)
        guard added != .failed else { return false }
        if move {
            guard added == .complete else {
                showUnsupportedOperation()
                return false
            }
            return deleteItems(items, toTrash: false, confirm: false)
        }
        return true
    }

    /// CopyFrom / CopyFromNoAsk: bring outside files into this folder (paste, drop, FS -> archive).
    /// `leavingOutMacFiles`: files from disk go into an archive, so "Leave out Mac files when
    /// compressing" applies (`MacMetadataFiles`); false for items extracted from another archive
    /// on their way here (a move would delete what was left out).
    @discardableResult
    func copyItemsIn(paths: [String], move: Bool, leavingOutMacFiles: Bool = true) -> Bool {
        addItems(paths: paths, move: move, leavingOutMacFiles: leavingOutMacFiles) != .failed
    }

    fileprivate func addItems(paths: [String], move: Bool, leavingOutMacFiles: Bool) -> CopyOutcome {
        guard let snap = snapshot, snap.supportsOperations else { showUnsupportedOperation(); return .failed }
        guard checkBeforeUpdate() else { return .failed }
        guard !paths.isEmpty else { return .failed }
        // The bridge takes names relative to one folder (IFolderOperations::CopyFrom).
        var groups: [String: [String]] = [:]
        for path in paths {
            let folderPath = (path as NSString).deletingLastPathComponent + "/"
            groups[folderPath, default: []].append((path as NSString).lastPathComponent)
        }
        var options = OperationRunner.Options(title: move ? Lang.text(6005, "Moving") : Lang.text(6004, "Copying"))
        options.initialStatus = move ? .moving : .copying
        options.titleFileName = snap.archivePath
        options.password = rememberedPassword
        let leaveOut = leavingOutMacFiles && snap.isArchive && MacMetadataFiles.leaveOutWhenCompressing
        var outcome = CopyOutcome.failed
        let result = runFolderOperation(options) { folder, runner -> Bool in
            // UpdateCallbackSpec->Password = fl.Password (PanelCopy.cpp:405-411); the re-open after
            // the update may ask, and the answer belongs to this level.
            defer { Self.rememberPassword(of: runner, in: folder) }
            for (source, names) in groups {
                try folder.copyItems(named: names, fromFolderPath: source, moveMode: move,
                                     excludeMacMetadata: leaveOut, progress: runner)
            }
            outcome = runner.collectedMessages.isEmpty ? .complete : .incomplete
            return true
        }
        guard case .success = result else { return .failed }
        refreshAfterOperation(selectNames: paths.map { ($0 as NSString).lastPathComponent })
        return outcome
    }

    /// The file-system copy the *target* panel performs for a drop from Finder (CopyFsItems).
    @discardableResult
    func copyFileSystemItems(paths: [String], toDirectory directory: String, move: Bool) -> Bool {
        guard !paths.isEmpty else { return false }
        var options = OperationRunner.Options(title: move ? Lang.text(6005, "Moving") : Lang.text(6004, "Copying"))
        options.initialStatus = move ? .moving : .copying
        options.parentWindow = view.window
        let result = OperationRunner.run(options) { runner -> Bool in
            try SZFileSystemFolder.copy(paths: paths, toDirectory: directory, move: move, delegate: runner)
            return true
        }
        guard case .success = result else { return false }
        refreshAfterOperation(selectNames: paths.map { ($0 as NSString).lastPathComponent })
        return true
    }

    /// fl.UsePassword / fl.Password = what the operation used (PanelItemOpen.cpp:1653-1658).
    /// Called on the operation's worker while the panel queue is parked.
    ///
    /// Not a password an item could not be read with, or one the user cancelled after: what is added to the archive later is
    /// encrypted with the remembered one, and nobody could open that with a mistyped password.
    static func rememberPassword(of runner: OperationRunner, in folder: SZFolder) {
        guard runner.passwordWasAsked, !runner.passwordIsDoubtful, let password = runner.password,
              let level = folder.archive else { return }
        level.password = password
    }

    // MARK: - Refresh after an operation

    /// RefreshListCtrl_SaveFocused: reload and restore focus by name, or by position when the
    /// items are gone (focus goes to the item after the deleted range, 01 §3.11).
    func refreshAfterOperation(selectNames: [String] = [], focusRow: Int? = nil) {
        let names = selectNames
        let fallbackRow = focusRow
        runOnQueue { [self] in
            guard let folder = self.folder else { return }
            let failure = self.loadInPlace(folder)
            let snap = self.makeSnapshot(folder)
            DispatchQueue.main.async {
                self.apply(self.listing(snap, after: failure), selectNames: names, focusName: names.first)
                if names.isEmpty, let row = fallbackRow {
                    // After Delete 7zFM focuses the item now at the deleted one's place
                    // without selecting it: "0 / 15 object(s) selected" (recheck §4).
                    self.setFocus(min(max(0, row), max(0, self.rows.count - 1)), extendingSelection: true)
                    self.refreshSelectionAppearance()
                }
                if let failure { self.showError(failure) }
            }
        }
    }
}
