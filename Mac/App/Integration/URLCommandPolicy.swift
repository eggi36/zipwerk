// URLCommandPolicy.swift -- what a `zipwerk:///run` URL may make the app do (sec113).
//
// A URL can be opened by any process: a web page (after one browser prompt), any local app, and a
// sandboxed app as well, since `NSWorkspace.open(URL)` is allowed from the sandbox. The app that
// receives it is not sandboxed. So a command URL is accepted only when
//
//  1. it carries the **secret token** the app generated (`URLCommandToken`) -- only the app's own
//     extensions can read it, through the snapshot the app pushes into their containers or the
//     read-only shared-preference exception on the app's domain; and
//  2. its argv has exactly one of the **shapes the extensions build** (`FinderMenuModel`, 03
//     section 1.4), for the paths it names, with every target outside the protected folders.
//
// (2) is defence in depth: it holds even if the token leaked. It does not parse the 7zG grammar a
// second time. It reads the selection the URL names, asks `FinderMenuModel` for every command it
// would offer for those items (under every setting that changes a switch: `-spe`, `-snz<N>`), and
// requires the argv to be one of them, token for token. Everything the extensions never send --
// `-sdel`, `-p`, `-y`, `-ao*`, `-sfx`, `-r`, `-x`, `u`, `d`, `rn`, `e`, an `-o` that is not the
// archive's own folder, a list file the extension did not write -- is refused by construction; the
// explicit checks below only give the log a precise reason.
//
// The full 7zG grammar stays available to a real command line (`open -a Zipwerk --args …`, the
// `7zG` argv), which already needs local code execution.
//
// Foundation only: the app, the Services and the unit tests share it.

import Foundation

// MARK: - The token

/// The URL secret's format and the comparison. Generation and storage live in the app
/// (`URLCommandTokenStore`), which links Security and the settings bridge.
enum URLCommandToken {

    /// The settings key, in the app's domain (`io.github.eggi36.zipwerk`) and in the extension
    /// snapshot (`IntegrationSettings.snapshotURL`).
    static let settingsKey = "Integration.URLToken"

    /// The query item that carries it.
    static let queryName = "token"

    /// 256 bits as 64 lowercase hex digits.
    static let byteCount = 32

    /// Values a test harness of this repository once used. They are public, so no build accepts
    /// them, wherever they are found (a URL, the settings, a snapshot). The harness now uses a
    /// random secret per run (`test.sh`, `uitest-url-token`).
    static let retiredTestTokens: Set<String> = [
        "5ec113" + String(repeating: "0123456789", count: 5) + "abcdefab",
    ]

    static func isWellFormed(_ token: String?) -> Bool {
        guard let token, token.utf8.count == byteCount * 2 else { return false }
        if retiredTestTokens.contains(token) { return false }
        return token.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    /// Hex encoding of `bytes`.
    static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Constant-time equality: every byte is compared whatever the earlier ones were, so the time
    /// taken says nothing about how much of a guess was right. The length is public (always 64).
    static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8)
        let y = Array(b.utf8)
        guard x.count == y.count, !x.isEmpty else { return false }
        var difference: UInt8 = 0
        for i in 0..<x.count { difference |= x[i] ^ y[i] }
        return difference == 0
    }

    /// Whether `presented` is the expected token. A missing or malformed value on either side is a
    /// mismatch.
    static func matches(_ presented: String?, expected: String?) -> Bool {
        guard isWellFormed(expected), isWellFormed(presented), let expected, let presented else { return false }
        return constantTimeEqual(presented, expected)
    }
}

// MARK: - The policy

struct URLCommandPolicy {

    /// What to do with one command.
    enum Decision: Equatable {
        /// Run `argv` (the selection inlined, list files already read) and delete `temporaryFiles`.
        case allow(argv: [String], temporaryFiles: [String])
        /// Refuse. `reason` is for the log only; the user sees `refusalMessage`.
        case refuse(String)

        var isAllowed: Bool { if case .allow = self { return true } else { return false } }
    }

    /// The one text the user sees. It does not say which check failed (the log does).
    static let refusalMessage =
        "\(SevenZipBundle.productName) did not run a command that another application sent to it. Only commands from the "
        + "\(SevenZipBundle.productName) Finder menu and Quick Actions are accepted this way."

