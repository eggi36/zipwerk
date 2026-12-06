// MacForm.swift -- the pieces every dialog is laid out with on macOS (the user asked for no
// Windows look at all, 2026-12-06): labels right-aligned to the left of their control, "Choose…"
// instead of "...", no group boxes, the round "?" at the bottom left, Cancel and the confirming
// button at the bottom right, the confirming button named after what it does (HIG).
//
// The controls themselves are unchanged: every dialog keeps each Windows control, its resource ID
// in a comment and its lang text, so every setting stays reachable (parity, 01b).

import AppKit

enum MacForm {

    /// A label for the left column: right-aligned, ends with the text the caller gives.
    static func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        return field
    }

    /// A secondary line (an explanation, a value next to a control). It wraps at `width`: a
    /// wrapping label without a preferred width asks for its whole text on one line, and a long
    /// path made the dialog as wide as the path, empty on the right.
    static func note(_ text: String, width: CGFloat = 360) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.preferredMaxLayoutWidth = width
        field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        field.isSelectable = false
        return field
    }

    /// A bold section title or heading, where Windows draws a group box. It wraps at `width`, so
    /// a heading that names a file does not make the dialog as wide as the name.
    static func section(_ text: String, width: CGFloat = 420) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        field.isSelectable = false
        field.preferredMaxLayoutWidth = width
        // up to `width` it keeps its text on one line (a wrapping label gives way at 250)
        field.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        return field
    }

    /// A one-line label for a name or path that may be long, shortened in the middle when it does
    /// not fit. With `width` it is never wider than that. Without it, only text set after the
    /// window was sized cannot widen it: text present at install still sets the width (fitting
    /// sizes compress at priority 50), so pass `width` for anything set up front.
    @discardableResult
    static func shrinkable(_ field: NSTextField, width: CGFloat? = nil) -> NSTextField {
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byTruncatingMiddle
        field.cell?.truncatesLastVisibleLine = true
        field.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        if let width {
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        }
        return field
    }

    static func row(_ views: [NSView], spacing: CGFloat = 8, alignment: NSLayoutConstraint.Attribute = .firstBaseline) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    static func column(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    /// Label / control rows; the label column is right-aligned.
    static func grid(_ rows: [[NSView]]) -> NSGridView {
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        return grid
    }

    /// A row whose control has no text baseline the grid can use (a combo in a stack, a list).
    static func centre(_ row: NSGridRow) {
        row.rowAlignment = .none
        row.yPlacement = .center
    }

    static func width(_ view: NSView, _ width: CGFloat, minimum: Bool = false) {
        view.translatesAutoresizingMaskIntoConstraints = false
        if minimum {
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
        } else {
            view.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
    }

    /// "Choose…" for a "..." browse button.
    static func chooseTitle() -> String { MacTerm.choose.title(windows: "...") }

    static func chooseButton(target: AnyObject, action: Selector) -> NSButton {
        DialogKit.button(chooseTitle(), target: target, action: action)
    }

    /// IDHELP as the round "?" (its text stays as the tooltip and accessibility label).
    static func helpButton(target: AnyObject, action: Selector) -> NSButton {
        makeHelp(DialogKit.button(Lang.text(409, "Help"), target: target, action: action))
    }

    @discardableResult
    static func makeHelp(_ button: NSButton) -> NSButton {
        if button.bezelStyle != .helpButton {
            button.setAccessibilityLabel(button.title)
            button.toolTip = button.title
            button.title = ""
            button.bezelStyle = .helpButton
        }
        return button
    }

    static func cancelButton(target: AnyObject, action: Selector) -> NSButton {
        DialogKit.button(Lang.text(402, "Cancel"), target: target, action: action, key: "\u{1b}")
    }

    static func confirmButton(_ title: String, target: AnyObject, action: Selector) -> NSButton {
        DialogKit.button(title, target: target, action: action, key: "\r")
    }

    /// The bottom row: `leading` (the "?" and any extra buttons) at the left, `trailing` at the
    /// right in the order given -- the confirming button last.
    static func buttonRow(leading: [NSView] = [], trailing: [NSView]) -> NSStackView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let row = NSStackView(views: leading + [spacer] + trailing)
        row.spacing = 12
        return row
    }

    /// The dialog body: `parts` from top to bottom, then the button row across the full width.
    static func body(_ parts: [NSView], buttons: NSStackView, spacing: CGFloat = 16) -> NSStackView {
        let stack = column(parts + [buttons], spacing: spacing)
        stack.setCustomSpacing(20, after: parts.last ?? buttons)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    /// A resizable dialog: `grid` takes the body's width and its control column fills it, so a
    /// wider window gives the path combos the room (Windows' OnSize stretches them). Cells in
    /// `fixedRows` keep their own width.
    static func stretch(_ grid: NSGridView, in body: NSStackView, fixedRows: [Int] = []) {
        fullWidth(grid, in: body)
        grid.column(at: grid.numberOfColumns - 1).xPlacement = .fill
        for row in fixedRows { grid.cell(atColumnIndex: grid.numberOfColumns - 1, rowIndex: row).xPlacement = .leading }
        let last = grid.numberOfColumns - 1
        for row in 0..<grid.numberOfRows {
            let view = grid.cell(atColumnIndex: last, rowIndex: row).contentView
            let inRow = (view as? NSStackView)?.arrangedSubviews ?? [view].compactMap { $0 }
            for case let combo as NSComboBox in inRow { combo.setContentHuggingPriority(.init(1), for: .horizontal) }
        }
    }

    /// Lets `view` take the full width of the body it is in.
    static func fullWidth(_ view: NSView, in body: NSStackView) {
        view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
    }

    /// The window takes its content's height again (a disclosure or a hidden row changed it),
    /// its top edge staying where it is.
    static func refit(_ window: NSWindow, content: NSView, minimumWidth: CGFloat) {
        guard let host = window.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        let width = max(minimumWidth, fitting.width + 2 * DialogKit.margin)
        let size = NSSize(width: width, height: fitting.height + 2 * DialogKit.margin)
        window.contentMinSize = size
        var frame = window.frame
        let newFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.y += frame.height - newFrame.height
        frame.size.height = newFrame.height
        frame.size.width = max(frame.width, newFrame.width)
        // Kept on the screen: a taller window moves up rather than past the Dock (not a sheet,
        // which stays on its parent's title bar).
        if window.sheetParent == nil, let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
            if frame.maxY > visible.maxY { frame.origin.y = max(visible.minY, visible.maxY - frame.height) }
        }
        window.setFrame(frame, display: true, animate: false)
    }

    /// A list or text that fills the window (`size` at first, never smaller than half of it),
    /// with the button row under it.
    static func fill(_ view: NSView, buttons: NSStackView, size: NSSize) -> NSStackView {
        view.translatesAutoresizingMaskIntoConstraints = false
        let width = view.widthAnchor.constraint(equalToConstant: size.width)
        width.priority = .init(200)
        let height = view.heightAnchor.constraint(equalToConstant: size.height)
        height.priority = .init(200)
        NSLayoutConstraint.activate([
            width, height,
            view.widthAnchor.constraint(greaterThanOrEqualToConstant: size.width / 2),
            view.heightAnchor.constraint(greaterThanOrEqualToConstant: size.height / 2),
        ])
        view.setContentHuggingPriority(.init(1), for: .vertical)
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        let body = body([view], buttons: buttons)
        fullWidth(view, in: body)
        return body
    }
}
