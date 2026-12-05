import CoreGraphics

/// How tagged windows share the screen when alt is released.
public enum TileLayout: String, CaseIterable, Sendable {
    /// One window fills the screen.
    case maximize
    /// One window, full height, centered in two thirds of the width.
    case center
    /// Side by side, equal widths.
    case columns
    /// Stacked top to bottom, equal heights.
    case rows
    /// The first window takes two thirds on the left; the rest stack on the right.
    case mainSide
    /// The first window takes the left half; the rest stack on the right.
    case mainStack
    /// A roughly square grid; a short last row stretches to fill.
    case grid

    public var name: String {
        switch self {
        case .maximize: "Maximize"
        case .center: "Center"
        case .columns: "Columns"
        case .rows: "Rows"
        case .mainSide: "Main + side"
        case .mainStack: "Main + stack"
        case .grid: "Grid"
        }
    }

    /// The layouts ⇧T cycles through for `count` windows; the first is the default.
    public static func options(for count: Int) -> [TileLayout] {
        switch count {
        case ..<1: []
        case 1: [.maximize, .center]
        case 2: [.columns, .rows, .mainSide]
        case 3: [.mainStack, .columns, .rows]
        default: [.grid, .mainStack, .columns]
        }
    }

    /// One frame per window, in tag order, inside `rect` (any coordinate space with y growing
    /// either way), with `gap` points around and between the windows, on whole points.
    public func frames(count: Int, in rect: CGRect, gap: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let outer = rect.insetBy(dx: gap / 2, dy: gap / 2)
        return unitRects(count).map { u in
            let x0 = (outer.minX + u.minX * outer.width + gap / 2).rounded()
            let x1 = (outer.minX + u.maxX * outer.width - gap / 2).rounded()
            let y0 = (outer.minY + u.minY * outer.height + gap / 2).rounded()
            let y1 = (outer.minY + u.maxY * outer.height - gap / 2).rounded()
            return CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
        }
    }

    /// The layout in the unit square.
    func unitRects(_ n: Int) -> [CGRect] {
        switch self {
        case .maximize: n == 1 ? [CGRect(x: 0, y: 0, width: 1, height: 1)] : Self.columns(n)
        case .center: n == 1 ? [CGRect(x: 1.0 / 6, y: 0, width: 2.0 / 3, height: 1)] : Self.columns(n)
        case .columns: Self.columns(n)
        case .rows: Self.rows(n)
        case .mainSide: Self.main(n, fraction: 2.0 / 3)
        case .mainStack: Self.main(n, fraction: 0.5)
        case .grid: Self.grid(n)
        }
    }

    private static func columns(_ n: Int) -> [CGRect] {
        (0..<n).map { CGRect(x: CGFloat($0) / CGFloat(n), y: 0, width: 1 / CGFloat(n), height: 1) }
    }

    private static func rows(_ n: Int) -> [CGRect] {
        (0..<n).map { CGRect(x: 0, y: CGFloat($0) / CGFloat(n), width: 1, height: 1 / CGFloat(n)) }
    }

    private static func main(_ n: Int, fraction: CGFloat) -> [CGRect] {
        guard n > 1 else { return [CGRect(x: 0, y: 0, width: 1, height: 1)] }
        let side = rows(n - 1).map { CGRect(x: fraction, y: $0.minY, width: 1 - fraction, height: $0.height) }
        return [CGRect(x: 0, y: 0, width: fraction, height: 1)] + side
    }

    private static func grid(_ n: Int) -> [CGRect] {
        let cols = Int(Double(n).squareRoot().rounded(.up))
        let rowCount = (n + cols - 1) / cols
        var rects: [CGRect] = []
        for r in 0..<rowCount {
            let inRow = min(cols, n - r * cols)
            for c in 0..<inRow {
                rects.append(CGRect(
                    x: CGFloat(c) / CGFloat(inRow), y: CGFloat(r) / CGFloat(rowCount),
                    width: 1 / CGFloat(inRow), height: 1 / CGFloat(rowCount)
                ))
            }
        }
        return rects
    }
}

/// Windows tagged with T for tiling, in the order they were tagged, and the chosen layout.
///
/// Generic over the window key: the switcher keys windows by window ID, the overview by index.
public struct TileMarks<ID: Hashable & Sendable>: Equatable, Sendable {
    /// More windows than this would make slivers on a laptop screen.
    public static var maxCount: Int { 6 }

    public private(set) var order: [ID] = []
    /// Which of `TileLayout.options(for:)` to use; ⇧T advances it, tagging resets it.
    public private(set) var variant = 0

    public init() {}

    public var isEmpty: Bool { order.isEmpty }

    public func contains(_ id: ID) -> Bool { order.contains(id) }

    /// The window's place in the layout, counted from 1.
    public func number(of id: ID) -> Int? { order.firstIndex(of: id).map { $0 + 1 } }

    /// Tags `id` (last), or untags it and renumbers the rest. Returns whether anything changed.
    @discardableResult
    public mutating func toggle(_ id: ID) -> Bool {
        if remove(id) { return true }
        guard order.count < Self.maxCount else { return false }
        order.append(id)
        variant = 0
        return true
    }

    @discardableResult
    public mutating func remove(_ id: ID) -> Bool {
        guard let i = order.firstIndex(of: id) else { return false }
        order.remove(at: i)
        variant = 0
        return true
    }

    /// Moves to the next layout for the current tags. Returns whether anything changed.
    @discardableResult
    public mutating func cycleLayout() -> Bool {
        guard TileLayout.options(for: order.count).count > 1 else { return false }
        variant += 1
        return true
    }

    /// The layout for `count` windows: fewer than tagged when some have gone away.
    public func layout(forCount count: Int) -> TileLayout? {
        let options = TileLayout.options(for: count)
        return options.isEmpty ? nil : options[variant % options.count]
    }

    /// The window to leave focused after tiling: the selected one if it is tagged, else the first.
    public func focusTarget(selected: ID?) -> ID? {
        if let selected, contains(selected) { return selected }
        return order.first
    }
}
