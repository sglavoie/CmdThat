import AppKit
import CmdThatCore
import SwiftUI

/// What the mouse can point at in a panel: an app (switcher row) or a window (list row or card).
enum HoverTarget: Hashable {
    case app(pid_t, row: SwitcherRow)
    case switcherWindow(CGWindowID, row: SwitcherRow)
    case window(CGWindowID)
}

typealias HoverRegion = PointerRegion<HoverTarget>

/// A borderless, non-activating floating panel: it never takes focus from the frontmost app.
/// It covers the whole screen, menu bar and Dock included, the way LaunchGrid's Full Screen mode does.
///
/// Moving the mouse selects the item under it, and scrolling steps through the items.
/// The switcher also handles right-clicks; releasing the modifier applies the session.
final class HUDPanel<Content: View>: NSPanel {
    let hosting: HUDHostingView<Content>

    /// What the pointer rests on, each time the mouse really moves (never when the panel opens
    /// under a resting pointer, nor when its content moves under one).
    var onPointer: ((PointerHit<HoverTarget>) -> Void)? {
        get { hosting.onPointer }
        set { hosting.onPointer = newValue }
    }

    var onRightClick: ((PointerHit<HoverTarget>) -> Void)?

    /// Selection steps from the scroll wheel or trackpad: positive is next, negative previous.
    var onScroll: ((Int) -> Void)? {
        get { hosting.onScroll }
        set { hosting.onScroll = newValue }
    }

    init(rootView: Content) {
        hosting = HUDHostingView(rootView: FullScreenHUD(content: rootView))
        // The panel's frame is the screen's; the content must not resize it.
        hosting.sizingOptions = []
        super.init(contentRect: .zero, styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        // Above the menu bar and the Dock.
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        // The content is always drawn light-on-dark over the dimmed backdrop.
        appearance = NSAppearance(named: .darkAqua)
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        contentView = hosting
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Scrolls and clicks are handled here, before SwiftUI's own views can take them.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .scrollWheel:
            hosting.scroll(event)
        case .rightMouseDown:
            onRightClick?(hosting.pointerHit(for: event))
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseUp,
             .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            break
        default:
            super.sendEvent(event)
        }
    }

    /// Renders `view` and fills `screen` with the panel.
    func present(_ view: Content, on screen: NSScreen) {
        hosting.rootView = FullScreenHUD(content: view) { [weak hosting] in hosting?.regions = $0 }
        if frame != screen.frame { setFrame(screen.frame, display: true) }
        if !isVisible {
            hosting.panelWillAppear()
            orderFrontRegardless()
        }
    }
}

/// The panel's content view: follows the mouse over the items its SwiftUI content reports.
final class HUDHostingView<Content: View>: NSHostingView<FullScreenHUD<Content>> {
    /// The items and groups on screen, top-left origin, as the content last laid them out.
    var regions: [HoverRegion] = []
    var onPointer: ((PointerHit<HoverTarget>) -> Void)?
    var onScroll: ((Int) -> Void)?
    /// Where the pointer was when last seen, in screen coordinates: a move event that does not
    /// change it is not a real move.
    private var lastPointer: NSPoint?
    private var scroll = ScrollStepper()
    private lazy var tracking = NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil
    )

    func panelWillAppear() {
        lastPointer = NSEvent.mouseLocation
        scroll.reset()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if !trackingAreas.contains(tracking) { addTrackingArea(tracking) }
    }

    override func mouseMoved(with event: NSEvent) {
        let location = NSEvent.mouseLocation
        guard location != lastPointer else { return }
        lastPointer = location
        onPointer?(pointerHit(for: event))
    }

    func pointerHit(for event: NSEvent) -> PointerHit<HoverTarget> {
        let p = convert(event.locationInWindow, from: nil)
        let point = isFlipped ? p : NSPoint(x: p.x, y: bounds.height - p.y)
        return HoverRegion.hit(point, in: regions)
    }

    func scroll(_ event: NSEvent) {
        // Momentum after a flick would race through the list: only the fingers' travel counts.
        guard event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { scroll.reset() }
        let steps = scroll.steps(deltaY: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas)
        if steps != 0 { onScroll?(steps) }
    }
}

