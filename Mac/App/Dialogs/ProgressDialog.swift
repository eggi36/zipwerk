// ProgressDialog.swift -- the operation progress window: CProgressDialog / IDD_PROGRESS 97
// (ProgressDialog2.cpp/.rc + ProgressDialog2a.rc), built in code.
// Every control keeps its Windows ID in a comment and its text from the lang file by ID.
// Parity: 01b-fm-dialogs-settings.md 4.17, 01-fm-feature-inventory.md 8.7.
//
// The dialog is passive: OperationRunner drives it from a 200 ms timer (kTimerElapse) with
// a ProgressSnapshot and answers the button callbacks. All methods are main-thread only.

import AppKit
import SevenZipKit

protocol ProgressDialogDelegate: AnyObject {
    /// IDB_PAUSE 446 / IDS_CONTINUE 411 -- Sync.Set_Paused(paused)
    func progressDialog(_ dialog: ProgressDialog, didSetPaused paused: Bool)
    /// IDB_PROGRESS_BACKGROUND 444 / IDS_PROGRESS_FOREGROUND 445 -- process priority
    func progressDialog(_ dialog: ProgressDialog, didSetBackground background: Bool)
    /// IDCANCEL after the user confirmed IDS_PROGRESS_ASK_CANCEL -- Sync.Set_Stopped(true)
    func progressDialogDidConfirmCancel(_ dialog: ProgressDialog)
    /// IDCANCEL turned into IDS_CLOSE 408 once the worker finished (MessagesDisplayed).
    func progressDialogDidRequestClose(_ dialog: ProgressDialog)
}

final class ProgressDialog: NSObject, NSWindowDelegate {

    // MARK: window

    let window: NSWindow
    weak var delegate: ProgressDialogDelegate?

    /// "7-Zip" -- CProgressDialog::MainTitle, used for the message boxes.
    let mainTitle: String
    /// The operation name in the title ("Extracting", "Compressing", ...).
    private let operationTitle: String
    /// ShowCompressionInfo: the Compressed size / Compression ratio rows (:408).
    private let showCompressionInfo: Bool

    private(set) var isPaused = false
    private(set) var isBackground = false
    /// _waitCloseByCancelButton: the worker finished and messages are on screen.
    private(set) var isFinished = false

    // MARK: controls (Windows IDs in comments)

    private let elapsedValue = DialogKit.label("", alignment: .right)        // IDT_PROGRESS_ELAPSED_VAL 120
    private let remainingValue = DialogKit.label("", alignment: .right)      // IDT_PROGRESS_REMAINING_VAL 121
    private let filesValue = DialogKit.label("", alignment: .right)          // IDT_PROGRESS_FILES_VAL 111
    private let filesTotalValue = DialogKit.label("", alignment: .right)     // IDT_PROGRESS_FILES_TOTAL 112
    private let errorsLabel = DialogKit.label(Lang.text(3906, "Errors:"))   // IDT_PROGRESS_ERRORS 3906
    private let errorsValue = DialogKit.label("", alignment: .right)         // IDT_PROGRESS_ERRORS_VAL 126
    private let totalValue = DialogKit.label("", alignment: .right)          // IDT_PROGRESS_TOTAL_VAL 122
    private let speedValue = DialogKit.label("", alignment: .right)          // IDT_PROGRESS_SPEED_VAL 123
    private let processedValue = DialogKit.label("", alignment: .right)      // IDT_PROGRESS_PROCESSED_VAL 124
    // kLangIDs_Colon (ProgressDialog2.cpp:66-70): IDT_PROGRESS_PACKED and IDT_PROGRESS_FILES take
    // the property name from the lang file plus ":" (LangSetDlgItems_Colon) -- 7zFM 25.01 shows
    // "Files:" (ai/reports/wincompare.md).
    private let packedLabel = DialogKit.label(Lang.dialogTextColon(97, 1008, "Compressed size:"))  // IDT_PROGRESS_PACKED 1008
    private let packedValue = DialogKit.label("", alignment: .right)         // IDT_PROGRESS_PACKED_VAL 110
    private let ratioLabel = DialogKit.label(Lang.text(3905, "Compression ratio:")) // IDT_PROGRESS_RATIO 3905
    private let ratioValue = DialogKit.label("", alignment: .right)          // IDT_PROGRESS_RATIO_VAL 125
    private let statusLabel = DialogKit.label("")       // IDT_PROGRESS_STATUS 103
    private let fileNameLabel = DialogKit.label("")     // IDT_PROGRESS_FILE_NAME 102 (two lines)
    private let progressBar = WinProgressBar()          // IDC_PROGRESS1 100 (msctls_progress32)
    private let messageList = MessageListView(showsHeader: false)  // IDL_PROGRESS_MESSAGES 101
    private let backgroundButton: NSButton              // IDB_PROGRESS_BACKGROUND 444
    private let pauseButton: NSButton                   // IDB_PAUSE 446
    private let cancelButton: NSButton                  // IDCANCEL -> IDS_CLOSE 408

