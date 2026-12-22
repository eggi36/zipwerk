// MacTermsLanguageTests.swift -- texts the 7-Zip lang files do not have stay in the app's language
// (the user's report, 2026-12-07: with German chosen, the app menu said "Hide Zipwerk", "Quit
// Zipwerk", "Services" and Options > Settings said "Reset All Settings...").
//
// The Mac names (MacTerm, MacTerms.swift: English there, lang IDs 10000 and up) and the other macOS
// additions with a lang ID (the theme 9900s, Reset 9960s, Quick Look 9970s, edited items 9990s) come from
// LangMac/<code>.txt, which SZLang reads with the language.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class MacTermsLanguageTests: AppHostTestCase {

    /// The lang ID of every Mac name is fixed and unique (translations name them).
    func testEveryMacTermHasItsOwnLangID() {
        XCTAssertEqual(MacTerm.idOrder.count, MacTerm.allCases.count)
        XCTAssertEqual(Set(MacTerm.idOrder), Set(MacTerm.allCases))
        // pinned, so a reordering of idOrder (which would swap translations) fails here
        XCTAssertEqual(MacTerm.settings.langID, 10_000)
        XCTAssertEqual(MacTerm.services.langID, 10_056)
        XCTAssertEqual(MacTerm.quickLook.langID, 10_072)
        XCTAssertEqual(MacTerm.legacyTrashQuestion.langID, 10_089)
        XCTAssertEqual(MacTerm.extNotReady.langID, 10_099)
        XCTAssertEqual(Set(MacTerm.allCases.map(\.langID)).count, MacTerm.allCases.count)
    }

    /// Every LangMac/<code>.txt has every Mac name, with the English text's placeholders, so a new
    /// term cannot be added in English only and a translation cannot drop a "%1".
    func testEveryLangMacFileHasEveryMacTerm() throws {
        defer { useLanguage("-") }
        let codes = try Self.langMacCodes()
        XCTAssertGreaterThanOrEqual(codes.count, 35, codes.description)
        func marks(_ text: String) -> [String] {
            let regex = try? NSRegularExpression(pattern: #"%\d|\{\d\}|\n"#)
            let range = NSRange(text.startIndex..., in: text)
            return (regex?.matches(in: text, range: range) ?? []).compactMap { Range($0.range, in: text).map { String(text[$0]) } }.sorted()
        }
        for code in codes {
            useLanguage(code)
            XCTAssertEqual(SZLang.shared.currentLanguageCode, code)
            for term in MacTerm.allCases {
                guard let text = SZLang.shared.translatedString(forID: term.langID) else {
                    XCTFail("LangMac/\(code).txt lacks MacTerm.\(term.rawValue) (\(term.langID))"); continue
                }
                XCTAssertEqual(marks(text), marks(term.english), "\(code) \(term.rawValue): \(text)")
                XCTAssertFalse(text.trimmingCharacters(in: .whitespaces).isEmpty, "\(code) \(term.rawValue)")
            }
            // the other macOS additions (theme, Reset, Quick Look) and the status bar sentence
            let others: [(UInt32, String)] = [(9900, "Theme:"), (9901, "System"), (9902, "Light"), (9903, "Dark"),
                                              (9960, "Reset All Settings..."), (9961, "Reset all settings?"),
                                              (9970, "Quick Look preview for archives"),
                                              (9972, ""), (9973, "{0}"), (9974, ""), (9975, ""), (9976, ""), (9977, ""),
                                              (9990, "{0}"), (9991, "{0}"), (9992, "{0}"),
                                              (10_100, "%1 %2"), (10_101, "%1"), (10_120, "%1 %2")]
                + StatusTerm.keys.dropFirst(3).compactMap { key in StatusTerm.langID(key).map { ($0, "%1") } }
            for (id, english) in others {
                let text = SZLang.shared.translatedString(forID: id)
                XCTAssertNotNil(text, "LangMac/\(code).txt lacks \(id)")
                XCTAssertEqual(marks(text ?? ""), marks(english), "\(code) \(id): \(text ?? "")")
            }
        }
    }

    /// Every language the app names in CFBundleLocalizations (Finder's languages) has a LangMac file.
    func testEveryBundleLocalizationHasALangMacFile() throws {
        let codes = try Self.langMacCodes()
        XCTAssertGreaterThanOrEqual(Self.bundleLocalizations().count, 36)
        for lproj in Self.bundleLocalizations() where lproj != "en" {
            XCTAssertTrue(codes.contains(Self.langCode(lproj: lproj)), "no LangMac file for \(lproj)")
        }
    }

    /// The 7-Zip lang codes of the bundled LangMac files.
    static func langMacCodes() throws -> [String] {
        let dir = try XCTUnwrap(Bundle(for: SZLang.self).path(forResource: "LangMac", ofType: nil), "LangMac is not bundled")
        return try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".txt") }
            .map { String($0.dropLast(4)) }.sorted()
    }

    static func bundleLocalizations() -> [String] {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String] ?? []
    }

    /// The 7-Zip lang code of an .lproj name (pt-BR, zh-Hans ...).
    static func langCode(lproj: String) -> String {
        ["pt-BR": "pt-br", "pt-PT": "pt", "zh-Hans": "zh-cn", "zh-Hant": "zh-tw"][lproj] ?? lproj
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

        // Every item: the German bar against the English one, item by item (the same structure).
        // A title that is the same in both is English left over, unless it is a word German uses
        // too or a name.
        useLanguage("-")
        let englishBar = MainMenu.build()
        var same: [String] = []
        func compare(_ german: NSMenu, _ english: NSMenu) {
            if german.title == english.title { same.append(german.title) }
            // Hidden items (IDM_VER_* 580-583, which Windows does not translate either) and items
            // with a digit (the timestamp formats, dates) are not English words.
            for (g, e) in zip(german.items, english.items)
            where !g.isSeparatorItem && !g.isHidden && !g.title.contains(where: \.isNumber) {
                if g.title == e.title { same.append(g.title) }
                if let gs = g.submenu, let es = e.submenu { compare(gs, es) }
            }
        }
        compare(bar, englishBar)
        let alike: Set<String> = [name, "", "CRC", "CRC-32", "CRC-64", "XXH64", "MD5", "SHA-1", "SHA-256",
                                  "SHA-384", "SHA-512", "SHA3-256", "BLAKE2sp", "*", "Details",
                                  "Benchmark", "Name", "UTC", "-",
                                  "NSMenuItem", "MainMenu", NSUserName(),
                                  (NSHomeDirectory() as NSString).lastPathComponent]
        XCTAssertEqual(Set(same).subtracting(alike), [], "English left in the German menu bar")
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
                       "Schnellansicht für Archive")
        useLanguage("-")
        XCTAssertEqual(SettingsReset.buttonTitle, "Reset All Settings...")
        XCTAssertEqual(AppTheme.labelText, "Theme:")
    }

    /// The Info.plist texts Finder and macOS show (permission prompts, archive kinds, Services and
    /// Quick Action names) have a text in the .lproj of every language CFBundleLocalizations names.
    func testInfoPlistTextsAreTranslated() throws {
        let root = try XCTUnwrap(TestPaths.repoRoot, "the worktree root was not found")
        func dictionary(_ path: String) throws -> [String: Any] {
            let data = try Data(contentsOf: URL(fileURLWithPath: root + path))
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], path)
        }
        let info = try dictionary("/Mac/App/Info.plist")
        var english = info.keys.filter { $0.hasSuffix("UsageDescription") }
        english += (info["CFBundleDocumentTypes"] as? [[String: Any]] ?? []).compactMap { $0["CFBundleTypeName"] as? String }
        english += (info["UTImportedTypeDeclarations"] as? [[String: Any]] ?? []).compactMap { $0["UTTypeDescription"] as? String }
        XCTAssertGreaterThan(english.count, 50)
        let titles = try (info["NSServices"] as? [[String: Any]] ?? []).map {
            try XCTUnwrap(($0["NSMenuItem"] as? [String: String])?["default"])
        }
        let languages = (info["CFBundleLocalizations"] as? [String] ?? []).filter { $0 != "en" }
        XCTAssertGreaterThanOrEqual(languages.count, 35)
        for lproj in languages {
            let strings = try dictionary("/Mac/App/\(lproj).lproj/InfoPlist.strings")
            for key in english {
                XCTAssertFalse((strings[key] as? String ?? "").isEmpty, "\(lproj).lproj/InfoPlist.strings lacks \"\(key)\"")
            }
            let services = try dictionary("/Mac/App/\(lproj).lproj/ServicesMenu.strings")
            for title in titles {
                XCTAssertFalse((services[title] as? String ?? "").isEmpty, "\(lproj).lproj/ServicesMenu.strings lacks \"\(title)\"")
            }
            for action in ["Extract", "Compress"] {
                let names = try dictionary("/Mac/QuickAction/\(action)/\(lproj).lproj/InfoPlist.strings")
                XCTAssertFalse((names["CFBundleDisplayName"] as? String ?? "").isEmpty, "\(lproj) \(action)")
                XCTAssertFalse((names["NSExtensionServiceFinderPreviewLabel"] as? String ?? "").isEmpty, "\(lproj) \(action)")
            }
        }
    }

    /// Show / Hide Toolbar leaves Settings' page bar alone: hidden, no other page could be chosen.
    func testToolbarItemIsOffForTheSettingsPageBar() throws {
        let settings = try XCTUnwrap(OptionsWindowController.shared.window)
        XCTAssertEqual(settings.toolbarStyle, .preference)
        XCTAssertFalse(AppDelegate.toolbarItemState(for: settings).enabled)
        XCTAssertFalse(AppDelegate.toolbarItemState(for: nil).enabled)
        let plain = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled],
                             backing: .buffered, defer: true)
        XCTAssertFalse(AppDelegate.toolbarItemState(for: plain).enabled, "no toolbar")
        plain.toolbar = NSToolbar(identifier: "test.toolbar")
        plain.toolbarStyle = .unified
        XCTAssertEqual(AppDelegate.toolbarItemState(for: plain).enabled, true)
        XCTAssertEqual(AppDelegate.toolbarItemState(for: plain).title, MacTerm.hideToolbar.title)
    }

    /// Placeholders: "%1", "%2" in order, in one pass (an argument's own "%2" stays).
    func testFormatFillsThePlaceholders() {
        XCTAssertEqual(MacTerm.finderExtOtherCopy.format("%2", "/p"), "Finder uses another copy's extension (%2): /p")
        XCTAssertEqual(MacTerm.newWindow.format("x"), "New Window")
        for failure in CommandURL.ExtensionFailure.allCases {
            XCTAssertEqual(URLCommands.text(of: failure), failure.message, "the English of \(failure) drifted")
        }
        defer { useLanguage("-") }
        useLanguage("de")
        XCTAssertEqual(MacTerm.finderExtOtherCopy.format(MacTerm.extensionOn.title, "/x"),
                       "Der Finder verwendet die Erweiterung einer anderen Kopie (ein): /x")
        XCTAssertTrue(LegacyMigration.trashQuestion(appPath: "/Applications/7-Zip.app").contains("/Applications/7-Zip.app"))
        XCTAssertTrue(LegacyMigration.trashQuestion(appPath: "/a").contains("Papierkorb"))
        XCTAssertTrue(LegacyMigration.trashQuestion(appPath: "/a").contains("ersetzt 7-Zip for macOS"), "the old name is not branded")
        XCTAssertTrue(LegacyMigration.trashQuestion(appPath: "/a").hasPrefix(SevenZipBundle.productName))
        for failure in CommandURL.ExtensionFailure.allCases {
            XCTAssertNotEqual(URLCommands.text(of: failure), failure.message, "\(failure) stays English")
        }
        XCTAssertEqual(MainWindowController.macExtraSpec(.szBack)?.label, "Zurück")
    }

    /// View > Show / Hide Toolbar is titled in the app's language by the app (not by AppKit, which
    /// uses the system language).
    func testToolbarItemIsTitledByTheApp() throws {
        defer { useLanguage("-") }
        useLanguage("de")
        let item = NSMenuItem(title: "", action: #selector(AppDelegate.toggleMacToolbar(_:)), keyEquivalent: "")
        let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
        _ = delegate.validateMenuItem(item)
        XCTAssertTrue([MacTerm.showToolbar.title, MacTerm.hideToolbar.title].contains(item.title), item.title)
        XCTAssertTrue(item.title.hasPrefix("Symbolleiste"), item.title)
        let services = NSApp.servicesMenu, windows = NSApp.windowsMenu, help = NSApp.helpMenu
        defer { NSApp.servicesMenu = services; NSApp.windowsMenu = windows; NSApp.helpMenu = help }
        var stack = MainMenu.build().items
        var actions: [Selector] = []
        while let next = stack.popLast() {
            if let action = next.action { actions.append(action) }
            stack += next.submenu?.items ?? []
        }
        XCTAssertTrue(actions.contains(#selector(AppDelegate.toggleMacToolbar(_:))))
        XCTAssertFalse(actions.contains(#selector(NSWindow.toggleToolbarShown(_:))), "an AppKit-titled toolbar item is back")
    }
}
