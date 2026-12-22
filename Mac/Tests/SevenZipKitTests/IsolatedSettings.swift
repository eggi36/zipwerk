// IsolatedSettings.swift -- a settings domain of its own for one unit test, so that a test which
// writes settings never touches the user's (docs/PRINCIPLES.md, "Tests do not depend on the Mac
// they run on").

import XCTest
import SevenZipKit

extension XCTestCase {

    /// Points `SEVENZIP_DEFAULTS_SUITE` at a plist of this test's own until the test ends, then puts
    /// the previous value back and removes the plist. Returns the domain, which
    /// `SZSettings.applicationID` and the engine-side accessors now resolve to.
    @discardableResult
    func useIsolatedSettings() -> String {
        let name = SZSettingsSuiteEnvironmentVariable
        let previous = getenv(name).map { String(cString: $0) }
        let path = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("settings-\(UUID().uuidString).plist")
        setenv(name, path, 1)
        addTeardownBlock {
            if let previous { setenv(name, previous, 1) } else { unsetenv(name) }
            try? FileManager.default.removeItem(atPath: path)
        }
        return path
    }
}