    private var errorsRow: [NSView] = []
    /// The Errors row in both halves of the details (EnableErrorsControls :332).
    private var errorsGridRows: [NSGridRow] = []
    private var detailsView: NSView?
    private var stackView: NSStackView?
    /// details.width == stack.width, active only while the details are shown: a hidden view keeps
    /// its own constraints, and hidden details must not hold the compact window wide.
    private var detailsWidth: NSLayoutConstraint?
    /// The two halves of the details, measured for the width floor (fitHeight).
    private var detailsHalves: [NSGridView] = []
    /// The least gap between the halves: the details stack's spacing on either side of its spacer.
    private static let halvesGap: CGFloat = 24
    /// DialogKit.install's minimumWidth for this window.
    private static let minimumWidth: CGFloat = 460
    /// "12.3 MB / 45 MB · Remaining time: 00:00:23" under the bar (macOS addition; the values are
    /// IDT_PROGRESS_PROCESSED_VAL 124, IDT_PROGRESS_TOTAL_VAL 122 and IDT_PROGRESS_REMAINING_VAL 121).
    private let summaryLabel = NSTextField(labelWithString: "")
    /// Shows the Windows values (macOS addition).
    private let disclosure = NSButton(title: "", target: nil, action: nil)
    private var lastPercent: Int = -1
    private var lastElapsedSecond = -1
    private var didShowStats = false
    /// CProgressDialog::MainWindow / AddToTitle (ProgressDialog2.cpp:294-301): while the operation
    /// runs, the main window's title is the progress prefix + the operation title + MainTitle
    /// ("29% Checksum calculating... 7-Zip"); the old title comes back when the dialog ends.
    weak var mainWindow: NSWindow? {
        didSet { savedMainTitle = mainWindow?.title; updateTitle(percent: lastPercent >= 0 ? lastPercent : nil, fileName: lastTitleFileName) }
    }
    private var savedMainTitle: String?
    private var lastTitleFileName = ""

    /// kTitleFileNameSizeLimit (ProgressDialog2.cpp:31)
    private static let titleFileNameSizeLimit = 80
    /// _numReduceSymbols for the file-name field (:324)
    private static let fileNameSizeLimit = 96

