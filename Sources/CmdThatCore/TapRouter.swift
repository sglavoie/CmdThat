/// One keyboard event, as the event tap sees it.
public struct TapInput: Equatable, Sendable {
    public enum Kind: Sendable { case keyDown, keyUp, flagsChanged }

    public var kind: Kind
    public var keyCode: UInt16
    public var alt: Bool
    public var shift: Bool
    public var command: Bool
    public var control: Bool
    public var characters: String?
    public var isRepeat: Bool

    public init(
        kind: Kind, keyCode: UInt16 = 0, alt: Bool = false, shift: Bool = false, command: Bool = false,
        control: Bool = false, characters: String? = nil, isRepeat: Bool = false
    ) {
        self.kind = kind
        self.keyCode = keyCode
        self.alt = alt
        self.shift = shift
        self.command = command
        self.control = control
        self.characters = characters
        self.isRepeat = isRepeat
    }
}

extension TapInput {
    /// Whether the modifier that keeps a session in `mode` open is down: alt for the switcher, cmd for the overview.
    public func holds(_ mode: SessionMode) -> Bool {
        switch mode {
        case .idle: return false
        case .switcher: return alt
        case .overview: return command
        }
    }
}

/// What the tap reports to the main thread. Each event carries its session so stale ones can be dropped.
public enum TapEvent: Equatable, Sendable {
    case openSwitcher(reverse: Bool, session: SessionWord)
    case openOverview(session: SessionWord)
    case key(SessionKey, session: SessionWord)
    /// The session's modifier (alt or cmd) was released: apply the session.
    case modifierReleased(session: SessionWord)
    /// alt+digit while idle, for a slot that holds a pin: go to the pinned window. No session opens.
    case jumpToPin(Int)
}

/// Session state the router reads and changes; shared with the main thread in the app.
public protocol SessionStore: AnyObject {
    var current: SessionWord { get }
    /// Starts a new session in `mode` and returns it.
    func begin(_ mode: SessionMode) -> SessionWord
    /// Ends `session` if it is still current; returns whether it did.
    @discardableResult func end(_ session: SessionWord) -> Bool
    /// The pin slots (1–9) that hold a window, as bits (bit n for slot n). alt+digit is taken
    /// only for these, so the others still type ¡ ™ £ and so on.
    var pinnedSlots: UInt16 { get }
}

/// The event tap's decisions, kept free of CoreGraphics so they can be tested.
///
/// While idle it takes only alt+tab, cmd+` and alt+digit for a pinned slot. While a session is open it takes every key
/// (so nothing leaks to the frontmost app) and ends the session when the modifier that opened it
/// (alt for the switcher, cmd for the overview) is released. alt+` is left alone: on US layouts it
/// is the dead key for a grave accent (à, è). Modifier
/// changes always pass through, so the system never believes alt is stuck. Any key whose
/// key-down was taken also has its key-up taken, even after the session has ended.
public struct TapRouter {
    public private(set) var swallowedUps = Set<UInt16>()

    public init() {}

    public struct Decision: Equatable {
        public var swallow: Bool
        public var event: TapEvent?
    }

    public mutating func route(_ input: TapInput, store: SessionStore) -> Decision {
        let session = store.current

        if input.kind == .flagsChanged {
            if session.mode != .idle, !input.holds(session.mode), store.end(session) {
                return Decision(swallow: false, event: .modifierReleased(session: session))
            }
            return Decision(swallow: false, event: nil)
        }

        let isDown = input.kind == .keyDown

        if session.mode == .idle {
            if isDown, input.command, !input.alt, !input.control, !input.shift,
               KeyMapper.isGrave(keyCode: input.keyCode, characters: input.characters) {
                // cmd+shift+` stays the system's reverse window cycling.
                swallowedUps.insert(input.keyCode)
                return Decision(swallow: true, event: .openOverview(session: store.begin(.overview)))
            }
            if isDown, input.alt, !input.command, !input.control {
                if input.keyCode == KeyCode.tab {
                    swallowedUps.insert(input.keyCode)
                    return Decision(swallow: true, event: .openSwitcher(reverse: input.shift, session: store.begin(.switcher)))
                }
                if !input.shift, let n = KeyCode.digit(input.keyCode), store.pinnedSlots & (1 << n) != 0 {
                    swallowedUps.insert(input.keyCode)
                    // Holding it down must not bounce between the pin and the way back.
                    return Decision(swallow: true, event: input.isRepeat ? nil : .jumpToPin(n))
                }
            }
            return Decision(swallow: !isDown && swallowedUps.remove(input.keyCode) != nil, event: nil)
        }

        // A session is open, so its modifier should be held. A key without it means the release was missed.
        if !input.holds(session.mode) {
            let event: TapEvent? = store.end(session) ? .modifierReleased(session: session) : nil
            let swallow = !isDown && swallowedUps.remove(input.keyCode) != nil
            return Decision(swallow: swallow, event: event)
        }

        guard isDown else {
            swallowedUps.remove(input.keyCode)
            return Decision(swallow: true, event: nil)
        }
        swallowedUps.insert(input.keyCode)
        let key = KeyMapper.map(keyCode: input.keyCode, shift: input.shift, characters: input.characters)
        // Holding an arrow or tab repeats; holding an action letter must not toggle it back and forth.
        if input.isRepeat, key.isToggle { return Decision(swallow: true, event: nil) }
        return Decision(swallow: true, event: .key(key, session: session))
    }
}
