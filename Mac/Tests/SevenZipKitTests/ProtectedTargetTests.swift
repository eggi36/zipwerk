// ProtectedTargetTests.swift -- what `URLCommandPolicy` cannot see before a command starts is
// checked while the engine writes (`SZExtractOptions.protectedPathTest`): a link that is already in
// the output folder and leads into `~/Library`, and an output folder whose name is stored in the
// archive (the partition of a disk image). The upstream patch is `Apple_IsRefused` in
// CPP/7zip/UI/Common/ArchiveExtractCallback.cpp and Extract.cpp (Mac/docs/upstream-patches.md).
//
// Every test asks the policy first, with the command line of the Finder menu, and extracts with the
// options `CommandExecutor` would set. The home folder is a temporary one.

import XCTest
import SevenZipKit

final class ProtectedTargetTests: XCTestCase {

    private let fm = FileManager.default
    private var home = ""
    private var downloads = ""
    private var agents = ""
    private var policy: URLCommandPolicy!

    override func setUpWithError() throws {
        useIsolatedSettings()
        let temp = try XCTUnwrap(URLCommandPolicy.realPath(NSTemporaryDirectory()))
        home = temp + "/sz-protected-\(UUID().uuidString)"
        downloads = home + "/Downloads"
        agents = home + "/Library/LaunchAgents"
        for folder in [downloads, agents, home + "/Documents"] {
            try fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }
        policy = URLCommandPolicy(homeDirectory: home, listFileDirectories: [])
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(atPath: home)
    }

    // MARK: - Archives

    private struct Item {
        var name: String
        var type: Character = "0"          // ustar: 0 file, 1 hard link, 5 folder
        var link = ""
        var mode = 0o644
    }

    private func tar(_ items: [Item]) -> Data {
        var out = Data()
        for item in items {
            let body = item.type == "0" ? Data("planted".utf8) : Data()
            var header = [UInt8](repeating: 0, count: 512)
            func put(_ text: String, at offset: Int) { for (i, byte) in text.utf8.enumerated() { header[offset + i] = byte } }
            // A name of more than 100 bytes goes into two fields, split at a "/".
            let long = item.name.utf8.count > 100
            put(long ? (item.name as NSString).lastPathComponent : item.name, at: 0)
            if long { put((item.name as NSString).deletingLastPathComponent, at: 345) }
            put(String(format: "%07o", item.mode), at: 100)
            put("0000000", at: 108)
            put("0000000", at: 116)
            put(String(format: "%011o", body.count), at: 124)
            put("00000000000", at: 136)
            put("        ", at: 148)
            put(String(item.type), at: 156)
            put(item.link, at: 157)
            put("ustar", at: 257)
            put("00", at: 263)
            put(String(format: "%06o", header.reduce(0) { $0 + Int($1) }) + "\0 ", at: 148)
            out.append(contentsOf: header)
            out.append(body)
            out.append(Data(count: (512 - body.count % 512) % 512))
        }
        out.append(Data(count: 1024))
        return out
    }