    init(title: String, mainTitle: String = SevenZipBundle.productName, showCompressionInfo: Bool) {
        self.operationTitle = title
        self.mainTitle = mainTitle
        self.showCompressionInfo = showCompressionInfo
        // MY_MODAL_RESIZE_DIALOG_STYLE, caption "Progress" -- BIG_DIALOG_SIZE(360, 192)
        window = DialogKit.window(title: title.isEmpty ? mainTitle : title, resizable: true)
        backgroundButton = DialogKit.button(Lang.text(444, "Background"), target: nil, action: #selector(NSObject.doesNotRecognizeSelector(_:)))
        pauseButton = DialogKit.button(Lang.text(446, "Pause"), target: nil, action: #selector(NSObject.doesNotRecognizeSelector(_:)))
        cancelButton = DialogKit.button(Lang.text(402, "Cancel"), target: nil, action: #selector(NSObject.doesNotRecognizeSelector(_:)), key: "\u{1b}")
        super.init()
        build()
    }

    // MARK: layout

    private func build() {
        backgroundButton.target = self
        backgroundButton.action = #selector(togglePriority(_:))
        pauseButton.target = self
        pauseButton.action = #selector(togglePause(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked(_:))

        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.doubleValue = 0

        // Errors label/value appear only once a message arrives (EnableErrorsControls :332)
        errorsRow = [errorsLabel, errorsValue]
        setErrorsControlsVisible(false)
        messageList.isHidden = true

        // IDD_PROGRESS 97 (ProgressDialog2a.rc) laid out the Mac way (the user's choice after the
        // MacPacker comparison): what is being done, the bar, "done / total · remaining" and
        // Pause / Cancel; the ten Windows label / value pairs and Background sit under "Details".
        // Every control of the .rc is still there, with its ID and its lang text (01b §4.17).
        let pairs: [(NSTextField?, NSTextField)] = [
            (DialogKit.label(Lang.text(3900, "Elapsed time:")), elapsedValue),        // IDT_PROGRESS_ELAPSED 3900
            (DialogKit.label(Lang.text(3902, "Total size:")), totalValue),            // IDT_PROGRESS_TOTAL 3902
            (DialogKit.label(Lang.text(3901, "Remaining time:")), remainingValue),    // IDT_PROGRESS_REMAINING 3901
            (DialogKit.label(Lang.dialogText(97, 3903, "Speed:")), speedValue),       // IDT_PROGRESS_SPEED 3903
            (DialogKit.label(Lang.dialogTextColon(97, 1032, "Files:")), filesValue),  // IDT_PROGRESS_FILES 1032
            (DialogKit.label(Lang.text(3904, "Processed:")), processedValue),         // IDT_PROGRESS_PROCESSED 3904
            (packedLabel, packedValue),                                                // IDT_PROGRESS_PACKED 1008
            (ratioLabel, ratioValue),                                                  // IDT_PROGRESS_RATIO 3905
            (errorsLabel, errorsValue),                                                // IDT_PROGRESS_ERRORS 3906
            (nil, NSTextField(labelWithString: "")),
        ]
        // "12 / 34" in one cell: IDT_PROGRESS_FILES_VAL 111 + IDT_PROGRESS_FILES_TOTAL 112
        let filesCell = NSStackView(views: [filesValue, filesTotalValue])
        filesCell.spacing = 0
        filesValue.alignment = .right
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        // Two halves, the left pairs and the right pairs of the .rc, each a label / value grid. The
        // left half sits at the leading edge and the right half at the trailing edge, so its values
        // end where the bar and Cancel end, at any window width (no empty strip on the right).
        var halves: [[[NSView]]] = [[], []]
        for (i, (label, value)) in pairs.enumerated() {
            let labelView = label ?? NSTextField(labelWithString: "")
            labelView.font = small
            labelView.textColor = .secondaryLabelColor
            value.font = digits
            halves[i % 2].append([labelView, value === filesValue ? filesCell : value])
        }
        filesTotalValue.font = digits
        let grids = halves.map { cells -> NSGridView in
            let grid = NSGridView(views: cells)
            grid.rowSpacing = 4
            grid.columnSpacing = 8
            grid.column(at: 1).xPlacement = .trailing
            grid.setContentHuggingPriority(.required, for: .horizontal)
            return grid
        }
        // the Errors row (index 4) appears only once a message arrives (EnableErrorsControls :332)
        errorsGridRows = grids.map { $0.row(at: 4) }
        for row in errorsGridRows { row.isHidden = true }
        if !showCompressionInfo {
            packedLabel.isHidden = true
            packedValue.isHidden = true
            ratioLabel.isHidden = true
            ratioValue.isHidden = true
            for grid in grids { grid.row(at: 3).isHidden = true }
        }
        let gridSpacer = NSView()
        gridSpacer.setContentHuggingPriority(.init(1), for: .horizontal)
        detailsHalves = grids
        let detailsGrids = NSStackView(views: [grids[0], gridSpacer, grids[1]])
        detailsGrids.orientation = .horizontal
        detailsGrids.alignment = .top
        detailsGrids.spacing = Self.halvesGap / 2    // either side of the spacer
        backgroundButton.controlSize = .small
        backgroundButton.font = small
        let details = NSStackView(views: [detailsGrids, backgroundButton])
        details.orientation = .vertical
        details.alignment = .leading
        details.spacing = 10
        for view in [detailsGrids, backgroundButton] {
            view.widthAnchor.constraint(equalTo: details.widthAnchor).isActive = true
        }
        detailsView = details

        statusLabel.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        statusLabel.lineBreakMode = .byTruncatingTail
        fileNameLabel.font = small
        fileNameLabel.textColor = .secondaryLabelColor
        // one line, shortened in the middle as Finder's copy window does; Windows' two lines
        // (folder, then name) would leave the name cut off at this width
        MacForm.shrinkable(fileNameLabel)                 // never widens the window
        statusLabel.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        summaryLabel.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        summaryLabel.font = digits
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.setAccessibilityIdentifier("progressSummary")
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.heightAnchor.constraint(equalToConstant: 12).isActive = true

        disclosure.bezelStyle = .disclosure
        disclosure.setButtonType(.pushOnPushOff)
        disclosure.title = ""
        disclosure.target = self
        disclosure.action = #selector(toggleDetails(_:))
        disclosure.setAccessibilityIdentifier("progressDetails")
        disclosure.setAccessibilityLabel(MacTerm.details.title(windows: "Details"))
        let detailsTitle = NSButton(title: MacTerm.details.title(windows: "Details"), target: self, action: #selector(toggleDetailsFromTitle(_:)))
        detailsTitle.isBordered = false
        detailsTitle.font = small
        detailsTitle.contentTintColor = .secondaryLabelColor
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        // Pause and Cancel at the right, the confirming-side button last (HIG)
        let buttonRow = NSStackView(views: [disclosure, detailsTitle, spacer, pauseButton, cancelButton])
        buttonRow.spacing = 8
        buttonRow.setCustomSpacing(2, after: disclosure)

        messageList.translatesAutoresizingMaskIntoConstraints = false
        messageList.heightAnchor.constraint(greaterThanOrEqualToConstant: 110).isActive = true
        messageList.setContentHuggingPriority(.init(1), for: .vertical)

        let stack = NSStackView(views: [statusLabel, fileNameLabel, progressBar, summaryLabel, messageList, details, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(10, after: fileNameLabel)
        stack.setCustomSpacing(14, after: summaryLabel)
        stack.setCustomSpacing(14, after: messageList)
        stack.setCustomSpacing(14, after: details)
        for view in [statusLabel, fileNameLabel, progressBar, summaryLabel, messageList, buttonRow] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        detailsWidth = details.widthAnchor.constraint(equalTo: stack.widthAnchor)
        stack.setHuggingPriority(.defaultHigh, for: .vertical)
        stackView = stack
        details.isHidden = !Settings.bool(ProgressDialog.detailsKey)
        disclosure.state = details.isHidden ? .off : .on
        detailsWidth?.isActive = !details.isHidden

        window.delegate = self
        // Centred on the window the operation was started from (the key / main window), as
        // CProgressDialog is created with the main window as its owner -- not on the screen.
        DialogKit.install(stack, in: window, parent: nil, minimumWidth: Self.minimumWidth)
        updateTitle(percent: nil, fileName: "")
    }

    /// Remembered between operations, as Finder remembers its own disclosures.
    static let detailsKey = "FM.ProgressDetails"

    var isShowingDetails: Bool { !(detailsView?.isHidden ?? true) }

    @objc private func toggleDetailsFromTitle(_ sender: Any?) {
        disclosure.state = disclosure.state == .on ? .off : .on
        toggleDetails(disclosure)
    }

    @objc private func toggleDetails(_ sender: Any?) {
        detailsView?.isHidden = disclosure.state != .on
        detailsWidth?.isActive = disclosure.state == .on
        Settings.setBool(disclosure.state == .on, ProgressDialog.detailsKey)
        fitHeight()
    }

    /// The window takes the stack's height (details or messages shown or hidden), its top edge
    /// staying where it is; the width is the user's.
    private func fitHeight() {
        guard let stack = stackView, let host = window.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let height = stack.fittingSize.height + 2 * DialogKit.margin
        // The floor follows what is shown: collapsing the details lets the window narrow again
        // (install took the floor from the content as it was opened, details included). It is
        // measured from the details' halves only: the stack's own fitting width counts the full
        // text of the status, file-name and summary labels, which shorten on screen and must
        // never widen the window.
        var floor = Self.minimumWidth
        if isShowingDetails, detailsHalves.count == 2 {
            let halves = detailsHalves[0].fittingSize.width + Self.halvesGap + detailsHalves[1].fittingSize.width
            floor = max(floor, halves + 2 * DialogKit.margin)
        }
        let minimumWidth = floor
        let width = max(minimumWidth, host.bounds.width)
        window.contentMinSize = NSSize(width: minimumWidth, height: height)
        var frame = window.frame
        let newFrame = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: width, height: height))
        frame.origin.y += frame.height - newFrame.height
        frame.size = newFrame.size
        window.setFrame(frame, display: true)
    }

    private func setErrorsControlsVisible(_ visible: Bool) {
        for view in errorsRow { view.isHidden = !visible }
        for row in errorsGridRows { row.isHidden = !visible }
    }

    // MARK: updates (main thread, every kTimerElapse = 200 ms)

    func update(_ snapshot: ProgressSnapshot) {
        // UpdateStatInfo (ProgressDialog2.cpp:700-905): the total and the bar on every tick; the
        // elapsed time when its second changes; everything else -- errors, remaining time, speed,
        // the title's percentage, files, processed / compressed size, ratio -- only on those
        // second changes (or for the final showAll). Measured on 7zFM 26.03: the title's percent
        // changes once a second (recheck §5).
        totalValue.stringValue = snapshot.totalBytes.map { ProgressFormatting.size($0) } ?? ""
        let second = Int(max(0, snapshot.elapsed.rounded(.down)))
        let secondChanged = second != lastElapsedSecond
        if secondChanged {
            lastElapsedSecond = second
            elapsedValue.stringValue = ProgressFormatting.time(snapshot.elapsed)
        }
        let showAll = secondChanged || snapshot.finished || !didShowStats
        if showAll {
            didShowStats = true
            if snapshot.completedBytes != 0 {
                remainingValue.stringValue = ProgressFormatting.remaining(elapsed: snapshot.elapsed,
                                                                          total: snapshot.totalBytes,
                                                                          completed: snapshot.completedBytes)
                speedValue.stringValue = ProgressFormatting.speed(bytes: snapshot.completedBytes, elapsed: snapshot.elapsed)
            }
            filesValue.stringValue = "\(snapshot.currentFiles)"                  // ConvertUInt64ToString
            filesTotalValue.stringValue = snapshot.totalFiles.map { " / \($0)" } ?? ""
            processedValue.stringValue = ProgressFormatting.size(snapshot.completedBytes)
            if showCompressionInfo {
                packedValue.stringValue = snapshot.outSize.map { ProgressFormatting.size($0) } ?? ""
                ratioValue.stringValue = ProgressFormatting.ratio(inSize: snapshot.inSize, outSize: snapshot.outSize)
            }
        }

        if showAll { updateSummary(snapshot) }

        statusLabel.stringValue = snapshot.status == .none
            ? "" : Lang.text(snapshot.status.rawValue, ProgressDialog.fallbackStatus(snapshot.status))
        fileNameLabel.stringValue = ProgressFormatting.reduce(snapshot.filePath, limit: ProgressDialog.fileNameSizeLimit)
        if fileNameLabel.toolTip != snapshot.filePath { fileNameLabel.toolTip = snapshot.filePath }

        if let total = snapshot.totalBytes, total > 0 {
            progressBar.isIndeterminate = false
            progressBar.maxValue = Double(total)
            progressBar.doubleValue = Double(min(snapshot.completedBytes, total))
        } else if !snapshot.finished {
            progressBar.maxValue = 1
            progressBar.doubleValue = 0
        }

        if showAll, !snapshot.messages.isEmpty {
            setErrorsControlsVisible(true)
            errorsValue.stringValue = "\(snapshot.messages.count)"
            // ShowItem(IDL_PROGRESS_MESSAGES) in its place; the window keeps its size.
            let appeared = messageList.isHidden
            messageList.isHidden = false
            messageList.setMessages(snapshot.messages)
            if appeared { fitHeight() }
        }

        let percent = showAll
            ? ProgressFormatting.percent(completed: snapshot.completedBytes, total: snapshot.totalBytes)
            : (lastPercent >= 0 ? lastPercent : nil)
        if percent != (lastPercent >= 0 ? lastPercent : nil) || snapshot.titleFileName != lastTitleFileName
            || snapshot.paused != isPaused {
            lastPercent = percent ?? -1
            lastTitleFileName = snapshot.titleFileName
            isPaused = snapshot.paused
            updateTitle(percent: percent, fileName: snapshot.titleFileName)
        }
    }

    /// "12.3 MB / 45 MB · Remaining time: 00:00:23" -- the values of IDT_PROGRESS_PROCESSED_VAL,
    /// IDT_PROGRESS_TOTAL_VAL and IDT_PROGRESS_REMAINING_VAL in one line under the bar.
    private func updateSummary(_ snapshot: ProgressSnapshot) {
        var parts: [String] = []
        if let total = snapshot.totalBytes, total > 0 {
            parts.append("\(ProgressFormatting.size(snapshot.completedBytes)) / \(ProgressFormatting.size(total))")
        } else if snapshot.completedBytes > 0 {
            parts.append(ProgressFormatting.size(snapshot.completedBytes))
        }
        if !snapshot.finished, !remainingValue.stringValue.isEmpty {
            parts.append("\(Lang.text(3901, "Remaining time:")) \(remainingValue.stringValue)")
        }
        summaryLabel.stringValue = parts.joined(separator: " · ")
    }

    /// SetTitleText (:1084-1127): "<Paused> <NN%> <Title> <Background> <fileName>".
    /// SetTitleText (ProgressDialog2.cpp:1084-1122): "[Paused ]N%[ Background] <title>[ <file>]",
    /// measured "Paused 29% Checksum calculating...", "47% Background Checksum calculating...".
    private func updateTitle(percent: Int?, fileName: String) {
        var prefix: [String] = []
        if isPaused { prefix.append(Lang.text(447, "Paused")) }          // IDS_PROGRESS_PAUSED 447
        if let percent { prefix.append("\(percent)%") }
        if isBackground { prefix.append(Lang.text(444, "Background")) }  // IDB_PROGRESS_BACKGROUND 444
        var parts = prefix
        if !operationTitle.isEmpty { parts.append(operationTitle) }
        let name = (fileName as NSString).lastPathComponent
        if !name.isEmpty {
            parts.append(ProgressFormatting.reduce(name, limit: ProgressDialog.titleFileNameSizeLimit))
        }
        window.title = parts.isEmpty ? mainTitle : parts.joined(separator: " ")
        if let mainWindow, !isFinished {
            // AddToTitle(prefix + " " + MainAddTitle) + MainTitle
            mainWindow.title = (prefix + (operationTitle.isEmpty ? [] : [operationTitle]) + [mainTitle]).joined(separator: " ")
        }
    }

    /// ~CProgressDialog: AddToTitle(L"") -- the main window gets its own title back.
    func restoreMainWindowTitle() {
        if let mainWindow, let savedMainTitle { mainWindow.title = savedMainTitle }
        savedMainTitle = nil
    }

    private static func fallbackStatus(_ status: SZProgressStatus) -> String {
        switch status {
        case .extracting: return "Extracting"
        case .compressing: return "Compressing"
        case .testing: return "Testing"
        case .opening: return "Opening..."
        case .scanning: return "Scanning..."
        case .removing: return "Removing"
        case .add: return "Adding"
        case .update: return "Updating"
        case .analyze: return "Analyzing"
        case .replicate: return "Replicating"
        case .repack: return "Repacking"
        case .skipping: return "Skipping"
        case .delete: return "Deleting"
        case .header: return "Header creating"
        case .copying: return "Copying..."
        case .moving: return "Moving..."
        case .renaming: return "Renaming..."
        case .deleting: return "Deleting..."
        case .checksum: return "Checksum calculating..."
        default: return ""
        }
    }

    // MARK: finish (OnExternalCloseMessage, :991-1035)

    /// The worker is done. With messages on screen the window stays open and Cancel becomes
    /// Close (MessagesDisplayed); without them the runner closes the dialog itself.
    func operationDidFinish(hasMessages: Bool) {
        isFinished = true
        pauseButton.isHidden = true
        backgroundButton.isHidden = true
        cancelButton.title = Lang.text(408, "Close")     // IDS_CLOSE 408
        cancelButton.keyEquivalent = "\r"
        // No status text of its own: OnExternalCloseMessage only re-labels the buttons, so the
        // count stays in the Errors row and IDT_PROGRESS_STATUS 103 is empty (winmatch,
        // wincompare dlg-test-broken-final).
        if hasMessages { statusLabel.stringValue = "" }
        // The Mac layout drops the empty status / path lines and the remaining time, so the
        // messages sit right under the bar.
        summaryLabel.stringValue = summaryLabel.stringValue.components(separatedBy: " · ")
            .filter { !$0.hasPrefix(Lang.text(3901, "Remaining time:")) }.joined(separator: " · ")
        statusLabel.isHidden = statusLabel.stringValue.isEmpty
        fileNameLabel.isHidden = fileNameLabel.stringValue.isEmpty
        if hasMessages { fitHeight() }
    }

    // MARK: actions

    @objc private func togglePause(_ sender: Any?) {
        // OnPauseButton (:1130): Sync.Set_Paused(!paused); the worker parks in CheckStop.
        setPaused(!isPaused)
    }

    private func setPaused(_ paused: Bool) {
        isPaused = paused
        pauseButton.title = paused ? Lang.text(411, "Continue") : Lang.text(446, "Pause")
        delegate?.progressDialog(self, didSetPaused: paused)
        updateTitle(percent: lastPercent >= 0 ? lastPercent : nil, fileName: lastTitleFileName)
    }

    @objc private func togglePriority(_ sender: Any?) {
        // OnPriorityButton (:1150): IDLE_PRIORITY_CLASS <-> NORMAL_PRIORITY_CLASS for the
        // whole process; on macOS the runner changes the process QoS instead.
        isBackground = !isBackground
        backgroundButton.title = isBackground ? Lang.text(445, "Foreground") : Lang.text(444, "Background")
        delegate?.progressDialog(self, didSetBackground: isBackground)
        updateTitle(percent: lastPercent >= 0 ? lastPercent : nil, fileName: lastTitleFileName)
    }

    @objc private func cancelClicked(_ sender: Any?) {
        if isFinished {
            delegate?.progressDialogDidRequestClose(self)
            return
        }
        // OnButtonClicked (:1234-1294): auto-pause, ask, and only on Yes stop the worker.
        let wasPaused = isPaused
        if !wasPaused { setPaused(true) }

        // MessageBoxW(*this, IDS_PROGRESS_ASK_CANCEL 448, _title, MB_YESNOCANCEL): no icon.
        let response = WinMessageBox.run(Lang.text(448, "Are you sure you want to cancel?"),
                                         caption: operationTitle.isEmpty ? mainTitle : operationTitle,
                                         buttons: .yesNoCancel, owner: window)

        if response == .yes {
            if !wasPaused { setPaused(false) }     // undo the automatic pause, then abort
            delegate?.progressDialogDidConfirmCancel(self)
        } else if !wasPaused {
            setPaused(false)
        }
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // The close box behaves like Cancel (WM_CLOSE -> OnButtonClicked).
        cancelClicked(nil)
        return false
    }
}
