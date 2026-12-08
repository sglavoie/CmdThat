import Foundation

/// A window pinned to a slot: digit n in a panel pins it, alt+n jumps to it from anywhere.
///
/// Window IDs and pids only hold while the app runs, so the app's bundle ID and the window's title
/// are kept too: they let a pin find its window again after the app or CmdThat relaunches.
public struct PinnedWindow: Codable, Equatable, Sendable {
    public var windowID: UInt32
    public var pid: Int32
    public var bundleID: String?
    public var appName: String
    public var title: String

    public init(windowID: UInt32, pid: Int32, bundleID: String?, appName: String, title: String) {
        self.windowID = windowID
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
    }

    /// Whether `pid`/`bundleID` is this pin's app: by bundle ID when there is one, else by pid.
    public func isSameApp(pid: Int32, bundleID: String?) -> Bool {
        if let mine = self.bundleID { return mine == bundleID }
        return pid == self.pid
    }
}

/// The nine pin slots. A window holds at most one slot and a slot at most one window.
public struct PinBoard: Codable, Equatable, Sendable {
    public static let slots = 1...9

    public private(set) var pins: [Int: PinnedWindow] = [:]

    public init() {}

    public var isEmpty: Bool { pins.isEmpty }

    /// The pinned slots as bits, bit n for slot n (what the event tap reads).
    public var pinnedSlots: UInt16 {
        pins.keys.reduce(0) { $0 | (1 << UInt16($1)) }
    }

    public subscript(slot: Int) -> PinnedWindow? { pins[slot] }

    /// The slot holding this window. Both IDs must match: window IDs start over after a reboot,
    /// so a stale pin's ID may now name another app's window.
    public func slot(of windowID: UInt32, pid: Int32) -> Int? {
        pins.first { $0.value.windowID == windowID && $0.value.pid == pid }?.key
    }

    /// The lowest slot pinned to a window of `pid`, for the app's icon.
    public func lowestSlot(pid: Int32) -> Int? {
        pins.filter { $0.value.pid == pid }.keys.min()
    }

    /// Digit `slot` pressed on `window`: pins it there, taking it from any other slot and
    /// replacing what the slot held. On the window the slot already holds, unpins it.
    /// Returns whether anything changed.
    @discardableResult
    public mutating func toggle(_ slot: Int, window: PinnedWindow) -> Bool {
        guard Self.slots.contains(slot) else { return false }
        if pins[slot]?.windowID == window.windowID, pins[slot]?.pid == window.pid {
            pins[slot] = nil
            return true
        }
        if let old = self.slot(of: window.windowID, pid: window.pid) { pins[old] = nil }
        pins[slot] = window
        return true
    }

    /// Points `slot` at another window (its pin found it again under a new ID), keeping the slot.
    /// Not at a window another slot holds. Returns whether it did.
    @discardableResult
    public mutating func rebind(_ slot: Int, to window: PinnedWindow) -> Bool {
        guard pins[slot] != nil, pins[slot] != window else { return false }
        if let other = self.slot(of: window.windowID, pid: window.pid), other != slot { return false }
        pins[slot] = window
        return true
    }

    public mutating func unpin(_ slot: Int) { pins[slot] = nil }

    public mutating func clear() { pins.removeAll() }
}

/// A window somewhere on the system, as a pin may see it.
public struct PinCandidate: Equatable, Sendable {
    public var windowID: UInt32
    public var pid: Int32
    public var bundleID: String?
    public var title: String

    public init(windowID: UInt32, pid: Int32, bundleID: String?, title: String) {
        self.windowID = windowID
        self.pid = pid
        self.bundleID = bundleID
        self.title = title
    }
}

/// A running app, as a pin may see it.
public struct PinApp: Equatable, Sendable {
    public var pid: Int32
    public var bundleID: String?

    public init(pid: Int32, bundleID: String?) {
        self.pid = pid
        self.bundleID = bundleID
    }
}

/// Where alt+n should take you.
public enum PinResolution: Equatable, Sendable {
    /// The pinned window itself. `rebound`: it was found by its title under a new ID, so the
    /// slot should follow it.
    case window(windowID: UInt32, pid: Int32, rebound: Bool)
    /// The window is gone but its app runs: its front window.
    case app(pid: Int32)
    /// The app is not running: launch it.
    case launch(bundleID: String)
    case nothing

    /// Finds `pin`'s window among `windows` (front to back), or failing that its app among `apps`.
    public static func resolve(_ pin: PinnedWindow, windows: [PinCandidate], apps: [PinApp]) -> PinResolution {
        if windows.contains(where: { $0.windowID == pin.windowID && $0.pid == pin.pid }) {
            return .window(windowID: pin.windowID, pid: pin.pid, rebound: false)
        }
        // A missing window ID in the original process means the window closed.
        let running = apps.filter { pin.isSameApp(pid: $0.pid, bundleID: $0.bundleID) }
        if running.contains(where: { $0.pid == pin.pid }) { return .app(pid: pin.pid) }
        // After a relaunch the window has a new ID: an untouched title finds it again.
        if !pin.title.isEmpty,
           let match = windows.first(where: { pin.isSameApp(pid: $0.pid, bundleID: $0.bundleID) && $0.title == pin.title }) {
            return .window(windowID: match.windowID, pid: match.pid, rebound: true)
        }
        if let app = running.first {
            return .app(pid: app.pid)
        }
        if let bundleID = pin.bundleID { return .launch(bundleID: bundleID) }
        return .nothing
    }
}

/// A window to focus, or just its app when there is no window.
public struct PinTarget: Equatable, Sendable {
    public var pid: Int32
    public var windowID: UInt32?

    public init(pid: Int32, windowID: UInt32?) {
        self.pid = pid
        self.windowID = windowID
    }

    fileprivate func matchesFocus(_ focused: PinTarget?) -> Bool {
        pid == focused?.pid && (windowID == nil || windowID == focused?.windowID)
    }
}

/// Pressing the same pin shortcut at its last destination returns to the origin.
public struct PinHistory: Equatable, Sendable {
    public private(set) var origin: PinTarget?
    private var lastSlot: Int?
    private var lastTarget: PinTarget?
    private var pendingLaunch: UUID?

    public init() {}

    /// Save the origin before launch takes focus. The new window ID is resolved on the next press.
    @discardableResult
    public mutating func beginLaunch(slot: Int, from focused: PinTarget?) -> UUID {
        let request = UUID()
        if !isLaunching(slot: slot) { origin = focused }
        lastSlot = slot
        lastTarget = nil
        pendingLaunch = request
        return request
    }

    public func isLaunching(slot: Int) -> Bool {
        lastSlot == slot && pendingLaunch != nil
    }

    public mutating func launchFailed(_ request: UUID) {
        if pendingLaunch == request { self = PinHistory() }
    }

    public mutating func pinsEdited(from old: PinBoard, to new: PinBoard) {
        if let slot = lastSlot, old[slot] != new[slot] { self = PinHistory() }
    }

    /// Returns the window to focus, or nil when focus should stay where it is.
    public mutating func jump(slot: Int, to target: PinTarget, from focused: PinTarget?) -> PinTarget? {
        if target.matchesFocus(focused) {
            defer { self = PinHistory() }
            guard lastSlot == slot, pendingLaunch != nil || lastTarget?.matchesFocus(focused) == true else { return nil }
            return origin
        }
        // A launching app may still be in the background with no windows. Keep its original return point.
        if target.windowID == nil, isLaunching(slot: slot) { return target }
        pendingLaunch = nil
        lastSlot = slot
        lastTarget = target
        origin = focused
        return target
    }
}
