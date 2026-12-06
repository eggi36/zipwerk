// MacTerms.swift -- native-look: the macOS names of menu commands (HIG "The menu bar": Settings…,
// New Folder, Get Info, Move to Trash, Close Window, Go, Sort By ...).
//
// The 7-Zip lang files only have the Windows names, so the Mac names come from this table, in
// the languages it has; any other language keeps its own translation of the Windows name rather
// than fall back to English in the middle of a translated menu bar.

import Foundation
import SevenZipKit

enum MacTerm: String {
    case settings, newTab, newFolder, newFile, getInfo, moveToTrash, deleteImmediately, closeWindow
    case go, enclosingFolder, sortBy, customizeToolbar, showToolbar, showPathBar, hidePathBar, help
    case choose, combine, create, split
    case passwordLabel, links, defaultValue
    case replace, skip, keepBoth, applyToAll, alreadyExists, existingItem, newItem

    private var table: [String: String] {
        switch self {
        case .settings: return ["en": "Settings…", "de": "Einstellungen …"]
        case .newTab: return ["en": "New Tab", "de": "Neuer Tab"]
        case .newFolder: return ["en": "New Folder", "de": "Neuer Ordner"]
        case .newFile: return ["en": "New File", "de": "Neue Datei"]
        case .getInfo: return ["en": "Get Info", "de": "Informationen"]
        case .moveToTrash: return ["en": "Move to Trash", "de": "In den Papierkorb legen"]
        case .deleteImmediately: return ["en": "Delete Immediately…", "de": "Sofort löschen …"]
        case .closeWindow: return ["en": "Close Window", "de": "Fenster schließen"]
        case .go: return ["en": "Go", "de": "Gehe zu"]
        case .enclosingFolder: return ["en": "Enclosing Folder", "de": "Übergeordneter Ordner"]
        case .sortBy: return ["en": "Sort By", "de": "Sortieren nach"]
        case .customizeToolbar: return ["en": "Customize Toolbar…", "de": "Symbolleiste anpassen …"]
        case .showToolbar: return ["en": "Show Toolbar", "de": "Symbolleiste einblenden"]
        case .showPathBar: return ["en": "Show Path Bar", "de": "Pfadleiste einblenden"]
        case .hidePathBar: return ["en": "Hide Path Bar", "de": "Pfadleiste ausblenden"]
        case .help: return ["en": "\(SevenZipBundle.productName) Help", "de": "\(SevenZipBundle.productName)-Hilfe"]
        // the "..." browse buttons of every dialog (MacForm)
        case .choose: return ["en": "Choose…", "de": "Wählen …"]
        case .combine: return ["en": "Combine", "de": "Zusammenfügen"]
        case .create: return ["en": "Create", "de": "Erstellen"]
        case .split: return ["en": "Split", "de": "Aufteilen"]
        case .passwordLabel: return ["en": "Password:", "de": "Passwort:"]
        // Compress Options: IDG_COMPRESS_NTFS 115 and the tri-state pop-ups' "not set" entry
        case .links: return ["en": "Links:", "de": "Verknüpfungen:"]
        case .defaultValue: return ["en": "Default (%1)", "de": "Standard (%1)"]
        // the Overwrite dialog as Finder asks (01b §4.15)
        case .replace: return ["en": "Replace", "de": "Ersetzen"]
        case .skip: return ["en": "Skip", "de": "Überspringen"]
        case .keepBoth: return ["en": "Keep Both", "de": "Beide behalten"]
        case .applyToAll: return ["en": "Apply to all", "de": "Für alle übernehmen"]
        case .alreadyExists: return ["en": "An item named “%1” already exists in this location.",
                                     "de": "Ein Objekt mit dem Namen „%1“ ist an diesem Ort bereits vorhanden."]
        case .existingItem: return ["en": "Existing item", "de": "Vorhandenes Objekt"]
        case .newItem: return ["en": "New item", "de": "Neues Objekt"]
        }
    }

    /// The language the menus are in: the loaded lang file's code, "en" when none is loaded.
    static var languageCode: String {
        let code = SZLang.shared.currentLanguageCode.lowercased()
        return code.isEmpty || code == "-" ? "en" : code
    }

    /// The Mac name in the current language; `windows` (the lang text of the Windows command)
    /// when this table has no entry for the language.
    func title(windows: @autoclosure () -> String) -> String {
        let code = Self.languageCode
        if let text = table[code] ?? table[String(code.prefix(2))] { return text }
        return windows()
    }

    /// The Mac name, English when the language has none (for items with no Windows counterpart).
    var title: String { title(windows: table["en"] ?? rawValue) }
}
