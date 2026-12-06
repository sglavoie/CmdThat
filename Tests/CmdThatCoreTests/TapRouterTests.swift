import Testing
@testable import CmdThatCore

private final class FakeStore: SessionStore {
    var current = SessionWord(generation: 0, mode: .idle)
    var pinnedSlots: UInt16 = 0

    func begin(_ mode: SessionMode) -> SessionWord {
        current = current.next(mode)
        return current
    }

    func end(_ session: SessionWord) -> Bool {
        guard current == session else { return false }
        current = session.ended
        return true
    }
}

private func down(_ code: UInt16, alt: Bool = true, shift: Bool = false, command: Bool = false, chars: String? = nil, isRepeat: Bool = false) -> TapInput {
    TapInput(kind: .keyDown, keyCode: code, alt: alt, shift: shift, command: command, characters: chars, isRepeat: isRepeat)
}

private func up(_ code: UInt16, alt: Bool = true) -> TapInput {
    TapInput(kind: .keyUp, keyCode: code, alt: alt)
}

private func flags(alt: Bool) -> TapInput {
    TapInput(kind: .flagsChanged, keyCode: 58, alt: alt)
}

@Suite struct TapRouterTests {
    @Test func idleTypingPassesThrough() {
        var r = TapRouter(); let s = FakeStore()
        #expect(r.route(down(0, alt: false, chars: "a"), store: s) == .init(swallow: false, event: nil))
        #expect(r.route(up(0, alt: false), store: s) == .init(swallow: false, event: nil))
        // alt+letter (typing special characters) is not ours either.
        #expect(r.route(down(KeyCode.w, chars: "w"), store: s).swallow == false)
        // cmd+alt+tab belongs to someone else.
        #expect(r.route(down(KeyCode.tab, command: true), store: s).swallow == false)
    }

    @Test func fullSwitcherSession() {
        var r = TapRouter(); let s = FakeStore()
        let open = r.route(down(KeyCode.tab), store: s)
        let session = SessionWord(generation: 1, mode: .switcher)
        #expect(open == .init(swallow: true, event: .openSwitcher(reverse: false, session: session)))
        #expect(r.route(up(KeyCode.tab), store: s) == .init(swallow: true, event: nil))
        #expect(r.route(down(KeyCode.down), store: s) == .init(swallow: true, event: .key(.down, session: session)))
        #expect(r.route(down(KeyCode.down, isRepeat: true), store: s).event == .key(.down, session: session))
        // Letters reach the switcher (it ignores them) but never the frontmost app.
        #expect(r.route(down(0, chars: "a"), store: s).swallow)
        // Shift changes pass through and do not end the session.
        #expect(r.route(TapInput(kind: .flagsChanged, keyCode: 56, alt: true, shift: true), store: s) == .init(swallow: false, event: nil))
        // Releasing alt ends it; the modifier event itself passes through.
        #expect(r.route(flags(alt: false), store: s) == .init(swallow: false, event: .modifierReleased(session: session)))
        #expect(s.current.mode == .idle)
        // Key-ups of keys taken during the session are still taken afterwards.
        #expect(r.route(up(KeyCode.down, alt: false), store: s).swallow)
        #expect(r.route(up(0, alt: false), store: s).swallow)
        #expect(r.swallowedUps.isEmpty)
    }

    @Test func shiftAltTabOpensReversed() {
        var r = TapRouter(); let s = FakeStore()
        #expect(r.route(down(KeyCode.tab, shift: true), store: s).event == .openSwitcher(reverse: true, session: SessionWord(generation: 1, mode: .switcher)))
    }

    @Test func overviewOpensByCmdGraveAndRepeatedLettersAreDropped() {
        var r = TapRouter(); let s = FakeStore()
        let session = SessionWord(generation: 1, mode: .overview)
        #expect(r.route(down(KeyCode.grave, alt: false, command: true, chars: "`"), store: s).event == .openOverview(session: session))
        #expect(r.route(down(KeyCode.w, alt: false, command: true, chars: "w"), store: s).event == .key(.letter("w"), session: session))
        #expect(r.route(down(KeyCode.w, alt: false, command: true, chars: "w", isRepeat: true), store: s) == .init(swallow: true, event: nil))
    }

    @Test func overviewEndsWhenCmdIsReleasedNotAlt() {
        var r = TapRouter(); let s = FakeStore()
        _ = r.route(down(KeyCode.grave, alt: false, command: true, chars: "`"), store: s)
        let session = s.current
        // Neither alt changes nor shift end it: only cmd does.
        #expect(r.route(TapInput(kind: .flagsChanged, keyCode: 56, shift: true, command: true), store: s) == .init(swallow: false, event: nil))
        #expect(r.route(down(KeyCode.right, alt: false, command: true), store: s).event == .key(.right, session: session))
        #expect(r.route(TapInput(kind: .flagsChanged, keyCode: 55), store: s) == .init(swallow: false, event: .modifierReleased(session: session)))
        #expect(s.current.mode == .idle)
        #expect(r.route(up(KeyCode.right, alt: false), store: s).swallow)
    }

    @Test func missedCmdReleaseIsRecoveredOnTheNextKey() {
        var r = TapRouter(); let s = FakeStore()
        _ = r.route(down(KeyCode.grave, alt: false, command: true, chars: "`"), store: s)
        let session = s.current
        #expect(r.route(down(0, alt: false, chars: "a"), store: s) == .init(swallow: false, event: .modifierReleased(session: session)))
        #expect(s.current.mode == .idle)
    }

    @Test func altGraveTypesTheGraveAccent() {
        var r = TapRouter(); let s = FakeStore()
        // alt+` is the dead key for à, è on US layouts: it goes to the app.
        #expect(r.route(down(KeyCode.grave, chars: "`"), store: s) == .init(swallow: false, event: nil))
        #expect(r.route(up(KeyCode.grave), store: s) == .init(swallow: false, event: nil))
    }

    @Test func otherCmdGraveVariantsAreNotTaken() {
        var r = TapRouter(); let s = FakeStore()
        for input in [
            down(KeyCode.grave, alt: false, shift: true, command: true, chars: "~"), // system reverse cycling
            down(KeyCode.grave, alt: true, command: true, chars: "`"),
            TapInput(kind: .keyDown, keyCode: KeyCode.grave, command: true, control: true, characters: "`"),
        ] {
            #expect(r.route(input, store: s) == .init(swallow: false, event: nil))
        }
        #expect(s.current.mode == .idle)
    }

    @Test func missedAltReleaseIsRecoveredOnTheNextKey() {
        var r = TapRouter(); let s = FakeStore()
        _ = r.route(down(KeyCode.tab), store: s)
        let session = s.current
        // A key arrives without alt: the session ends and this key goes to the app.
        #expect(r.route(down(0, alt: false, chars: "a"), store: s) == .init(swallow: false, event: .modifierReleased(session: session)))
        #expect(s.current.mode == .idle)
    }

    @Test func sessionEndedByMainThreadStopsTakingKeys() {
        var r = TapRouter(); let s = FakeStore()
        _ = r.route(down(KeyCode.tab), store: s)
        _ = s.end(s.current) // esc handled on the main thread
        // alt still held: a new alt+tab starts a fresh session with a new generation.
        #expect(r.route(down(KeyCode.tab), store: s).event == .openSwitcher(reverse: false, session: SessionWord(generation: 2, mode: .switcher)))
        // Releasing alt only ends the current session once.
        #expect(r.route(flags(alt: false), store: s).event == .modifierReleased(session: SessionWord(generation: 2, mode: .switcher)))
        #expect(r.route(flags(alt: false), store: s).event == nil)
    }
}
