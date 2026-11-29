// LegacyMigration.swift -- zipwerk: the first launch of Zipwerk takes over from "7-Zip for macOS"
// 1.x, the same app under its old name and bundle identifier (`com.yrambler2001.7zip`,
// ai/zipwerk-plan.md step 4). macOS sees two different apps, so nothing carries over by itself.
//
// Once, on the first launch of the real app:
//
//  1. **Settings** (`copySettingsIfNeeded`, before anything reads a setting): every value of the
//     old preferences domain is copied into Zipwerk's, unless Zipwerk already has settings of its
//     own. Left out: the URL secret (each app makes its own), the one-time integration markers (so
//     Zipwerk's first launch elects its own extensions) and AppKit's own window state. The old
//     domain is read only, never changed: the way back stays open.
//  2. **After launch** (`finishAfterLaunch`), once step 1 copied something, on the first launch from
//     `/Applications` or `~/Applications` (a launch from the disk image leaves it pending, as
//     `FirstLaunchIntegration` defers):
//     * a Finder integration or Quick Look preview the user had switched off in 1.x stays off;
//     * the old copy's four extensions are elected "ignore", so Finder shows one menu, not two;
//     * every archive type whose default app was the old copy now opens in Zipwerk;
//     * when the old app is still installed, one question offers to move it to the Trash.
//
// The marker `Migration.FromLegacy` makes step 1 happen once, `Migration.FromLegacy.Pending` keeps
// step 2 until an installed launch has done it. Never in a test instance.

import AppKit

enum LegacyMigration {

    /// Present once the migration ran (whether or not there was anything to copy).
    static let markerKey = "Migration.FromLegacy"

    /// Present while step 2 still has to run (the settings were copied, no installed launch yet).
    static let pendingKey = "Migration.FromLegacy.Pending"

    /// Set by `finishAfterLaunch` when it ran in this launch: Zipwerk's own extensions are elected
    /// even though the copied settings define CascadedMenu (`FirstLaunchIntegration.decide`).
    private(set) static var finishedThisLaunch = false

    // MARK: - Pure decisions (tested)

    /// Keys that are never copied.
    static func isExcluded(_ key: String) -> Bool {
        if key == URLCommandToken.settingsKey { return true }
        if key == FirstLaunchIntegration.markerKey || key == QuickLookExtensionControl.firstLaunchMarkerKey { return true }
        if key == markerKey || key == pendingKey { return true }
        // AppKit's and the system's own state (window frames, NSNavPanel..., Apple...).
        return key.hasPrefix("NS") || key.hasPrefix("Apple") || key.hasPrefix("com.apple.")
    }

    /// What to copy: nil when the migration already ran; empty when there is nothing to do (no
    /// old settings, or Zipwerk already has settings of its own, which are never overwritten).
    static func plan(legacy: [String: Any], current: [String: Any]) -> [String: Any]? {
        if current[markerKey] != nil { return nil }
        if current.keys.contains(where: { !isExcluded($0) }) { return [:] }
        return legacy.filter { !isExcluded($0.key) }
    }

    /// Whether this process is the real app (not a test host, probe or XCTest run).
    static func isRealApp(testSupport: Bool, xctestLoaded: Bool, bundleIdentifier: String?) -> Bool {
        !testSupport && !xctestLoaded && bundleIdentifier == SevenZipBundle.app
    }

    // MARK: - Step 1: settings

