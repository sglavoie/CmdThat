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
/// is asked to quit). The dummy writes what
/// happened to it into REPORT. Releasing alt acts on the dummy only (`onlyActOn`), so a session
/// that lands on another app does nothing to it. Quit any running CmdThat first, or both taps take
/// the keys.
@MainActor
enum SelfTest {
    static func run(store: WindowStore, controller: SessionController, report: URL, tapRunning: Bool) async {
        print("selftest: accessibility=\(Permissions.accessibility) tap=\(tapRunning)")
        guard tapRunning, let exe = Bundle.main.executableURL else { return }
        try? Data().write(to: report)

        let dummy = Process()
        dummy.executableURL = exe
        dummy.arguments = ["--selftest-dummy", report.path]
        do { try dummy.run() } catch {
            print("selftest: cannot launch dummy: \(error.localizedDescription)")
            return
        }
        controller.onlyActOn = dummy.processIdentifier
        defer { if dummy.isRunning { dummy.terminate() } }
        try? await Task.sleep(for: .seconds(2.5))
        // A background launch is not activated, which would leave the dummy last in the switcher
        // and many tabs away; bring it to the front so it is one key away.
        _ = SkyLight.focus(pid: dummy.processIdentifier, windowID: 0)
        try? await Task.sleep(for: .seconds(0.5))

        print("selftest: round 0 (T ↓ ↓ T: tile)")
        guard await openSwitcher(on: dummy.processIdentifier, store: store) else { return }
        await press(KeyCode.t) // the app row: tags the front window
        await press(KeyCode.down)
        await press(KeyCode.down)
        await press(KeyCode.t)
        altUp()
        try? await Task.sleep(for: .seconds(1.5))
        reportTiles(pid: dummy.processIdentifier)

        print("selftest: round P (↓ 1: pin; ⌥1 jumps there, ⌥1 again goes back)")
        guard await openSwitcher(on: dummy.processIdentifier, store: store) else { return }
        await press(KeyCode.down)
        let pinned = focusedTitle(pid: dummy.processIdentifier)
        await press(KeyCode.digits[0])
        altUp()
        try? await Task.sleep(for: .seconds(1))
        print("selftest: pinned to ⌥1: \(pinned)")
        guard await openSwitcher(on: dummy.processIdentifier, store: store) else { return }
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
        guard await openSwitcher(on: dummy.processIdentifier, store: store) else { return }
        await press(KeyCode.down)
        await press(KeyCode.w)
        await press(KeyCode.down)
        await press(KeyCode.m)
        altUp()
        try? await Task.sleep(for: .seconds(1.5))

        print("selftest: round 2 (Q)")
        guard await openSwitcher(on: dummy.processIdentifier, store: store) else { return }
        await press(KeyCode.q)
        altUp()
        try? await Task.sleep(for: .seconds(2))

        print("selftest: dummy still running=\(dummy.isRunning)")
        print("selftest: dummy report:")
        print((try? String(contentsOf: report, encoding: .utf8)) ?? "(none)", terminator: "")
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
    private static func openSwitcher(on pid: pid_t, store: WindowStore) async -> Bool {
        store.refreshNow(pid) // its second window may not have been seen yet
        let apps = store.snapshot(onscreen: OnscreenWindows.current())
        guard let index = apps.firstIndex(where: { $0.pid == pid }) else {
            print("selftest: dummy not in the switcher (\(apps.map(\.name)))")
            return false
        }
        print("selftest: dummy is app \(index) with \(apps[index].windows.map(\.title))")
        altDown()
        // Keys posted right after alt goes down can arrive without it, which ends the session.
        try? await Task.sleep(for: .milliseconds(400))
        await press(KeyCode.tab) // selects app 1, or app 0 when it is the only one
        if apps.count > 1 {
            if index == 0 {
                await press(KeyCode.left)
            } else {
                for _ in 1..<index { await press(KeyCode.tab) }
            }
        }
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
