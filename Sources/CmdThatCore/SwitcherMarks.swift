/// The alt+tab switcher's deferred actions: M, W and Q, applied when alt is released.
///
/// Windows are keyed by window ID and apps by pid, not by list position, because the switcher's
/// window lists update live while it is open.
public struct SwitcherMarks: Equatable, Sendable {
    public private(set) var windows: [UInt32: WindowMark] = [:]
    public private(set) var quitApps: Set<Int32> = []

    public init() {}

    public var isEmpty: Bool { windows.isEmpty && quitApps.isEmpty }

    /// The window the switcher has highlighted, if any.
    public struct Target: Equatable, Sendable {
        public var id: UInt32
        public var isMinimized: Bool

        public init(id: UInt32, isMinimized: Bool) {
            self.id = id
            self.isMinimized = isMinimized
        }
    }

    /// Applies an action letter for the selected app (`pid`) and window. M and W need a highlighted
    /// window; Q works from the app row too. Returns whether anything changed.
    public mutating func handle(_ key: SessionKey, pid: Int32, window: Target?) -> Bool {
        let before = self
        switch key {
        case .letter("m"):
            if let window, !window.isMinimized { toggle(.minimize, window.id) }
        case .letter("w"):
            if let window { toggle(.close, window.id) }
        case .letter("q"):
            if quitApps.remove(pid) == nil { quitApps.insert(pid) }
        default:
            break
        }
        return self != before
    }

    /// Whether releasing alt should still switch to the selection: not when the selected window is
    /// marked or the selected app is quitting.
    public func shouldSwitch(pid: Int32, window: UInt32?) -> Bool {
        if quitApps.contains(pid) { return false }
        if let window, windows[window] != nil { return false }
        return true
    }

    /// Same key again unmarks; a different key replaces the mark.
    private mutating func toggle(_ mark: WindowMark, _ id: UInt32) {
        windows[id] = windows[id] == mark ? nil : mark
    }
}
