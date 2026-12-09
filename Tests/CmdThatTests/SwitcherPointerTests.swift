import CmdThatCore
import SwiftUI
import Testing
@testable import CmdThat

@MainActor
@Test(arguments: [SwitcherRow.top, .bottom])
func switcherRegionsDistinguishRowsAndGaps(activeRow: SwitcherRow) throws {
    var state = SwitcherViewState()
    let icon = NSImage(size: NSSize(width: 32, height: 32))
    state.apps = [
        .init(id: 1, name: "TextEdit", icon: icon, windowCount: 1, isHidden: false),
        .init(id: 2, name: "Finder", icon: icon, windowCount: 1, isHidden: false),
    ]
    state.removedApps = state.apps
    state.activeRow = activeRow
    state.selectedApp = 2
    state.listedApp = 2
    state.expandedAppName = "Finder"
    state.windows = [.init(id: 3, title: "Downloads", isMinimized: false)]

    var regions: [HoverRegion] = []
    let host = NSHostingView(rootView: FullScreenHUD(content: SwitcherView(state: state)) { regions = $0 })
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    window.layoutIfNeeded()

    let left = try #require(regions.first { $0.kind == .item(.app(1, row: activeRow)) }?.frame)
    let right = try #require(regions.first { $0.kind == .item(.app(2, row: activeRow)) }?.frame)
    let row = try #require(regions.first { $0.kind == .item(.switcherWindow(3, row: activeRow)) }?.frame)
    try #require(right.maxX < row.maxX)
    let besideApps = CGPoint(x: (right.maxX + row.maxX) / 2, y: right.midY)
    let betweenApps = CGPoint(x: (left.maxX + right.minX) / 2, y: right.midY)
    let towardList = activeRow == .top ? right.maxY + SwitcherView.rowToListSpacing / 2
                                       : right.minY - SwitcherView.rowToListSpacing / 2
    #expect(HoverRegion.hit(besideApps, in: regions) == .backdrop)
    #expect(HoverRegion.hit(betweenApps, in: regions) == .gap)
    #expect(HoverRegion.hit(CGPoint(x: right.midX, y: towardList), in: regions) == .gap)
    for tileRow in [SwitcherRow.top, .bottom] {
        let target = HoverTarget.app(2, row: tileRow)
        let frame = try #require(regions.first { $0.kind == .item(target) }?.frame)
        #expect(HoverRegion.hit(CGPoint(x: frame.midX, y: frame.midY), in: regions) == .item(target))
    }
}

@MainActor
@Test(arguments: [SwitcherRow.top, .bottom])
func switcherHoverTargetsWindowsInEitherRow(row: SwitcherRow) throws {
    let store = WindowStore()
    let tap = TapState()
    let removed = RemovedService(persists: false)
    let pins = PinService(store: store, tapState: tap, persists: false)
    let controller = SessionController(store: store, pins: pins, removed: removed,
                                       thumbnails: ThumbnailService(), tapState: tap, switcherPanel: nil)
    controller.onlyActOn = -1
    let pid: pid_t = 10
    let element = AXUIElementCreateApplication(pid)
    let windows = [CGWindowID(101), 202, 303].map {
        WindowSnapshot(id: $0, title: "Document", isMinimized: false, element: element)
    }
    let app = AppSnapshot(pid: pid, bundleID: "test.editor", name: "Editor", icon: NSImage(),
                          isHidden: false, windows: windows)
    var initial = RemovedItems()
    for id: CGWindowID in [101, 303] {
        initial.toggleWindow(id: id, pid: pid, title: "Document", bundleID: app.bundleID)
    }
    removed.replace(with: initial)

    let token = tap.begin(.switcher)
    controller.openSwitcher(reverse: false, token: token, apps: [app], screen: try #require(NSScreen.main))
    controller.handle(.key(.other, session: token))
    controller.pointer(.item(.app(pid, row: .bottom)))
    controller.pointer(.item(.app(pid, row: row)))
    controller.pointer(.item(.switcherWindow(row == .top ? 202 : 101, row: row)))
    controller.pointer(.gap)
    controller.handle(.key(.letter("d"), session: token))
    controller.pointer(.backdrop)
    controller.handle(.key(.letter("d"), session: token))
    controller.handle(.modifierReleased(session: token))

    #expect(removed.items.apps.isEmpty)
    #expect(Set(removed.items.windows.keys) == (row == .top ? [101, 202, 303] : [303]))
}

@MainActor
@Test func switcherRightClickTargetsItsEventLocationAndIgnoresEmptySpace() throws {
    let store = WindowStore()
    let tap = TapState()
    let removed = RemovedService(persists: false)
    let pins = PinService(store: store, tapState: tap, persists: false)
    let controller = SessionController(store: store, pins: pins, removed: removed,
                                       thumbnails: ThumbnailService(), tapState: tap, switcherPanel: nil)
    controller.onlyActOn = -1
    let panel = HUDPanel(rootView: SwitcherView(state: SwitcherViewState()))
    panel.setContentSize(NSSize(width: 400, height: 300))
    panel.onRightClick = { controller.pointer($0, rightClick: true) }

    let apps = [
        AppSnapshot(pid: 10, bundleID: "test.editor", name: "Editor", icon: NSImage(), isHidden: false, windows: []),
        AppSnapshot(pid: 20, bundleID: "test.browser", name: "Browser", icon: NSImage(), isHidden: false, windows: []),
    ]
    let screen = try #require(NSScreen.main)
    func openSwitcher() -> SessionWord {
        let token = tap.begin(.switcher)
        controller.openSwitcher(reverse: false, token: token, apps: apps, screen: screen)
        controller.handle(.key(.other, session: token))
        return token
    }

    let tile = CGRect(x: 20, y: 20, width: 20, height: 20)
    let group = CGRect(x: 20, y: 20, width: 60, height: 20)
    panel.hosting.regions = [.init(.item(.app(20, row: .top)), frame: tile), .init(.group, frame: group)]
    func send(_ type: NSEvent.EventType, x: CGFloat) throws {
        let host = panel.hosting
        let point = CGPoint(x: x, y: host.isFlipped ? 30 : host.bounds.height - 30)
        let event = try #require(NSEvent.mouseEvent(
            with: type, location: host.convert(point, to: nil), modifierFlags: .option,
            timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        panel.sendEvent(event)
    }

    var token = openSwitcher()
    controller.pointer(.item(.app(10, row: .top)))
    try send(.rightMouseDown, x: 30) // Browser, without a preceding hover there.
    #expect(removed.items.apps.isEmpty)
    controller.handle(.modifierReleased(session: token))
    #expect(removed.items.apps == ["test.browser": "Browser"])

    token = openSwitcher()
    panel.hosting.regions[0].kind = .item(.app(20, row: .bottom))
    try send(.rightMouseDown, x: 30)
    controller.handle(.modifierReleased(session: token))
    #expect(removed.items.apps.isEmpty)

    token = openSwitcher()
    controller.pointer(.item(.app(20, row: .top)))
    panel.hosting.regions[0].kind = .item(.app(10, row: .top))
    try send(.leftMouseDown, x: 30)
    try send(.rightMouseUp, x: 30)
    try send(.rightMouseDown, x: 60) // Gap.
    try send(.rightMouseDown, x: 90) // Backdrop.
    controller.handle(.key(.letter("d"), session: token))
    controller.handle(.modifierReleased(session: token))

    #expect(removed.items.apps == ["test.browser": "Browser"])
}
