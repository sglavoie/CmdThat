import AppKit
import CmdThatCore
import Testing
@testable import CmdThat

@MainActor
@Test(arguments: [true, false])
func switcherRefreshPreservesSelectedWindow(onBackdrop: Bool) throws {
    let pid: pid_t = 10
    let element = AXUIElementCreateApplication(pid)
    let windows = [CGWindowID(101), 202, 303].map {
        WindowSnapshot(id: $0, title: "Document", isMinimized: false, element: element)
    }
    var app = AppSnapshot(pid: pid, bundleID: nil, name: "Editor", icon: NSImage(),
                          isHidden: false, windows: windows)
    let screen = try #require(NSScreen.main)
    var session = try #require(SessionController.SwitcherSession(
        token: SessionWord(generation: 1, mode: .switcher),
        apps: [app], screen: screen, pins: PinBoard(),
        removed: RemovedItems(), frontmostPID: pid, allWindows: { _ in [] }
    ))
    _ = session.machine.handle(.down)
    _ = session.machine.handle(.down)
    #expect(session.selectedWindow?.id == 202)
    if onBackdrop { _ = session.machine.point(at: nil) }

    app.windows.removeFirst()
    session.refreshApps([app], allWindows: { _ in app.windows })

    #expect(session.machine.selection == .window(app: 0, window: 0))
    #expect(session.selectedWindow?.id == (onBackdrop ? nil : 202))
}

@MainActor
@Test(arguments: [true, false])
func switcherCommitsRemovalOnlyOnRelease(cancel: Bool) throws {
    let store = WindowStore()
    let tap = TapState()
    let removed = RemovedService(persists: false)
    let pins = PinService(store: store, tapState: tap, persists: false)
    let controller = SessionController(store: store, pins: pins, removed: removed,
                                       thumbnails: ThumbnailService(), tapState: tap, switcherPanel: nil)
    controller.onlyActOn = -1
    let app = AppSnapshot(pid: 10, bundleID: "test.editor", name: "Editor", icon: NSImage(),
                          isHidden: false, windows: [])
    let token = tap.begin(.switcher)
    controller.openSwitcher(reverse: false, token: token, apps: [app], screen: try #require(NSScreen.main))
    controller.handle(.key(.letter("d"), session: token))
    #expect(removed.items.apps.isEmpty)

    if cancel { controller.handle(.key(.escape, session: token)) }
    controller.handle(.modifierReleased(session: token))

    #expect(removed.items.apps == (cancel ? [:] : ["test.editor": "Editor"]))
}

@MainActor
@Test func switcherKeepsRemovedWindowsFromOtherSpacesInBottomRow() throws {
    let pid: pid_t = 10
    let element = AXUIElementCreateApplication(pid)
    let windows = [CGWindowID(101), 202, 303].map {
        WindowSnapshot(id: $0, title: "Document", isMinimized: false, element: element)
    }
    let app = AppSnapshot(pid: pid, bundleID: "test.editor", name: "Editor", icon: NSImage(),
                          isHidden: false, windows: [windows[0]])
    var removed = RemovedItems()
    for window in windows.dropFirst() {
        removed.toggleWindow(id: window.id, pid: pid, title: window.title, bundleID: app.bundleID)
    }
    let screen = try #require(NSScreen.main)
    var session = try #require(SessionController.SwitcherSession(
        token: SessionWord(generation: 1, mode: .switcher),
        apps: [app], screen: screen, pins: PinBoard(),
        removed: removed, frontmostPID: pid, allWindows: { _ in windows }
    ))
    #expect(session.apps(in: .top).first?.windows.map(\.id) == [101])
    _ = session.machine.handle(.grave(reverse: false))
    _ = session.machine.handle(.up)
    #expect(session.selectedWindow?.id == 202)

    session.refreshApps([app], allWindows: { _ in windows.reversed() })
    #expect(session.selectedWindow?.id == 202)
    #expect(session.toggleRemoval() == .changed)
    #expect(!session.removed.isRemoved(window: 202))
    #expect(session.selectedWindow?.id == 303)
    _ = session.machine.handle(.down)
    #expect(session.toggleRemoval() == .changed)
    #expect(session.activeRow == .top)
    #expect(session.apps(in: .bottom).isEmpty)
    #expect(session.selectedApp.windows.map(\.id) == [101])
}