/// Fills the screen with a blurred, dimmed backdrop and centers `content` on it.
struct FullScreenHUD<Content: View>: View {
    var content: Content
    var onRegions: ([HoverRegion]) -> Void = { _ in }

    var body: some View {
        ZStack {
            VisualEffect()
            Color.black.opacity(0.25) // LaunchGrid's default dimming
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .coordinateSpace(name: hudSpace)
        .onPreferenceChange(HoverRegionsKey.self) { onRegions($0) }
    }
}

/// The panel's coordinate space, in which items report their frames.
let hudSpace = "hud"

private struct HoverRegionsKey: PreferenceKey {
    static var defaultValue: [HoverRegion] { [] }

    static func reduce(value: inout [HoverRegion], nextValue: () -> [HoverRegion]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// Reports this view's frame to the panel, as an item the pointer selects or as a group of items.
    func pointerRegion(_ kind: HoverRegion.Kind) -> some View {
        background {
            GeometryReader { g in
                Color.clear.preference(
                    key: HoverRegionsKey.self,
                    value: [HoverRegion(kind, frame: g.frame(in: .named(hudSpace)))]
                )
            }
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .fullScreenUI
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_: NSVisualEffectView, context: Context) {}
}

// MARK: Tile preview

/// A miniature of the screen showing where the windows tagged with T will go.
struct TilePreview {
    struct Cell: Identifiable {
        /// The window's place in the layout, counted from 1.
        let id: Int
        /// The cell's frame inside the miniature, top-left origin.
        let frame: CGRect
        let icon: NSImage?
    }

    var name: String
    var cells: [Cell]
    var size: CGSize
    var canCycle: Bool

    static let height: CGFloat = 96
}

struct TilePreviewView: View {
    var preview: TilePreview

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.black.opacity(0.35))
                    .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                ForEach(preview.cells) { cell in
                    let side = min(cell.frame.width, cell.frame.height)
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.teal.opacity(0.55))
                        if let icon = cell.icon {
                            Image(nsImage: icon).resizable()
                                .frame(width: side * 0.55, height: side * 0.55)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        Text("\(cell.id)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(3)
                    }
                    .frame(width: cell.frame.width, height: cell.frame.height)
                    .offset(x: cell.frame.minX, y: cell.frame.minY)
                }
            }
            .frame(width: preview.size.width, height: preview.size.height)
            VStack(alignment: .leading, spacing: 3) {
                Text(preview.name).font(.system(size: 13, weight: .semibold))
                Text(preview.cells.count == 1 ? "1 window" : "\(preview.cells.count) windows")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if preview.canCycle {
                    Text("⇧T next layout").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.25)))
    }
}

/// The "Tile n" badge on a window tagged with T.
struct TileBadge: View {
    var number: Int
    var scale: CGFloat = 1

    var body: some View {
        Label("Tile", systemImage: "\(number).circle.fill")
            .font(.system(size: 11 * scale, weight: .semibold))
            .padding(.horizontal, 7 * scale).padding(.vertical, 2 * scale)
            .background(Capsule().fill(Color.teal.opacity(0.9)))
            .foregroundStyle(.white)
    }
}

/// The "⌥n" badge on a window pinned to slot n: alt+n jumps to it from anywhere.
struct PinBadge: View {
    var slot: Int
    var scale: CGFloat = 1

    static let color = Color.indigo

    var body: some View {
        Label("⌥\(slot)", systemImage: "pin.fill")
            .font(.system(size: 11 * scale, weight: .semibold))
            .padding(.horizontal, 7 * scale).padding(.vertical, 2 * scale)
            .background(Capsule().fill(Self.color.opacity(0.9)))
            .foregroundStyle(.white)
    }
}
