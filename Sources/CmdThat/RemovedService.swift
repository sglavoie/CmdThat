import CmdThatCore
import Foundation
import os

private let removedLog = Logger(subsystem: "com.sglavoie.cmdthat", category: "removed")

@MainActor
final class RemovedService {
    private static let defaultsKey = "removed.v1"

    private(set) var items = RemovedItems()
    private let persists: Bool
    private let defaults: UserDefaults

    init(persists: Bool = true, defaults: UserDefaults = .standard) {
        self.persists = persists
        self.defaults = defaults
        if persists, let data = defaults.data(forKey: Self.defaultsKey) {
            do {
                items = try JSONDecoder().decode(RemovedItems.self, from: data)
            } catch {
                removedLog.error("cannot read saved removals: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func replace(with new: RemovedItems) {
        let appsChanged = items.apps != new.apps
        items = new
        guard persists, appsChanged else { return }
        do {
            defaults.set(try JSONEncoder().encode(items), forKey: Self.defaultsKey)
        } catch {
            removedLog.error("cannot save removals: \(error.localizedDescription, privacy: .public)")
        }
    }

    func restoreApp(bundleID: String) {
        var new = items
        new.restoreApp(bundleID: bundleID)
        replace(with: new)
    }

    func restoreWindow(id: UInt32) {
        items.restoreWindow(id: id)
    }

    func restoreAll() {
        replace(with: RemovedItems())
    }

    func prune(using store: WindowStore) {
        items.prune(using: store)
    }
}

extension RemovedItems {
    @MainActor
    mutating func prune(using store: WindowStore) {
        let liveIDs = windows.compactMap { id, window in
            store.allWindows(for: window.pid).contains { $0.id == id } ? id : nil
        }
        pruneWindows(keeping: Set(liveIDs))
    }
}
