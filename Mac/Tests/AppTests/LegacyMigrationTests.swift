// LegacyMigrationTests.swift -- zipwerk: what the first launch of Zipwerk takes over from
// "7-Zip for macOS" 1.x (`LegacyMigration.swift`, ai/history/zipwerk-plan.md step 4). The decisions are
// pure; nothing here touches the user's real preferences domains.

import AppKit
import XCTest
@testable import SevenZipAppHost

final class LegacyMigrationTests: XCTestCase {

    private let legacySettings: [String: Any] = [
        "FM.Panels.numPanels": 2,
        "Options.CascadedMenu": true,
        "Options.ContextMenu": 0x1234,
        "Lang": "de",
        URLCommandToken.settingsKey: "old-secret",
        FirstLaunchIntegration.markerKey: true,
        QuickLookExtensionControl.firstLaunchMarkerKey: true,
        "NSWindow Frame Main": "0 0 100 100",
        "AppleLanguages": ["de"],
    ]

    func testCopiesTheUserSettingsIntoAnEmptyDomain() throws {
        let plan = try XCTUnwrap(LegacyMigration.plan(legacy: legacySettings, current: [:]))
        XCTAssertEqual(Set(plan.keys), ["FM.Panels.numPanels", "Options.CascadedMenu", "Options.ContextMenu", "Lang"])
        XCTAssertEqual(plan["Options.ContextMenu"] as? Int, 0x1234)
    }

    func testNeverCopiesTheSecretTheMarkersOrAppKitState() throws {
        let plan = try XCTUnwrap(LegacyMigration.plan(legacy: legacySettings, current: [:]))
        XCTAssertNil(plan[URLCommandToken.settingsKey], "each app makes its own URL secret")
        XCTAssertNil(plan[FirstLaunchIntegration.markerKey], "Zipwerk's own extensions must still be elected")
        XCTAssertNil(plan[QuickLookExtensionControl.firstLaunchMarkerKey])
        XCTAssertNil(plan["NSWindow Frame Main"])
        XCTAssertNil(plan["AppleLanguages"])
    }

    func testRunsOnce() {
        XCTAssertNil(LegacyMigration.plan(legacy: legacySettings, current: [LegacyMigration.markerKey: true]))
    }

    func testNeverOverwritesZipwerksOwnSettings() throws {
        let plan = try XCTUnwrap(LegacyMigration.plan(legacy: legacySettings, current: ["Lang": "fr"]))
        XCTAssertTrue(plan.isEmpty)
    }

    func testAppKitStateAloneDoesNotCountAsOwnSettings() throws {
        // A first launch may already have saved a window frame before the copy runs.
        let plan = try XCTUnwrap(LegacyMigration.plan(legacy: legacySettings,
                                                      current: ["NSWindow Frame Main": "1 1 2 2"]))
        XCTAssertFalse(plan.isEmpty)
    }

    func testNothingToDoWithoutOldSettings() throws {
        let plan = try XCTUnwrap(LegacyMigration.plan(legacy: [:], current: [:]))
        XCTAssertTrue(plan.isEmpty)
    }

    func testOnlyTheRealAppMigrates() {
        XCTAssertTrue(LegacyMigration.isRealApp(testSupport: false, xctestLoaded: false,
                                                bundleIdentifier: SevenZipBundle.app))
        XCTAssertFalse(LegacyMigration.isRealApp(testSupport: true, xctestLoaded: false,
                                                 bundleIdentifier: SevenZipBundle.app))
        XCTAssertFalse(LegacyMigration.isRealApp(testSupport: false, xctestLoaded: true,
                                                 bundleIdentifier: SevenZipBundle.app))
        XCTAssertFalse(LegacyMigration.isRealApp(testSupport: false, xctestLoaded: false,
                                                 bundleIdentifier: SevenZipBundle.app + "-host"))
        // This very process is a test host: the migration must not run here.
        XCTAssertFalse(LegacyMigration.isRealApp(testSupport: TestSupport.isEnabled,
                                                 xctestLoaded: NSClassFromString("XCTestCase") != nil,
                                                 bundleIdentifier: Bundle.main.bundleIdentifier))
    }

    func testAMigratedLaunchStillElectsZipwerksExtensions() {
        var env = FirstLaunchIntegration.Environment(
            testSupport: false, xctestLoaded: false, bundleIdentifier: SevenZipBundle.app,
            bundlePath: "/Applications/Zipwerk.app", homeDirectory: "/Users/x", hasEmbeddedAppex: true,
            markerSet: false, cascadedDefined: true)
        XCTAssertEqual(FirstLaunchIntegration.decide(env), .alreadyDone,
                       "without a migration, a defined CascadedMenu means the user already chose")
        env.migratedFromLegacy = true
        XCTAssertEqual(FirstLaunchIntegration.decide(env), .enable,
                       "the copied CascadedMenu came from 1.x; Zipwerk's own extensions still need electing")
        env.markerSet = true
        XCTAssertEqual(FirstLaunchIntegration.decide(env), .alreadyDone,
                       "the integration was off in 1.x: the migration set the marker, nothing is elected")
    }

    func testTheFollowUpWaitsForAnInstalledCopy() {
        let home = "/Users/x"
        XCTAssertTrue(LegacyMigration.shouldFinish(realApp: true, pending: true,
                                                   bundlePath: "/Applications/Zipwerk.app", home: home))
        XCTAssertTrue(LegacyMigration.shouldFinish(realApp: true, pending: true,
                                                   bundlePath: "/Users/x/Applications/Zipwerk.app", home: home))
        XCTAssertFalse(LegacyMigration.shouldFinish(realApp: true, pending: true,
                                                    bundlePath: "/Volumes/Zipwerk 2.0.0/Zipwerk.app", home: home),
                       "a launch from the disk image leaves it pending")
        XCTAssertFalse(LegacyMigration.shouldFinish(realApp: true, pending: false,
                                                    bundlePath: "/Applications/Zipwerk.app", home: home))
        XCTAssertFalse(LegacyMigration.shouldFinish(realApp: false, pending: true,
                                                    bundlePath: "/Applications/Zipwerk.app", home: home))
    }

    func testThePendingFlagIsNeverCopied() throws {
        let plan = try XCTUnwrap(LegacyMigration.plan(legacy: [LegacyMigration.pendingKey: true, "Lang": "de"],
                                                      current: [:]))
        XCTAssertEqual(Set(plan.keys), ["Lang"])
    }

    func testTheOldIdentifiersAreTheOnes1xUsed() {
        XCTAssertEqual(SevenZipBundle.Legacy.app, "com.yrambler2001.7zip")
        XCTAssertEqual(SevenZipBundle.Legacy.extensions,
                       ["com.yrambler2001.7zip.FinderSync", "com.yrambler2001.7zip.QuickActionExtract",
                        "com.yrambler2001.7zip.QuickActionCompress", "com.yrambler2001.7zip.QuickLook"])
    }

    func testTheTrashQuestionNamesTheAppAndThePath() {
        let text = LegacyMigration.trashQuestion(appPath: "/Applications/7-Zip.app")
        XCTAssertTrue(text.contains("/Applications/7-Zip.app"))
        XCTAssertTrue(text.contains(SevenZipBundle.productName))
        XCTAssertTrue(text.contains("Trash"))
    }
}
