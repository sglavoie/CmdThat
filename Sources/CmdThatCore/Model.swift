import CoreGraphics

/// Most-recently-used order of app identifiers (front = most recent).
public struct MRUOrder<ID: Hashable & Sendable>: Sendable {
    public private(set) var items: [ID]

    public init(_ initial: [ID] = []) {
        var seen = Set<ID>()
        items = initial.filter { seen.insert($0).inserted }
    }

    public mutating func touch(_ id: ID) {
        items.removeAll { $0 == id }
        items.insert(id, at: 0)
    }

    public mutating func remove(_ id: ID) {
        items.removeAll { $0 == id }
    }

    /// `present` in MRU order; ids never touched keep their given order, after the known ones.
    public func ordered(_ present: [ID]) -> [ID] {
        let presentSet = Set(present)
        let known = items.filter { presentSet.contains($0) }
        let knownSet = Set(known)
        return known + present.filter { !knownSet.contains($0) }
    }
}

/// One window as read from Accessibility.
public struct WindowRecord: Equatable, Sendable {
    public var id: UInt32
    public var title: String
    public var isMinimized: Bool

    public init(id: UInt32, title: String, isMinimized: Bool) {
        self.id = id
        self.title = title
        self.isMinimized = isMinimized
    }
}

public enum WindowFilter {
    /// Whether an AX element with this role and subrole is a window worth switching to.
    public static func isSwitchable(role: String?, subrole: String?) -> Bool {
        guard role == "AXWindow" else { return false }
        return subrole == "AXStandardWindow" || subrole == "AXDialog"
    }
}

public enum WindowOrdering {
    /// Windows for the current Space: on-screen ones front to back, then (for hidden apps)
    /// their windows, then minimized ones. Non-minimized windows that are not on screen
    /// belong to another Space and are dropped, unless the app is hidden.
    /// - Parameter onscreenRank: CG window id -> position in the front-to-back on-screen list.
    public static func currentSpace(
        _ windows: [WindowRecord], onscreenRank: [UInt32: Int], appIsHidden: Bool
    ) -> [WindowRecord] {
        var onscreen: [(Int, WindowRecord)] = []
        var hidden: [WindowRecord] = []
        var minimized: [WindowRecord] = []
        for w in windows {
            if w.isMinimized {
                minimized.append(w)
            } else if let rank = onscreenRank[w.id] {
                onscreen.append((rank, w))
            } else if appIsHidden {
                hidden.append(w)
            }
        }
        return onscreen.sorted { $0.0 < $1.0 }.map(\.1) + hidden + minimized
    }
}

public enum ScreenGeometry {
    /// Converts a CG (top-left origin, primary display) rect to AppKit (bottom-left origin) coordinates.
    public static func appKitRect(fromCG rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Converts an AppKit (bottom-left origin) rect to CG/Accessibility (top-left origin, primary display) coordinates.
    public static func cgRect(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Index of the screen frame with the largest overlap with `rect`, or nil if none overlap.
    public static func bestScreen(for rect: CGRect, screens: [CGRect]) -> Int? {
        var best: (index: Int, area: CGFloat)?
        for (i, frame) in screens.enumerated() {
            let overlap = frame.intersection(rect)
            guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
            let area = overlap.width * overlap.height
            if best == nil || area > best!.area { best = (i, area) }
        }
        return best?.index
    }

    /// A rect of `size` centered in `frame`, clamped to fit, on whole points.
    public static func centered(size: CGSize, in frame: CGRect) -> CGRect {
        let w = min(size.width, frame.width)
        let h = min(size.height, frame.height)
        return CGRect(x: (frame.midX - w / 2).rounded(), y: (frame.midY - h / 2).rounded(), width: w.rounded(), height: h.rounded())
    }
}

public enum SessionMode: UInt8, Sendable {
    case idle = 0
    case switcher = 1
    case overview = 2
}

/// The event tap's session state packed into one atomic word: a generation counter and a mode.
/// Every session gets a new generation, so stale events from an earlier session can be ignored.
public struct SessionWord: Equatable, Sendable {
    public var generation: UInt64
    public var mode: SessionMode

    public init(generation: UInt64, mode: SessionMode) {
        self.generation = generation & 0x00FF_FFFF_FFFF_FFFF
        self.mode = mode
    }

    public init(raw: UInt64) {
        generation = raw >> 8
        mode = SessionMode(rawValue: UInt8(raw & 0xFF)) ?? .idle
    }

    public var raw: UInt64 { (generation << 8) | UInt64(mode.rawValue) }

    public func next(_ mode: SessionMode) -> SessionWord {
        SessionWord(generation: generation &+ 1, mode: mode)
    }

    public var ended: SessionWord { SessionWord(generation: generation, mode: .idle) }
}

public enum Timing {
    /// alt+tab released faster than this switches without drawing the panel.
    public static let quickTapThreshold: Double = 0.15
}