    /// The user's real home directory.
    var homeDirectory: String
    /// Directories a `7zL-<uuid>.txt` list file may come from: the extensions' temporary folders
    /// and the app's own (`CommandURL.temporaryRoot`, the Services' long selections).
    var listFileDirectories: [String]
    /// Container names under `~/Library/Containers` that are not protected (test support only:
    /// the sandboxed XCUITest runner's scratch folder lives there).
    var exemptContainerSuffixes: [String] = []
    /// `homeDirectory` with its links resolved, while a command is evaluated.
    var resolvedHome: String?

    /// Folders under `~/Library` that hold ordinary user documents: iCloud Drive and the File
    /// Provider clouds (Dropbox, OneDrive, Google Drive, ...).
    static let documentFoldersInLibrary = ["Library/Mobile Documents", "Library/CloudStorage"]

    /// System folders a command from a URL never writes into or reads from.
    static let protectedSystemRoots = ["/System", "/Library", "/usr", "/bin", "/sbin", "/etc",
                                       "/private/etc", "/private/var/db"]

    /// Commands the extensions build (`FinderMenuModel`): extract, test, add, hash.
    static let allowedCommands: Set<String> = ["x", "t", "a", "h"]

    /// Upper bounds, so a URL cannot make the app read an arbitrarily large list.
    static let maximumItems = 100_000
    static let maximumListFileBytes = 64 * 1024 * 1024

    /// The extensions' bundle identifiers, plus the same names under a differently-named build's
    /// identifier (`SevenZipBundle.runningAppIdentifier`).
    static func extensionBundleIDs(appIdentifier: String = SevenZipBundle.runningAppIdentifier) -> [String] {
        var ids = [SevenZipBundle.finderSync, SevenZipBundle.quickActionExtract,
                   SevenZipBundle.quickActionCompress]
        if appIdentifier != SevenZipBundle.app {
            ids += ["FinderSync", "QuickActionExtract", "QuickActionCompress"].map { appIdentifier + "." + $0 }
        }
        return ids
    }

    /// Debug builds are the ones the XCUITest suites drive. A URL launch from the sandboxed test
    /// runner reaches the app without the runner's environment (no `SZ_TEST_SUPPORT`), and the
    /// runner can only write inside its own container, so a Debug build does not protect the
    /// `*.xctrunner` containers. A Release build never exempts anything.
    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    /// The policy the app applies: the real home, the extensions' `tmp` folders and its own
    /// temporary root; with `SZ_TEST_SUPPORT=1` or in a Debug build, the XCUITest runners'
    /// containers are not protected.
    static func standard(testSupport: Bool = CommandURL.testSupportEnabled || isDebugBuild) -> URLCommandPolicy {
        let home = SevenZipBundle.realHomeDirectory
        var lists = extensionBundleIDs().map {
            (home as NSString).appendingPathComponent("Library/Containers/\($0)/Data/tmp")
        }
        lists.append(CommandURL.temporaryRoot)
        lists.append(NSTemporaryDirectory())
        return URLCommandPolicy(homeDirectory: home, listFileDirectories: lists,
                                exemptContainerSuffixes: testSupport ? [".xctrunner"] : [])
    }

    // MARK: - Evaluation

    func evaluate(argv: [String], temporaryFiles: [String]) -> Decision {
        var policy = self
        policy.resolvedHome = Self.realPath(homeDirectory)       // once, not for every path
        return policy.decide(argv: argv, temporaryFiles: temporaryFiles)
    }

