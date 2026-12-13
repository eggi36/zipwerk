// FinderSyncDirectoriesTests.swift -- the folders the Finder Sync extension registers
// (`FinderSyncDirectories.swift`, 03-shell-integration-inventory.md section 6.3).
//
// The case that matters: Finder shows the 7-Zip menu on a network volume only when that volume's
// mount point is registered itself, so every network mount -- visible or hidden -- must be in the
// set, and so must every visible local volume (an external disk). Hidden local volumes and Time
// Machine's private mounts stay out.

import XCTest

final class FinderSyncDirectoriesTests: XCTestCase {

    private typealias Volume = FinderSyncDirectories.Volume
    private let home = "/Users/someone"

    private func dir(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: true) }

    private func volume(_ path: String, local: Bool?, browsable: Bool?) -> Volume {
        Volume(url: URL(fileURLWithPath: path), isLocal: local, isBrowsable: browsable)
    }

    func testFixedRootsAlwaysPresent() {
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [])
        XCTAssertEqual(urls, [dir("/"), dir("/Volumes"), dir("/Users/someone/Library/CloudStorage")])
    }

    func testVisibleNetworkVolumeIsRegistered() {
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            volume("/Volumes/Files", local: false, browsable: true),
            volume("/Volumes/Share", local: false, browsable: nil),
        ])
        XCTAssertTrue(urls.contains(dir("/Volumes/Files")))
        XCTAssertTrue(urls.contains(dir("/Volumes/Share")))
    }

    func testHiddenNetworkVolumeIsRegistered() {
        // An automounted share is mounted `nobrowse`.
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            volume("/System/Volumes/Data/Network/Servers/srv01/Files", local: false, browsable: false),
            volume("/net/srv01/Files", local: false, browsable: false),
        ])
        XCTAssertTrue(urls.contains(dir("/System/Volumes/Data/Network/Servers/srv01/Files")))
        XCTAssertTrue(urls.contains(dir("/net/srv01/Files")))
    }

    func testVisibleLocalVolumeIsRegistered() {
        // `/Volumes` does not cover it: without its own entry the Finder menu is missing there.
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            volume("/Volumes/USB Stick", local: true, browsable: true),
            volume("/Volumes/Disk", local: true, browsable: nil),
        ])
        XCTAssertTrue(urls.contains(dir("/Volumes/USB Stick")))
        XCTAssertTrue(urls.contains(dir("/Volumes/Disk")))
    }

    func testHiddenLocalVolumeIsLeftOut() {
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            volume("/System/Volumes/Data", local: true, browsable: false),
            volume("/System/Volumes/VM", local: true, browsable: false),
        ])
        XCTAssertEqual(urls.count, 3)
    }

    func testTimeMachineMountsAreLeftOut() {
        // The SMB backup destination is a hidden network mount below a dot folder.
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            volume("/Volumes/.timemachine/timemachine/DE86/TimeMachine", local: false, browsable: false),
            volume("/Volumes/.timemachine/4460/2026-11-17-025611.backup", local: true, browsable: false),
        ])
        XCTAssertEqual(urls.count, 3)
    }

    func testUnknownLocalityIsRegisteredUnlessHidden() {
        // Better one folder too many than a missing menu.
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            volume("/Volumes/Mystery", local: nil, browsable: nil),
            volume("/Volumes/Visible Mystery", local: nil, browsable: true),
            volume("/Volumes/Hidden Mystery", local: nil, browsable: false),
        ])
        XCTAssertTrue(urls.contains(dir("/Volumes/Mystery")))
        XCTAssertTrue(urls.contains(dir("/Volumes/Visible Mystery")))
        XCTAssertFalse(urls.contains(dir("/Volumes/Hidden Mystery")))
    }

    func testSpellingsOfOneMountPointCollapse() {
        let urls = FinderSyncDirectories.urls(homeDirectory: home, volumes: [
            Volume(url: URL(string: "file:///Volumes/Files/")!, isLocal: false, isBrowsable: true),
            Volume(url: URL(fileURLWithPath: "/Volumes/Files"), isLocal: false, isBrowsable: true),
            Volume(url: URL(fileURLWithPath: "/Volumes/./Files"), isLocal: false, isBrowsable: true),
            Volume(url: URL(fileURLWithPath: "/"), isLocal: true, isBrowsable: true),
        ])
        XCTAssertEqual(urls.count, 4)
    }

    func testCurrentVolumesIncludesTheRootVolume() {
        let volumes = FinderSyncDirectories.currentVolumes()
        XCTAssertTrue(volumes.contains { $0.url.standardizedFileURL.path == "/" })
    }
}
