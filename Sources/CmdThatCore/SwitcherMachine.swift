/// What a session did with a key.
public enum SessionResponse: Equatable, Sendable {
    case changed
    case unchanged
    case cancel
}

public enum SwitcherSelection: Equatable, Sendable {
    case app(Int)
    case window(app: Int, window: Int)

    public var appIndex: Int {
        switch self {
        case .app(let i): return i
        case .window(let i, _): return i
        }
    }
}

/// The alt+tab two-level switcher: a row of apps, with a drill-down into one app's windows.
public struct SwitcherMachine: Equatable, Sendable {
    public private(set) var windowCounts: [Int]
    public private(set) var selection: SwitcherSelection
    /// False while the mouse pointer rests on the backdrop, off every app and window: releasing alt
    /// then switches nowhere. `selection` keeps the last item, where the keyboard resumes.
    public private(set) var hasSelection = true

    /// Starts a session. The previous app (index 1) is selected, or the last app when reversed.
    /// Returns nil when there are no apps.
    public init?(windowCounts: [Int], reverse: Bool = false) {
        guard !windowCounts.isEmpty else { return nil }
        self.windowCounts = windowCounts
        let n = windowCounts.count
        selection = .app(n == 1 ? 0 : (reverse ? n - 1 : 1))
    }

    public var appIndex: Int { selection.appIndex }

    public var isExpanded: Bool {
        if case .window = selection { return true }
        return false
    }

    public mutating func handle(_ key: SessionKey) -> SessionResponse {
        let old = self
        if !hasSelection, key.isNavigation {
            // Moving resumes from the last item, as if it had stayed selected.
            hasSelection = true
        }
        switch key {
        case .escape:
            return .cancel
        case .tab(let reverse):
            selection = .app(step(reverse ? -1 : 1))
        case .left, .right:
            let next = step(key == .right ? 1 : -1)
            if isExpanded, windowCounts[next] > 0 {
                selection = .window(app: next, window: 0)
            } else {
                selection = .app(next)
            }
        case .down:
            switch selection {
            case .app(let i):
                if windowCounts[i] > 0 { selection = .window(app: i, window: 0) }
            case .window(let i, let w):
                if w + 1 < windowCounts[i] { selection = .window(app: i, window: w + 1) }
            }
        case .up:
            if case .window(let i, let w) = selection {
                selection = w == 0 ? .app(i) : .window(app: i, window: w - 1)
            }
        case .grave(let reverse):
            // Steps through the selected app's windows, wrapping, like cmd+` does within an app.
            let i = appIndex, n = windowCounts[i]
            guard n > 0 else { break }
            switch selection {
            case .app:
                selection = .window(app: i, window: reverse ? n - 1 : 0)
            case .window(_, let w):
                selection = .window(app: i, window: ((w + (reverse ? -1 : 1)) % n + n) % n)
            }
        case .letter, .digit, .other:
            break
        }
        return self == old ? .unchanged : .changed
    }

    /// Follows the mouse pointer: selects the app or window under it, or nothing (nil) when it
    /// rests on the backdrop. A target that no longer exists is ignored.
    public mutating func point(at target: SwitcherSelection?) -> SessionResponse {
        let old = self
        switch target {
        case nil:
            hasSelection = false
        case .app(let i)?:
            guard windowCounts.indices.contains(i) else { break }
            selection = .app(i)
            hasSelection = true
        case .window(let i, let w)?:
            guard windowCounts.indices.contains(i), (0..<windowCounts[i]).contains(w) else { break }
            selection = .window(app: i, window: w)
            hasSelection = true
        }
        return self == old ? .unchanged : .changed
    }

    /// Follows the selected window to its new index, or clamps its old row if the window closed.
    public mutating func updateWindowCounts(_ counts: [Int], selectedWindowIndex: Int? = nil) {
        guard counts.count == windowCounts.count else { return }
        windowCounts = counts
        if case .window(let i, let w) = selection {
            if counts[i] == 0 {
                selection = .app(i)
            } else {
                selection = .window(app: i, window: min(max(0, selectedWindowIndex ?? w), counts[i] - 1))
            }
        }
    }

    private func step(_ delta: Int) -> Int {
        let n = windowCounts.count
        return ((appIndex + delta) % n + n) % n
    }
}