    private func decide(argv: [String], temporaryFiles: [String]) -> Decision {
        guard let first = argv.first else { return .refuse("empty command") }
        if argv.contains(where: { $0.contains("\0") }) { return .refuse("NUL in an argument") }

        // "Open archive" (A1 / A2): the 7zFM argv `<path> [-t<type>]`. It only opens a window.
        if first.hasPrefix("/") {
            return evaluateOpen(argv)
        }
        guard Self.allowedCommands.contains(first) else {
            return .refuse("command '\(first)' is not built by the extensions")
        }
        if let reason = forbiddenSwitchReason(argv) { return .refuse(reason) }

        // Split the argv around the selection switches.
        let end = argv.firstIndex(of: "--") ?? argv.count
        let selectionIndices = (1..<max(end, 1)).filter { isSelectionSwitch(argv[$0]) }
        guard let low = selectionIndices.first, let high = selectionIndices.last else {
            return .refuse("no selection")
        }
        guard selectionIndices.count == high - low + 1 else { return .refuse("split selection") }
        let selectionTokens = Array(argv[low...high])
        let kind: CommandURL.SelectionKind
        var prefixEnd = low
        if selectionTokens.allSatisfy({ $0.hasPrefix("-aiw-") }) {
            kind = .archives
            guard low >= 2, argv[low - 1] == "-an" else { return .refuse("archive selection without -an") }
            prefixEnd = low - 1
        } else if selectionTokens.allSatisfy({ $0.hasPrefix("-iw-") }) {
            kind = .items
        } else {
            return .refuse("mixed selection switches")
        }
        let prefix = Array(argv[0..<prefixEnd])
        let suffix = Array(argv[(high + 1)...])

        // The selected paths: inline, or one list file the extension wrote.
        let switchPrefix = kind.switchPrefix + "w-"
        var paths: [String] = []
        var acceptedTemporaryFiles: [String] = []
        let lists = selectionTokens.filter { $0.hasPrefix(switchPrefix + "@") }
        if lists.isEmpty {
            paths = selectionTokens.map { String($0.dropFirst(switchPrefix.count + 1)) }
        } else {
            guard selectionTokens.count == 1 else { return .refuse("list file mixed with names") }
            let listPath = String(selectionTokens[0].dropFirst(switchPrefix.count + 1))
            guard temporaryFiles.contains(listPath) else { return .refuse("list file not declared in tmp") }
            switch readListFile(listPath) {
            case .success(let read): paths = read
            case .failure(let reason): return .refuse(reason.text)
            }
            acceptedTemporaryFiles = [listPath]
        }
        guard !paths.isEmpty, paths.count <= Self.maximumItems else { return .refuse("selection size") }

        // Every selected item: an absolute, clean path to something that exists, outside the
        // protected folders once symbolic links are resolved.
        var followFlags: [Bool] = []
        var linkFlags: [Bool] = []
        var harmlessFolders: [String: Bool] = [:]
        for path in paths {
            guard Self.isCleanAbsolutePath(path) else { return .refuse("unclean path") }
            guard let info = Self.fileInfo(path) else { return .refuse("selected item does not exist") }
            // What lies in a folder that is neither protected nor above a protected one is fine,
            // unless it is a link.
            let folder = ArchiveNaming.directoryPrefix(path)
            let harmless = harmlessFolders[folder] ?? {
                resolvedPath(folder).map { !isProtected($0) && !containsProtected($0) } ?? false
            }()
            harmlessFolders[folder] = harmless
            if info.isLink || !harmless {
                guard let real = resolvedPath(path), !isProtected(real) else {
                    return .refuse("selected item in a protected folder")
                }
            }
            followFlags.append(info.followsToDirectory)
            linkFlags.append(info.isDirectory)
        }

        // The argv must be one the menu would build for exactly these items.
        guard let command = matchingCommand(paths: paths, flagVariants: [followFlags, linkFlags],
                                            kind: kind, prefix: prefix, suffix: suffix) else {
            return .refuse("not a command the extensions build")
        }

        // Where it writes.
        for target in outputTargets(of: command, prefix: prefix, suffix: suffix) {
            guard Self.isCleanAbsolutePath(target) else { return .refuse("unclean target") }
            guard let real = resolvedPath(target) else { return .refuse("unresolvable target") }
            if isProtected(real) { return .refuse("target in a protected folder") }
        }

        // An archive can hold any path below the folder it is extracted to, so a target above a
        // protected folder (the home folder, "/") is only good for archives that lie in it. A
        // caller could otherwise name any file of the home folder first, which makes that folder
        // the target, and its own archive second.
        if first == "x", let output = outputTargets(of: command, prefix: prefix, suffix: suffix).first,
           let reason = extractionReason(output: output, archives: paths) {
            return .refuse(reason)
        }

        // The command that runs names the items inline, so a list file cannot change between
        // this check and the parse.
        let inline = paths.map { switchPrefix + "!" + $0 }
        let selection = (kind.needsNoArchiveName ? ["-an"] : []) + inline
        return .allow(argv: prefix + selection + suffix, temporaryFiles: acceptedTemporaryFiles)
    }

