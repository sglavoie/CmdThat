import AppKit
import CmdThatCore

/// `open -n -W --stdout F build/CmdThat.app --args --selftest-switcher REPORT`: drives the alt+tab
/// switcher's window actions end to end, through the app's own event tap and Accessibility grant.
///
/// It launches a copy of itself as a dummy app with two windows of its own (`--selftest-dummy`),
/// then posts real key events: ⌥⇥ to the dummy, T ↓ ↓ T, release (its two windows tile side by
/// side; their frames are printed against the expected ones), then pins: ⌥⇥ to the dummy, ↓ 1,
/// release (pins its front window to slot 1), ⌥⇥ ↓ ↓ release (focuses the other window), ⌥1 (back
/// to the pinned one), ⌥1 again (back again); the focused window is printed after each. Then ⌥⇥ to the dummy, ↓ W ↓ M,
/// release (one window closes, the other minimizes), then ⌥⇥ to the dummy, Q, release (the dummy
/// is asked to quit). A fresh dummy then exercises removal and restoration of one window.
/// The dummy writes what happened to it into REPORT. Releasing alt acts on the dummy only (`onlyActOn`), so a session
/// that lands on another app does nothing to it. Quit any running CmdThat first, or both taps take
/// the keys.
@MainActor
enum SelfTest {
    static func run(store: WindowStore, controller: SessionController, report: URL, tapRunning: Bool,
                    removed: RemovedService, defaults: UserDefaults, suiteName: String) async -> Bool {
        print("selftest: accessibility=\(Permissions.accessibility) tap=\(tapRunning)")
        guard tapRunning else { return false }
        guard removed.items.apps.isEmpty else {
            print("selftest: \(suiteName) loaded the seeded \(RemovedService.defaultsKey)")
            return false
        }
        try? Data().write(to: report)

        guard let dummy = await launchDummy(report: report, controller: controller) else { return false }
        defer { if dummy.isRunning { dummy.terminate() } }
        defer {
            controller.onlyActOn = -1
            if controller.activeSwitcher != nil { altUp() }
        }
        let openDummy = { await openSwitcher(on: dummy.processIdentifier, store: store, controller: controller) }

        print("selftest: round 0 (T ↓ ↓ T: tile)")
        guard await openDummy() else { return false }
        await press(KeyCode.t) // the app row: tags the front window
        await press(KeyCode.down)
        await press(KeyCode.down)
        await press(KeyCode.t)
        altUp()
        try? await Task.sleep(for: .seconds(1.5))
        reportTiles(pid: dummy.processIdentifier)

        print("selftest: round P (↓ 1: pin; ⌥1 jumps there, ⌥1 again goes back)")
        guard await openDummy() else { return false }
        await press(KeyCode.down)
        let pinned = focusedTitle(pid: dummy.processIdentifier)
        await press(KeyCode.digits[0])
        altUp()
        try? await Task.sleep(for: .seconds(1))
        print("selftest: pinned to ⌥1: \(pinned)")
        guard await openDummy() else { return false }
        await press(KeyCode.down)
        await press(KeyCode.down)
        altUp()
        try? await Task.sleep(for: .seconds(1))
        print("selftest: focused before ⌥1: \(focusedTitle(pid: dummy.processIdentifier))")
        for n in 1...2 {
            altDown()
            try? await Task.sleep(for: .milliseconds(400))
            await press(KeyCode.digits[0])
            altUp()
            try? await Task.sleep(for: .seconds(1))
            print("selftest: focused after ⌥1 #\(n): \(focusedTitle(pid: dummy.processIdentifier))")
        }

        print("selftest: round 1 (↓ W ↓ M)")
        guard await openDummy() else { return false }
        await press(KeyCode.down)
        await press(KeyCode.w)
        await press(KeyCode.down)
        await press(KeyCode.m)
        altUp()
        try? await Task.sleep(for: .seconds(1.5))

        print("selftest: round 2 (Q)")
        guard await openDummy() else { return false }
        await press(KeyCode.q)
        altUp()
        try? await Task.sleep(for: .seconds(2))

        print("selftest: dummy still running=\(dummy.isRunning)")
        print("selftest: dummy report:")
        print((try? String(contentsOf: report, encoding: .utf8)) ?? "(none)", terminator: "")
        guard !dummy.isRunning,
              let replacement = await launchDummy(report: report, controller: controller) else { return false }
        defer { if replacement.isRunning { replacement.terminate() } }
        guard await removeAndRestoreWindow(pid: replacement.processIdentifier, store: store, controller: controller),
              verifyAppEdit(removed: removed, defaults: defaults, suiteName: suiteName) else { return false }
        print("selftest: PASS window removal and restoration round trip and nonpersistent app-list edit")
        return true
    }

