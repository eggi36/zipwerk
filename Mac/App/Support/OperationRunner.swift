// OperationRunner.swift -- runs one blocking bridge call with the 7zFM progress machinery
// around it: CProgressThreadVirt + CProgressDialog + CProgressSync
// (ProgressDialog2.cpp:1412-1475, 01b-fm-dialogs-settings.md 4.17,
// 01-fm-feature-inventory.md 8.7) in Swift.
//
// It is the single entry point every long operation in the app uses:
//
//     let result = OperationRunner.run(.init(title: Lang.text(3300, "Extracting"))) { runner in
//         try folder.extractItems(at: indexes, toPath: dest, pathMode: .fullPaths,
//                                 overwriteMode: .ask, testMode: false, progress: runner)
//     }
//
// * `work` runs on a dedicated thread and gets the runner as its `SZProgressDelegate`.
// * The runner owns the Progress dialog, marshals the callbacks to the main thread
//   (a 200 ms timer reading the lock-protected ProgressSync, exactly like 7zFM), and
//   answers askOverwrite / askPassword / requestMemoryUse by running the matching dialog
//   modally while the worker blocks.
// * Cancel auto-pauses, asks Yes/No/Cancel (IDS_PROGRESS_ASK_CANCEL 448) and only then
//   stops the worker, which sees E_ABORT; Pause parks the worker inside checkBreak;
//   Background changes the *process* QoS (macOS equivalent of IDLE_PRIORITY_CLASS).
// * Messages collected during the run keep the dialog open at the end, and can be shown
//   again with `MessagesDialog.show(messages:)`.
//
// `run` must be called on the main thread; it returns once the dialog has closed.

import AppKit
import SevenZipKit

final class OperationRunner: NSObject, SZProgressDelegate, ProgressDialogDelegate {

    // MARK: options

    struct Options {
        /// The operation name in the window title ("Extracting", "Compressing", ...).
        var title: String
        /// CProgressDialog::MainTitle, used for message boxes.
        var mainTitle: String = SevenZipBundle.productName
        /// First status-line value, before the engine reports its own.
        var initialStatus: SZProgressStatus = .none
        /// ShowCompressionInfo: show the Compressed size / Compression ratio rows.
        var showCompressionInfo = false
        /// The window the dialogs are centred over.
        var parentWindow: NSWindow?
        /// WaitMode (kCreateDelay = 500 ms): operations that finish that fast without
        /// messages show no dialog at all.
        var waitMode = true
        /// FinalMessage.OkMessage: shown after a clean run (e.g. the Test summary).
        var okMessage: String?
        /// The archive shown in the title and in the password dialog.
        var titleFileName: String = ""
        /// Ask for a password to *encrypt* with (ICryptoGetTextPassword2, compress side).
        var asksPasswordForEncryption = false
        /// Show the "Encrypt file names" checkbox in that password dialog.
        var showsEncryptFileNames = false
        /// Pre-seeded password (7zFM remembers it per archive chain, CFolderLink).
        var password: String?
        /// An operation the user started (extract, compress, test, copy, delete ...), as opposed
        /// to an archive being opened or written back on the way: only these end a pending Quit
        /// (`userStartCount`, AppDelegate).
        var isStartedByUser = true

        init(title: String) { self.title = title }
    }

    // MARK: state

    private let options: Options
    private let sync = ProgressSync()
    private var dialog: ProgressDialog?
    private var timer: Timer?
    private var isBackground = false
    private let finishedSemaphore = DispatchSemaphore(value: 0)
    private var finishHandled = false
    private var isModal = false
    /// The window-modal loop and the file-manager window it blocks, while one runs.
    private var windowModal: (session: WindowModalSession, owner: NSWindow)?
    /// The window this operation blocks, from the start of its loop until `execute` returns --
    /// which can be after the loop was stopped (see `endWindowModal`).
    private var blockedOwner: NSWindow?