    /// A1 / A2: `<path>` or `<path> -t<type>` with a type from the "Open archive >" submenu.
    private func evaluateOpen(_ argv: [String]) -> Decision {
        guard argv.count <= 2, Self.isCleanAbsolutePath(argv[0]) else { return .refuse("open: bad shape") }
        if argv.count == 2 {
            let types = ArchiveNaming.openTypes.filter { !$0.isEmpty }.map { "-t" + $0 }
            guard types.contains(argv[1]) else { return .refuse("open: unexpected type") }
        }
        return .allow(argv: argv, temporaryFiles: [])
    }

    // MARK: - Shape matching

    /// The menu command whose argv, for `paths`, is `prefix + <selection> + suffix`, under any of
    /// the settings that change a switch and either reading of "is a directory" (Finder reports a
    /// symbolic link to a folder as a file; `stat` follows it).
    private func matchingCommand(paths: [String], flagVariants: [[Bool]],
                                 kind: CommandURL.SelectionKind, prefix: [String],
                                 suffix: [String]) -> FinderMenuCommand? {
        // Building the menu for a long selection takes time, so the settings the switches show first.
        let zone = prefix.first { $0.hasPrefix("-snz") }.flatMap { Int($0.dropFirst(4)) } ?? -1
        let all = Self.settingVariants()
        let shown = all.filter { $0.eliminateDuplicateRoot == prefix.contains("-spe") && $0.writeZoneIdExtract == zone }
        let variants = shown + all.filter { !shown.contains($0) }
        var seen = Set<[Bool]>()
        for flags in flagVariants where seen.insert(flags).inserted {
            let selection = FinderSelection(paths: paths, directoryFlags: flags)
            for settings in variants {
                for command in FinderMenuModel.allCommands(selection: selection, settings: settings)
                where command.selectionKind == kind
                    && command.prefixArguments == prefix && command.suffixArguments == suffix {
                    // `InvokeCommandCommon` refuses extract/test on a folder (ContextMenu.cpp:1280).
                    if command.refusesDirectories, flags.contains(true) { continue }
                    return command
                }
            }
        }
        return nil
    }

    /// `ElimDupExtract` on and off times `WriteZoneIdExtract` none / 0 / 1 / 2.
    static func settingVariants() -> [IntegrationSettings] {
        var out: [IntegrationSettings] = []
        for spe in [true, false] {
            for zone in [-1, 0, 1, 2] {
                var s = IntegrationSettings()
                s.eliminateDuplicateRoot = spe
                s.writeZoneIdExtract = zone
                out.append(s)
            }
        }
        return out
    }

    /// The paths a matched command writes: the `-o` folder of an extract, the archive of an add
    /// (not the e-mail variants, which build in 7-Zip's own temporary folder).
    private func outputTargets(of command: FinderMenuCommand, prefix: [String],
                               suffix: [String]) -> [String] {
        var targets: [String] = []
        for token in prefix where token.hasPrefix("-o") { targets.append(String(token.dropFirst(2))) }
        if prefix.first == "a", !suffix.contains("-seml."), let last = suffix.last,
           suffix.dropLast().last == "--" {
            targets.append(last)
        }
        return targets
    }

    /// Why extracting `archives` into `output` could write into a protected folder; nil when it
    /// cannot. `ExtractTarget` decides, for the same list as in the executor (one `-aiw-!` per item:
    /// their order, repeated ones too), whether a `*` is a name or stands for a folder per archive.
    private func extractionReason(output: String, archives: [String]) -> String? {
        guard let target = ExtractTarget.resolve(output, archives: archives) else { return "ambiguous target" }
        var folder = target.directory
        while folder.utf8.count > 1, folder.utf8.last == UInt8(ascii: "/") { folder.unicodeScalars.removeLast() }
        if target.mode == .direct { return folderReason(folder, archives: archives) }

        // A folder per archive. The engine takes its name from the innermost archive it opens, which
        // can be a name stored in the file, so no link beside those folders may lead to a protected
        // folder, whatever the archives are called.
        if target.mode == .replaceAsterisk {
            guard ArchiveNaming.lastComponent(folder) == "*" else { return "unexpected target" }
            folder = (folder as NSString).deletingLastPathComponent
            guard !folder.unicodeScalars.contains("*") else { return "unexpected target" }
        }
        if let reason = folderReason(folder, archives: archives) { return reason }
        if let reason = linkReason(in: folder) { return reason }
        guard let real = resolvedPath(folder) else { return "unresolvable target" }
        let reserved = Set(protectedNames(in: real).map(Self.fileNameKey))
        guard !reserved.isEmpty else { return nil }
        for archive in archives {
            let names = Self.possibleFolderNames(ArchiveNaming.lastComponent(archive))
            if names.contains(where: { reserved.contains(Self.fileNameKey($0)) }) {
                return "target in a protected folder"
            }
        }
        return nil
    }

