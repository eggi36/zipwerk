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
    case excludeMacFilesCompressing, excludeMacFilesExtracting
    case archiveNames, automatic, utf8Only
    case openRecent, clearMenu
    case details
    case destination, choose, intoNewFolder, pathsLabel, existingFiles, extractAction, showShort
    case saveAs, whereLabel, formatLabel, levelLabel, passwordLabel, verifyLabel, moreOptions, create
    case combine, split
    case links, defaultValue
    case replace, skip, keepBoth, applyToAll, alreadyExists, existingItem, newItem
    case benchmarkLog, addAction, keepBothAll
    case keptInTemporaryFolder, keptInTemporaryFolderMoveNow

    private var table: [String: String] {
        switch self {
        case .settings: return ["en": "Settings…", "de": "Einstellungen …"]
        case .benchmarkLog: return ["en": "Log", "de": "Protokoll"]
        case .addAction: return ["en": "Add", "de": "Hinzufügen"]
        case .keepBothAll: return ["en": "Keeps both files, for this and every later conflict",
                                   "de": "Behält beide Dateien, für diesen und jeden weiteren Konflikt"]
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
        case .openRecent: return ["en": "Open Recent", "de": "Zuletzt geöffnet"]
        case .clearMenu: return ["en": "Clear Menu", "de": "Einträge löschen"]
        case .help: return ["en": "\(SevenZipBundle.productName) Help", "de": "\(SevenZipBundle.productName)-Hilfe"]
        // Options > Settings (OptionsMacSettings.swift): no Windows counterpart.
        case .excludeMacFilesCompressing:
            return ["en": "Leave out Mac files when compressing (.DS_Store, ._*, __MACOSX)",
                    "de": "Beim Komprimieren Mac-Dateien weglassen (.DS_Store, ._*, __MACOSX)"]
        case .excludeMacFilesExtracting:
            return ["en": "Leave out Mac files when extracting (__MACOSX, ._*, .DS_Store)",
                    "de": "Beim Entpacken Mac-Dateien weglassen (__MACOSX, ._*, .DS_Store)"]
        // Options > Settings, the name encoding of legacy archives (ArchiveNameEncoding.swift).
        case .archiveNames: return ["en": "File names in old archives:", "de": "Dateinamen in alten Archiven:"]
        case .automatic: return ["en": "Automatic", "de": "Automatisch"]
        case .utf8Only: return ["en": "UTF-8 only", "de": "Nur UTF-8"]
        // The progress window's disclosure for the Windows values (01b §4.17)
        case .details: return ["en": "Details", "de": "Details"]
        // the Extract dialog's Mac labels (01b §4.25; the Windows texts are 3401, 3410, 3420, OK)
        case .destination: return ["en": "Destination:", "de": "Ziel:"]
        case .choose: return ["en": "Choose…", "de": "Wählen …"]
        case .intoNewFolder: return ["en": "Into new folder", "de": "In neuen Ordner"]
        case .pathsLabel: return ["en": "Paths:", "de": "Pfade:"]
        case .existingFiles: return ["en": "Existing files:", "de": "Vorhandene Dateien:"]
        case .extractAction: return ["en": "Extract", "de": "Entpacken"]
        case .showShort: return ["en": "Show", "de": "Zeigen"]
        // the Add to Archive dialog's Mac labels (01b §4.19; the Windows texts are 4001, 4003, 4004,
        // 3801, 3802 and OK)
        case .saveAs: return ["en": "Save As:", "de": "Sichern unter:"]
        case .whereLabel: return ["en": "Where:", "de": "Ort:"]
        case .formatLabel: return ["en": "Format:", "de": "Format:"]
        case .levelLabel: return ["en": "Level:", "de": "Stärke:"]
        case .passwordLabel: return ["en": "Password:", "de": "Passwort:"]
        case .verifyLabel: return ["en": "Verify:", "de": "Bestätigen:"]
        case .moreOptions: return ["en": "More Options", "de": "Weitere Optionen"]
        case .create: return ["en": "Create", "de": "Erstellen"]
        // the confirming buttons of Combine and Split (MacForm)
        case .combine: return ["en": "Combine", "de": "Zusammenfügen"]
        case .split: return ["en": "Split", "de": "Aufteilen"]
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
        // 3010 for an edit that could not be moved out of its temp folder (EditRecovery); 7zFM
        // always leaves it there, so there is no Windows text.
        case .keptInTemporaryFolder:
            return ["en": "This folder is temporary and macOS may delete it after a few days. Move the file somewhere safe.",
                    "de": "Dieser Ordner ist temporär und macOS kann ihn nach einigen Tagen löschen. Verschieben Sie die Datei an einen sicheren Ort."]
        case .keptInTemporaryFolderMoveNow:
            return ["en": "This folder is temporary and may be deleted the next time the app starts. Move the file somewhere safe now.",
                    "de": "Dieser Ordner ist temporär und kann beim nächsten Start der App gelöscht werden. Verschieben Sie die Datei jetzt an einen sicheren Ort."]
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