    private static func launchDummy(report: URL, controller: SessionController) async -> Process? {
        let dummy = Process()
        dummy.executableURL = Bundle.main.executableURL
        dummy.arguments = ["--selftest-dummy", report.path]
        do { try dummy.run() } catch {
            print("selftest: cannot launch dummy: \(error.localizedDescription)")
            return nil
        }
        controller.onlyActOn = dummy.processIdentifier
        try? await Task.sleep(for: .seconds(2.5))
        // Bring the background launch near the head of the MRU order.
        _ = SkyLight.focus(pid: dummy.processIdentifier, windowID: 0)
        try? await Task.sleep(for: .seconds(0.5))
        return dummy
    }

    private static func removeAndRestoreWindow(pid: pid_t, store: WindowStore, controller: SessionController) async -> Bool {
        print("selftest: round D (remove a window, reopen, restore, reopen)")
        guard await openSwitcher(on: pid, store: store, controller: controller) else { return false }
        await press(KeyCode.down)
        guard let target = controller.activeSwitcher?.selectedWindow,
              controller.activeSwitcher?.selectedApp.pid == pid else {
            print("selftest: could not select a dummy window for removal")
            return false
        }
        await press(KeyCode.d)
        altUp()
        try? await Task.sleep(for: .milliseconds(500))

        guard await openSwitcher(on: pid, store: store, controller: controller) else { return false }
        await press(KeyCode.grave)
        guard await selectDummy(pid, in: .bottom, controller: controller),
              let index = controller.activeSwitcher?.selectedApp.windows.firstIndex(where: { $0.id == target.id }) else {
            print("selftest: \(target.title) (\(target.id)) missing from the reopened bottom row")
            return false
        }
        print("selftest: reopened bottom row lists \(target.title) (\(target.id))")
        for _ in 0...index { await press(KeyCode.up) }
        guard controller.activeSwitcher?.selectedWindow?.id == target.id else {
            print("selftest: could not select the same dummy window for restoration")
            return false
        }
        await press(KeyCode.d)
        altUp()
        try? await Task.sleep(for: .milliseconds(500))

        guard await openSwitcher(on: pid, store: store, controller: controller),
              let reopened = controller.activeSwitcher, reopened.activeRow == .top,
              reopened.selectedApp.windows.contains(where: { $0.id == target.id }),
              !reopened.apps(in: .bottom).contains(where: { $0.pid == pid }) else {
            print("selftest: \(target.title) (\(target.id)) missing from the restored top list or dummy still in bottom row")
            return false
        }
        print("selftest: reopened top row lists \(target.title) (\(target.id)) after restoration")
        await press(KeyCode.escape)
        altUp()
        return true
    }

    private static func verifyAppEdit(removed: RemovedService, defaults: UserDefaults, suiteName: String) -> Bool {
        let key = RemovedService.defaultsKey
        let before = defaults.persistentDomain(forName: suiteName)?[key] as? Data
        let fixture = removed.items
        defer { removed.replace(with: fixture) }
        let bundleID = "com.sglavoie.cmdthat.selftest.edited"
        var edited = fixture
        edited.toggleApp(bundleID: bundleID, name: "Self-test edit")
        removed.replace(with: edited)
        let changed = removed.items.isRemoved(app: bundleID)
        let after = defaults.persistentDomain(forName: suiteName)?[key] as? Data
        let equal = before != nil && before == after
        print("selftest: domain=\(suiteName) key=\(key) seedLoaded=false inMemoryApp=\(bundleID) inMemoryChanged=\(changed) storedBytesEqual=\(equal)")
        return changed && equal
    }

    /// The title of the focused window, when it is `pid`'s; else which app has focus.
    private static func focusedTitle(pid: pid_t) -> String {
        guard let front = NSWorkspace.shared.frontmostApplication else { return "(no front app)" }
        guard front.processIdentifier == pid else { return "(another app: \(front.localizedName ?? "?"))" }
        let app = AXUIElementCreateApplication(pid)
        guard let window: AXUIElement = app.attribute(kAXFocusedWindowAttribute) else { return "(no focused window)" }
        return window.attribute(kAXTitleAttribute) ?? "(untitled)"
    }

