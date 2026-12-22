// PanelStatusSentence.swift -- the status bar as one quiet sentence in the middle, as Finder's
// (macOS addition; the user asked for a friendlier bar after comparing with MacPacker).
//
// 7zFM's status bar has four parts (Refresh_StatusBar, PanelListNotify.cpp:759-820, 01 §1.2):
// "N / M object(s) selected", the selection's size, the focused item's size and time. Those parts
// are still computed (`statusSections`, `statusBarTexts`: the parity tests read them) but hidden;
// what shows is:
//
//   a folder        "13 items · 182 GB available"
//                   "1 of 13 selected · 296 bytes · 182 GB available"
//   an archive      "24 files, 3 folders · 12.4 MB → 8.1 MB (65 %)"
//                   "2 of 27 selected · 1.2 MB"
//
// in the languages with a LangMac/<code>.txt (StatusTerm); any other language keeps its lang file's 3002 text
// ("{0} object(s) selected" with "N / M") followed by the same sizes, so nothing turns English.

import AppKit
import SevenZipKit

enum StatusTerm {
    /// The CLDR plural categories, in the order of their lang IDs.
    static let categories = ["zero", "one", "two", "few", "many", "other"]
    static let nouns = ["item", "file", "folder"]

    /// "%1" / "%2" are replaced; the noun forms are "<noun>.<category>" (PluralRule).
    static let english: [String: String] = [
        "lang": "en", "selected": "%1 of %2 selected", "selectedOne": "%1 of %2 selected", "available": "%1 available",
        "item.one": "%1 item", "item.other": "%1 items", "file.one": "%1 file", "file.other": "%1 files",
        "folder.one": "%1 folder", "folder.other": "%1 folders",
    ]

    /// Where each text is in LangMac/<code>.txt: 10100 "selected", 10101 "available", then from
    /// 10102 the six categories of "item", "file" and "folder" (a language repeats "other" in
    /// the categories it does not have), and 10120 "selectedOne" (Finder's form for exactly one
    /// selected item: "1 sur 13 sélectionné").
    static func langID(_ key: String) -> UInt32? {
        if key == "selected" { return 10_100 }
        if key == "available" { return 10_101 }
        if key == "selectedOne" { return 10_120 }
        let parts = key.split(separator: ".").map(String.init)
        guard parts.count == 2, let noun = nouns.firstIndex(of: parts[0]),
              let category = categories.firstIndex(of: parts[1]) else { return nil }
        return UInt32(10_102 + noun * categories.count + category)
    }

    static var keys: [String] {
        ["selected", "available", "selectedOne"] + nouns.flatMap { noun in categories.map { "\(noun).\($0)" } }
    }

    /// The texts for the current language: English, LangMac/<code>.txt, or nil when that file has
    /// none (the Windows text is shown then).
    static var current: [String: String]? {
        let code = MacTerm.languageCode
        if code == "en" { return english }
        if let cached, cached.code == code { return cached.table }
        var table: [String: String]? = nil
        if SZLang.shared.translatedString(forID: 10_100) != nil {
            var texts = ["lang": code]
            for key in keys {
                if let id = langID(key), let text = SZLang.shared.translatedString(forID: id) { texts[key] = text }
            }
            table = texts
        }
        cached = (code, table)
        return table
    }

    /// The last language's texts (the sentence is rebuilt on every selection change). Keyed by the
    /// language code, so it assumes one lang file per code; main thread only, as its one app caller
    /// (PanelViewController.refreshStatusBar).
    private static var cached: (code: String, table: [String: String]?)?

    static func text(_ t: [String: String], _ key: String, _ a: String = "", _ b: String = "") -> String {
        (t[key] ?? key).replacingOccurrences(of: "%1", with: a).replacingOccurrences(of: "%2", with: b)
    }

    /// "%1 items" in the plural form the count takes in the table's language.
    static func count(_ t: [String: String], _ n: Int, _ noun: String) -> String {
        let category = PluralRule.category(of: n, language: t["lang"] ?? "en")
        let form = t["\(noun).\(category)"] ?? t["\(noun).other"] ?? noun
        return form.replacingOccurrences(of: "%1", with: number(n))
    }

