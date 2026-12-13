// FinderSyncDirectories.swift -- the folders the Finder Sync extension registers as
// `directoryURLs` (03-shell-integration-inventory.md section 6.3).
//
// 7-Zip's Explorer handler is available everywhere, so the extension monitors `/`. That is not
// enough on its own:
//  * items on File Provider domains are not under `/` from Finder's point of view, hence
//    `~/Library/CloudStorage`;
//  * Finder does not ask the extension about items on a network volume (SMB, AFP, NFS, WebDAV)
//    unless that volume's mount point is itself registered -- `/` and `/Volumes` do not cover it.
//    So every network volume is registered, including hidden ones (an automounted share under
//    `/net` or `/Network/Servers` is mounted `nobrowse`), and the extension recomputes the set
//    whenever a volume is mounted, unmounted or renamed (`VolumeWatcher.swift`).
// Local volumes are not registered: `/` and `/Volumes` cover them, and Finder's sidebar shows a
// registered folder with the app's icon, so an external disk would lose its own.
//
// Pure Foundation and shared with the unit tests; only `currentVolumes()` touches the system, and
// it reads mount points only, never a volume's contents (sandbox, 03 section 6.4).

import Foundation

enum FinderSyncDirectories {

    /// A mounted volume as far as the choice is concerned. `nil` means the value was unavailable.
    struct Volume: Equatable {
        let url: URL
        let isLocal: Bool?
        let isBrowsable: Bool?
    }

    /// The folders that are always registered.
    static func fixedRoots(homeDirectory: String) -> [URL] {
        [
            URL(fileURLWithPath: "/"),
            URL(fileURLWithPath: "/Volumes"),
            URL(fileURLWithPath: homeDirectory).appendingPathComponent("Library/CloudStorage"),
        ]
    }

    /// Whether a mounted volume's mount point is registered: every network volume, even when it is
    /// hidden, and a visible volume that does not say whether it is local. Local volumes and
    /// anything below a dot folder (`/Volumes/.timemachine/...`) are left out.
    static func includes(_ volume: Volume) -> Bool {
        let path = volume.url.standardizedFileURL.path
        if path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { return false }
        guard let isLocal = volume.isLocal else { return volume.isBrowsable != false }
        return !isLocal
    }

    /// The whole set: the fixed roots plus the mount point of every included volume.
    static func urls(homeDirectory: String, volumes: [Volume]) -> Set<URL> {
        var urls = Set(fixedRoots(homeDirectory: homeDirectory).map(normalized))
        for volume in volumes where includes(volume) {
            urls.insert(normalized(volume.url))
        }
        return urls
    }

    /// The mounted volumes, hidden ones included.
    static func currentVolumes() -> [Volume] {
        let keys: [URLResourceKey] = [.volumeIsLocalKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: []) ?? []
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return Volume(url: url, isLocal: values?.volumeIsLocal,
                          isBrowsable: values?.volumeIsBrowsable)
        }
    }

    /// One spelling per folder (`file:///Volumes/Files/` and `file:///Volumes/Files` are the same
    /// mount point), so the set has no duplicates.
    private static func normalized(_ url: URL) -> URL {
        URL(fileURLWithPath: url.standardizedFileURL.path, isDirectory: true)
    }
}