    /// Password the user typed, kept so the caller can remember it (CFolderLink::Password).
    private(set) var password: String?
    /// YES when the engine asked for a password during the run (PasswordWasAsked).
    private(set) var passwordWasAsked = false
    /// An encrypted item could not be read, or the user stopped the operation before that could show
    /// (many formats notice at the end of an item): the password typed may be wrong. Written by the
    /// worker, read by it (`PanelViewController.rememberPassword`).
    private(set) var passwordIsDoubtful = false
    /// The engine asked whether to replace an existing file (written by the worker).
    private(set) var overwriteWasAsked = false
    /// "Encrypt file names" as answered in the compress-side password dialog.
    private(set) var encryptFileNames = false
    /// The memory dialog's answer to repeat for the rest of the run.
    private var rememberedMemoryAnswer: SZMemoryUseAnswer?
    /// Every message the operation collected, in order (CProgressSync::Messages).
    var collectedMessages: [String] { sync.snapshot(background: isBackground).messages }
    /// True once the user confirmed Cancel (_cancelWasPressed).
    private(set) var cancelWasPressed = false

    private init(options: Options) {
        self.options = options
        self.password = options.password
        super.init()
    }

    // MARK: public entry point

    /// Runs `work` with the progress UI. Main thread only; returns when the dialog closed.
    /// `completion` (optional) is called with the same result just before returning.
    @discardableResult
    static func run<T>(_ options: Options,
                       work: @escaping (OperationRunner) throws -> T,
                       completion: ((Result<T, Error>) -> Void)? = nil) -> Result<T, Error> {
        precondition(Thread.isMainThread, "OperationRunner.run must be called on the main thread")
        if options.isStartedByUser { userStartCount += 1 }
        let runner = OperationRunner(options: options)
        // The window the operation was started in: another window can have become the active one
        // while it ran (only its own window is blocked), and the caller's follow-up
        // (`ActiveContext.refresh()` and the like) is about the window that started it. Read
        // through the pins: a run started by a follow-up belongs to that same window.
        let origin = ActiveContext.effective
        let result = runner.execute(work: work)
        ActiveContext.pin(origin)
        unpinAfterFollowUp(origin, depth: DialogKit.modalDepth, modalWindow: NSApp.modalWindow)
        completion?(result)
        return result
    }