    /// An Apple Partition Map with one partition, which the engine opens as the archive in it.
    private func partitioned(_ data: Data, name: String) -> Data {
        func big32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (24 - 8 * $0)) } }
        let blocks = data.count / 512
        var driver = [UInt8](repeating: 0, count: 512)
        driver.replaceSubrange(0..<8, with: Array("ER".utf8) + [2, 0] + big32(blocks + 2))
        var map = [UInt8](repeating: 0, count: 512)
        map.replaceSubrange(0..<2, with: Array("PM".utf8))
        map.replaceSubrange(4..<16, with: big32(1) + big32(2) + big32(blocks))
        map.replaceSubrange(16..<(16 + name.utf8.count), with: Array(name.utf8))
        map.replaceSubrange(48..<57, with: Array("Apple_HFS".utf8))
        map.replaceSubrange(0x58..<0x5C, with: big32(3))
        return Data(driver) + Data(map) + data
    }

    private func write(_ data: Data, to path: String) throws { try data.write(to: URL(fileURLWithPath: path)) }

    private func link(_ path: String, to target: String) throws {
        try fm.createSymbolicLink(atPath: path, withDestinationPath: target)
    }

    // MARK: - The command

    /// What the Finder command `verb` does with `archives`, checked while it runs unless `checked`
    /// is false.
    private func run(_ verb: String, _ archives: [String], checked: Bool = true,
                     pathMode: SZExtractPathMode = .fullPaths) throws -> SZExtractResult {
        let selection = FinderSelection(paths: archives, directoryFlags: archives.map { _ in false })
        let command = try XCTUnwrap(FinderMenuModel.command(verb: verb, selection: selection))
        guard case .allow(let argv, _) = policy.evaluate(argv: command.argv(for: archives).argv, temporaryFiles: []) else {
            throw NSError(domain: "the policy refused \(verb)", code: 1)
        }
        let output = try XCTUnwrap(argv.first { $0.hasPrefix("-o") }).dropFirst(2)
        let target = try XCTUnwrap(ExtractTarget.resolve(String(output), archives: archives))
        let options = SZExtractOptions()
        options.outputDirectory = target.directory
        options.outDirMode = try XCTUnwrap(SZExtractOutDirMode(rawValue: target.mode.rawValue))
        options.overwriteMode = .overwrite
        options.pathMode = pathMode
        options.eliminateDuplicateRoot = NSNumber(value: argv.contains("-spe"))
        if checked {
            let policy = try XCTUnwrap(self.policy.whileExtracting(chosen: nil))
            options.protectedPathTest = { policy.refusesWriting(to: $0, isOutputFolder: $1) }
        }
        let outcome: Result<SZExtractResult?, Error> = try offMain {
            do { return .success(try SZArchiveExtractor.extractArchives(at: archives, options: options, progress: nil)) }
            catch { return .failure(error) }
        }
        // Not inside XCTUnwrap, which would record an error a test expects as its failure.
        let result = try outcome.get()
        return try XCTUnwrap(result)
    }

    private func names(_ folder: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).sorted() }

    // MARK: - A link in the output folder

    func testNothingIsWrittenThroughALinkIntoAProtectedFolder() throws {
        try fm.createDirectory(atPath: downloads + "/deep/er", withIntermediateDirectories: true)
        try link(downloads + "/x", to: "../Library")
        try link(downloads + "/deep/er/y", to: agents)
        try link(downloads + "/chain", to: "x")
        try link(downloads + "/up", to: "..")
        let archive = downloads + "/a.tar"
        try write(tar([Item(name: "x/LaunchAgents/1.txt"), Item(name: "deep/er/y/2.txt"), Item(name: "chain/LaunchAgents/3.txt"),
                       Item(name: "up/Library/LaunchAgents/4.txt"), Item(name: "x/New/5.txt"), Item(name: "x/Dir", type: "5"),
                       Item(name: "good.txt")]), to: archive)

        let result = try run("SevenZipExtractHere", [archive])
        XCTAssertFalse(result.isOK)
        XCTAssertEqual(result.messages.filter { $0.contains("the folder is protected") }.count, 6, "\(result.messages)")
        XCTAssertEqual(names(agents), [])
        XCTAssertEqual(names(home + "/Library"), ["LaunchAgents"])
        XCTAssertTrue(fm.fileExists(atPath: downloads + "/good.txt"), "the other items are extracted")

        // Without the check the engine follows them all: what the test above is about.
        _ = try run("SevenZipExtractHere", [archive], checked: false)
        XCTAssertEqual(names(agents), ["1.txt", "2.txt", "3.txt", "4.txt"])
    }

    func testAnExistingFileBehindTheLinkStays() throws {
        try link(downloads + "/x", to: agents)
        try "mine".write(toFile: agents + "/a.plist", atomically: true, encoding: .utf8)
        let archive = downloads + "/a.tar"
        try write(tar([Item(name: "x/a.plist")]), to: archive)
        XCTAssertFalse(try run("SevenZipExtractHere", [archive]).isOK)
        XCTAssertEqual(try String(contentsOfFile: agents + "/a.plist", encoding: .utf8), "mine")
    }

    /// A folder item sets the mode of a folder that exists. The start mode has no owner write bit,
    /// which the engine always gives a folder, so the test does not depend on the umask.
    func testAProtectedFolderKeepsItsMode() throws {
        let library = home + "/Library"
        try link(downloads + "/up", to: "..")
        try link(downloads + "/x", to: library)
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: library)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: library) }
        func mode() throws -> Int? { try fm.attributesOfItem(atPath: library)[.posixPermissions] as? Int }
        let archive = downloads + "/a.tar"
        for (name, pathMode) in [("x", .fullPaths), ("up/Library", .fullPaths), (library, .absPaths)] as [(String, SZExtractPathMode)] {
            try write(tar([Item(name: name, type: "5", mode: 0o755)]), to: archive)
            let result = try run("SevenZipExtractHere", [archive], pathMode: pathMode)
            XCTAssertTrue(result.messages.contains { $0.contains("the folder is protected") }, "\(name): \(result.messages)")
            XCTAssertEqual(try mode(), 0o500, name)
        }
        _ = try run("SevenZipExtractHere", [archive], checked: false, pathMode: .absPaths)
        XCTAssertNotEqual(try mode(), 0o500)
    }

    func testNoHardLinkToAFileBehindTheLink() throws {
        // In the home folder: a link that leaves the output folder is refused by an older check.
        try link(home + "/x", to: agents)
        try "mine".write(toFile: agents + "/a.plist", atomically: true, encoding: .utf8)
        let archive = home + "/a.tar"
        try write(tar([Item(name: "alias", type: "1", link: "x/a.plist")]), to: archive)
        func links() throws -> Int? { try fm.attributesOfItem(atPath: agents + "/a.plist")[.referenceCount] as? Int }
        let result = try run("SevenZipExtractHere", [archive])
        XCTAssertTrue(result.messages.contains { $0.contains("the folder is protected") }, "\(result.messages)")
        XCTAssertEqual(try links(), 1)
        _ = try run("SevenZipExtractHere", [archive], checked: false)
        XCTAssertEqual(try links(), 2)
    }

    /// "Absolute pathnames" of the Extract dialog.
    func testAnAbsolutePathIntoAProtectedFolder() throws {
        let archive = downloads + "/a.tar"
        try write(tar([Item(name: agents + "/1.txt"), Item(name: home + "/Documents/2.txt")]), to: archive)
        let result = try run("SevenZipExtractHere", [archive], pathMode: .absPaths)
        XCTAssertEqual(result.messages.filter { $0.contains("the folder is protected") }.count, 1, "\(result.messages)")
        XCTAssertEqual(names(agents), [])
        XCTAssertEqual(names(home + "/Documents"), ["2.txt"])
    }

    func testOrdinaryLinksAreFollowed() throws {
        try fm.createDirectory(atPath: home + "/Library/Mobile Documents/Cloud", withIntermediateDirectories: true)
        try link(downloads + "/docs", to: "../Documents")
        try link(downloads + "/cloud", to: home + "/Library/Mobile Documents/Cloud")
        try link(downloads + "/up", to: home)
        let archive = downloads + "/a.tar"
        try write(tar([Item(name: "docs/new/1.txt"), Item(name: "cloud/2.txt"),
                       Item(name: "up/3.txt")]), to: archive)
        let result = try run("SevenZipExtractHere", [archive])
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertEqual(names(home + "/Documents/new"), ["1.txt"])
        XCTAssertEqual(names(home + "/Library/Mobile Documents/Cloud"), ["2.txt"])
        XCTAssertTrue(fm.fileExists(atPath: home + "/3.txt"))
    }

    /// Decided: Extract Here in the home folder writes what the archive holds, a `Library` too.
    func testExtractHereInTheHomeFolderStaysAsItIs() throws {
        let archive = home + "/a.tar"
        try write(tar([Item(name: "Library/LaunchAgents/1.txt")]), to: archive)
        let result = try run("SevenZipExtractHere", [archive])
        XCTAssertTrue(result.isOK, "\(result.messages)")
        XCTAssertEqual(names(agents), ["1.txt"])
    }

    // MARK: - The output folder's name

    func testAFolderNamedByTheArchiveIsNotAProtectedOne() throws {
        let archives = ["photos.zip", "more.zip"].map { home + "/" + $0 }
        // On a case-sensitive volume "library" is another folder.
        let sensitive = try URL(fileURLWithPath: home).resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames ?? false
        for name in sensitive ? ["Library"] : ["library", "Library"] {
            for archive in archives {
                try write(partitioned(tar([Item(name: "LaunchAgents/1.txt")]), name: name), to: archive)
            }
            XCTAssertThrowsError(try run("SevenZipExtractTo", archives)) {
                XCTAssertTrue($0.localizedDescription.contains("The output folder is protected"), "\($0)")
            }
            XCTAssertEqual(names(agents), [], name)
        }
        // Without the check: what the test above is about.
        _ = try run("SevenZipExtractTo", archives, checked: false)
        XCTAssertEqual(names(agents), ["1.txt"])

        for (archive, name) in zip(archives, ["Trip", "Party"]) {
            try write(partitioned(tar([Item(name: "LaunchAgents/1.txt")]), name: name), to: archive)
        }
        _ = try run("SevenZipExtractTo", archives)          // with a warning: they are not zip files
        XCTAssertEqual(names(home + "/Trip/LaunchAgents") + names(home + "/Party/LaunchAgents"), ["1.txt", "1.txt"])
    }

    // MARK: - The rule

    func testTheRule() throws {
        try link(downloads + "/loop", to: "loop")
        try link(downloads + "/later", to: "../Library/NotThereYet")
        for path in [agents, home + "/Library/New/deeper", downloads + "/later/x", downloads + "/loop/x", "/etc/x"] {
            XCTAssertTrue(policy.refusesWriting(to: path, isOutputFolder: false), path)
        }
        for path in [home, downloads, downloads + "/new/x", home + "/Library/CloudStorage/x"] {
            XCTAssertFalse(policy.refusesWriting(to: path, isOutputFolder: false), path)
        }
        XCTAssertTrue(policy.refusesWriting(to: home, isOutputFolder: true), "above a protected folder")
        XCTAssertFalse(policy.refusesWriting(to: downloads, isOutputFolder: true))

        // Only a protected folder the user chose in the Extract dialog lifts the check.
        XCTAssertNil(policy.whileExtracting(chosen: agents))
        XCTAssertNotNil(policy.whileExtracting(chosen: downloads))
        XCTAssertNotNil(policy.whileExtracting(chosen: nil))
    }
}
