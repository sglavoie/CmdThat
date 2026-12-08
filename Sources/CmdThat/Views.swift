import AppKit
import CmdThatCore
import SwiftUI

/// What the mouse can point at in a panel: an app (switcher row) or a window (list row or card).
enum HoverTarget: Hashable {
    case app(pid_t)
    case window(CGWindowID)
}

typealias HoverRegion = PointerRegion<HoverTarget>

/// A borderless, non-activating floating panel: it never takes focus from the frontmost app.
/// It covers the whole screen, menu bar and Dock included, the way LaunchGrid's Full Screen mode does.
///
/// The mouse only points: moving it over an app or window selects it (`onPointer`), and scrolling
/// steps through the items (`onScroll`). Clicks do nothing; releasing the modifier still decides.
final class HUDPanel<Content: View>: NSPanel {
    let hosting: HUDHostingView<Content>

    /// What the pointer rests on, each time the mouse really moves (never when the panel opens
    /// under a resting pointer, nor when its content moves under one).
    var onPointer: ((PointerHit<HoverTarget>) -> Void)? {
        get { hosting.onPointer }
        set { hosting.onPointer = newValue }
    }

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
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
             .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            break // clicks do nothing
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
        let p = convert(event.locationInWindow, from: nil)
        let point = isFlipped ? p : NSPoint(x: p.x, y: bounds.height - p.y)
        onPointer?(HoverRegion.hit(point, in: regions))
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
private let hudSpace = "hud"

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

private struct VisualEffect: NSViewRepresentable {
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

// MARK: Switcher (alt+tab)

struct SwitcherViewState {
    struct App: Identifiable {
        let id: pid_t
        let name: String
        let icon: NSImage
        let windowCount: Int
        let isHidden: Bool
    }

    struct Window: Identifiable {
        let id: CGWindowID
        let title: String
        let isMinimized: Bool
    }

    var apps: [App] = []
    /// The selected app; nil when the pointer rests on the backdrop and nothing is selected.
    var selectedApp: pid_t?
    /// The app whose windows are listed: the selected one, or the last one selected.
    var listedApp: pid_t?
    /// Apps marked to quit on release (Q).
    var quitApps: Set<pid_t> = []
    /// Windows marked to minimize or close on release (M, W), by window ID.
    var marks: [CGWindowID: WindowMark] = [:]
    /// Windows tagged to tile (T), by window ID: their place in the layout, from 1.
    var tiles: [CGWindowID: Int] = [:]
    /// The lowest tile number among each app's tagged windows, for the app row.
    var appTiles: [pid_t: Int] = [:]
    /// Pinned windows of the selected app, by window ID: their slot (1–9).
    var pins: [CGWindowID: Int] = [:]
    /// The lowest slot pinned to each app's windows, for the app row.
    var appPins: [pid_t: Int] = [:]
    var tilePreview: TilePreview?
    var tileWidth: CGFloat = 100
    /// The selected app's windows (a visible slice of them); nil when it has none.
    var windows: [Window]?
    /// The highlighted window, once the list is entered; nil while the app itself is selected.
    var selectedWindow: CGWindowID?
    var hiddenAbove = 0
    var hiddenBelow = 0
    var expandedAppName = ""
    /// The tile row's distance from the top of the screen.
    var rowTop: CGFloat = 14
    /// The window titles' font size; the rest of the list scales with it.
    var listFontSize: CGFloat = SwitcherListLayout.minFont
    var listWidth: CGFloat = 460
}

struct SwitcherView: View {
    static let rowToListSpacing: CGFloat = 10
    var state: SwitcherViewState

    var body: some View {
        // The tile row sits in the top quarter of the screen, so the list below it has room
        // to grow: its font is as large as lets every window fit (see SwitcherListLayout).
        VStack(spacing: Self.rowToListSpacing) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(state.apps) { tile($0) }
                }
                .fixedSize()
                .pointerRegion(.group)
                if let windows = state.windows {
                    windowList(windows)
                        .fixedSize()
                        .padding(.top, Self.rowToListSpacing)
                        .pointerRegion(.group)
                }
            }
            if let preview = state.tilePreview {
                TilePreviewView(preview: preview).fixedSize()
            }
            Text("M minimize   W close   T tile   1–9 pin   Q quit app   esc cancel   release ⌥ to apply")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.top, state.rowTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The ratio of the list's dimensions to its 13pt base design.
    private var s: CGFloat { state.listFontSize / SwitcherListLayout.minFont }