    /// The rule for one folder: not in a protected one, and above one only for archives in it.
    private func folderReason(_ folder: String, archives: [String]) -> String? {
        guard let real = resolvedPath(folder) else { return "unresolvable target" }
        if isProtected(real) { return "target in a protected folder" }
        guard containsProtected(real) else { return nil }
        let allInside = Set(archives.map(ArchiveNaming.directoryPrefix)).allSatisfy { resolvedPath($0) == real }
        return allInside ? nil : "target above a protected folder, archive from elsewhere"
    }

    /// Why a symbolic link directly in `folder` makes it unfit for a folder per archive. A folder
    /// that does not exist has none; one that cannot be read is refused.
    private func linkReason(in folder: String) -> String? {
        guard let stream = opendir(folder) else {
            return errno == ENOENT ? nil : "unreadable target folder"
        }
        defer { closedir(stream) }
        errno = 0
        while let entry = readdir(stream) {
            let type = Int32(entry.pointee.d_type)
            guard type == DT_LNK || type == DT_UNKNOWN else { continue }
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            let path = folder + "/" + name
            if type == DT_UNKNOWN, Self.fileInfo(path)?.isLink != true { errno = 0; continue }
            // No folder can be made through a link to a file or through a loop.
            var info = stat()
            let status = stat(path, &info)
            if status == 0 ? info.st_mode & S_IFMT != S_IFDIR : errno == ELOOP { errno = 0; continue }
            guard let real = Self.linkDestination(path), !isProtected(real), !containsProtected(real) else {
                return "a link beside the target leads to a protected folder"
            }
            errno = 0
        }
        return errno == 0 ? nil : "unreadable target folder"
    }

