// MacTermsLanguageTests.swift -- texts the 7-Zip lang files do not have stay in the app's language
// (the user's report, 2026-12-07: with German chosen, the app menu said "Hide Zipwerk", "Quit
// Zipwerk", "Services" and Options > Settings said "Reset All Settings...").
//
// The Mac names come from MacTerm (MacTerms.swift); the macOS additions with a lang ID (the theme
// 9900s, Reset 9960s, Quick Look 9970s) from LangMac/<code>.txt, which SZLang reads with the
// language.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class MacTermsLanguageTests: AppHostTestCase {

    /// Every Mac name has a German text, so a new one cannot be added in English only.
    func testEveryMacTermHasGerman() {
        for term in MacTerm.allCases {
            XCTAssertTrue(term.languages.isSuperset(of: ["en", "de"]), "MacTerm.\(term.rawValue) lacks en or de")
        }
    }

    /// The standard items of the app, Edit and Window menus follow the language (HIG "The menu bar").
    func testStandardMenuItemsFollowTheLanguage() {
        let services = NSApp.servicesMenu, windows = NSApp.windowsMenu, help = NSApp.helpMenu
        defer {
            useLanguage("-")
            NSApp.servicesMenu = services
            NSApp.windowsMenu = windows
            NSApp.helpMenu = help
        }
        useLanguage("de")
        let bar = MainMenu.build()
        let name = SevenZipBundle.productName
        let app = bar.items[0].submenu?.items.map(\.title) ?? []
        for title in ["Dienste", "\(name) ausblenden", "Andere ausblenden", "Alle einblenden", "\(name) beenden"] {
            XCTAssertTrue(app.contains(title), "app menu \(app) lacks \(title)")
        }
        let edit = bar.items[2].submenu?.items.map(\.title) ?? []
        for title in ["Widerrufen", "Wiederholen", "Ausschneiden", "Kopieren", "Einsetzen"] {
            XCTAssertTrue(edit.contains(title), "Edit menu \(edit) lacks \(title)")
        }
        let window = bar.items.compactMap(\.submenu).first { $0.items.contains { $0.action == #selector(NSWindow.performMiniaturize(_:)) } }
        XCTAssertEqual(window?.title, "Fenster")
        XCTAssertEqual(window?.items.first?.title, "Im Dock ablegen")

        let english = ["Services", "Hide \(name)", "Hide Others", "Show All", "Quit \(name)", "Undo", "Redo",
                       "Cut", "Copy", "Paste", "Window", "Minimize", "Zoom", "Bring All to Front"]
        var titles: [String] = []
        func walk(_ menu: NSMenu) {
            titles.append(menu.title)
            for item in menu.items {
                titles.append(item.title)
                if let sub = item.submenu { walk(sub) }
            }
        }
        walk(bar)
        XCTAssertEqual(titles.filter(english.contains), [], "English left in the German menu bar")
    }

    /// The macOS additions in Options > Settings, from LangMac/de.txt.
    func testSettingsAdditionsFollowTheLanguage() {
        defer { useLanguage("-") }
        useLanguage("de")
        XCTAssertEqual(SettingsReset.buttonTitle, "Alle Einstellungen zurücksetzen …")
        XCTAssertTrue(SettingsReset.questionText.contains(SevenZipBundle.productName), SettingsReset.questionText)
        XCTAssertFalse(SettingsReset.questionText.contains("7-Zip"), SettingsReset.questionText)
        XCTAssertEqual(AppTheme.labelText, "Erscheinungsbild:")
        XCTAssertEqual(AppTheme.dark.title, "Dunkel")
        XCTAssertEqual(Lang.text(PreviewLangID.checkbox, "Quick Look preview for archives"),
                       "Übersicht (Quick Look) für Archive")
        useLanguage("-")
        XCTAssertEqual(SettingsReset.buttonTitle, "Reset All Settings...")
        XCTAssertEqual(AppTheme.labelText, "Theme:")
    }

    /// The Info.plist texts Finder and macOS show (permission prompts, archive kinds, Services and
    /// Quick Action names) each have a German text in the matching de.lproj.
    func testInfoPlistTextsHaveGerman() throws {
        let root = try XCTUnwrap(TestPaths.repoRoot, "the worktree root was not found")
        func dictionary(_ path: String) throws -> [String: Any] {
            let data = try Data(contentsOf: URL(fileURLWithPath: root + path))
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], path)
        }
        let info = try dictionary("/Mac/App/Info.plist")
        let strings = try dictionary("/Mac/App/de.lproj/InfoPlist.strings")
        var english = info.keys.filter { $0.hasSuffix("UsageDescription") }
        english += (info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []).compactMap { $0["CFBundleTypeName"] as? String }
        english += (info["UTImportedTypeDeclarations"] as? [[String: Any]] ?? []).compactMap { $0["UTTypeDescription"] as? String }
        XCTAssertGreaterThan(english.count, 50)
        for key in english { XCTAssertNotNil(strings[key], "de.lproj/InfoPlist.strings lacks \"\(key)\"") }

        let services = try dictionary("/Mac/App/de.lproj/ServicesMenu.strings")
        for service in info["NSServices"] as? [[String: Any]] ?? [] {
            let title = try XCTUnwrap((service["NSMenuItem"] as? [String: String])?["default"])
            XCTAssertNotNil(services[title], "de.lproj/ServicesMenu.strings lacks \"\(title)\"")
        }
        for action in ["Extract", "Compress"] {
            let names = try dictionary("/Mac/QuickAction/\(action)/de.lproj/InfoPlist.strings")
            XCTAssertNotNil(names["CFBundleDisplayName"], action)
            XCTAssertNotNil(names["NSExtensionServiceFinderPreviewLabel"], action)
        }
    }

    /// Placeholders: "%1", "%2" in order.
    func testFormatFillsThePlaceholders() {
        defer { useLanguage("-") }
        useLanguage("de")
        XCTAssertEqual(MacTerm.finderExtOtherCopy.format(MacTerm.extensionOn.title, "/x"),
                       "Der Finder verwendet die Erweiterung einer anderen Kopie (ein): /x")
        XCTAssertTrue(LegacyMigration.trashQuestion(appPath: "/Applications/7-Zip.app").contains("/Applications/7-Zip.app"))
        XCTAssertTrue(LegacyMigration.trashQuestion(appPath: "/a").contains("Papierkorb"))
    }
}
