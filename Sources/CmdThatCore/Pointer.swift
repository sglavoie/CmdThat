import CoreGraphics

/// What the mouse pointer rests on in a panel.
public enum PointerHit<Target: Hashable>: Equatable {
    /// An app or window: hovering it selects it.
    case item(Target)
    /// A gap between items, such as the space between the app row and the window list: it
    /// leaves the selection as it is, so crossing from one item to the next never drops it.
    case gap
    /// The backdrop around the panel's content: hovering it selects nothing.
    case backdrop
}

/// A part of a panel that reacts to the pointer, with its frame (top-left origin).
public struct PointerRegion<Target: Hashable>: Equatable {
    public enum Kind: Equatable {
        case item(Target)
        /// The outline of a group of items: inside it but off every item is a gap.
        case group
    }

    public var kind: Kind
    public var frame: CGRect

    public init(_ kind: Kind, frame: CGRect) {
        self.kind = kind
        self.frame = frame
    }

    /// What `point` rests on among `regions`: items win over groups.
    public static func hit(_ point: CGPoint, in regions: [PointerRegion]) -> PointerHit<Target> {
        for region in regions where region.frame.contains(point) {
            if case .item(let target) = region.kind { return .item(target) }
        }
        return regions.contains { $0.kind == .group && $0.frame.contains(point) } ? .gap : .backdrop
    }
}

/// Turns scroll-wheel and trackpad deltas into selection steps.
public struct ScrollStepper: Equatable, Sendable {
    /// Points of trackpad travel per step.
    public static let pointsPerStep: CGFloat = 24

    private var pending: CGFloat = 0

    public init() {}

    /// Starts a new gesture, dropping travel left over from the last one.
    public mutating func reset() { pending = 0 }

    /// The steps for one scroll event: positive moves to the next item (down the list), negative
    /// to the previous. `deltaY` follows the system's scroll direction, as `NSEvent.scrollingDeltaY`
    /// does: content moving up (negative) reveals what is below. A mouse wheel's notch (`precise`
    /// false) is one step; trackpad travel adds up until it reaches a step.
    public mutating func steps(deltaY: CGFloat, precise: Bool) -> Int {
        guard deltaY != 0 else { return 0 }
        guard precise else { return deltaY < 0 ? 1 : -1 }
        if pending != 0, (pending > 0) != (deltaY < 0) { pending = 0 } // a change of direction starts over
        pending -= deltaY
        let steps = Int(pending / Self.pointsPerStep)
        pending -= CGFloat(steps) * Self.pointsPerStep
        return steps
    }
}