    /// Where a path leads, also through links to something that does not exist (yet). nil: a loop,
    /// or a path that cannot be followed.
    private static func linkDestination(_ path: String, depth: Int = 0) -> String? {
        if let real = realPath(path) { return real }
        guard depth < 32 else { return nil }
        // With a slash at the end lstat would follow a link that is the last component.
        var existing = path
        while existing.utf8.count > 1, existing.utf8.last == UInt8(ascii: "/") { existing.unicodeScalars.removeLast() }
        var missing: [String] = []
        var st = stat()
        while existing != "/", lstat(existing, &st) != 0 {
            let name = (existing as NSString).lastPathComponent
            guard name != "..", !existing.isEmpty else { return nil }
            missing.insert(name, at: 0)
            existing = (existing as NSString).deletingLastPathComponent
        }
        let rest = missing.map { "/" + $0 }.joined()
        if let real = realPath(existing) { return (real == "/" ? "" : real) + rest }
        guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: existing) else { return nil }
        let base = next.utf8.first == UInt8(ascii: "/") ? "" : (existing as NSString).deletingLastPathComponent + "/"
        return linkDestination(base + next + rest, depth: depth + 1)
    }

    /// What an allowed command may still not write to while it runs (`SZProtectedPathTest`): the
    /// name of an output folder and the links in it are only known then. An output folder named by
    /// the archive may not be above a protected folder either: the archive holds any path below it.
    func refusesWriting(to path: String, isOutputFolder: Bool) -> Bool {
        guard let real = Self.linkDestination(path) else { return true }
        return isProtected(real) || (isOutputFolder && containsProtected(real))
    }

    /// The policy for the extraction itself. `chosen` is the folder the user confirmed in the
    /// Extract dialog; nil when that is a protected one, which is their decision.
    func whileExtracting(chosen: String?) -> URLCommandPolicy? {
        var policy = self
        policy.resolvedHome = Self.realPath(homeDirectory)       // once, not for every path
        if let chosen, policy.refusesWriting(to: chosen, isOutputFolder: false) { return nil }
        return policy
    }

    /// The names directly in the resolved `folder` that are a protected folder or lead to one.
    private func protectedNames(in folder: String) -> [String] {
        let prefix = folder == "/" ? "/" : folder + "/"
        return protectedRoots.filter { $0.hasPrefix(prefix) }.compactMap {
            $0.dropFirst(prefix.count).split(separator: "/").first.map(String.init)
        }
    }

    /// A key that is equal for all spellings a volume may take for one name: case, composed or
    /// decomposed letters, and the invisible characters HFS+ ignores.
    static func fileNameKey(_ name: String) -> String {
        if name.utf8.allSatisfy({ $0 < 0x80 }) { return name.lowercased() }
        var key = String.UnicodeScalarView()
        key.append(contentsOf: name.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint })
        return String(key).uppercased().lowercased().decomposedStringWithCanonicalMapping
    }

    /// The names the engine may derive from an archive's own name (`GetDefaultName2`,
    /// DefaultName.cpp): one extension off per level it opens (`Library.tar.001` gives `Library`),
    /// then what the format adds (`.tar` for `tgz`, `~.swf` for a compressed `swf`) or `~` when there
    /// is no dot, then the spaces at the end off.
    static func possibleFolderNames(_ archiveName: String) -> Set<String> {
        func trimmed(_ name: String) -> String {
            var scalars = name.unicodeScalars
            while let last = scalars.last, last == " " || last == "\t" { scalars.removeLast() }
            return String(scalars)
        }
        var names: Set<String> = []
        var stem = archiveName
        while true {
            for form in [stem, trimmed(stem)] {
                for suffix in ["", "~", ".tar", "~.swf"] {
                    names.insert(ArchiveNaming.correctFileSystemName(trimmed(form + suffix)))
                }
            }
            guard let dot = stem.unicodeScalars.lastIndex(of: "."), dot != stem.startIndex else { return names }
            stem = String(stem[..<dot])
        }
    }

    // MARK: - Switches

    private func isSelectionSwitch(_ token: String) -> Bool {
        ["-aiw-!", "-aiw-@", "-iw-!", "-iw-@"].contains { token.hasPrefix($0) }
    }

    /// A precise reason for the log when a switch the extensions never send is present. The shape
    /// match refuses these anyway.
    func forbiddenSwitchReason(_ argv: [String]) -> String? {
        let end = argv.firstIndex(of: "--") ?? argv.count
        for token in argv[1..<max(end, 1)] {
            let t = token.lowercased()
            if t == "-sdel" { return "-sdel" }
            if t.hasPrefix("-p") { return "-p (password)" }
            if t == "-y" { return "-y" }
            if t.hasPrefix("-ao") { return "-ao (overwrite mode)" }
            if t.hasPrefix("-sfx") { return "-sfx" }
            if t.hasPrefix("-r") { return "-r (recursion)" }
            if t.hasPrefix("-x") || t.hasPrefix("-ax") { return "-x (exclude)" }
            if t.hasPrefix("-w") { return "-w (working folder)" }
            if t.hasPrefix("-v") { return "-v (volumes)" }
            if t.hasPrefix("-spf") || t.hasPrefix("-snl") || t.hasPrefix("-snh") {
                return "\(token) (path handling)"
            }
            if t.hasPrefix("-i@") || t.hasPrefix("-ai@") || t.hasPrefix("-i!") || t.hasPrefix("-ai!") {
                return "\(t.prefix(4)) (wildcard selection)"
            }
        }
        return nil
    }

    // MARK: - List files

    struct ListFileError: Error {
        let text: String
        static func refused(_ text: String) -> ListFileError { ListFileError(text: text) }
    }

    /// Reads a `7zL-<uuid>.txt` the extension wrote: in one of `listFileDirectories`, a regular
    /// file (not a link) owned by this user, UTF-8, one path per line.
    func readListFile(_ path: String) -> Result<[String], ListFileError> {
        guard Self.isCleanAbsolutePath(path) else { return .failure(.refused("list file: unclean path")) }
        let name = (path as NSString).lastPathComponent
        guard name.hasPrefix("7zL-"), name.hasSuffix(".txt"),
              UUID(uuidString: String(name.dropFirst(4).dropLast(4))) != nil else {
            return .failure(.refused("list file: unexpected name"))
        }
        let directory = (path as NSString).deletingLastPathComponent
        guard let realDirectory = Self.realPath(directory),
              listFileDirectories.compactMap({ Self.realPath($0) }).contains(realDirectory) else {
            return .failure(.refused("list file: unexpected folder"))
        }
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_uid == getuid(),
              st.st_size <= off_t(Self.maximumListFileBytes) else {
            return .failure(.refused("list file: not a regular file of this user"))
        }
        guard let data = FileManager.default.contents(atPath: path),
              let text = String(data: data, encoding: .utf8) else {
            return .failure(.refused("list file: unreadable"))
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        return .success(lines)
    }

    // MARK: - Paths

    /// Absolute, no `.` or `..` component, no empty component, no line break. `..` is refused
    /// outright rather than standardised away: the extensions never produce one.
    /// By bytes: a `/` or `.` with a combining mark after it is one Swift `Character`.
    static func isCleanAbsolutePath(_ path: String) -> Bool {
        let bytes = Array(path.utf8)
        guard bytes.first == UInt8(ascii: "/"), !bytes.contains(where: { $0 == 0 || $0 == 10 || $0 == 13 })
        else { return false }
        if bytes.count == 1 { return true }
        var components = bytes.dropFirst().split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false)
        if components.last?.isEmpty == true { components.removeLast() }       // one trailing slash
        return components.allSatisfy { !$0.isEmpty && !$0.elementsEqual(".".utf8) && !$0.elementsEqual("..".utf8) }
    }

    struct FileInfo {
        /// `lstat`: the item itself is a directory.
        var isDirectory: Bool
        /// `lstat`: the item itself is a symbolic link.
        var isLink: Bool
        /// `stat`: the item, following a link, is a directory.
        var followsToDirectory: Bool
    }

    static func fileInfo(_ path: String) -> FileInfo? {
        var l = stat()
        guard lstat(path, &l) == 0 else { return nil }
        var s = stat()
        let follows = stat(path, &s) == 0 && (s.st_mode & S_IFMT) == S_IFDIR
        return FileInfo(isDirectory: (l.st_mode & S_IFMT) == S_IFDIR, isLink: (l.st_mode & S_IFMT) == S_IFLNK,
                        followsToDirectory: follows)
    }

    /// `realpath(3)`, nil when the path cannot be resolved.
    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The path with every symbolic link resolved: the deepest part that exists goes through
    /// `realpath`, the part that does not exist yet is appended. A dangling link -- something
    /// exists, but cannot be resolved -- is nil, because where it would write is unknown.
    func resolvedPath(_ path: String) -> String? {
        // Without the trailing slash: `lstat("link/")` follows the link, so a dangling one would
        // look absent and its name would be appended unresolved.
        var existing = path
        while existing.count > 1, existing.hasSuffix("/") { existing.removeLast() }
        var missing: [String] = []
        while existing != "/" {
            var st = stat()
            if lstat(existing, &st) == 0 { break }
            missing.insert((existing as NSString).lastPathComponent, at: 0)
            existing = (existing as NSString).deletingLastPathComponent
        }
        guard var real = Self.realPath(existing) else { return nil }
        for component in missing { real = (real as NSString).appendingPathComponent(component) }
        return real
    }

    /// Whether a protected folder lies somewhere below the resolved path.
    func containsProtected(_ resolved: String) -> Bool {
        let prefix = resolved == "/" ? "/" : resolved + "/"
        return protectedRoots.contains { $0.hasPrefix(prefix) }
    }

    private var home: String { resolvedHome ?? Self.realPath(homeDirectory) ?? homeDirectory }

    private var protectedRoots: [String] {
        Self.protectedSystemRoots + [(home as NSString).appendingPathComponent("Library")]
    }

    /// Whether a resolved path is in `~/Library` (outside its document folders) or a system folder.
    func isProtected(_ resolved: String) -> Bool {
        func isInside(_ path: String, _ root: String) -> Bool {
            // `hasPrefix` misses a name after the "/" that starts with a combining mark.
            path == root || path.hasPrefix(root + "/") || path.utf8.starts(with: (root + "/").utf8)
        }
        for root in Self.protectedSystemRoots where isInside(resolved, root) { return true }
        let home = self.home
        let library = (home as NSString).appendingPathComponent("Library")
        guard isInside(resolved, library) else { return false }
        for folder in Self.documentFoldersInLibrary
        where isInside(resolved, (home as NSString).appendingPathComponent(folder)) {
            return false
        }
        if !exemptContainerSuffixes.isEmpty {
            let containers = (library as NSString).appendingPathComponent("Containers")
            if isInside(resolved, containers), resolved.count > containers.count + 1 {
                let rest = resolved.dropFirst(containers.count + 1)
                let container = rest.split(separator: "/").first.map(String.init) ?? ""
                if exemptContainerSuffixes.contains(where: { container.hasSuffix($0) }) { return false }
            }
        }
        return true
    }
}
