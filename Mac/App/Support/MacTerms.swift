// MacTerms.swift -- native-look: the macOS names of menu commands (HIG "The menu bar": Settings…,
// New Folder, Get Info, Move to Trash, Close Window, Go, Sort By ...).
//
// The 7-Zip lang files only have the Windows names, so the Mac names come from LangMac/<code>.txt
// (the English is here); a language without that file keeps its own translation of the Windows
// name rather than fall back to English in the middle of a translated menu bar.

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

    /// Where each term's text is in LangMac/<code>.txt: lang ID 10000 + its place here. The order
    /// is fixed, since the translations name these IDs; a new term goes at the end.
    static let idOrder: [MacTerm] = [
        .settings, .newTab, .newFolder, .newFile, .getInfo, .moveToTrash, .deleteImmediately, .closeWindow,
        .go, .enclosingFolder, .sortBy, .customizeToolbar, .showToolbar, .hideToolbar, .showPathBar,
        .hidePathBar, .help, .excludeMacFilesCompressing, .excludeMacFilesExtracting, .archiveNames,
        .automatic, .utf8Only, .openRecent, .clearMenu, .details, .destination, .choose, .intoNewFolder,
        .pathsLabel, .existingFiles, .extractAction, .showShort, .saveAs, .whereLabel, .formatLabel,
        .levelLabel, .passwordLabel, .verifyLabel, .moreOptions, .create, .combine, .split, .links,
        .defaultValue, .replace, .skip, .keepBoth, .applyToAll, .alreadyExists, .existingItem, .newItem,
        .benchmarkLog, .addAction, .keepBothAll, .keptInTemporaryFolder, .keptInTemporaryFolderMoveNow,
        .services, .hideApp, .hideOthers, .showAll, .quitApp, .undo, .redo, .cut, .copy, .paste, .window,
        .minimize, .zoom, .bringAllToFront, .openWith, .showInFinder, .quickLook, .saveAsType,
        .finderExtNotEmbedded, .finderExtNotRegistered, .finderExtEnabled, .finderExtDisabled,
        .finderExtOtherCopy, .finderExtCannotTurnOn, .finderExtCannotTurnOff, .finderExtUseSettings,
        .quickLookExtNotEmbedded, .quickLookExtNotRegistered, .quickLookExtEnabled, .quickLookExtDisabled,
        .quickLookExtOtherCopy, .extensionOn, .extensionOff, .legacyTrashQuestion, .legacyTrashFailed,
        .noResult, .newWindow, .back, .forward, .noMailApp, .extNoItems, .extUnknownCommand, .extNotAvailable,
        .extNotReady
    ]

    private static let ids = Dictionary(uniqueKeysWithValues: idOrder.enumerated().map { ($1, UInt32(10_000 + $0)) })

    /// The lang ID of the term in LangMac/<code>.txt; one no file has for a term missing from
    /// `idOrder` (not 0, which is "7-Zip" in every lang file), so it falls back to English.
    var langID: UInt32 { Self.ids[self] ?? .max }

    /// The English text: the language when none is loaded, and the reference for LangMac/<code>.txt.
    var english: String {
        switch self {
        case .settings: return "Settings…"
        case .benchmarkLog: return "Log"
        case .addAction: return "Add"
        case .keepBothAll: return "Keeps both files, for this and every later conflict"
        case .newTab: return "New Tab"
        case .newFolder: return "New Folder"
        case .newFile: return "New File"
        case .getInfo: return "Get Info"
        case .moveToTrash: return "Move to Trash"
        case .deleteImmediately: return "Delete Immediately…"
        case .closeWindow: return "Close Window"
        case .go: return "Go"
        case .enclosingFolder: return "Enclosing Folder"
        case .sortBy: return "Sort By"
        case .customizeToolbar: return "Customize Toolbar…"
        case .showToolbar: return "Show Toolbar"
        case .hideToolbar: return "Hide Toolbar"
        case .showPathBar: return "Show Path Bar"
        case .hidePathBar: return "Hide Path Bar"
        case .openRecent: return "Open Recent"
        case .clearMenu: return "Clear Menu"
        case .help: return "\(SevenZipBundle.productName) Help"
        // Options > Settings (OptionsMacSettings.swift): no Windows counterpart.
        case .excludeMacFilesCompressing:
            return "Leave out Mac files when compressing (.DS_Store, ._*, __MACOSX)"
        case .excludeMacFilesExtracting:
            return "Leave out Mac files when extracting (__MACOSX, ._*, .DS_Store)"
        // Options > Settings, the name encoding of legacy archives (ArchiveNameEncoding.swift).
        case .archiveNames: return "File names in old archives:"
        case .automatic: return "Automatic"
        case .utf8Only: return "UTF-8 only"
        // The progress window's disclosure for the Windows values (01b §4.17)
        case .details: return "Details"
        // the Extract dialog's Mac labels (01b §4.25; the Windows texts are 3401, 3410, 3420, OK)
        case .destination: return "Destination:"
        case .choose: return "Choose…"
        case .intoNewFolder: return "Into new folder"
        case .pathsLabel: return "Paths:"
        case .existingFiles: return "Existing files:"
        case .extractAction: return "Extract"
        case .showShort: return "Show"
        // the Add to Archive dialog's Mac labels (01b §4.19; the Windows texts are 4001, 4003, 4004,
        // 3801, 3802 and OK)
        case .saveAs: return "Save As:"
        case .whereLabel: return "Where:"
        case .formatLabel: return "Format:"
        case .levelLabel: return "Level:"
        case .passwordLabel: return "Password:"
        case .verifyLabel: return "Verify:"
        case .moreOptions: return "More Options"
        case .create: return "Create"
        // the confirming buttons of Combine and Split (MacForm)
        case .combine: return "Combine"
        case .split: return "Split"
        // Compress Options: IDG_COMPRESS_NTFS 115 and the tri-state pop-ups' "not set" entry
        case .links: return "Links:"
        case .defaultValue: return "Default (%1)"
        // the Overwrite dialog as Finder asks (01b §4.15)
        case .replace: return "Replace"
        case .skip: return "Skip"
        case .keepBoth: return "Keep Both"
        case .applyToAll: return "Apply to all"
        case .alreadyExists: return "An item named “%1” already exists in this location."
        case .existingItem: return "Existing item"
        case .newItem: return "New item"
        // 3010 for an edit that could not be moved out of its temp folder (EditRecovery); 7zFM
        // always leaves it there, so there is no Windows text.
        case .keptInTemporaryFolder:
            return "This folder is temporary and macOS may delete it after a few days. Move the file somewhere safe."
        // The standard macOS menu items (app, Edit, Window menus; HIG "The menu bar"), which 7zFM
        // does not have.
        case .services: return "Services"
        case .hideApp: return "Hide \(SevenZipBundle.productName)"
        case .hideOthers: return "Hide Others"
        case .showAll: return "Show All"
        case .quitApp: return "Quit \(SevenZipBundle.productName)"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .cut: return "Cut"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .window: return "Window"
        case .minimize: return "Minimize"
        case .zoom: return "Zoom"
        case .bringAllToFront: return "Bring All to Front"
        // the panel context menu's System submenu (PanelContextMenu) and the Save panel's type pop-up
        case .openWith: return "Open With"
        case .showInFinder: return "Show in Finder"
        case .quickLook: return "Quick Look"
        case .saveAsType: return "Save as type:"
        // the tool tips of Options > Zipwerk "Integrate Zipwerk to shell context menu" and Options >
        // Settings "Quick Look preview" (FinderExtensionControl / QuickLookExtensionControl)
        case .finderExtNotEmbedded: return "This copy of \(SevenZipBundle.productName) has no Finder extension."
        case .finderExtNotRegistered: return "The Finder extension is not registered."
        case .finderExtEnabled: return "Finder uses this copy's extension: %1"
        case .finderExtDisabled: return "This copy's Finder extension is turned off."
        case .finderExtOtherCopy: return "Finder uses another copy's extension (%1): %2"
        case .finderExtCannotTurnOn: return "The Finder extension could not be turned on."
        case .finderExtCannotTurnOff: return "The Finder extension could not be turned off."
        case .finderExtUseSettings:
            return "Use System Settings > General > Login Items & Extensions > Finder."
        case .quickLookExtNotEmbedded: return "This copy of \(SevenZipBundle.productName) has no Quick Look extension."
        case .quickLookExtNotRegistered: return "The Quick Look extension is not registered yet."
        case .quickLookExtEnabled: return "Quick Look uses this copy's extension: %1"
        case .quickLookExtDisabled: return "This copy's Quick Look extension is turned off."
        case .quickLookExtOtherCopy: return "Quick Look uses another copy's extension (%1): %2"
        case .extensionOn: return "on"
        case .extensionOff: return "off"
        // the one question after the move from 7-Zip for macOS 1.x (LegacyMigration)
        case .legacyTrashQuestion:
            return "\(SevenZipBundle.productName) replaces %2 and has taken over its settings.\n\nThe old app is still installed:\n%1\n\nMove it to the Trash? Its Finder menu has been switched off either way."
        case .legacyTrashFailed: return "The old app could not be moved to the Trash: %1"
        // File > New Window and Go > Back / Forward (menu and toolbar): macOS additions
        case .newWindow: return "New Window"
        case .back: return "Back"
        case .forward: return "Forward"
        // Compress and email with no mail service (CompressCommands.compose)
        case .noMailApp: return "No mail application is configured"
        // the Finder extension's hand-over failures (CommandURL.ExtensionFailure, whose `message`
        // is the English the appexes keep: they do not link SevenZipKit)
        case .extNoItems:
            return "\(SevenZipBundle.productName) did not receive the selected items from Finder. Select the files again and retry."
        case .extUnknownCommand:
            return "\(SevenZipBundle.productName) could not identify the menu command that was chosen. Open the menu again and retry."
        case .extNotAvailable:
            return "This \(SevenZipBundle.productName) command is not available for the selected items."
        case .extNotReady:
            return "\(SevenZipBundle.productName) has finished setting up its Finder integration. Choose the command again."
        // OperationRunner: an operation that ended without an outcome
        case .noResult: return "The operation did not produce a result"
        case .keptInTemporaryFolderMoveNow:
            return "This folder is temporary and may be deleted the next time the app starts. Move the file somewhere safe now."
        }
    }

    /// The language the menus are in: the loaded lang file's code, "en" when none is loaded.
    static var languageCode: String {
        let code = SZLang.shared.currentLanguageCode.lowercased()
        return code.isEmpty || code == "-" ? "en" : code
    }

    /// The Mac name in the current language, from LangMac/<code>.txt (SZLang reads it with the
    /// lang file, and puts the product name for "7-Zip"); `windows` (the lang text of the Windows
    /// command) when that file has no text for it.
    func title(windows: @autoclosure () -> String) -> String {
        if Self.languageCode == "en" { return english }
        return SZLang.shared.translatedString(forID: langID) ?? windows()
    }

    /// The Mac name, English when the language has none (for items with no Windows counterpart).
    var title: String { title(windows: english) }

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
