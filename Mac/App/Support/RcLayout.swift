// RcLayout.swift -- what is left of the layout of the dialogs from their Windows .rc templates
// (reports/dlgfeel.md): the dialogs are laid out with `MacForm` now. Still in use: the horizontal
// dialog unit the Options window is sized with (`DLU`), the dialog font (`DialogMetrics`), a flipped
// container that gives a too long text the free room beside it (`RcFormView`: About, the message
// boxes, the Options pages) and the progress bar (`WinProgressBar`).

import AppKit

// MARK: - dialog units

enum DLU {
    /// The horizontal base unit of MS Shell Dlg 8 pt at 96 dpi.
    static let baseX = 6

    /// Segoe UI 9 pt's "A".."Z" + "a".."z" on the PC (GetTextExtentPoint32: 192 + 155 px,
    /// feel3-data/win/font-segoe.txt): the text Windows fits into the 6 x 13 grid.
    static let segoeAlphabetWidth: CGFloat = 347

    /// sffont: how much wider than Windows the dialogs are laid out horizontally. The dialog font
    /// (SF Pro 12.2 by default) is wider than Segoe UI 9 -- 381.5 pt for the same alphabet, x1.10 --
    /// so every x and width of a template is stretched by that ratio, as Windows itself would do
    /// with a wider dialog font (its base units come from the font's average character width):
    /// the dialog keeps Windows' proportions and every label keeps the room it has on Windows.
    /// Never below 1 (a narrower FM.ListFont, e.g. Helvetica Neue 11, keeps Windows' exact
    /// pixels). Rounded to 1 %. The heights stay Windows': SF Pro 12.2's line is 15 pt, Segoe
    /// UI's 15 px.
    /// native-look: computed per look (the Mac look's dialog font is wider), cached.
    static var scaleX: CGFloat {
        let font = DialogMetrics.font
        if let cached = scaleCache[font] { return cached }
        let width = ("ABCDEFGHIJKLMNOPQRSTUVWXYZ" as NSString).size(withAttributes: [.font: font]).width
            + ("abcdefghijklmnopqrstuvwxyz" as NSString).size(withAttributes: [.font: font]).width
        let scale = max(1, (width / segoeAlphabetWidth * 100).rounded() / 100)
        scaleCache[font] = scale
        return scale
    }
    private static var scaleCache: [NSFont: CGFloat] = [:]

    /// Windows' MulDiv: a * b / c rounded half away from zero.
    static func mulDiv(_ a: Int, _ b: Int, _ c: Int) -> Int {
        let p = a * b
        return p >= 0 ? (p + c / 2) / c : -((-p + c / 2) / c)
    }

    /// MulDiv(v, baseX, 4), stretched by `scaleX` (identical to MulDiv when it is 1).
    static func x(_ v: Int) -> CGFloat {
        scaleX == 1 ? CGFloat(mulDiv(v, baseX, 4)) : (CGFloat(v * baseX) * scaleX / 4).rounded()
    }

    /// A horizontal distance measured in Windows pixels (a hand-placed control, a column width),
    /// stretched as the template's are.
    static func px(_ windowsPixels: CGFloat) -> CGFloat { (windowsPixels * scaleX).rounded() }
}

// MARK: - the dialog font

enum DialogMetrics {
    /// 7zFM 26.03 draws its dialog text in Segoe UI 9 pt (the captures: cap height 9, "Compression
    /// level:" 98 px). macOS has no Segoe UI; the dialogs use the list's font, SF Pro 12.2 by
    /// default (sffont: Segoe's rendered height in the macOS UI face; `DLU.scaleX` gives its extra
    /// width room), or whatever FM.ListFont picks.
    /// native-look: the Mac look's dialogs use the system font at its regular size (13 pt).
    static var font: NSFont { NSFont.systemFont(ofSize: NSFont.systemFontSize) }
}

// MARK: - containers

/// The client area of a dialog: flipped, so frames read like the .rc (top-left origin).
class RcFormView: NSView {
    override var isFlipped: Bool { true }

