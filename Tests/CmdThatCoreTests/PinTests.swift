import Foundation
import Testing
@testable import CmdThatCore

private func pin(_ id: UInt32, pid: Int32 = 10, bundle: String? = "com.example.editor", title: String = "main.swift") -> PinnedWindow {
    PinnedWindow(windowID: id, pid: pid, bundleID: bundle, appName: "Editor", title: title)
}

private final class PinStore: SessionStore {
    var current = SessionWord(generation: 0, mode: .idle)
    var pinnedSlots: UInt16 = 0
    func begin(_ mode: SessionMode) -> SessionWord { current = current.next(mode); return current }
    func end(_ session: SessionWord) -> Bool {
        guard current == session else { return false }
        current = session.ended
        return true
    }
}

@Suite struct PinBoardTests {
    @Test func pinsMovesAndUnpins() {
        var b = PinBoard()
        let pinned = b.toggle(1, window: pin(100))
        #expect(pinned)
        #expect(b.slot(of: 100, pid: 10) == 1)
        #expect(b.pinnedSlots == 0b10)
        // The same window on another slot moves there: one slot per window.
        b.toggle(3, window: pin(100))
        #expect(b[1] == nil && b.slot(of: 100, pid: 10) == 3)
        // Another window on a held slot replaces it.
        b.toggle(3, window: pin(200))
        #expect(b.slot(of: 100, pid: 10) == nil && b.slot(of: 200, pid: 10) == 3)
        // The same digit on the same window unpins.
        b.toggle(3, window: pin(200))
        #expect(b.isEmpty && b.pinnedSlots == 0)
        // Slots are 1–9.
        let zero = b.toggle(0, window: pin(1)), ten = b.toggle(10, window: pin(1))
        #expect(!zero && !ten)
    }

    @Test func aWindowIDNeedsItsPidToo() {
        var b = PinBoard()
        b.toggle(1, window: pin(100, pid: 10))
        #expect(b.slot(of: 100, pid: 20) == nil)
        // Another app's window with the same ID is a different window: both can be pinned.
        b.toggle(2, window: pin(100, pid: 20))
        #expect(b.slot(of: 100, pid: 10) == 1 && b.slot(of: 100, pid: 20) == 2)
    }

    @Test func rebindKeepsTheSlotButNeverDoublesAWindow() {
        var b = PinBoard()
        b.toggle(1, window: pin(100))
        b.toggle(2, window: pin(200))
        let moved = b.rebind(1, to: pin(300, pid: 11))
        #expect(moved && b.slot(of: 300, pid: 11) == 1)
        let doubled = b.rebind(1, to: pin(200)), empty = b.rebind(5, to: pin(400))
        #expect(!doubled && !empty)
    }

    @Test func lowestSlotPerAppAndBits() {
        var b = PinBoard()
        b.toggle(5, window: pin(1, pid: 10))
        b.toggle(2, window: pin(2, pid: 10))
        b.toggle(9, window: pin(3, pid: 20))
        #expect(b.lowestSlot(pid: 10) == 2)
        #expect(b.lowestSlot(pid: 20) == 9)
        #expect(b.lowestSlot(pid: 30) == nil)
        #expect(b.pinnedSlots == (1 << 2) | (1 << 5) | (1 << 9))
    }

    @Test func survivesARoundTripThroughJSON() throws {
        var b = PinBoard()
        b.toggle(1, window: pin(1))
        b.toggle(4, window: pin(2, bundle: nil, title: ""))
        let decoded = try JSONDecoder().decode(PinBoard.self, from: JSONEncoder().encode(b))
        #expect(decoded == b)
    }
}

@Suite struct PinResolutionTests {
    let apps = [PinApp(pid: 10, bundleID: "com.example.editor"), PinApp(pid: 20, bundleID: "com.example.browser")]

    @Test func findsTheSameWindow() {
        let windows = [PinCandidate(windowID: 100, pid: 10, bundleID: "com.example.editor", title: "renamed")]
        #expect(PinResolution.resolve(pin(100), windows: windows, apps: apps) == .window(windowID: 100, pid: 10, rebound: false))
    }

    @Test func aReusedWindowIDInAnotherAppIsNotThePin() {
        // After a reboot, window IDs start over: 100 now belongs to the browser.
        let windows = [PinCandidate(windowID: 100, pid: 20, bundleID: "com.example.browser", title: "main.swift")]
        #expect(PinResolution.resolve(pin(100), windows: windows, apps: apps) == .app(pid: 10))
    }

