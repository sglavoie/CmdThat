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
        let old = selection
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
        return selection == old ? .unchanged : .changed
    }

    /// Updates window counts while a session is open (apps keep their order). Clamps the selection.
    public mutating func updateWindowCounts(_ counts: [Int]) {
        guard counts.count == windowCounts.count else { return }
        windowCounts = counts
        if case .window(let i, let w) = selection {
            if counts[i] == 0 {
                selection = .app(i)
            } else if w >= counts[i] {
                selection = .window(app: i, window: counts[i] - 1)
            }
        }
    }

    private func step(_ delta: Int) -> Int {
        let n = windowCounts.count
        return ((appIndex + delta) % n + n) % n
    }
}
