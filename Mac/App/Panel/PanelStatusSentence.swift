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
// in the languages `StatusTerm` has; any other language keeps its lang file's 3002 text
// ("{0} object(s) selected" with "N / M") followed by the same sizes, so nothing turns English.

import AppKit
import SevenZipKit

enum StatusTerm {
    // "%1" / "%2" are replaced; the plural forms are chosen by the count.
    private static let table: [String: [String: String]] = [
        "en": ["item": "1 item", "items": "%1 items", "selected": "%1 of %2 selected",
               "available": "%1 available", "file": "1 file", "files": "%1 files",
               "folder": "1 folder", "folders": "%1 folders"],
        "de": ["item": "1 Objekt", "items": "%1 Objekte", "selected": "%1 von %2 ausgewählt",
               "available": "%1 verfügbar", "file": "1 Datei", "files": "%1 Dateien",
               "folder": "1 Ordner", "folders": "%1 Ordner"],
    ]

    /// The table for the current language, nil when it has none.
    static var current: [String: String]? {
        let code = MacTerm.languageCode
        return table[code] ?? table[String(code.prefix(2))]
    }

    static func text(_ t: [String: String], _ key: String, _ a: String = "", _ b: String = "") -> String {
        (t[key] ?? key).replacingOccurrences(of: "%1", with: a).replacingOccurrences(of: "%2", with: b)
    }

    static func count(_ t: [String: String], _ n: Int, one: String, many: String) -> String {
        n == 1 ? text(t, one) : text(t, many, Self.number(n))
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
            parts.append(StatusTerm.text(t, "selected", StatusTerm.number(selected), StatusTerm.number(total)))
            parts.append(StatusTerm.bytes(selectedSize))
        } else if isArchive {
            var counts: [String] = []
            if files > 0 || folders == 0 { counts.append(StatusTerm.count(t, files, one: "file", many: "files")) }
            if folders > 0 { counts.append(StatusTerm.count(t, folders, one: "folder", many: "folders")) }
            parts.append(counts.joined(separator: ", "))
            if size > 0 || (packSize ?? 0) > 0 {
                if let packSize, size > 0 {
                    let ratio = Int((Double(packSize) / Double(size) * 100).rounded())
                    parts.append("\(StatusTerm.bytes(size)) → \(StatusTerm.bytes(packSize)) (\(ratio) %)")
                } else {
                    parts.append(StatusTerm.bytes(size))
                }
            }
        } else {
            parts.append(StatusTerm.count(t, total, one: "item", many: "items"))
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