    @Test func findsItsWindowAgainByTitleAfterARelaunch() {
        let windows = [
            PinCandidate(windowID: 7, pid: 11, bundleID: "com.example.editor", title: "other.swift"),
            PinCandidate(windowID: 8, pid: 11, bundleID: "com.example.editor", title: "main.swift"),
        ]
        let relaunched = [PinApp(pid: 11, bundleID: "com.example.editor")]
        #expect(PinResolution.resolve(pin(100), windows: windows, apps: relaunched) == .window(windowID: 8, pid: 11, rebound: true))
    }

    @Test func closedWindowFallsBackToItsRunningAppDespiteMatchingTitle() {
        let finder = "com.apple.finder"
        let closed = pin(101, bundle: finder, title: "Downloads")
        let windows = [
            PinCandidate(windowID: 303, pid: closed.pid, bundleID: finder, title: "Documents"),
            PinCandidate(windowID: 202, pid: closed.pid, bundleID: finder, title: "Downloads"),
        ]
        let running = [PinApp(pid: closed.pid, bundleID: finder)]
        #expect(PinResolution.resolve(closed, windows: windows, apps: running) == .app(pid: closed.pid))
    }

    @Test func fallsBackToTheAppThenToLaunchingIt() {
        #expect(PinResolution.resolve(pin(100, title: "gone"), windows: [], apps: apps) == .app(pid: 10))
        #expect(PinResolution.resolve(pin(100), windows: [], apps: []) == .launch(bundleID: "com.example.editor"))
        #expect(PinResolution.resolve(pin(100, bundle: nil), windows: [], apps: []) == .nothing)
    }

    @Test func prefersThePinsOwnCopyOfAnApp() {
        let two = [PinApp(pid: 30, bundleID: "com.example.editor"), PinApp(pid: 10, bundleID: "com.example.editor")]
        #expect(PinResolution.resolve(pin(100, title: ""), windows: [], apps: two) == .app(pid: 10))
    }

    @Test func untitledWindowsAreNotMatchedByTitle() {
        let windows = [PinCandidate(windowID: 8, pid: 10, bundleID: "com.example.editor", title: "")]
        #expect(PinResolution.resolve(pin(100, title: ""), windows: windows, apps: apps) == .app(pid: 10))
    }

    @Test func withoutABundleIDItMatchesByPid() {
        let windows = [PinCandidate(windowID: 8, pid: 10, bundleID: nil, title: "main.swift")]
        #expect(PinResolution.resolve(pin(100, bundle: nil), windows: windows, apps: []) == .window(windowID: 8, pid: 10, rebound: true))
    }
}

private func step(_ h: inout PinHistory, _ slot: Int, _ target: PinTarget, _ focused: PinTarget?) -> PinTarget? {
    h.jump(slot: slot, to: target, from: focused)
}

@Suite struct PinHistoryTests {
    let editor = PinTarget(pid: 10, windowID: 1)
    let browser = PinTarget(pid: 20, windowID: 2)
    let terminal = PinTarget(pid: 30, windowID: 3)

    @Test func pressingAgainGoesBackAndForth() {
        var h = PinHistory()
        #expect(step(&h, 1, editor, browser) == editor)
        #expect(step(&h, 1, editor, editor) == browser) // back
        #expect(step(&h, 1, editor, browser) == editor) // and there again
    }

    @Test(arguments: [nil, UInt32(99)]) func samePinReturnsFromAWindowlessApp(focusedWindowID: UInt32?) {
        var history = PinHistory()
        let finder = PinTarget(pid: 40, windowID: nil)
        let focused = PinTarget(pid: finder.pid, windowID: focusedWindowID)
        #expect(step(&history, 1, finder, editor) == finder)
        #expect(step(&history, 1, finder, focused) == editor)
        #expect(step(&history, 1, finder, editor) == finder)
    }

    @Test func samePinReturnsAfterLaunchingItsApp() {
        var history = PinHistory()
        history.beginLaunch(slot: 1, from: browser)
        #expect(step(&history, 1, editor, editor) == browser)
        #expect(step(&history, 1, editor, browser) == editor)
    }

    @Test func windowlessLaunchRetryPreservesTheOriginalWindow() {
        var history = PinHistory()
        let launching = PinTarget(pid: editor.pid, windowID: nil)
        history.beginLaunch(slot: 1, from: browser)
        #expect(step(&history, 1, launching, terminal) == launching)
        #expect(step(&history, 1, editor, editor) == browser)
    }

