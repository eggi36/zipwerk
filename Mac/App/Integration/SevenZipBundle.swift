// SevenZipBundle.swift -- the product name and the bundle identifiers of the app and its
// extensions (Zipwerk; ai/history/zipwerk-plan.md), shared by every target. Foundation only.

import Foundation

/// The identifiers the bundles use, and the product's name, in one place.
enum SevenZipBundle {
    /// The product name the user sees (the app, menus, window and message-box titles, the Finder
    /// menu). The engine keeps its own name, 7-Zip, wherever the text means the engine.
    static let productName = "Zipwerk"

    static let app = "io.github.eggi36.zipwerk"
    static let finderSync = "io.github.eggi36.zipwerk.FinderSync"
    static let quickActionExtract = "io.github.eggi36.zipwerk.QuickActionExtract"
    static let quickActionCompress = "io.github.eggi36.zipwerk.QuickActionCompress"
    static let quickLook = "io.github.eggi36.zipwerk.QuickLook"

    /// The identifiers of "7-Zip for macOS" 1.x, the same app before the rename to Zipwerk
    /// (`LegacyMigration`). Read once to carry the user's settings over and to switch off that
    /// copy's extensions; never written.
    enum Legacy {
        /// Its name (a lang text's "7-Zip" would become the product name, so it is passed as an argument).
        static let name = "7-Zip for macOS"
        static let app = "com.yrambler2001.7zip"
        static let extensions = ["com.yrambler2001.7zip.FinderSync",
                                 "com.yrambler2001.7zip.QuickActionExtract",
                                 "com.yrambler2001.7zip.QuickActionCompress",
                                 "com.yrambler2001.7zip.QuickLook"]
    }

    /// `SEVENZIP_DEFAULTS_SUITE` (`NMacPrefs::kSuiteEnvVar`), honoured on every access so a test
    /// can switch domains mid-process.
    static let suiteEnvironmentVariable = "SEVENZIP_DEFAULTS_SUITE"

    /// The user's real home directory. `NSHomeDirectory()` is the container root inside a
    /// sandboxed extension (`~/Library/Containers/<id>/Data`), so the prefix is stripped.
    static var realHomeDirectory: String {
        let home = NSHomeDirectory()
        guard let range = home.range(of: "/Library/Containers/") else { return home }
        return String(home[home.startIndex..<range.lowerBound])
    }

    /// The containing `Zipwerk.app`, seen from an appex inside `Contents/PlugIns`.
    static var containingAppURL: URL {
        var url = Bundle.main.bundleURL
        while url.pathExtension == "appex" || url.lastPathComponent == "PlugIns"
            || url.lastPathComponent == "Contents" {
            url = url.deletingLastPathComponent()
        }
        return url
    }

    /// The preferences domain in use, exactly as `NMacPrefs::ApplicationID()` resolves it.
    static var preferencesDomain: String {
        if let env = ProcessInfo.processInfo.environment[suiteEnvironmentVariable], !env.isEmpty {
            return env
        }
        return app
    }

    /// The identifier of the **app**, as seen from whichever process is asking: its own identifier
    /// in the app, and the identifier with the last component dropped in an appex (an appex id is
    /// always `<app id>.<name>`, `ai/api/finder.md` section 7). The literal `app` is the
    /// fallback, so an unidentified bundle behaves exactly as before.
    ///
    /// This is what lets two copies built with different bundle identifiers coexist: everything
    /// instance-specific that is not derived from `SZ_STATE_DIR` is derived from here.
    static var runningAppIdentifier: String {
        guard let id = Bundle.main.bundleIdentifier else { return app }
        if Bundle.main.bundleURL.pathExtension == "appex" {
            let parent = id.split(separator: ".").dropLast().joined(separator: ".")
            return parent.isEmpty ? app : parent
        }
        return id
    }
}