    /// Undoes the pin once the caller's follow-up is over: on the first turn of the run loop the
    /// caller returned to. A turn of a loop nested in the follow-up -- a message box, a dialog, a
    /// second operation it runs -- is not that turn, so the pin stays until that is closed and
    /// the follow-up has finished.
    ///
    /// "Nested" is judged by state, not by which window is modal: one of this file's loops deeper
    /// than at the pin (`DialogKit.modalDepth`), or -- for a modal session of AppKit's own, a
    /// save panel say -- a modal window while there was none at the pin, or another one on top
    /// of the pin's modal window while that one is still on screen. The poll also ends when the
    /// pinned window is gone. No time limit: a dialog the follow-up shows ("There are no errors")
    /// may stay up as long as the user likes, and the follow-up's refresh after it still belongs
    /// to the pinned window. Only the first turn can find nothing nested, so a dialog the user
    /// opens later is never mistaken for the follow-up's.
    private static func unpinAfterFollowUp(_ origin: OperationContextProviding?, depth: Int,
                                           modalWindow: NSWindow?) {
        weak let modalAtPin = modalWindow
        let hadModalAtPin = modalWindow != nil
        weak let pinned = origin                    // a closed window is not kept alive for this
        func isNested() -> Bool {
            if DialogKit.modalDepth > depth { return true }
            guard let modal = NSApp.modalWindow, modal.isVisible else { return false }
            if !hadModalAtPin { return true }
            guard let outer = modalAtPin, outer.isVisible else { return false }
            return modal !== outer
        }
        func attempt() {
            if pinned != nil, isNested() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { attempt() }
            } else {
                ActiveContext.unpin(pinned)
            }
        }
        DispatchQueue.main.async { attempt() }
    }

    private func execute<T>(work: @escaping (OperationRunner) throws -> T) -> Result<T, Error> {
        Self.liveRunners.append(self)                 // test support: see `cancelActiveOperations`
        defer { Self.liveRunners.removeAll { $0 === self } }
        sync.setStatus(options.initialStatus)
        if !options.titleFileName.isEmpty {
            sync.setTitleFileName(options.titleFileName)
        }
        sync.restartClock()

        var outcome: Result<T, Error>?
        // CProgressThreadVirt::Process (:1432-1470): the worker catches everything and the
        // result becomes FinalMessage.
        let thread = Thread { [weak self] in
            guard let self else { return }
            do {
                outcome = .success(try work(self))
            } catch {
                outcome = .failure(error)
            }
            self.sync.setFinished()
            self.finishedSemaphore.signal()
            // The 200 ms tick picks this up; the post only shortens the latency when the
            // main thread happens to be in a mode that delivers it.
            DispatchQueue.main.async { [weak self] in self?.workerDidFinish() }
        }
        thread.name = "\(SevenZipBundle.productName) operation"
        thread.stackSize = 8 << 20          // the engine recurses (nested archives)
        thread.qualityOfService = .userInitiated
        thread.start()

        // WaitMode: wait kCreateDelay for a fast operation before showing anything.
        if options.waitMode,
           finishedSemaphore.wait(timeout: .now() + ProgressSync.createDelay) == .success,
           sync.messageCount == 0 {
            finishHandled = true
            restoreForegroundPriority()
            return finish(outcome: outcome, showedDialog: false)
        }

        let progressDialog = ProgressDialog(title: options.title, mainTitle: options.mainTitle,
                                            showCompressionInfo: options.showCompressionInfo)
        progressDialog.delegate = self
        progressDialog.mainWindow = options.parentWindow.flatMap { $0.windowController is MainWindowController ? $0 : nil }
            ?? NSApp.windows.first { $0.isMainWindow && $0.windowController is MainWindowController }
        dialog = progressDialog
        (progressDialog.window as? DialogWindow)?.worksWhenModalIf = { [weak self] in
            self?.worksWhenOtherWindowIsModal ?? false
        }
        ProgressDockTile.shared.begin(self)          // the taskbar button's progress (01b §4.17)
        update()
        progressDialog.window.makeKeyAndOrderFront(nil)

        // .common covers the modal-panel and event-tracking modes, so the 200 ms tick keeps
        // running while a nested question dialog is up. The tick is also what notices that
        // the worker finished (CheckNeedClose, ProgressDialog2.cpp:1296): a main-queue block
        // is not delivered reliably inside NSApp.runModal, a timer is.
        let ticker = Timer(timeInterval: ProgressSync.timerInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.update()
            if self.sync.isFinished && !self.finishHandled {
                self.workerDidFinish()
            }
            if self.pendingAppModalStop && self.isModal {
                self.stopModal()
            }
        }
        RunLoop.main.add(ticker, forMode: .common)
        timer = ticker

        if sync.isFinished && !finishHandled {
            workerDidFinish()               // finished during the create delay, with messages
        }
        if !finishHandled || sync.messageCount != 0 {
            isModal = true
            if let owner = Self.blockableOwner(of: progressDialog) {
                // 7zFM: the progress dialog disables only its own window (01b §4.17); the other
                // file-manager windows stay usable.
                let session = WindowModalSession()
                windowModal = (session, owner)
                blockedOwner = owner
                Self.blockedWindows.append(owner)
                DialogKit.runModal(for: progressDialog.window, session: session,
                                   isBlocked: Self.isBlocked, onBlockedClick: Self.bringProgressForward)
                endWindowModal()
                // Only now, with the loop really returned: see `endWindowModal`.
                if let index = Self.blockedWindows.firstIndex(where: { $0 === owner }) {
                    Self.blockedWindows.remove(at: index)
                }
                blockedOwner = nil
            } else {
                DialogKit.runModal(for: progressDialog.window)
            }
            isModal = false
        }

        ticker.invalidate()
        timer = nil
        ProgressDockTile.shared.end(self)            // finished, failed or cancelled: TBPF_NOPROGRESS
        progressDialog.window.orderOut(nil)
        // `cancelActiveOperations` ends the modal session before the worker has seen E_ABORT.
        // CProgressDialog never returns before its thread has (WaitCreating + the close message),
        // so let the worker reach its next CheckBreak; spinning the run loop (not blocking) keeps
        // a worker that is waiting on the main thread for a question dialog alive. Without this
        // the outcome is still nil here and a cancelled run reported "did not produce a result".
        while !sync.isFinished {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        dialog?.restoreMainWindowTitle()
        dialog = nil
        restoreForegroundPriority()
        return finish(outcome: outcome, showedDialog: true)
    }

    /// OnExternalCloseMessage (:991-1035) + CProgressThreadVirt result handling.
    private func finish<T>(outcome: Result<T, Error>?, showedDialog: Bool) -> Result<T, Error> {
        let messages = collectedMessages
        let result: Result<T, Error> = outcome ?? .failure(NSError(
            domain: SZErrorDomain, code: SZError.Code.unknown.rawValue,
            userInfo: [NSLocalizedDescriptionKey: MacTerm.noResult.title]))

        switch result {
        case .failure(let error as NSError) where error.code == SZError.Code.cancelled.rawValue:
            break                                   // E_ABORT is silent (8.7)
        case .failure(let error):
            // FinalMessage.ErrorMessage, shown with MB_ICONERROR (:1009-1016).
            guard let text = Self.failureMessage(for: error) else { break }
            if showedDialog && messages.contains(text) { break }    // read in the progress dialog already
            WinMessageBox.run(text, caption: options.mainTitle, icon: .error, owner: options.parentWindow)
        case .success:
            // FinalMessage.OkMessage is only shown when nothing went wrong (:1023-1034).
            if let okMessage = options.okMessage, messages.isEmpty {
                WinMessageBox.run(okMessage, caption: options.mainTitle, owner: options.parentWindow)   // MB_OK
            } else if !messages.isEmpty && !showedDialog {
                // Messages without a progress dialog (a fast operation): show them the way
                // 7zFM does after a drag-and-drop copy (PanelDrag.cpp:1788).
                MessagesDialog.show(messages: messages, parent: options.parentWindow)
            }
        }
        return result
    }

    /// The text CProgressThreadVirt::Process (ProgressDialog2.cpp:1432-1475) puts in
    /// FinalMessage.ErrorMessage for a failed operation, or nil for E_ABORT (silent, 01 §8.7).
    ///
    /// * `HResultToMessage` (:1477-1483): E_OUTOFMEMORY is IDS_MEM_ERROR 3000, not the errno
    ///   text; `SevenZipFailureLadder.classify` already recognises every spelling of it the
    ///   bridge produces (the code, the HRESULT, ENOMEM).
    /// * the catch arms: `catch (int v)` is "Error #v" (the bridge says "Internal Error #v") and
    ///   `catch (...)` is "Error" (the bridge says "Unknown error" or nothing).
    /// * anything else is the engine's own text, which for per-item and open failures is already
    ///   the lang-file string (3721-3729, 3005/3006/3017, IDS_EXTRACT_MSG_WRONG_PSW_CLAIM 3729).
    static func failureMessage(for error: Error) -> String? {
        let memoryText = Lang.text(3000, SevenZipFailureLadder.englishMemoryErrorMessage)   // IDS_MEM_ERROR
        let failure = SevenZipFailureLadder.classify(error, memoryMessage: memoryText)
        switch failure.exitCode {
        case .userBreak:
            return nil
        case .memoryError:
            return memoryText
        default:
            break
        }
        let text = (error as NSError).localizedDescription
        let internalPrefix = "Internal Error #"
        if text.hasPrefix(internalPrefix) {
            let digits = text.dropFirst(internalPrefix.count)
            if !digits.isEmpty, digits.allSatisfy(\.isNumber) { return "Error #" + digits }
        }
        if text.isEmpty || text == "Unknown error" { return "Error" }
        return text
    }

    private func update() {
        guard let dialog else { return }
        let snapshot = sync.snapshot(background: isBackground)
        dialog.update(snapshot)
        if !finishHandled {
            ProgressDockTile.shared.update(self, .init(completed: snapshot.completedBytes,
                                                      total: snapshot.totalBytes,
                                                      paused: snapshot.paused,
                                                      hasErrors: !snapshot.messages.isEmpty))
        }
    }

    /// kCloseMessage (:1305): the worker is done.
    private func workerDidFinish() {
        guard !finishHandled else { return }
        finishHandled = true
        update()
        // OnExternalCloseMessage (:995): the taskbar bar goes even when the dialog stays open
        // to show its messages.
        ProgressDockTile.shared.end(self)
        let hasMessages = sync.messageCount != 0
        guard let dialog else { return }
        dialog.operationDidFinish(hasMessages: hasMessages)
        if !hasMessages && isModal {
            stopModal()                     // the dialog closes itself
        }
    }

    /// Ends the progress dialog's modal session: the window-modal loop, or `NSApp.runModal`.
    ///
    /// `NSApp.stopModal()` ends the innermost session, whichever window it belongs to; when that
    /// is not this progress window (a message box on top of it, say), the stop waits for the 200 ms
    /// tick that finds this window's session innermost again, instead of ending someone else's.
    private func stopModal() {
        if windowModal != nil {
            endWindowModal()
        } else if let window = dialog?.window, NSApp.modalWindow !== window {
            pendingAppModalStop = true
        } else {
            pendingAppModalStop = false
            NSApp.stopModal()
        }
    }

    /// Set while an app-modal stop waits for this progress window's session to be innermost.
    private var pendingAppModalStop = false

    /// Stops the window-modal loop and takes the finished progress window off the screen.
    ///
    /// The window stays blocked until the loop has really returned (`execute`). An operation
    /// started in another window while this one ran nests inside this loop, so when this one ends
    /// first its caller -- and whatever it holds: the panel queue of an archive open or a nested
    /// write-back, the follow-up refresh -- resumes only after that one has ended. Giving the
    /// window back earlier let the user start a second operation in it that parked behind the
    /// first one's queue for good, or close it into a `queue.sync` on that queue (a deadlock). A
    /// click on the window meanwhile brings forward the operation it is waiting for
    /// (`bringProgressForward`).
    private func endWindowModal() {
        guard let (session, _) = windowModal else { return }
        windowModal = nil
        session.stop()
        dialog?.window.orderOut(nil)
        dialog?.restoreMainWindowTitle()
    }

    // MARK: blocking one window (window-modal progress)

    /// How many questions of this operation's worker are on screen (`onMain`). Main thread only.
    private var questionDepth = 0

    /// The progress window of a window-modal operation stays usable while a dialog opened in
    /// another window runs its own `NSApp.runModal` (`DialogWindow.worksWhenModal`): that dialog
    /// has nothing to do with this operation, which must not be frozen behind it. Not while the
    /// modal window is one of this operation's own questions or the progress window's own message
    /// box (Cancel's "Are you sure"): the progress window waits behind those, as in 7zFM.
    private var worksWhenOtherWindowIsModal: Bool {
        guard windowModal != nil, questionDepth == 0, let progress = dialog?.window else { return false }
        // Nor while another operation runs app-modal (7zG mode, a run inside a dialog) and its
        // progress window or one of its boxes is the modal window: that session must end first,
        // and a box opened from this window on top of it (Cancel's "Are you sure") would be in
        // the way of that. A window-modal operation's own boxes do not count: its loop ends by
        // its flag, not by `NSApp.stopModal()`, so this window stays usable behind them.
        let progressWindows = Self.liveRunners
            .filter { $0 !== self && $0.windowModal == nil && $0.isModal }
            .compactMap { $0.dialog?.window }
        var candidate = NSApp.modalWindow
        var seen = 0
        while let window = candidate, seen < 16 {
            if window === progress || progressWindows.contains(where: { $0 === window }) { return false }
            candidate = DialogWindow.ownerWindow(of: window)
            seen += 1
        }
        return true
    }

    /// How many operations the user started so far (`Options.isStartedByUser`; a pending Quit
    /// ends when another one starts, AppDelegate). Main thread only.
    private(set) static var userStartCount = 0

    /// The file-manager windows a running operation blocks.
    private static var blockedWindows: [NSWindow] = []

    /// True while an operation started in `window` runs: its menus and toolbar are disabled and
    /// it does not close.
    static func isBlocked(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return blockedWindows.contains { $0 === window }
    }

    /// True while any window is blocked by an operation.
    static var blocksAnyWindow: Bool { !blockedWindows.isEmpty }

    /// Brings forward the newest progress window on screen (a window that is busy because another
    /// window's operation parked one of its panels).
    static func bringAnyProgressForward() {
        liveRunners.last { $0.dialog?.window.isVisible == true }?.dialog?.window.makeKeyAndOrderFront(nil)
    }

    /// Brings forward the progress window of the operation that blocks `window`; when that one is
    /// done and only waits for an operation started after it (nested in its loop, see
    /// `endWindowModal`), the progress window of that one.
    static func bringProgressForward(of window: NSWindow) {
        guard liveRunners.contains(where: { $0.blockedOwner === window }) else { return }
        let showing = liveRunners.filter { $0.dialog?.window.isVisible == true }
        let progress = showing.last(where: { $0.blockedOwner === window }) ?? showing.last
        progress?.dialog?.window.makeKeyAndOrderFront(nil)
    }

    /// The window the progress dialog blocks instead of the whole app: the file-manager window
    /// it belongs to. nil -- `NSApp.runModal` as before -- in 7zG mode, without such a window,
    /// and inside another modal session, whose own blocking a custom loop would undo.
    private static func blockableOwner(of dialog: ProgressDialog) -> NSWindow? {
        guard !GMode.isActive, NSApp.modalWindow == nil, let owner = dialog.mainWindow,
              owner.windowController is MainWindowController else { return nil }
        return owner
    }

    // MARK: cancelling from outside the dialog (test support, ai/api/resetcmd.md)

    /// Every runner whose `execute` has not returned yet. Appended and removed on the main thread
    /// only -- `run` is main-thread-only by contract, so no lock is needed.
    private static var liveRunners: [OperationRunner] = []

    /// True while any operation is still running. `zipwerk://test/reset` waits for this to go
    /// false before it rebuilds the panels, so a cancelled operation can never still be holding a
    /// panel's `SZFolder` on a worker thread while the panel replaces it.
    static var hasActiveOperation: Bool { !liveRunners.isEmpty }

    /// Cancels every running operation the way the Cancel button does, minus the confirmation:
    /// the worker sees `E_ABORT` at its next `progressCheckBreak` and the operation fails with
    /// `SZError.Code.cancelled`, which is silent. Nothing about the real cancel path changes.
    static func cancelActiveOperations() {
        for runner in liveRunners { runner.cancelFromOutside() }
    }

    private func cancelFromOutside() {
        cancelWasPressed = true
        sync.setPaused(false)               // a worker parked in checkBreak has to be let go first
        sync.setStopped(true)               // -> E_ABORT, exactly as progressDialogDidConfirmCancel
        if isModal { stopModal() }
        dialog?.restoreMainWindowTitle()
        dialog?.window.orderOut(nil)
    }

    // MARK: process priority (OnPriorityButton :1150)

    /// IDLE_PRIORITY_CLASS <-> NORMAL_PRIORITY_CLASS for the whole process. On macOS the
    /// equivalent is the Darwin background priority band, which also throttles I/O.
    private func setBackgroundPriority(_ background: Bool) {
        isBackground = background
        setpriority(PRIO_DARWIN_PROCESS, 0, background ? PRIO_DARWIN_BG : 0)
    }

    private func restoreForegroundPriority() {
        if isBackground { setBackgroundPriority(false) }
    }

    // MARK: ProgressDialogDelegate

    func progressDialog(_ dialog: ProgressDialog, didSetPaused paused: Bool) {
        sync.setPaused(paused)
    }

    func progressDialog(_ dialog: ProgressDialog, didSetBackground background: Bool) {
        setBackgroundPriority(background)
    }

    func progressDialogDidConfirmCancel(_ dialog: ProgressDialog) {
        cancelWasPressed = true
        sync.setStopped(true)               // Sync.Set_Stopped(true) -> workers get E_ABORT
    }

    func progressDialogDidRequestClose(_ dialog: ProgressDialog) {
        if isModal { stopModal() }
    }

    // MARK: SZProgressDelegate (worker thread)

    func progressSetTotal(_ total: UInt64) { sync.setTotal(total) }
    func progressSetCompleted(_ completed: UInt64) { sync.setCompleted(completed) }

    func progressSetRatioInfo(inSize: UInt64, outSize: UInt64) {
        sync.setRatio(inSize: inSize, outSize: outSize)
    }

    func progressSetCurrentFile(_ path: String, isDirectory: Bool) {
        sync.setFilePath(path, isDir: isDirectory)
    }

    func progressSetNumFilesProcessed(_ numFiles: UInt64) { sync.setCurrentFiles(numFiles) }
    func progressShowMessage(_ message: String) { sync.addMessage(message) }

    func progressSetTotalFiles(_ totalFiles: UInt64) { sync.setTotalFiles(totalFiles) }

    func progressSetStatus(_ status: SZProgressStatus) { sync.setStatus(status) }

    func progressSetTitleFileName(_ name: String) { sync.setTitleFileName(name) }

    func progressSetOperationResult(_ result: SZOperationResult, path: String, isEncrypted: Bool) {
        // The message text was already produced by the callback adapter
        // (SetExtractErrorMessage).
        if result != .OK, isEncrypted || result == .wrongPassword { passwordIsDoubtful = true }
    }

    func progressScanFolders(_ numFolders: UInt64, files: UInt64, totalSize: UInt64,
                             path: String, isDirectory: Bool) {
        sync.setStatus(.scanning)
        sync.setTotalFiles(files)
        sync.setFilePath(path, isDir: isDirectory)
    }

    func progressCheckBreak() -> Bool {
        let stop = sync.checkStop()
        if stop { passwordIsDoubtful = true }
        return stop
    }

    // MARK: questions (worker thread blocks while the dialog runs on the main thread)

    func progressAskOverwriteExisting(_ existName: String, existTime: Date?, existSize: NSNumber?,
                                      newName: String, newTime: Date?, newSize: NSNumber?,
                                      suggestedName: AutoreleasingUnsafeMutablePointer<NSString?>?) -> SZOverwriteAnswer {
        overwriteWasAsked = true
        let answer = onMain { () -> OverwriteDialog.Result in
            OverwriteDialog.run(
                oldFile: .init(path: existName, size: existSize?.uint64Value, time: existTime,
                               isFileSystemFile: true),
                newFile: .init(path: newName, size: newSize?.uint64Value, time: newTime,
                               isFileSystemFile: false),
                showExtraButtons: true,
                parent: self.dialog?.window ?? self.options.parentWindow)
        }
        if let name = answer.suggestedName, answer.answer == .autoRename {
            suggestedName?.pointee = name as NSString
        }
        _ = sync.checkStop()                 // Sync.CheckStop after the dialog (8.4)
        return answer.answer
    }

    func progressAskPassword(forPath path: String) -> String? {
        passwordWasAsked = true
        if let password { return password }          // asked once per run (PasswordIsDefined)
        let entered = onMain { () -> String? in
            PasswordDialog.askPassword(forPath: path.isEmpty ? self.options.titleFileName : path,
                                       parent: self.dialog?.window ?? self.options.parentWindow)
        }
        password = entered
        _ = sync.checkStop()
        return entered
    }

    func progressAskPassword(forEncryptionCancelled cancelled: UnsafeMutablePointer<ObjCBool>) -> String? {
        passwordWasAsked = true
        if let password { return password }
        // CUpdateCallbackGUI2::CryptoGetTextPassword2: the plain CPasswordDialog (dlgfeel).
        let options = PasswordDialog.Options()
        let result = onMain { () -> PasswordDialog.Result? in
            PasswordDialog.run(options, parent: self.dialog?.window ?? self.options.parentWindow)
        }
        guard let result else {
            cancelled.pointee = ObjCBool(true)
            return nil
        }
        password = result.password.isEmpty ? nil : result.password
        encryptFileNames = result.encryptFileNames
        _ = sync.checkStop()
        return password
    }

    func progressRequestMemoryUse(forPath path: String?, requiredSize: UInt64,
                                  allowedSize: UnsafeMutablePointer<UInt64>,
                                  testMode: Bool, allowSkipArchive: Bool) -> SZMemoryUseAnswer {
        // "Repeat selected action for current operation" (_remember / _skipArc, ExtractCallback.cpp:1073)
        if let rememberedMemoryAnswer { return rememberedMemoryAnswer }
        let gb: (UInt64) -> UInt32 = { UInt32(min(UInt64(UInt32.max), ($0 + (1 << 30) - 1) >> 30)) }
        var memOptions = MemoryUseDialog.Options()
        memOptions.requiredGB = gb(requiredSize)
        memOptions.limitGB = gb(allowedSize.pointee)
        memOptions.ramGB = UInt32(ProcessInfo.processInfo.physicalMemory >> 30)
        memOptions.testMode = testMode
        memOptions.filePath = path ?? ""
        memOptions.archivePath = options.titleFileName
        memOptions.showRemember = allowSkipArchive
        let result = onMain { () -> MemoryUseDialog.Result? in
            MemoryUseDialog.run(memOptions, parent: self.dialog?.window ?? self.options.parentWindow)
        }
        _ = sync.checkStop()
        guard let result else { return .stop }
        allowedSize.pointee = UInt64(result.limitGB) << 30
        if result.remember { rememberedMemoryAnswer = result.answer }
        return result.answer
    }

    // MARK: temp-archive move (IFolderArchiveUpdateCallback_MoveArc)

    func progressMoveArchive(from sourcePath: String, toPath destinationPath: String, size: UInt64) {
        sync.setStatus(.moving)
        sync.setFilePath(destinationPath, isDir: false)
        sync.setTotal(size)
    }

    func progressMoveArchiveCompleted(_ current: UInt64, total: UInt64) {
        sync.setTotal(total)
        sync.setCompleted(current)
    }

    func progressMoveArchiveFinished() {
        sync.setStatus(.none)
    }

    /// Before_ArcReopen: clear the break state so the archive can be re-opened.
    func progressClearCancelState() {
        sync.clearStopStatus()
    }

    // MARK: helpers

    /// Runs `body` on the main thread and blocks the worker until it answers. Safe from the
    /// main thread too (a question raised before the dialog exists).
    ///
    /// Not `DispatchQueue.main.sync`: when the runner was started from inside a main-queue block
    /// (a `DispatchQueue.main.async` caller, a `main.sync` from another queue), the main queue is
    /// busy with that block for the whole modal session, and the nested run loop never delivers
    /// a second main-queue block -- the worker's question then waited for ever (requests.md,
    /// navgaps -> every scope). A run-loop block in the common modes is delivered by the modal
    /// session, the event-tracking loop and the post-cancel spin alike.
    private func onMain<T>(_ body: @escaping () -> T) -> T {
        let question = { () -> T in
            self.questionDepth += 1                 // the progress window waits behind it
            defer { self.questionDepth -= 1 }
            return body()
        }
        if Thread.isMainThread { return question() }
        var value: T?
        let done = DispatchSemaphore(value: 0)
        let mainLoop = CFRunLoopGetMain()
        CFRunLoopPerformBlock(mainLoop, CFRunLoopMode.commonModes.rawValue) {
            value = question()
            done.signal()
        }
        CFRunLoopWakeUp(mainLoop)
        done.wait()
        return value!
    }
}