    /// What `growTextIntoFreeSpace` changed: each control's frame before and after, and its font
    /// before it was stepped down.
    private var grown: [ObjectIdentifier: (original: NSRect, applied: NSRect, font: NSFont?)] = [:]

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        growTextIntoFreeSpace()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { growTextIntoFreeSpace() }
    }

    /// A dialog changes its texts after it is built (a drop-down's selection, a relabel on a
    /// format change, a value): before each display the pass runs again when any control's text,
    /// visibility or frame differs from what the last pass left.
    override func viewWillDraw() {
        if textSignature() != lastSignature { growTextIntoFreeSpace() }
        super.viewWillDraw()
    }

    private var lastSignature = ""

    private func textSignature() -> String {
        var parts: [String] = []
        parts.reserveCapacity(subviews.count)
        for view in subviews {
            let text: String
            switch view {
            case let p as NSPopUpButton: text = p.titleOfSelectedItem ?? ""
            case let b as NSButton: text = b.title
            case let f as NSTextField: text = f.stringValue
            default: continue
            }
            parts.append("\(view.isHidden)\(view.frame)\(text)")
        }
        return parts.joined(separator: "|")
    }

    // MARK: text wider than its template rect (sffont)

    /// The room a control's text needs beyond its frame: a static's text on its line, a button's
    /// title beyond the rect AppKit draws it in (`titleRect(forBounds:)`), 0 when it fits.
    static let pushTitleMargin: CGFloat = 9

    static func overflow(of view: NSView) -> CGFloat {
        if let field = view as? NSTextField {
            guard !field.isEditable, !field.isBezeled, let cell = field.cell,
                  !field.stringValue.isEmpty, !field.stringValue.contains("\n") else { return 0 }
            // A path or value that is cut on purpose keeps its frame.
            if [.byTruncatingTail, .byTruncatingMiddle, .byTruncatingHead].contains(field.lineBreakMode)
                || cell.truncatesLastVisibleLine { return 0 }
            // Only a one-line static grows; a taller one wraps inside its rect, as on Windows.
            guard field.frame.height < 2 * RcPlace.lineHeight - 1 else { return 0 }
            let needed = ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 100_000, height: 100_000)).width)
            return max(0, needed - field.frame.width)
        }
        if let popup = view as? NSPopUpButton, let cell = popup.cell as? NSPopUpButtonCell {
            // The selected item's title in the room AppKit's pop-up leaves it beside its arrows.
            let title = popup.titleOfSelectedItem ?? ""
            guard !title.isEmpty else { return 0 }
            let width = ceil((title as NSString).size(withAttributes: [.font: popup.font ?? DialogMetrics.font]).width)
            return max(0, width - cell.titleRect(forBounds: popup.bounds).width)
        }
        if let button = view as? NSButton, !(button is NSPopUpButton), let cell = button.cell as? NSButtonCell {
            guard !button.title.isEmpty else { return 0 }
            let title = ceil(button.attributedTitle.size().width)
            if cell.bezelStyle == .rounded && button.isBordered {
                // A push button draws its title whole down to about 9 pt of bezel on each side
                // (measured: "..." in 31 pt, "Abbrechen" in 81 pt).
                return max(0, title + 2 * pushTitleMargin - button.frame.width)
            }
            // A check box or radio button: the title starts where titleRect puts it (after the box
            // and its gap) and has the rest of the frame.
            let room = button.bounds.width - cell.titleRect(forBounds: button.bounds).minX
            return max(0, title - room)
        }
        return 0
    }

    /// A translated label, check box or button whose text is wider than its .rc rect -- longer
    /// than the English it was laid out for, or set in SF Pro, which is wider than Segoe UI -- takes
    /// the free room beside it: to the right for left-aligned text, to the left for right-aligned
    /// text (RTEXT), never past a sibling on the same line or past
    /// the form's 4 DLU edge. What Windows clips stays readable where there is room; where there is
    /// none the control keeps its rect. Runs whenever the form is sized (OnSize re-places controls
    /// on their rects first) and when it is put in a window.
    func growTextIntoFreeSpace() {
        undoMacLabelAlignment()
        // Undo the previous pass first (the text may have changed since: a language switch
        // relabels the Options pages in place), unless OnSize has re-placed the control.
        for (key, change) in grown {
            guard let view = subviews.first(where: { ObjectIdentifier($0) == key }) else { continue }
            if view.frame == change.applied { view.frame = change.original }
            if let font = change.font, let control = view as? NSControl { control.font = font }
        }
        grown = [:]
        let edge = DLU.x(4)
        let views = subviews.filter { !$0.isHidden }
        for view in views where view.frame.width > 4 && view.frame.height > 4 {   // placed controls only
            let overflow = Self.overflow(of: view)
            guard overflow > 0 else { continue }
            let f = view.frame
            var minX: CGFloat = edge, maxX = bounds.width - edge
            for other in views where other !== view {
                let o = other.frame
                // Only what shares the control's line: overlapping rows, more than a pixel.
                guard o.maxY > f.minY + 1, o.minY < f.maxY - 1 else { continue }
                if o.minX >= f.maxX - 1 { maxX = min(maxX, o.minX - 1) }
                else if o.maxX <= f.minX + 1 { minX = max(minX, o.maxX + 1) }
            }
            let alignment = (view as? NSTextField)?.alignment ?? .left
            var r = f
            if alignment == .right {
                let grow = min(overflow, max(0, f.minX - minX))
                r.origin.x -= grow
                r.size.width += grow
            } else if alignment == .center {
                let grow = min(overflow, max(0, f.minX - minX), max(0, maxX - f.maxX) * 2)
                r.origin.x -= (grow / 2).rounded(.down)
                r.size.width += grow
            } else {
                r.size.width += min(overflow, max(0, maxX - f.maxX))
            }
            defer { if view.frame != f || grown[ObjectIdentifier(view)]?.font != nil {
                grown[ObjectIdentifier(view)] = (f, view.frame, grown[ObjectIdentifier(view)]?.font)
            } }
            if r != f {
                view.frame = r
                (view as? NSTextField)?.preferredMaxLayoutWidth = r.width - 2 * RcPlace.labelInset
            }
            guard Self.overflow(of: view) > 0 else { continue }
            // Still too long (a translation that Windows clips too). A one-line static takes a
            // second line when the room below it is free ...
            if let field = view as? NSTextField, let cell = field.cell {
                let two = NSRect(x: r.minX, y: r.minY, width: r.width, height: ceil(2 * RcPlace.lineHeight))
                let fits = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: r.width, height: 100_000)).height <= two.height
                let free = !views.contains { other in
                    other !== view && other.frame.intersects(two)
                        && !(other.frame.maxY <= r.maxY)                  // what is above it or on its line
                }
                if fits && free {
                    field.frame = two
                    continue
                }
            }
            // ... else its font steps down, 0.2 pt at a time to 10 pt, until the text fits.
            guard let control = view as? NSControl, let base = control.font else { continue }
            grown[ObjectIdentifier(view)] = (f, view.frame, base)
            var size = base.pointSize
            while Self.overflow(of: view) > 0, size > 10.05 {
                size -= 0.2
                control.font = NSFontManager.shared.convert(base, toSize: size)
            }
        }
        applyMacLabelAlignment()
        lastSignature = textSignature()
    }

    // MARK: native-look: labels right-aligned against their control

    /// What `applyMacLabelAlignment` changed: each label's frame and alignment before, its frame after.
    private var alignedLabels: [ObjectIdentifier: (original: NSRect, applied: NSRect, alignment: NSTextAlignment)] = [:]

    private func undoMacLabelAlignment() {
        for (key, change) in alignedLabels {
            guard let field = subviews.first(where: { ObjectIdentifier($0) == key }) as? NSTextField else { continue }
            if field.frame == change.applied { field.frame = change.original }
            field.alignment = change.alignment
        }
        alignedLabels = [:]
    }

    /// The control a label names: a pop-up, combo box, edit field or slider on the label's line
    /// that starts just after the label's template rect -- not a control in another column, and
    /// not the field under a label that stands above it.
    static func labelPartner(of label: NSView, among views: [NSView]) -> NSView? {
        let f = label.frame
        let line = f.minY + min(f.height, RcPlace.lineHeight) / 2           // the first line's middle
        func isInput(_ view: NSView) -> Bool {
            view is NSPopUpButton || view is NSComboBox || view is NSSlider
                || ((view as? NSTextField)?.isEditable ?? false)
        }
        // A label with its field right under it is a label above its field.
        let below = views.contains { other in
            let o = other.frame
            return other !== label && isInput(other) && o.minY >= f.maxY - 4
                && o.minY <= f.maxY + RcPlace.lineHeight && o.minX < f.minX + 40 && o.maxX > f.minX
        }
        if below { return nil }
        var best: NSView?
        for other in views where other !== label && isInput(other) {
            let o = other.frame
            // The nearest input right of where the label starts -- its rect may reach into it.
            guard o.minY - 4 <= line, o.maxY + 4 >= line, o.minX >= f.minX + 8 else { continue }
            if best == nil || o.minX < best!.frame.minX { best = other }
        }
        return best
    }

    /// A static whose (first line of) text ends in a colon: the name of a control, not a value.
    static func isColonLabel(_ field: NSTextField) -> Bool {
        guard let first = field.stringValue.split(separator: "\n", omittingEmptySubsequences: false).first else { return false }
        let text = first.trimmingCharacters(in: .whitespaces)
        return text.hasSuffix(":") || text.hasSuffix("：")
    }

    /// A label with its value on the line under it ("Memory usage for Compressing:" over
    /// "3048 MB / ..."): the pair reads as one block, left-aligned.
    static func hasValueBelow(_ label: NSView, among views: [NSView]) -> Bool {
        let f = label.frame
        return views.contains { other in
            guard other !== label, let field = other as? NSTextField, !field.isEditable, !field.isBezeled,
                  !Self.isColonLabel(field) else { return false }        // the next label, not a value
            let o = other.frame
            return abs(o.minX - f.minX) <= 2 && o.minY >= f.maxY - 2 && o.minY <= f.maxY + RcPlace.lineHeight
        }
    }

    /// native-look (HIG "Layout": a form's labels are right-aligned against their controls):
    /// a static label that ends in a colon and stands left of the control it names on the same
    /// line is set right-aligned, its right edge one gap before the control. The template keeps
    /// the place of every control; only where the label's text sits changes.
    func applyMacLabelAlignment() {
        let views = subviews.filter { !$0.isHidden }
        var applied = alignedLabels
        for case let field as NSTextField in views where !field.isEditable && !field.isBezeled && !field.isBordered {
            guard field.alignment == .left || field.alignment == .natural, Self.isColonLabel(field),
                  let partner = Self.labelPartner(of: field, among: views),
                  !Self.hasValueBelow(field, among: views) else { continue }
            let f = field.frame
            let gap: CGFloat = 8
            let maxX = partner.frame.minX - gap
            let needed = ceil(field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 100_000, height: 100_000)).width ?? f.width)
            guard maxX - f.minX >= min(needed, f.width) else { continue }
            let r = NSRect(x: f.minX, y: f.minY, width: maxX - f.minX, height: f.height)
            applied[ObjectIdentifier(field)] = (f, r, field.alignment)
            field.frame = r
            field.alignment = .right
        }
        alignedLabels = applied
    }
}

