// VolumeWatcher.swift -- keeps the Finder Sync extension's `directoryURLs` in step with the mounted
// volumes (03-shell-integration-inventory.md section 6.3; the set itself is
// `FinderSyncDirectories`).
//
// One watcher per extension process: Finder may create several `FinderSync` instances, but
// `FIFinderSyncController.default()` is process-wide, so the set is registered once and refreshed
// from one place.
//
// Two sources, either of which is enough to trigger a refresh:
//  * the kernel's file-system event filter (`EVFILT_FS`: VQ_MOUNT, VQ_UNMOUNT, ...), which also
//    reports automounted shares (`/net`, `/Network/Servers`) that never post a workspace
//    notification;
//  * NSWorkspace's mount, unmount and rename notifications, which cover a rename (no FS event).
// A refresh re-reads the mount points only and writes `directoryURLs` only when the set changed.
// The FS event can come before the mount is listed, so it is followed by two later re-reads.

import Cocoa
import FinderSync
import os

final class VolumeWatcher {

    static let shared = VolumeWatcher()

    private let log = Logger(subsystem: ExtensionHandoff.subsystem, category: "FinderSync")
    private var current: Set<URL> = []
    private var started = false
    private var fsEvents: DispatchSourceRead?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    /// Registers the current set and starts watching. Idempotent; all state lives on the main
    /// thread.
    func start() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.start() }
            return
        }
        guard !started else { return }
        started = true
        refresh(reason: "start")
        startFileSystemEvents()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in self?.refresh(reason: "workspace")
            })
        }
    }

    private func refresh(reason: StaticString) {
        let volumes = FinderSyncDirectories.currentVolumes()
        let urls = FinderSyncDirectories.urls(homeDirectory: SevenZipBundle.realHomeDirectory,
                                              volumes: volumes)
        guard urls != current else { return }
        current = urls
        FIFinderSyncController.default().directoryURLs = urls
        log.log("monitoring \(urls.count, privacy: .public) folders (\(volumes.count, privacy: .public) volumes, \(reason, privacy: .public))")
    }

    /// `EVFILT_FS` on a private kqueue, read on the main queue. If the kqueue cannot be set up the
    /// workspace notifications still work, so a failure is only logged.
    private func startFileSystemEvents() {
        let kq = kqueue()
        guard kq >= 0 else {
            log.error("kqueue failed: \(errno, privacy: .public)")
            return
        }
        var change = kevent(ident: 0, filter: Int16(EVFILT_FS), flags: UInt16(EV_ADD | EV_CLEAR),
                            fflags: 0, data: 0, udata: nil)
        guard kevent(kq, &change, 1, nil, 0, nil) == 0 else {
            log.error("EVFILT_FS failed: \(errno, privacy: .public)")
            close(kq)
            return
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: kq, queue: .main)
        source.setEventHandler { [weak self] in
            // Drain what is pending, then refresh once for the whole burst.
            var event = kevent(ident: 0, filter: 0, flags: 0, fflags: 0, data: 0, udata: nil)
            var zero = timespec(tv_sec: 0, tv_nsec: 0)
            while kevent(kq, nil, 0, &event, 1, &zero) > 0 {}
            self?.log.debug("file-system event")
            self?.refresh(reason: "fs event")
            // The event can arrive before the new mount is listed (measured with a disk image:
            // the first re-read still has the old set), so look again shortly after.
            for delay in [1.0, 3.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.refresh(reason: "fs event, later")
                }
            }
        }
        source.setCancelHandler { close(kq) }
        source.resume()
        fsEvents = source
    }
}
