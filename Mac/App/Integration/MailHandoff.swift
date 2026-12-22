// MailHandoff.swift -- an archive on its way to the mail composer.
//
// `NSSharingService.perform` returns before the composer has the file. A launch made for "Compress
// to x.7z and email" would quit right then (GMode.swift), and a 7zG command line would `exit`
// (CommandLineEntry.swift), so the app has to stay until the service has answered.

import AppKit

final class MailHandoff: NSObject, NSSharingServiceDelegate {

    /// How long a service that never answers keeps a command-only launch alive.
    static var timeout: TimeInterval = 60

    /// The hand-offs the service has not answered yet; also what keeps the service alive.
    private static var pending: [MailHandoff] = []

    static var isPending: Bool { !pending.isEmpty }

    private let service: NSSharingService
    private var timer: Timer?

    private init(_ service: NSSharingService) { self.service = service }

    /// Hands `items` to `service` and holds the quit of a command-only launch until it answered.
    static func start(_ service: NSSharingService, items: [Any]) {
        begin(service)
        service.perform(withItems: items)
    }

    /// The bookkeeping without the `perform`, so a test can play the service's part.
    @discardableResult
    static func begin(_ service: NSSharingService) -> MailHandoff {
        let handoff = MailHandoff(service)
        service.delegate = handoff
        pending.append(handoff)
        let timer = Timer(timeInterval: timeout, repeats: false) { [weak handoff] _ in handoff?.finish() }
        RunLoop.main.add(timer, forMode: .common)
        handoff.timer = timer
        return handoff
    }

    /// Runs the event loop until every hand-off is answered: a command line exits right after.
    static func waitUntilDone() {
        while isPending {
            if let event = NSApp.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.1),
                                           inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }

    private func finish() {
        guard Self.pending.contains(where: { $0 === self }) else { return }
        timer?.invalidate()
        Self.pending.removeAll { $0 === self }
        GMode.quitIfDone()
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { finish() }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        finish()
    }
}