// MARK: - text metrics and the window

enum RcPlace {

    /// How far inside its frame an NSTextField label draws its text.
    static let labelInset: CGFloat = 2

    /// The dialog font's line: 12 pt for Helvetica Neue 11, 15 pt for SF Pro 12.2 (Segoe UI's 15 px).
    static var lineHeight: CGFloat { NSLayoutManager().defaultLineHeight(for: DialogMetrics.font) }

    /// Makes `form` the window's client area at `size` and centres the window on its owner, as
    /// DS_CENTER does (DialogKit.center). A fixed dialog cannot be resized; a resizable one starts
    /// at its template size, which is also its smallest (OnSize never lays out anything smaller).
    static func install(_ form: NSView, in window: NSWindow, size: NSSize, parent: NSWindow?) {
        form.frame = NSRect(origin: .zero, size: size)
        window.contentView = form
        window.setContentSize(size)
        if window.styleMask.contains(.resizable) {
            window.contentMinSize = size
        } else {
            window.contentMinSize = size
            window.contentMaxSize = size
        }
        DialogKit.center(window, over: parent)
        (form as? RcFormView)?.growTextIntoFreeSpace()
    }
}

/// msctls_progress32 as Windows 11 draws it in 7zFM's progress window (dlg-progress-run.png):
/// a 1 px (200,200,200) frame, a (235,235,235) track and a (0,138,17) bar, no animation.
final class WinProgressBar: NSView {
    var minValue: Double = 0 { didSet { needsDisplay = true } }
    var maxValue: Double = 1 { didSet { needsDisplay = true } }
    var doubleValue: Double = 0 { didSet { needsDisplay = true } }
    var isIndeterminate = false

    private static func color(_ light: (CGFloat, CGFloat, CGFloat), _ dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: 1)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    override func accessibilityValue() -> Any? { doubleValue }
    override func accessibilityMinValue() -> Any? { minValue }
    override func accessibilityMaxValue() -> Any? { maxValue }


    /// native-look: a rounded track with the accent colour, as NSProgressIndicator draws it.
    private func drawMac() {
        let h: CGFloat = 6
        let track = NSRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h)
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        NSBezierPath(roundedRect: track, xRadius: h / 2, yRadius: h / 2).fill()
        let span = maxValue - minValue
        let fraction = span > 0 ? max(0, min(1, (doubleValue - minValue) / span)) : 0
        guard fraction > 0 else { return }
        var bar = track
        bar.size.width = max(h, track.width * CGFloat(fraction))
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: bar, xRadius: h / 2, yRadius: h / 2).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        drawMac()
    }
}