    static func number(_ n: Int) -> String {
        NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal)
    }

    static func bytes(_ n: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: n), countStyle: .file)
    }
}

/// What the sentence is made of; pure, so the tests can check every case.
struct PanelStatusFacts {
    var total: Int
    var selected: Int
    var selectedSize: UInt64
    var isArchive: Bool
    var files: Int = 0
    var folders: Int = 0
    var size: UInt64 = 0
    var packSize: UInt64?
    var available: UInt64?
    /// The lang file's 3002 text with "N / M" filled in, for languages without `StatusTerm`.
    var windowsSelectedText: String = ""

    func sentence(_ table: [String: String]? = StatusTerm.current) -> String {
        var parts: [String] = []
        guard let t = table else {
            parts.append(windowsSelectedText)
            if selected > 0 { parts.append(StatusTerm.bytes(selectedSize)) }
            // Named, so it is not read as a second size: the lang file's property name
            // (IDS_PROP_FREE_SPACE 1057), as the Info box shows it.
            if let available, !isArchive {
                parts.append(Bidi.labelValue(Lang.text(1057, "Free Space"), StatusTerm.bytes(available)))
            }
            return parts.joined(separator: " · ")
        }
        if selected > 0 {
            // a table without the singular (a lang file with only 10100) takes the plural form
            parts.append(StatusTerm.text(t, selected == 1 && t["selectedOne"] != nil ? "selectedOne" : "selected",
                                         StatusTerm.number(selected), StatusTerm.number(total)))
            parts.append(StatusTerm.bytes(selectedSize))
        } else if isArchive {
            var counts: [String] = []
            if files > 0 || folders == 0 { counts.append(StatusTerm.count(t, files, "file")) }
            if folders > 0 { counts.append(StatusTerm.count(t, folders, "folder")) }
            parts.append(counts.joined(separator: ", "))
            if size > 0 || (packSize ?? 0) > 0 {
                if let packSize, size > 0 {
                    // Clamped: the sizes come from the archive, a damaged one can hold anything.
                    let ratio = Int(min(Double(packSize) / Double(size) * 100, 1e15).rounded())
                    parts.append("\(StatusTerm.bytes(size)) → \(StatusTerm.bytes(packSize)) (\(ratio) %)")
                } else {
                    parts.append(StatusTerm.bytes(size))
                }
            }
        } else {
            parts.append(StatusTerm.count(t, total, "item"))
        }
        if let available, !isArchive {
            parts.append(StatusTerm.text(t, "available", StatusTerm.bytes(available)))
        }
        return parts.joined(separator: " · ")
    }
}

extension PanelViewController {

    /// What a free-space read is keyed by, without touching the disk: the mount point for a
    /// path under /Volumes (one read per mounted volume), the server under /net and
    /// /Network/Servers, else the path itself, so a hung mount blocks only itself and never the
    /// startup volume.
    static func volumeKey(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Volumes" { return "/Volumes/" + parts[1] }
        // The automounted network roots: one key per server.
        if parts.count >= 2, parts[0] == "net" { return "/net/" + parts[1] }
        if parts.count >= 3, parts[0] == "Network", parts[1] == "Servers" { return "/Network/Servers/" + parts[2] }
        return path
    }