    /// Prints the dummy's window frames and the frames a two-column layout should give them.
    private static func reportTiles(pid: pid_t) {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let frames = info.filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { w -> String? in
                guard let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
                return "\(w[kCGWindowName as String] as? String ?? "?") \(NSStringFromRect(r))"
            }
        print("selftest: tiled frames: \(frames.sorted())")
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        for screen in NSScreen.screens {
            let area = ScreenGeometry.cgRect(fromAppKit: screen.visibleFrame, primaryHeight: primaryHeight)
            let expected = TileLayout.columns.frames(count: 2, in: area, gap: SessionController.tileGap).map(NSStringFromRect)
            print("selftest: expected on \(screen.localizedName): \(expected)")
        }
    }

    /// Holds alt, presses tab, then moves the selection to `pid`'s app in the switcher's order.
    private static func openSwitcher(on pid: pid_t, store: WindowStore, controller: SessionController) async -> Bool {
        store.refreshNow(pid) // its second window may not have been seen yet
        altDown()
        // Keys posted right after alt goes down can arrive without it, which ends the session.
        try? await Task.sleep(for: .milliseconds(400))
        await press(KeyCode.tab)
        return await selectDummy(pid, in: .top, controller: controller)
    }

    private static func selectDummy(_ pid: pid_t, in row: SwitcherRow, controller: SessionController) async -> Bool {
        guard let session = controller.activeSwitcher, session.shown, session.activeRow == row,
              let index = session.apps(in: row).firstIndex(where: { $0.pid == pid }) else {
            print("selftest: dummy not in active \(row) row")
            return false
        }
        let offset = index - session.machine.appIndex
        for _ in 0..<abs(offset) { await press(offset < 0 ? KeyCode.left : KeyCode.right) }
        guard let selected = controller.activeSwitcher, selected.activeRow == row,
              selected.machine.hasSelection, selected.selectedApp.pid == pid else {
            print("selftest: could not select dummy in \(row) row")
            return false
        }
        print("selftest: dummy is app \(index) in \(row) with \(selected.selectedApp.windows.map(\.title))")
        return true
    }

    private static let optionKey: CGKeyCode = 58

    /// One source for every event, so they agree on whether alt is down.
    private static let source = CGEventSource(stateID: .privateState)

    private static func post(_ key: CGKeyCode, down: Bool, alt: Bool, type: CGEventType? = nil) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return }
        if let type { e.type = type }
        e.flags = alt ? .maskAlternate : []
        e.post(tap: .cghidEventTap)
    }

    private static func altDown() { post(optionKey, down: true, alt: true, type: .flagsChanged) }
    private static func altUp() { post(optionKey, down: false, alt: false, type: .flagsChanged) }

    private static func press(_ key: CGKeyCode) async {
        post(key, down: true, alt: true)
        try? await Task.sleep(for: .milliseconds(80))
        post(key, down: false, alt: true)
        try? await Task.sleep(for: .milliseconds(250))
    }
}

/// The self-test's target: a regular app with two windows that records what is done to them.
@MainActor
final class SelfTestDummy: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let report: URL
    private var windows: [NSWindow] = []

    init(report: URL) { self.report = report }

    private func note(_ line: String) {
        guard let h = try? FileHandle(forWritingTo: report) else { return }
        h.seekToEndOfFile()
        h.write(Data("\(line)\n".utf8))
        try? h.close()
    }

    func applicationDidFinishLaunching(_: Notification) {
        for (i, title) in ["Selftest A", "Selftest B"].enumerated() {
            let w = NSWindow(
                contentRect: NSRect(x: 200 + i * 60, y: 300 - i * 60, width: 420, height: 220),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            w.title = title
            w.tabbingMode = .disallowed // "Prefer tabs" would merge the two into one tabbed window
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.makeKeyAndOrderFront(nil)
            windows.append(w)
        }
        NSApp.activate()
        note("dummy ready")
    }

    func windowWillClose(_ n: Notification) { note("closed \((n.object as? NSWindow)?.title ?? "?")") }
    func windowDidMiniaturize(_ n: Notification) { note("minimized \((n.object as? NSWindow)?.title ?? "?")") }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        note("quit requested")
        return .terminateNow
    }
}
