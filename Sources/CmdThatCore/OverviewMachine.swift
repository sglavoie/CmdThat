public enum WindowMark: Equatable, Sendable {
    case minimize
    case close
}

/// What to do when cmd is released in the overview.
public struct OverviewPlan: Equatable, Sendable {
    public var quitApp: Bool
    public var minimize: [Int]
    public var close: [Int]
    /// Windows to tile, in tag order, and how.
    public var tile: [Int]
    public var layout: TileLayout?
    /// The window to raise afterwards, if it is not itself marked; with tiles, a tiled one.
    public var raise: Int?

    public init(
        quitApp: Bool = false, minimize: [Int] = [], close: [Int] = [], tile: [Int] = [],
        layout: TileLayout? = nil, raise: Int? = nil
    ) {
        self.quitApp = quitApp
        self.minimize = minimize
        self.close = close
        self.tile = tile
        self.layout = layout
        self.raise = raise
    }
}

/// The cmd+` overview of the current app's windows, with deferred actions.
public struct OverviewMachine: Equatable, Sendable {
    public let isMinimized: [Bool]
    public private(set) var columns: Int
    public private(set) var selected: Int
    /// False while the mouse pointer rests on the backdrop, off every card: releasing cmd then
    /// raises nothing, and M, W, T and digits have no target. `selected` keeps the last card,
    /// where the keyboard resumes.
    public private(set) var hasSelection = true
    public private(set) var marks: [Int: WindowMark] = [:]
    public private(set) var quitApp = false
    /// Windows tagged with T, by index.
    public private(set) var tiles = TileMarks<Int>()

    public var count: Int { isMinimized.count }

    public init(isMinimized: [Bool], columns: Int, selected: Int = 0) {
        self.isMinimized = isMinimized
        self.columns = max(1, columns)
        self.selected = isMinimized.isEmpty ? 0 : min(max(0, selected), isMinimized.count - 1)
    }

    public mutating func handle(_ key: SessionKey) -> SessionResponse {
        let before = self
        if !hasSelection, key.isNavigation {
            // Moving resumes from the last card, as if it had stayed selected.
            hasSelection = true
        }
        switch key {
        case .escape:
            return .cancel
        case .letter("m") where !hasSelection, .letter("w") where !hasSelection, .letter("t") where !hasSelection:
            break // no target
        case .left, .right, .up, .down:
            selected = GridNavigation.move(selected, count: count, columns: columns, key: key)
        case .grave(let reverse), .tab(let reverse):
            if count > 0 { selected = ((selected + (reverse ? -1 : 1)) % count + count) % count }
        case .letter("m"):
            if count > 0, !isMinimized[selected] { toggle(.minimize) }
        case .letter("w"):
            if count > 0 { toggle(.close) }
        case .letter("q"):
            quitApp.toggle()
        case .letter("t"):
            if count > 0, tiles.toggle(selected), tiles.contains(selected) { marks[selected] = nil }
        case .letter("T"):
            tiles.cycleLayout()
        case .letter, .digit, .other:
            break
        }
        return self == before ? .unchanged : .changed
    }

    /// Follows the mouse pointer: selects the card under it, or nothing (nil) when it rests on the
    /// backdrop. An index out of range is ignored.
    public mutating func point(at index: Int?) -> SessionResponse {
        let before = self
        if let index {
            if (0..<count).contains(index) {
                selected = index
                hasSelection = true
            }
        } else {
            hasSelection = false
        }
        return self == before ? .unchanged : .changed
    }

    public func plan() -> OverviewPlan {
        if quitApp { return OverviewPlan(quitApp: true) }
        let minimize = marks.filter { $0.value == .minimize }.map(\.key).sorted()
        let close = marks.filter { $0.value == .close }.map(\.key).sorted()
        if !tiles.isEmpty {
            return OverviewPlan(
                minimize: minimize, close: close, tile: tiles.order,
                layout: tiles.layout(forCount: tiles.order.count), raise: tiles.focusTarget(selected: hasSelection ? selected : nil)
            )
        }
        let raise = (hasSelection && count > 0 && marks[selected] == nil) ? selected : nil
        return OverviewPlan(minimize: minimize, close: close, raise: raise)
    }

    /// Same key again unmarks; a different key replaces the mark, and untags the window for tiling.
    private mutating func toggle(_ mark: WindowMark) {
        if marks[selected] == mark {
            marks[selected] = nil
        } else {
            marks[selected] = mark
            tiles.remove(selected)
        }
    }
}

public enum GridNavigation {
    /// Moves a selection in a row-major grid. Left/right move linearly; up/down move by a row.
    public static func move(_ index: Int, count: Int, columns: Int, key: SessionKey) -> Int {
        guard count > 0 else { return 0 }
        let cols = max(1, columns)
        switch key {
        case .left:
            return max(0, index - 1)
        case .right:
            return min(count - 1, index + 1)
        case .up:
            return index - cols >= 0 ? index - cols : index
        case .down:
            if index + cols < count { return index + cols }
            let lastRow = (count - 1) / cols
            return index / cols < lastRow ? count - 1 : index
        default:
            return index
        }
    }

    /// Columns for a grid of `count` items: one row up to 3, then roughly square.
    public static func columns(forCount count: Int, maxColumns: Int) -> Int {
        let limit = max(1, maxColumns)
        guard count > 0 else { return 1 }
        if count <= 3 { return min(count, limit) }
        let square = Int((Double(count).squareRoot()).rounded(.up))
        return min(max(1, square), limit)
    }

    /// A window of at most `maxVisible` indices that contains `selected`, for long lists.
    public static func visibleRange(count: Int, selected: Int, maxVisible: Int) -> Range<Int> {
        let limit = max(1, maxVisible)
        guard count > limit else { return 0..<max(0, count) }
        let start = min(max(0, selected - limit / 2), count - limit)
        return start..<(start + limit)
    }
}