    /// `refreshAvailableSpace` at most every two seconds; a request inside that time is not
    /// dropped but runs when the two seconds are over (the Trash emptied right after a copy).
    func refreshAvailableSpaceThrottled() {
        guard let last = spaceReadAt else { return refreshAvailableSpace() }
        let wait = 2 - Date().timeIntervalSince(last)
        if wait <= 0 { return refreshAvailableSpace() }
        guard !spaceRefreshScheduled else { return }
        spaceRefreshScheduled = true
        let path = snapshot?.fullPath
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.spaceRefreshScheduled = false
            // Another folder since: its own read ran when it was opened.
            if self.snapshot?.fullPath == path { self.refreshAvailableSpace() }
        }
    }

    /// The free space of the volume a file-system folder is on, read off the main thread when the
    /// folder changes or reloads (one read per volume at a time); nil inside an archive and the
    /// virtual roots.
    func refreshAvailableSpace() {
        guard let snap = snapshot, snap.isFileSystem, !snap.isVolumesFolder,
              snap.fullPath.hasPrefix("/") else {
            availableSpace = nil
            return
        }
        let path = snap.fullPath
        let volume = Self.volumeKey(path)
        // A read of this volume is under way and may have started before the change: read again
        // when it ends.
        guard !spaceReadsInFlight.contains(volume) else {
            spaceReadPending.insert(volume)
            return
        }
        spaceReadsInFlight.insert(volume)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            let free = values?.volumeAvailableCapacityForImportantUsage.map { UInt64(max(0, $0)) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.spaceReadsInFlight.remove(volume)
                let again = self.spaceReadPending.remove(volume) != nil
                guard self.snapshot?.fullPath == path else {
                    if again { self.refreshAvailableSpace() }
                    return
                }
                self.spaceReadAt = Date()          // also when the volume did not answer: no retry storm
                self.availableSpace = free
                self.refreshStatusBar()
                if again { self.refreshAvailableSpace() }
            }
        }
    }

    func statusFacts(operated: [PanelRow], total: Int, windowsText: String) -> PanelStatusFacts {
        var facts = PanelStatusFacts(total: total, selected: selectedIndexes.isEmpty ? 0 : operated.count,
                                     selectedSize: operated.reduce(UInt64(0)) { $0 &+ $1.size },
                                     isArchive: snapshot?.isArchive ?? false,
                                     available: availableSpace, windowsSelectedText: windowsText)
        if facts.isArchive {
            var pack: UInt64 = 0, havePack = false
            for row in rows where !row.isParentRow {
                if row.isDirectory { facts.folders += 1 } else { facts.files += 1 }
                facts.size &+= row.size
                if let p = (row.sortKeys[.packSize] as? NSNumber)?.uint64Value { pack &+= p; havePack = true }
            }
            facts.packSize = havePack ? pack : nil
        }
        return facts
    }
}

/// The CLDR plural category of a whole number (unicode.org/cldr, "Language Plural Rules") for the
/// languages with a LangMac file, without the "many" of exact millions (fr, es, it, ca, pt), whose
/// text is the same as "other" there. Any other language: "one" for 1, else "other" (a LangMac
/// file for lt, lv, sr, be, ga … needs its rule added here).
enum PluralRule {
    static func category(of n: Int, language code: String) -> String {
        let n = abs(n), mod10 = n % 10, mod100 = n % 100
        let slavicFew = (2...4).contains(mod10) && !(12...14).contains(mod100)
        switch code {
        case "ja", "ko", "zh-cn", "zh-tw", "vi", "id", "ms", "th":
            return "other"
        case "fr", "pt-br", "hi":
            return n <= 1 ? "one" : "other"
        case "ru", "uk":
            if mod10 == 1 && mod100 != 11 { return "one" }
            return slavicFew ? "few" : "many"
        case "pl":
            if n == 1 { return "one" }
            return slavicFew ? "few" : "many"
        case "hr":
            if mod10 == 1 && mod100 != 11 { return "one" }
            return slavicFew ? "few" : "other"
        case "cs", "sk":
            if n == 1 { return "one" }
            return (2...4).contains(n) ? "few" : "other"
        case "sl":
            switch mod100 {
            case 1: return "one"
            case 2: return "two"
            case 3, 4: return "few"
            default: return "other"
            }
        case "ro":
            if n == 1 { return "one" }
            return n == 0 || (1...19).contains(mod100) ? "few" : "other"
        case "he":
            if n == 1 { return "one" }
            return n == 2 ? "two" : "other"
        case "ar":
            switch n {
            case 0: return "zero"
            case 1: return "one"
            case 2: return "two"
            default: break
            }
            if (3...10).contains(mod100) { return "few" }
            return (11...99).contains(mod100) ? "many" : "other"
        default:
            return n == 1 ? "one" : "other"
        }
    }
}
