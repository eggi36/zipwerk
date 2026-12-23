//  OperationContext.swift
//
//  Frozen contract between the panel scope and every command scope (extract,
//  compress, tools). The panel registers a provider; commands read the context.
//  Do not change the shape of these types without the orchestrator's agreement:
//  four scopes compile against them in parallel.
//
//  Main thread only. `folder` is owned by the panel's serial queue, so a command
//  must not call folder methods on the main thread; hand it to an operation that
//  runs off-main (see ai/api/opsinfra.md).

import AppKit
import SevenZipKit

/// The items a command operates on, captured from the panel that invoked it.
struct OperationContext {
    /// The folder the active panel currently shows.
    let folder: SZFolder
    /// Path as shown in the address bar.
    let displayPath: String
    /// True when the folder is inside an archive.
    let isArchive: Bool
    /// True when the folder is a file-system folder.
    let isFileSystem: Bool
    /// Item indices in `folder` the command applies to, by 7zFM's "operated
    /// items" rule (01, terms at the top): the selection. The focused item
    /// counts only in alternative selection mode.
    let indices: [Int]
    /// Names of `indices`, in the same order.
    let names: [String]
    /// Absolute file-system paths of `indices`. Empty when `isFileSystem` is false.
    let paths: [String]
    /// Absolute file-system path of the folder itself. Empty when the folder is
    /// not a file-system folder.
    let folderPath: String
    /// The other panel's file-system path when two panels are open, used as the
    /// default destination for copy and move. Nil with one panel.
    let otherPanelPath: String?
    /// The window the command should present sheets on.
    weak var window: NSWindow?
    /// The rows of `indices`, in the same order, for a command whose work can start after the list
    /// has changed. Nil when the context does not come from a panel's list.
    var items: PickedItems?
}

/// Implemented by the panel scope, consumed by the command scopes.
protocol OperationContextProviding: AnyObject {
    /// Context for the active panel, or nil when there is no active panel.
    func currentOperationContext() -> OperationContext?
    /// Re-read the active panel's folder and restore the selection, after an
    /// operation changed its contents.
    func refreshAfterOperation()
    /// Re-read both panels.
    func refreshAllPanels()
}

/// Registry the panel scope fills in and the command scopes read.
enum ActiveContext {
    private(set) static weak var provider: OperationContextProviding?

    /// Called by the panel scope when a window becomes active.
    static func register(_ provider: OperationContextProviding) {
        self.provider = provider
    }

    /// The providers `OperationRunner.run` put in front while its caller finishes: the window an
    /// operation was started in, which need not be the active one any more (only that window is
    /// blocked while the operation runs). Newest last.
    private static var pinned: [Weak] = []
    private struct Weak { weak var provider: OperationContextProviding? }

    /// The provider commands read now: the newest pinned one, else the registered one.
    static var effective: OperationContextProviding? {
        pinned.last?.provider ?? provider
    }

    /// Makes `provider` the one commands read until `unpin`. Main thread only.
    static func pin(_ provider: OperationContextProviding?) {
        pinned.append(Weak(provider: provider))
    }

    /// Undoes the newest `pin` of `provider`.
    static func unpin(_ provider: OperationContextProviding?) {
        if let index = pinned.lastIndex(where: { $0.provider === provider }) {
            pinned.remove(at: index)
        }
        pinned.removeAll { $0.provider == nil }
    }

    /// Context of the active panel, or nil when nothing is active.
    static func current() -> OperationContext? {
        effective?.currentOperationContext()
    }

    /// Refresh the active panel after an operation.
    static func refresh() {
        effective?.refreshAfterOperation()
    }

    /// Refresh both panels after an operation.
    static func refreshAll() {
        effective?.refreshAllPanels()
    }
}
