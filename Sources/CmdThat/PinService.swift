import AppKit
import CmdThatCore
import os

private let pinLog = Logger(subsystem: "com.sglavoie.cmdthat", category: "pins")

/// The window pins: kept in the user defaults, told to the event tap, and jumped to on alt+digit.
@MainActor
final class PinService {
    private static let defaultsKey = "pins.v1"

    private(set) var board = PinBoard()
    private var history = PinHistory()
    private let store: WindowStore
    private let tapState: TapState
    /// Off for the self-test, which must neither see nor change the user's pins.
    private let persists: Bool

    init(store: WindowStore, tapState: TapState, persists: Bool = true) {
        self.store = store
        self.tapState = tapState
        self.persists = persists
        if persists, let data = UserDefaults.standard.data(forKey: Self.defaultsKey) {
            do {
                board = try JSONDecoder().decode(PinBoard.self, from: data)
            } catch {
                pinLog.error("cannot read saved pins: \(error.localizedDescription, privacy: .public)")
            }
        }
        tapState.setPinnedSlots(board.pinnedSlots)
        pinLog.notice("pins: \(self.board.pins.count) loaded")
    }

    /// Replaces the pins with a session's edited copy, when released with changes.
    func replace(with new: PinBoard) {
        guard new != board else { return }
        history.pinsEdited(from: board, to: new)
        board = new
        saved()
        pinLog.notice("pins: \(self.describe(), privacy: .public)")
    }

    func unpin(_ slot: Int) {
        var new = board
        new.unpin(slot)
        replace(with: new)
    }

    func clear() {
        replace(with: PinBoard())
    }

    /// Lets pins whose window has a new ID (its app or CmdThat relaunched) find it again by title,
    /// so their badges show in a panel before the first jump, and keeps each pin's saved title
    /// current, so that finding it again works with the title it has now.
    func reconcile(_ apps: [AppSnapshot]) {
        guard !board.isEmpty else { return }
        // An overview shows one app, but another running copy can still own the pin.
        let running = NSWorkspace.shared.runningApplications.map { PinApp(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier) }
        var changed = false
        for (slot, pin) in board.pins {
            let windows = apps.filter { pin.isSameApp(pid: $0.pid, bundleID: $0.bundleID) }.flatMap { app in
                // The panel omits other Spaces, where the original pinned window may still be open.
                store.allWindows(for: app.pid).map {
                    PinCandidate(windowID: $0.id, pid: app.pid, bundleID: app.bundleID, title: $0.title)
                }
            }
            if case .window(let id, let pid, _) = PinResolution.resolve(pin, windows: windows, apps: running),
               let window = windows.first(where: { $0.windowID == id && $0.pid == pid }) {
                changed = board.rebind(slot, to: Self.pinned(window, name: pin.appName)) || changed
            }
        }
        if changed { saved() }
    }

    /// alt+`slot`: goes to the pinned window, or back where the last jump came from when it is
    /// already focused. A closed window falls back to its app; a quit app is launched.
    func jump(_ slot: Int) {
        guard let pin = board[slot] else { return }
        let running = NSWorkspace.shared.runningApplications.filter(WindowStore.isCandidate)
        let mine = running.filter { pin.isSameApp(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier) }
        // The cache may lag behind a window that just opened or was renamed.
        for app in mine { store.refreshNow(app.processIdentifier) }
        let candidates = mine.flatMap { app in
            store.allWindows(for: app.processIdentifier).map {
                PinCandidate(windowID: $0.id, pid: app.processIdentifier, bundleID: app.bundleIdentifier, title: $0.title)
            }
        }
        let resolution = PinResolution.resolve(pin, windows: candidates, apps: mine.map { PinApp(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier) })
        pinLog.notice("jump ⌥\(slot): \(String(describing: resolution), privacy: .public)")

        let target: PinTarget
        switch resolution {
        case .window(let id, let pid, _):
            // Follows a new ID, and refreshes the saved title either way.
            if let window = candidates.first(where: { $0.windowID == id && $0.pid == pid }),
               board.rebind(slot, to: Self.pinned(window, name: pin.appName)) {
                saved()
            }
            target = PinTarget(pid: pid, windowID: id)
        case .app(let pid):
            guard let app = mine.first(where: { $0.processIdentifier == pid }) else { return }
            let snapshot = store.appSnapshot(app, onscreen: OnscreenWindows.current())
            guard let front = snapshot.windows.first(where: { !$0.isMinimized }) ?? store.allWindows(for: pid).first else {
                if !history.isLaunching(slot: slot) { history = PinHistory() }
                WindowActions.activate(snapshot) // no windows at all: the app itself
                return
            }
            target = PinTarget(pid: pid, windowID: front.id)
        case .launch(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return NSSound.beep() }
            let request = history.beginLaunch(slot: slot, from: Self.focusedWindow())
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                guard error != nil else { return }
                Task { @MainActor in self?.history.launchFailed(request) }
            }
            return
        case .nothing:
            return NSSound.beep()
        }
        guard let destination = history.jump(slot: slot, to: target, from: Self.focusedWindow()) else { return }
        focus(destination)
    }

    /// Raises `ref`'s window, or activates its app when the window is gone.
    private func focus(_ ref: PinTarget) {
        if let window = store.allWindows(for: ref.pid).first(where: { $0.id == ref.windowID }) {
            WindowActions.focus(window, pid: ref.pid)
        } else if let app = NSRunningApplication(processIdentifier: ref.pid) {
            WindowActions.activate(store.appSnapshot(app, onscreen: OnscreenWindows.current()))
        }
    }

    /// The frontmost app's focused window.
    private static func focusedWindow() -> PinTarget? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let element = AXUIElementCreateApplication(pid)
        guard let window: AXUIElement = element.attribute(kAXFocusedWindowAttribute), let id = window.windowID else { return nil }
        return PinTarget(pid: pid, windowID: id)
    }

    private static func pinned(_ c: PinCandidate, name: String) -> PinnedWindow {
        PinnedWindow(windowID: c.windowID, pid: c.pid, bundleID: c.bundleID, appName: name, title: c.title)
    }

    private func saved() {
        tapState.setPinnedSlots(board.pinnedSlots)
        guard persists else { return }
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(board), forKey: Self.defaultsKey)
        } catch {
            pinLog.error("cannot save pins: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func describe() -> String {
        board.pins.keys.sorted().map { "⌥\($0)=\(board.pins[$0]!.appName)#\(board.pins[$0]!.windowID)" }.joined(separator: " ")
    }
}