    /// In `applicationWillFinishLaunching`, after test support and before anything reads a setting.
    static func copySettingsIfNeeded() {
        guard isRealApp(testSupport: TestSupport.isEnabled,
                        xctestLoaded: NSClassFromString("XCTestCase") != nil,
                        bundleIdentifier: Bundle.main.bundleIdentifier) else { return }
        let domain = SevenZipBundle.preferencesDomain
        guard let values = plan(legacy: allValues(SevenZipBundle.Legacy.app), current: allValues(domain))
        else { return }
        for (key, value) in values {
            CFPreferencesSetValue(key as CFString, value as CFPropertyList, domain as CFString,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        CFPreferencesSetValue(markerKey as CFString, true as CFPropertyList, domain as CFString,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if !values.isEmpty {
            CFPreferencesSetValue(pendingKey as CFString, true as CFPropertyList, domain as CFString,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if !values.isEmpty {
            NSLog("Zipwerk: took over %ld settings from %@", values.count, SevenZipBundle.Legacy.app)
        }
    }

    private static func allValues(_ domain: String) -> [String: Any] {
        let keys = CFPreferencesCopyKeyList(domain as CFString, kCFPreferencesCurrentUser,
                                            kCFPreferencesAnyHost) as? [String] ?? []
        guard !keys.isEmpty else { return [:] }
        return CFPreferencesCopyMultiple(keys as CFArray, domain as CFString, kCFPreferencesCurrentUser,
                                         kCFPreferencesAnyHost) as? [String: Any] ?? [:]
    }

    // MARK: - Step 2: after launch

    /// Whether step 2 runs now: settings were copied and not yet followed up, from an installed copy.
    static func shouldFinish(realApp: Bool, pending: Bool, bundlePath: String, home: String) -> Bool {
        realApp && pending && FirstLaunchIntegration.isInstalledLocation(bundlePath, home: home)
    }

    /// In the didFinishLaunching block, before `FirstLaunchIntegration.runIfNeeded()`.
    static func finishAfterLaunch() {
        let realApp = isRealApp(testSupport: TestSupport.isEnabled,
                                xctestLoaded: NSClassFromString("XCTestCase") != nil,
                                bundleIdentifier: Bundle.main.bundleIdentifier)
        guard shouldFinish(realApp: realApp, pending: Settings.hasKey(pendingKey),
                           bundlePath: Bundle.main.bundlePath, home: NSHomeDirectory()) else { return }
        Settings.removeKey(pendingKey)
        finishedThisLaunch = true

        // A Finder integration / preview the user had switched off stays off: its marker says
        // "already decided", so the first-launch election leaves it alone.
        let finder = legacyElection(SevenZipBundle.Legacy.extensions[0])
        if let finder, !finder.isEnabled { Settings.setBool(true, FirstLaunchIntegration.markerKey) }
        let quickLook = legacyElection(SevenZipBundle.Legacy.extensions[3])
        if let quickLook, !quickLook.isEnabled { Settings.setBool(true, QuickLookExtensionControl.firstLaunchMarkerKey) }
        Settings.synchronize()

        // One Finder menu, not two: the old copy's extensions are elected "ignore".
        FinderExtensionControl.launchQueue.async {
            for identifier in SevenZipBundle.Legacy.extensions {
                _ = FinderExtensionControl.runner(["-e", "ignore", "-i", identifier])
            }
        }

        takeOverFileTypes()

        // The question waits until the main window is up.
        DispatchQueue.main.async { offerToTrashLegacyApp() }
    }

    /// The registration PlugInKit reports for one of the old copy's extensions, nil when none.
    private static func legacyElection(_ identifier: String) -> FinderExtensionControl.Registration? {
        let output = FinderExtensionControl.runner(["-m", "-D", "-A", "-v", "-i", identifier]).output
        return FinderExtensionControl.parse(output, identifier: identifier).first
    }

    /// Every archive type the old copy opened by default now opens in Zipwerk.
    private static func takeOverFileTypes() {
        let workspace = NSWorkspace.shared
        for type in FileTypes.all {
            guard let ut = type.utType, let handler = workspace.urlForApplication(toOpen: ut),
                  Bundle(url: handler)?.bundleIdentifier == SevenZipBundle.Legacy.app else { continue }
            workspace.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: ut) { error in
                if let error { NSLog("Zipwerk: .%@ stays with the old app: %@", type.ext, error.localizedDescription) }
            }
        }
    }

    /// The old app, when Launch Services still knows a copy that exists.
    static func legacyAppURL() -> URL? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: SevenZipBundle.Legacy.app),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// The text of the one question (tested for its wording).
    static func trashQuestion(appPath: String) -> String {
        "\(SevenZipBundle.productName) replaces 7-Zip for macOS and has taken over its settings.\n\n"
            + "The old app is still installed:\n\(appPath)\n\n"
            + "Move it to the Trash? Its Finder menu has been switched off either way."
    }

    private static func offerToTrashLegacyApp() {
        guard let url = legacyAppURL() else { return }
        let answer = WinMessageBox.run(trashQuestion(appPath: url.path), caption: SevenZipBundle.productName,
                                       buttons: .yesNo, icon: .question, owner: NSApp.mainWindow)
        guard answer == .yes else { return }
        NSWorkspace.shared.recycle([url]) { _, error in
            if let error {
                DispatchQueue.main.async {
                    ErrorAlert.present("The old app could not be moved to the Trash: \(error.localizedDescription)",
                                       on: NSApp.mainWindow)
                }
            }
        }
    }
}