    @Test func reassigningALaunchingSlotDiscardsItsOrigin() throws {
        var history = PinHistory()
        var board = PinBoard()
        board.toggle(1, window: pin(try #require(editor.windowID), pid: editor.pid))
        history.beginLaunch(slot: 1, from: browser)
        var edited = board
        edited.toggle(1, window: pin(try #require(terminal.windowID), pid: terminal.pid))
        history.pinsEdited(from: board, to: edited)
        #expect(step(&history, 1, terminal, terminal) == nil)
    }

    @Test func launchFailureOnlyCancelsItsOwnReturn() {
        var history = PinHistory()
        let first = history.beginLaunch(slot: 1, from: browser)
        let retry = history.beginLaunch(slot: 1, from: nil)
        history.launchFailed(first)
        #expect(step(&history, 1, editor, editor) == browser)

        let next = history.beginLaunch(slot: 2, from: terminal)
        history.launchFailed(retry)
        history.launchFailed(next)
        #expect(step(&history, 2, editor, editor) == nil)
    }

    @Test func onThePinWithNowhereToGoBackItStays() {
        var h = PinHistory()
        #expect(step(&h, 1, editor, editor) == nil)
        #expect(step(&h, 1, editor, nil) == editor)
        #expect(step(&h, 1, editor, editor) == nil)
    }

    @Test func chainsAcrossSlots() {
        var h = PinHistory()
        #expect(step(&h, 1, editor, terminal) == editor)
        #expect(step(&h, 2, browser, editor) == browser)
        #expect(step(&h, 2, browser, browser) == editor)
    }

    @Test func manuallyFocusingAnotherPinnedWindowDoesNotReturnToThePreviousOrigin() {
        var h = PinHistory()
        #expect(step(&h, 1, editor, terminal) == editor)
        #expect(step(&h, 2, browser, browser) == nil)
    }

    @Test func twoSlotsResolvingToTheSameWindowDoNotShareAReturnJump() {
        var h = PinHistory()
        #expect(step(&h, 1, editor, terminal) == editor)
        #expect(step(&h, 2, editor, editor) == nil)
    }

    @Test func reassigningTheSameSlotDoesNotReuseItsReturnJump() {
        var h = PinHistory()
        #expect(step(&h, 1, editor, terminal) == editor)
        #expect(step(&h, 1, browser, browser) == nil)
    }
}

@Suite struct PinKeyTests {
    @Test func digitsMapByPosition() {
        #expect(KeyMapper.map(keyCode: 18, shift: false, characters: "1") == .digit(1))
        #expect(KeyMapper.map(keyCode: 25, shift: false, characters: "9") == .digit(9))
        // AZERTY types & on the 1 key: still slot 1.
        #expect(KeyMapper.map(keyCode: 18, shift: false, characters: "&") == .digit(1))
        #expect(KeyMapper.map(keyCode: 29, shift: false, characters: "0") == .other)
        #expect(SessionKey.digit(3).isToggle && SessionKey.letter("m").isToggle && !SessionKey.down.isToggle)
    }

    @Test func altDigitJumpsOnlyForPinnedSlots() {
        var r = TapRouter(); let s = PinStore()
        s.pinnedSlots = 1 << 2
        // Slot 1 is empty: alt+1 still types ¡.
        #expect(r.route(TapInput(kind: .keyDown, keyCode: 18, alt: true), store: s) == .init(swallow: false, event: nil))
        #expect(r.route(TapInput(kind: .keyUp, keyCode: 18, alt: true), store: s).swallow == false)
        // Slot 2 holds a pin: taken, with its key-up, and no session opens.
        #expect(r.route(TapInput(kind: .keyDown, keyCode: 19, alt: true), store: s) == .init(swallow: true, event: .jumpToPin(2)))
        #expect(s.current.mode == .idle)
        #expect(r.route(TapInput(kind: .keyDown, keyCode: 19, alt: true, isRepeat: true), store: s) == .init(swallow: true, event: nil))
        #expect(r.route(TapInput(kind: .keyUp, keyCode: 19, alt: true), store: s).swallow)
        // Not with shift, command or control, nor without alt.
        for input in [
            TapInput(kind: .keyDown, keyCode: 19, alt: true, shift: true),
            TapInput(kind: .keyDown, keyCode: 19, alt: true, command: true),
            TapInput(kind: .keyDown, keyCode: 19, alt: true, control: true),
            TapInput(kind: .keyDown, keyCode: 19),
        ] {
            #expect(r.route(input, store: s) == .init(swallow: false, event: nil))
        }
    }

    @Test func inASessionDigitsArePinKeysAndDoNotRepeat() {
        var r = TapRouter(); let s = PinStore()
        _ = r.route(TapInput(kind: .keyDown, keyCode: KeyCode.tab, alt: true), store: s)
        let session = s.current
        #expect(r.route(TapInput(kind: .keyDown, keyCode: 20, alt: true), store: s) == .init(swallow: true, event: .key(.digit(3), session: session)))
        #expect(r.route(TapInput(kind: .keyDown, keyCode: 20, alt: true, isRepeat: true), store: s) == .init(swallow: true, event: nil))
    }
}
