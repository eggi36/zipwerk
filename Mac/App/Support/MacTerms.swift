// MacTerms.swift -- native-look: the macOS names of menu commands (HIG "The menu bar": Settings…,
// New Folder, Get Info, Move to Trash, Close Window, Go, Sort By ...).
//
// The 7-Zip lang files only have the Windows names, so the Mac names come from this table, in
// the languages it has; any other language keeps its own translation of the Windows name rather
// than fall back to English in the middle of a translated menu bar.

import Foundation
import SevenZipKit

enum MacTerm: String, CaseIterable {
    case settings, newTab, newFolder, newFile, getInfo, moveToTrash, deleteImmediately, closeWindow
    case go, enclosingFolder, sortBy, customizeToolbar, showToolbar, hideToolbar, showPathBar, hidePathBar, help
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
    case services, hideApp, hideOthers, showAll, quitApp
    case undo, redo, cut, copy, paste
    case window, minimize, zoom, bringAllToFront
    case openWith, showInFinder, quickLook, saveAsType
    case finderExtNotEmbedded, finderExtNotRegistered, finderExtEnabled, finderExtDisabled, finderExtOtherCopy
    case finderExtCannotTurnOn, finderExtCannotTurnOff, finderExtUseSettings
    case quickLookExtNotEmbedded, quickLookExtNotRegistered, quickLookExtEnabled, quickLookExtDisabled
    case quickLookExtOtherCopy, extensionOn, extensionOff
    case legacyTrashQuestion, legacyTrashFailed, noResult
    case newWindow, back, forward, noMailApp
    case extNoItems, extUnknownCommand, extNotAvailable, extNotReady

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
        case .hideToolbar: return ["en": "Hide Toolbar", "de": "Symbolleiste ausblenden"]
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
        // The standard macOS menu items (app, Edit, Window menus; HIG "The menu bar"), which 7zFM
        // does not have.
        case .services: return ["en": "Services", "de": "Dienste"]
        case .hideApp: return ["en": "Hide \(SevenZipBundle.productName)", "de": "\(SevenZipBundle.productName) ausblenden"]
        case .hideOthers: return ["en": "Hide Others", "de": "Andere ausblenden"]
        case .showAll: return ["en": "Show All", "de": "Alle einblenden"]
        case .quitApp: return ["en": "Quit \(SevenZipBundle.productName)", "de": "\(SevenZipBundle.productName) beenden"]
        case .undo: return ["en": "Undo", "de": "Widerrufen"]
        case .redo: return ["en": "Redo", "de": "Wiederholen"]
        case .cut: return ["en": "Cut", "de": "Ausschneiden"]
        case .copy: return ["en": "Copy", "de": "Kopieren"]
        case .paste: return ["en": "Paste", "de": "Einsetzen"]
        case .window: return ["en": "Window", "de": "Fenster"]
        case .minimize: return ["en": "Minimize", "de": "Im Dock ablegen"]
        case .zoom: return ["en": "Zoom", "de": "Zoomen"]
        case .bringAllToFront: return ["en": "Bring All to Front", "de": "Alle nach vorne bringen"]
        // the panel context menu's System submenu (PanelContextMenu) and the Save panel's type pop-up
        case .openWith: return ["en": "Open With", "de": "Öffnen mit"]
        case .showInFinder: return ["en": "Show in Finder", "de": "Im Finder zeigen"]
        case .quickLook: return ["en": "Quick Look", "de": "Übersicht"]
        case .saveAsType: return ["en": "Save as type:", "de": "Dateityp:"]
        // the tool tips of Options > 7-Zip "Integrate 7-Zip to shell context menu" and Options >
        // Settings "Quick Look preview" (FinderExtensionControl / QuickLookExtensionControl)
        case .finderExtNotEmbedded: return ["en": "This copy of \(SevenZipBundle.productName) has no Finder extension.",
                                            "de": "Diese Kopie von \(SevenZipBundle.productName) hat keine Finder-Erweiterung."]
        case .finderExtNotRegistered: return ["en": "The Finder extension is not registered.",
                                              "de": "Die Finder-Erweiterung ist nicht registriert."]
        case .finderExtEnabled: return ["en": "Finder uses this copy's extension: %1",
                                        "de": "Der Finder verwendet die Erweiterung dieser Kopie: %1"]
        case .finderExtDisabled: return ["en": "This copy's Finder extension is turned off.",
                                         "de": "Die Finder-Erweiterung dieser Kopie ist ausgeschaltet."]
        case .finderExtOtherCopy: return ["en": "Finder uses another copy's extension (%1): %2",
                                          "de": "Der Finder verwendet die Erweiterung einer anderen Kopie (%1): %2"]
        case .finderExtCannotTurnOn: return ["en": "The Finder extension could not be turned on.",
                                             "de": "Die Finder-Erweiterung konnte nicht eingeschaltet werden."]
        case .finderExtCannotTurnOff: return ["en": "The Finder extension could not be turned off.",
                                              "de": "Die Finder-Erweiterung konnte nicht ausgeschaltet werden."]
        case .finderExtUseSettings:
            return ["en": "Use System Settings > General > Login Items & Extensions > Finder.",
                    "de": "Verwenden Sie Systemeinstellungen > Allgemein > Anmeldeobjekte & Erweiterungen > Finder."]
        case .quickLookExtNotEmbedded: return ["en": "This copy of \(SevenZipBundle.productName) has no Quick Look extension.",
                                               "de": "Diese Kopie von \(SevenZipBundle.productName) hat keine Übersicht-Erweiterung (Quick Look)."]
        case .quickLookExtNotRegistered: return ["en": "The Quick Look extension is not registered yet.",
                                                 "de": "Die Übersicht-Erweiterung (Quick Look) ist noch nicht registriert."]
        case .quickLookExtEnabled: return ["en": "Quick Look uses this copy's extension: %1",
                                           "de": "Die Übersicht (Quick Look) verwendet die Erweiterung dieser Kopie: %1"]
        case .quickLookExtDisabled: return ["en": "This copy's Quick Look extension is turned off.",
                                            "de": "Die Übersicht-Erweiterung (Quick Look) dieser Kopie ist ausgeschaltet."]
        case .quickLookExtOtherCopy: return ["en": "Quick Look uses another copy's extension (%1): %2",
                                             "de": "Die Übersicht (Quick Look) verwendet die Erweiterung einer anderen Kopie (%1): %2"]
        case .extensionOn: return ["en": "on", "de": "ein"]
        case .extensionOff: return ["en": "off", "de": "aus"]
        // the one question after the move from 7-Zip for macOS 1.x (LegacyMigration)
        case .legacyTrashQuestion:
            return ["en": "\(SevenZipBundle.productName) replaces 7-Zip for macOS and has taken over its settings.\n\nThe old app is still installed:\n%1\n\nMove it to the Trash? Its Finder menu has been switched off either way.",
                    "de": "\(SevenZipBundle.productName) ersetzt 7-Zip for macOS und hat dessen Einstellungen übernommen.\n\nDie alte App ist noch installiert:\n%1\n\nIn den Papierkorb legen? Ihr Finder-Menü ist so oder so ausgeschaltet."]
        case .legacyTrashFailed: return ["en": "The old app could not be moved to the Trash: %1",
                                         "de": "Die alte App konnte nicht in den Papierkorb gelegt werden: %1"]
        // File > New Window and Go > Back / Forward (menu and toolbar): macOS additions
        case .newWindow: return ["en": "New Window", "de": "Neues Fenster"]
        case .back: return ["en": "Back", "de": "Zurück"]
        case .forward: return ["en": "Forward", "de": "Vorwärts"]
        // Compress and email with no mail service (CompressCommands.compose)
        case .noMailApp: return ["en": "No mail application is configured",
                                 "de": "Es ist keine E-Mail-App eingerichtet"]
        // the Finder extension's hand-over failures (CommandURL.ExtensionFailure, whose `message`
        // is the English the appexes keep: they do not link SevenZipKit)
        case .extNoItems:
            return ["en": "\(SevenZipBundle.productName) did not receive the selected items from Finder. Select the files again and retry.",
                    "de": "\(SevenZipBundle.productName) hat die ausgewählten Objekte nicht vom Finder erhalten. Wählen Sie die Dateien erneut aus und versuchen Sie es noch einmal."]
        case .extUnknownCommand:
            return ["en": "\(SevenZipBundle.productName) could not identify the menu command that was chosen. Open the menu again and retry.",
                    "de": "\(SevenZipBundle.productName) konnte den gewählten Menübefehl nicht erkennen. Öffnen Sie das Menü erneut und versuchen Sie es noch einmal."]
        case .extNotAvailable:
            return ["en": "This \(SevenZipBundle.productName) command is not available for the selected items.",
                    "de": "Dieser \(SevenZipBundle.productName)-Befehl ist für die ausgewählten Objekte nicht verfügbar."]
        case .extNotReady:
            return ["en": "\(SevenZipBundle.productName) has finished setting up its Finder integration. Choose the command again.",
                    "de": "\(SevenZipBundle.productName) hat die Finder-Integration fertig eingerichtet. Wählen Sie den Befehl erneut."]
        // OperationRunner: an operation that ended without an outcome
        case .noResult: return ["en": "The operation did not produce a result",
                                "de": "Der Vorgang hat kein Ergebnis geliefert"]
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

    /// The languages this table has a text in (tests: every term has German).
    var languages: Set<String> { Set(table.keys) }

    /// `title` with "%1", "%2" ... replaced by `arguments` (the lang files' own placeholders).
    /// One pass, so an argument that itself contains "%2" is left as it is.
    func format(_ arguments: String...) -> String {
        var text = ""
        var rest = Substring(title)
        while let percent = rest.firstIndex(of: "%") {
            text += rest[..<percent]
            let next = rest.index(after: percent)
            if next < rest.endIndex, let digit = rest[next].wholeNumberValue, digit >= 1, digit <= arguments.count {
                text += arguments[digit - 1]
                rest = rest[rest.index(after: next)...]
            } else {
                text += "%"
                rest = rest[next...]
            }
        }
        return text + rest
    }
}