    private func tile(_ app: SwitcherViewState.App) -> some View {
        let selected = app.id == state.selectedApp
        let quitting = state.quitApps.contains(app.id)
        let icon = state.tileWidth * 0.62
        return VStack(spacing: 4) {
            Image(nsImage: app.icon)
                .resizable()
                .frame(width: icon, height: icon)
                .opacity(quitting ? 0.35 : (app.isHidden ? 0.55 : 1))
                .overlay(alignment: .bottom) {
                    if quitting {
                        Image(systemName: "power.circle.fill")
                            .font(.system(size: max(14, icon * 0.32), weight: .semibold))
                            .foregroundStyle(.white, .red)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let n = state.appTiles[app.id], !quitting {
                        Image(systemName: "\(n).circle.fill")
                            .font(.system(size: max(14, icon * 0.28), weight: .semibold))
                            .foregroundStyle(.white, .teal)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let n = state.appPins[app.id] {
                        Image(systemName: "\(n).circle.fill")
                            .font(.system(size: max(14, icon * 0.28), weight: .semibold))
                            .foregroundStyle(.white, PinBadge.color)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if app.windowCount > 1 {
                        Text("\(app.windowCount)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(.black.opacity(0.55)))
                            .foregroundStyle(.white)
                    }
                }
            Text(app.name)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .opacity(selected ? 1 : 0.75)
        }
        .frame(width: state.tileWidth - 12)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white.opacity(0.18) : .clear))
        .pointerRegion(.item(.app(app.id)))
    }

    private func windowList(_ windows: [SwitcherViewState.Window]) -> some View {
        let quitting = state.quitApps.contains(state.listedApp ?? -1)
        return VStack(alignment: .leading, spacing: 2) {
            Text(quitting ? "\(state.expandedAppName) — quits on release" : state.expandedAppName)
                .font(.system(size: 11 * s, weight: .semibold))
                .foregroundStyle(quitting ? Color.red : .secondary)
                .padding(.horizontal, 8 * s)
                .padding(.bottom, 2 * s)
            if state.hiddenAbove > 0 { more(state.hiddenAbove) }
            ForEach(windows) { w in
                let selected = w.id == state.selectedWindow
                let mark = state.marks[w.id]
                HStack(spacing: 8 * s) {
                    Image(systemName: w.isMinimized ? "minus.rectangle" : "macwindow")
                        .frame(width: 16 * s)
                    Text(w.title.isEmpty ? "Untitled window" : w.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .strikethrough(mark == .close)
                    Spacer(minLength: 12 * s)
                    if let n = state.pins[w.id] {
                        PinBadge(slot: n, scale: s)
                    }
                    if let mark {
                        markBadge(mark)
                    } else if let n = state.tiles[w.id] {
                        TileBadge(number: n, scale: s)
                    } else if w.isMinimized {
                        Text("minimized").font(.system(size: 11 * s)).foregroundStyle(selected ? .white.opacity(0.8) : .secondary)
                    }
                }
                .font(.system(size: state.listFontSize))
                .opacity(w.isMinimized && !selected ? 0.6 : 1)
                .padding(.horizontal, 8 * s).padding(.vertical, 5 * s)
                .foregroundStyle(selected ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 7 * s, style: .continuous).fill(selected ? Color.accentColor : .clear))
                .pointerRegion(.item(.window(w.id)))
            }
            if state.hiddenBelow > 0 { more(state.hiddenBelow) }
        }
        .frame(width: state.listWidth)
    }

    private func markBadge(_ mark: WindowMark) -> some View {
        let (text, symbol, color): (String, String, Color) = switch mark {
        case .minimize: ("Minimize", "minus.circle.fill", .orange)
        case .close: ("Close", "xmark.circle.fill", .red)
        }
        return Label(text, systemImage: symbol)
            .font(.system(size: 11 * s, weight: .semibold))
            .padding(.horizontal, 7 * s).padding(.vertical, 2 * s)
            .background(Capsule().fill(color.opacity(0.9)))
            .foregroundStyle(.white)
    }

    private func more(_ n: Int) -> some View {
        Text("⋯ \(n) more").font(.system(size: 11 * s)).foregroundStyle(.secondary).padding(.horizontal, 8 * s)
    }
}

// MARK: Overview (cmd+`)

struct OverviewViewState {
    struct Card: Identifiable {
        let id: CGWindowID
        let title: String
        let isMinimized: Bool
        let thumbnail: NSImage?
        let mark: WindowMark?
        /// Its place in the tile layout (T), from 1.
        let tile: Int?
        /// The pin slot (1–9) it is pinned to.
        let pin: Int?
    }

    var appName = ""
    var appIcon: NSImage?
    var cards: [Card] = []
    /// The selected card; nil when the pointer rests on the backdrop and nothing is selected.
    var selected: Int?
    var columns: Int = 1
    var cardWidth: CGFloat = 280
    var quitApp = false
    var tilePreview: TilePreview?
}

struct OverviewView: View {
    var state: OverviewViewState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if state.cards.isEmpty {
                Text("No windows on this Space")
                    .foregroundStyle(.secondary)
                    .frame(width: 320, height: 80)
            } else {
                grid
            }
            if let preview = state.tilePreview, !state.quitApp {
                TilePreviewView(preview: preview)
            }
            footer
        }
        .padding(16)
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let icon = state.appIcon {
                Image(nsImage: icon).resizable().frame(width: 22, height: 22)
            }
            Text(state.appName).font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 20)
            if state.quitApp {
                Label("Quits on release", systemImage: "power")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.red.opacity(0.85)))
                    .foregroundStyle(.white)
            }
        }
    }

    private var grid: some View {
        let rows = stride(from: 0, to: state.cards.count, by: state.columns).map {
            Array(state.cards.indices[$0..<min($0 + state.columns, state.cards.count)])
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.first) { row in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(row, id: \.self) { card(state.cards[$0], selected: $0 == state.selected) }
                }
                // Keep the gap above each row hoverable only as far as its last card.
                .padding(.top, row.first == 0 ? 0 : 10)
                .pointerRegion(.group)
            }
        }
        .opacity(state.quitApp ? 0.45 : 1)
    }

    private func card(_ card: OverviewViewState.Card, selected: Bool) -> some View {
        let w = state.cardWidth
        let h = (w * 0.625).rounded()
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.25))
                if let image = card.thumbnail {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(4)
                } else if let icon = state.appIcon {
                    Image(nsImage: icon).resizable().frame(width: h * 0.4, height: h * 0.4).opacity(0.7)
                }
                if card.isMinimized && card.mark == nil {
                    Image(systemName: "minus.rectangle.fill")
                        .font(.system(size: 14))
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: w, height: h)
            .opacity(card.mark != nil ? 0.35 : (card.isMinimized ? 0.7 : 1))
            .overlay {
                if let mark = card.mark { badge(mark) }
            }
            .overlay(alignment: .topLeading) {
                if let n = card.tile { TileBadge(number: n, scale: 1.15).padding(8) }
            }
            .overlay(alignment: .bottomLeading) {
                if let n = card.pin { PinBadge(slot: n, scale: 1.15).padding(8) }
            }
            Text(card.title.isEmpty ? "Untitled window" : card.title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: w, alignment: .leading)
                .strikethrough(card.mark == .close)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(selected ? Color.white.opacity(0.12) : .clear))
        )
        .pointerRegion(.item(.window(card.id)))
    }

    private func badge(_ mark: WindowMark) -> some View {
        let (text, symbol, color): (String, String, Color) = switch mark {
        case .minimize: ("Minimize", "minus.circle.fill", .orange)
        case .close: ("Close", "xmark.circle.fill", .red)
        }
        return Label(text, systemImage: symbol)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(color.opacity(0.9)))
            .foregroundStyle(.white)
    }

    private var footer: some View {
        Text("←→↑↓ / hjkl select   M minimize   W close   T tile   1–9 pin   Q quit app   esc cancel   release ⌘ to apply")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
    }
}
