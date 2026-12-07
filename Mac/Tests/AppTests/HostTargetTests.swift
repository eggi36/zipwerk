// HostTargetTests.swift -- the properties of the app-hosted target itself, asserted rather than
// assumed: an app-hosted test that quietly writes the developer's preferences, or that runs off the
// main thread, would be worse than no test at all.

import AppKit
import SevenZipKit
import XCTest
@testable import SevenZipAppHost

final class HostTargetTests: AppHostTestCase {

    /// The host app is a real 7-Zip process: it saves `FM.Position`, `FM.Columns.<type>`,
    /// `FM.Panels.splitterPos` and the rest when it quits, and these tests change those values on
    /// purpose. So its settings domain must be a throwaway plist, never
    /// `io.github.eggi36.zipwerk` (`AppHostTestCase.isolatedFromRealSettings`).
    func testSettingsAreIsolatedFromTheRealDomain() {
        XCTAssertTrue(SZSettings.usesOverrideSuite, "the app is using its real preferences domain")
        let domain = SZSettings.applicationID
        XCTAssertNotEqual(domain, "io.github.eggi36.zipwerk")
        XCTAssertTrue(domain.hasPrefix("/"), "the domain should be a plist path, not a name: \(domain)")
        // A write really does land in that file and not in the real domain.
        let key = "FM.FastUiIsolationProbe"
        SZSettings.setString("1", forKey: key)
        SZSettings.synchronize()
        defer { SZSettings.setString(nil, forKey: key) }   // nil removes
        let plist = (try? Data(contentsOf: URL(fileURLWithPath: domain)))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil) }
        XCTAssertEqual((plist as? [String: Any])?[key] as? String, "1",
                       "the write did not reach \(domain)")
    }

    /// XCTest runs these cases on the main thread, which is the only thread any of the app's
    /// windows, panels and dialogs may be touched from.
    func testCasesRunOnTheMainThread() {
        XCTAssertTrue(Thread.isMainThread)
        XCTAssertNotNil(NSApp.mainMenu, "the host app finished launching before the tests ran")
    }

    /// The three test-only app copies must claim **nothing** on this machine. macOS registers an app
    /// bundle with Launch Services the moment it is launched, and `NSWorkspace.open(URL)` hands a
    /// `zipwerk://` URL to whichever registered bundle owns the scheme -- with the probes registered
    /// that turned out to be a probe, and eleven UI tests of another scope that used an unaimed
    /// `NSWorkspace.open` were answered by it and failed (`ai/api/resetcmd.md` section 5). So the
    /// copies use `Mac/Tests/AppVariants/Info.plist`, which is `Mac/App/Info.plist` with the URL
    /// schemes, the 52 document types, their 35 type declarations and the five Services removed --
    /// and nothing else. This fails if either half drifts.
    func testTheVariantInfoPlistMatchesTheApps() throws {
        let root = try XCTUnwrap(TestPaths.repoRoot, "the worktree root was not found")
        let app = try plist(root + "/Mac/App/Info.plist")
        let variant = try plist(root + "/Mac/Tests/AppVariants/Info.plist")
        let claims = ["CFBundleURLTypes", "CFBundleDocumentTypes", "NSServices",
                      "UTImportedTypeDeclarations", "UTExportedTypeDeclarations"]
        for key in claims {
            XCTAssertNil(variant[key], "a test-only copy of the app must not declare \(key)")
        }
        // The running host app is one of those copies, so the claims are gone from *this* process too.
        for key in claims {
            XCTAssertNil(Bundle.main.infoDictionary?[key],
                         "the host app declares \(key); it is not built from the variant plist")
        }
        let expected = Set(app.keys).subtracting(claims)
        XCTAssertEqual(Set(variant.keys), expected,
                       "regenerate with: python3 - <<'PY'  (see the comment in "
                       + "Mac/Tests/AppVariants/Info.plist; strip \(claims) from Mac/App/Info.plist)")
        for key in expected where !(variant[key] as? String ?? "").hasPrefix("$(") {
            XCTAssertEqual(String(describing: variant[key] ?? ""), String(describing: app[key] ?? ""),
                           "\(key) drifted between Mac/App/Info.plist and the variant plist")
        }
    }

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let any = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(any as? [String: Any], "not a plist dictionary: \(path)")
    }

    /// The fixtures and the screenshot directory resolve, so the sweeps have something to work with
    /// and their PNGs land in the report directory rather than in a temporary folder.
    func testPathsResolve() {
        XCTAssertTrue(FileManager.default.fileExists(atPath: TestPaths.fixture("test.7z")),
                      "fixtures at \(TestPaths.fixtures)")
        XCTAssertNotNil(TestPaths.repoRoot, "the worktree root was not found")
        XCTAssertTrue(TestPaths.screenshots.hasSuffix("Mac/build/screenshots"),
                      "screenshots go to \(TestPaths.screenshots)")
    }

    /// Opening and closing windows leaves no worker thread behind. With AppKit's automatic window
    /// animations on, each order-in / close of a window ran an `_NSWindowTransformAnimation` in
    /// threaded mode on a GCD worker, and in the host process many never ended: once the 64
    /// workers of the pool were taken, a `DispatchQueue.global().async` block never ran
    /// (MacFilesPanelTests' `offMain`, in the full run only). `AppHostTestCase.windowAnimationsOff`
    /// turns them off. Plain windows, so the app's own `InactiveWindowAnimations` cannot hide a
    /// regression here (and no main window saves its state into the settings).
    func testClosingWindowsLeavesNoThreadBehind() {
        XCTAssertEqual(UserDefaults.standard.object(forKey: "NSAutomaticWindowAnimationsEnabled") as? Bool, false)
        assertNoThreadLeft {
            for _ in 0..<20 {
                let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 120),
                                      styleMask: [.titled, .closable], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.makeKeyAndOrderFront(nil)
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
                window.close()
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            }
        }
    }
}
