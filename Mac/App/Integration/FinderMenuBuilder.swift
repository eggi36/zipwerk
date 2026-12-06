// FinderMenuBuilder.swift -- turns a `FinderMenuModel` tree into the `NSMenu` the Finder Sync
// extension returns from `menu(for:)` (03-shell-integration-inventory.md section 1.4).
//
// finderfix: Finder copies that menu into its own process and keeps only an item's title, image,
// tag, action and submenu -- never `representedObject` or `target`. Every command item is therefore
// numbered through `tag` in `FinderMenuModel.flattenCommands` order, which is what
// `FinderMenuModel.resolveInvocation` reads back when the click arrives. Split out of
// `FinderSync.swift` so the unit tests can build the very menu Finder receives.
//
// AppKit only; compiled into the Finder Sync appex and the unit tests.

import AppKit

enum FinderMenuBuilder {

    /// The menu for `nodes`. `action` is sent to the extension's principal object (Finder ignores
    /// `target`); `image` goes on every item when the user asked for menu icons. `rootImage` goes
    /// on a top-level submenu (the cascaded "Zipwerk" item) either way.
    static func menu(for nodes: [FinderMenuNode], action: Selector, image: NSImage?,
                     rootImage: NSImage? = nil) -> NSMenu {
        let menu = NSMenu(title: "")
        var counter = 0
        append(nodes, to: menu, counter: &counter, action: action, image: image, rootImage: rootImage)
        return menu
    }

    /// The Zipwerk zipper (the app icon's pull tab and teeth, `AppIcon.icon/Assets/zipper.png`)
    /// as a one-colour 16 pt glyph in the menu's text colour, like the SF Symbols Finder puts on
    /// its own items. Finder copies the image as plain data, so a template image would stay black
    /// in a dark menu: the glyph is painted in the label colour of `dark` instead.
    static func zipperGlyph(dark: Bool, size: CGFloat = 16) -> NSImage {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            // zipper.png's shapes in its 1024 px space (y down): their bounding box ...
            let box = NSRect(x: 374, y: 108, width: 276, height: 806)
            let scale = (size - 1) / box.height
            let dx = (size - box.width * scale) / 2 - box.minX * scale
            let dy = (size - box.height * scale) / 2 - box.minY * scale
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
                NSRect(x: dx + x * scale, y: dy + y * scale, width: w * scale, height: h * scale)
            }
            let path = NSBezierPath()
            path.windingRule = .evenOdd
            // ... the pull tab with its hole ...
            let tab = rect(414, 108, 196, 392)
            path.appendRoundedRect(tab, xRadius: tab.width / 2, yRadius: tab.width / 2)
            path.appendOval(in: rect(471, 355, 82, 82))
            // ... and the four teeth, staggered.
            for (x, y) in [(374.0, 578.0), (427, 669), (374, 760), (427, 851)] {
                let tooth = rect(CGFloat(x), CGFloat(y), 223, 63)
                path.appendRoundedRect(tooth, xRadius: tooth.height / 2, yRadius: tooth.height / 2)
            }
            let fill = { NSColor.labelColor.setFill(); path.fill() }
            if let appearance { appearance.performAsCurrentDrawingAppearance(fill) } else { fill() }
            return true
        }
        image.accessibilityDescription = SevenZipBundle.productName
        return image
    }

    private static func append(_ nodes: [FinderMenuNode], to menu: NSMenu, counter: inout Int,
                               action: Selector, image: NSImage?, rootImage: NSImage? = nil) {
        for node in nodes {
            switch node {
            case .separator:
                menu.addItem(.separator())
            case .command(let command):
                let item = NSMenuItem(title: command.title, action: action, keyEquivalent: "")
                item.tag = FinderMenuModel.menuTag(forIndex: counter)
                counter += 1
                item.image = image
                menu.addItem(item)
            case .submenu(let title, _, let children):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.image = rootImage ?? image
                let submenu = NSMenu(title: title)
                append(children, to: submenu, counter: &counter, action: action, image: image)
                item.submenu = submenu
                menu.addItem(item)
            }
        }
    }

    /// Every command item of `menu`, depth first -- what a click can deliver.
    static func commandItems(of menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item -> [NSMenuItem] in
            if let submenu = item.submenu { return commandItems(of: submenu) }
            return item.action == nil || item.isSeparatorItem ? [] : [item]
        }
    }
}
