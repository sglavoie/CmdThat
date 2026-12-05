import AppKit
import CmdThatCore

/// `open -n -W --stdout F build/CmdThat.app --args --selftest-switcher REPORT`: drives the alt+tab
/// switcher's window actions end to end, through the app's own event tap and Accessibility grant.
///
/// It launches a copy of itself as a dummy app with two windows of its own (`--selftest-dummy`),
/// then posts real key events: ⌥⇥ to the dummy, ↓ W ↓ M, release (one window closes, the other
/// minimizes), then ⌥⇥ to the dummy, Q, release (the dummy is asked to quit). The dummy writes what
/// happened to it into REPORT. Acts on no other app's windows. Quit any running CmdThat first, or
/// both taps take the keys.
@MainActor
enum SelfTest {
    static func run(store: WindowStore, report: URL, tapRunning: Bool) async {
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
        defer { if dummy.isRunning { dummy.terminate() } }
        try? await Task.sleep(for: .seconds(2.5))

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

    /// Holds alt, presses tab, then moves the selection to `pid`'s app in the switcher's order.
    private static func openSwitcher(on pid: pid_t, store: WindowStore) async -> Bool {
        let apps = store.snapshot(onscreen: OnscreenWindows.current())
        guard let index = apps.firstIndex(where: { $0.pid == pid }) else {
            print("selftest: dummy not in the switcher (\(apps.map(\.name)))")
            return false
        }
        print("selftest: dummy is app \(index) with \(apps[index].windows.map(\.title))")
        altDown()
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

    private static func post(_ key: CGKeyCode, down: Bool, alt: Bool, type: CGEventType? = nil) {
        guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: key, keyDown: down) else { return }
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
                styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false
            )
            w.title = title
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
