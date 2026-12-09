/// What a session did with a key.
public enum SessionResponse: Equatable, Sendable {
    case changed
    case unchanged
    case cancel
}

public enum SwitcherRow: Equatable, Sendable {
    case top
    case bottom

    fileprivate var opposite: Self { self == .top ? .bottom : .top }
}

public enum SwitcherSelection: Equatable, Sendable {
    case app(Int, row: SwitcherRow = .top)
    case window(app: Int, window: Int, row: SwitcherRow = .top)

    public var appIndex: Int {
        switch self {
        case .app(let i, _), .window(let i, _, _): return i
        }
    }

    public var row: SwitcherRow {
        switch self {
        case .app(_, let row), .window(_, _, let row): return row
        }
    }
}

/// The alt+tab switcher: rows of apps, with a drill-down into one app's windows.
public struct SwitcherMachine: Equatable, Sendable {
    /// Window counts for the top row.
    public private(set) var windowCounts: [Int]
    public private(set) var bottomWindowCounts: [Int]
    public private(set) var selection: SwitcherSelection
    private let reverse: Bool
    /// False while the mouse pointer rests on the backdrop, off every app and window: releasing alt
    /// then switches nowhere. `selection` keeps the last item, where the keyboard resumes.
    public private(set) var hasSelection = true

    /// Starts on the previous app or the last app when reversed. If the frontmost app was removed,
    /// the previous app is first in the top row. Returns nil when both rows are empty.
    public init?(windowCounts: [Int], bottomWindowCounts: [Int] = [], reverse: Bool = false,
                 frontmostInTopRow: Bool = true) {
        let row: SwitcherRow = windowCounts.isEmpty ? .bottom : .top
        let count = row == .top ? windowCounts.count : bottomWindowCounts.count
        guard count > 0 else { return nil }
        self.windowCounts = windowCounts
        self.bottomWindowCounts = bottomWindowCounts
        self.reverse = reverse
        let index = row == .top && !frontmostInTopRow ? 0 : (reverse ? count - 1 : min(1, count - 1))
        selection = .app(index, row: row)
    }

    public var appIndex: Int { selection.appIndex }

    public func quickTapAppIndex(frontmostAppIndex: Int?) -> Int? {
        let indices = windowCounts.indices
        if reverse, let frontmostAppIndex { return indices.last { $0 != frontmostAppIndex } }
        return indices.first { $0 != frontmostAppIndex }
    }

    public var isExpanded: Bool {
        if case .window = selection { return true }
        return false
    }

    public mutating func handle(_ key: SessionKey) -> SessionResponse {
        if case .grave = key, windowCounts.isEmpty || bottomWindowCounts.isEmpty { return .unchanged }
        let old = self
        let row = selection.row
        let counts = counts(in: row)
        if !hasSelection, key.isNavigation {
            // Moving resumes from the last item, as if it had stayed selected.
            hasSelection = true
        }
        switch key {
        case .escape:
            return .cancel
        case .tab(let reverse):
            selection = .app(step(reverse ? -1 : 1, count: counts.count), row: row)
        case .left, .right:
            let next = step(key == .right ? 1 : -1, count: counts.count)
            if isExpanded, counts[next] > 0 {
                selection = .window(app: next, window: 0, row: row)
            } else {
                selection = .app(next, row: row)
            }
        case .up, .down:
            let awayFromRow: SessionKey = row == .top ? .down : .up
            if key == awayFromRow {
                switch selection {
                case .app(let i, _):
                    if counts[i] > 0 { selection = .window(app: i, window: 0, row: row) }
                case .window(let i, let w, _):
                    if w + 1 < counts[i] { selection = .window(app: i, window: w + 1, row: row) }
                }
            } else if case .window(let i, let w, _) = selection {
                selection = w == 0 ? .app(i, row: row) : .window(app: i, window: w - 1, row: row)
            }
        case .grave:
            selection = .app(0, row: row.opposite)
        case .letter, .digit, .other:
            break
        }
        return self == old ? .unchanged : .changed
    }

    /// Follows the mouse pointer: selects the app or window under it, or nothing (nil) when it
    /// rests on the backdrop. A target that no longer exists is ignored.
    public mutating func point(at target: SwitcherSelection?) -> SessionResponse {
        let old = self
        if let target {
            let counts = counts(in: target.row)
            guard counts.indices.contains(target.appIndex) else { return .unchanged }
            if case .window(let i, let w, _) = target, w < 0 || w >= counts[i] { return .unchanged }
            selection = target
            hasSelection = true
        } else {
            hasSelection = false
        }
        return self == old ? .unchanged : .changed
    }

    /// Replaces both rows and clamps the selection, moving to the other row if needed.
    /// A session needs at least one app, so an empty update is ignored.
    public mutating func updateWindowCounts(_ topWindowCounts: [Int], bottomWindowCounts: [Int] = [],
                                            selectedWindowIndex: Int? = nil) {
        guard !topWindowCounts.isEmpty || !bottomWindowCounts.isEmpty else { return }
        windowCounts = topWindowCounts
        self.bottomWindowCounts = bottomWindowCounts
        let row = counts(in: selection.row).isEmpty ? selection.row.opposite : selection.row
        let rowCounts = counts(in: row)
        let i = min(appIndex, rowCounts.count - 1)
        if case .window(let oldApp, let w, let oldRow) = selection,
           oldRow == row, oldApp == i, rowCounts[i] > 0 {
            selection = .window(app: i, window: min(max(0, selectedWindowIndex ?? w), rowCounts[i] - 1), row: row)
        } else {
            selection = .app(i, row: row)
        }
    }

    private func counts(in row: SwitcherRow) -> [Int] {
        row == .top ? windowCounts : bottomWindowCounts
    }

    private func step(_ delta: Int, count: Int) -> Int {
        (appIndex + delta + count) % count
    }
}
