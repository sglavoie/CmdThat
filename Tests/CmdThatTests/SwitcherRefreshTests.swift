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
    let app = AppSnapshot(pid: pid, bundleID: nil, name: "Editor", icon: NSImage(),
                          isHidden: false, windows: windows)
    var session = SessionController.SwitcherSession(
        token: SessionWord(generation: 1, mode: .switcher),
        machine: try #require(SwitcherMachine(windowCounts: [3])),
        apps: [app], screen: try #require(NSScreen.main), pins: PinBoard()
    )
    _ = session.machine.handle(.down)
    _ = session.machine.handle(.down)
    #expect(session.selectedWindow?.id == 202)
    if onBackdrop { _ = session.machine.point(at: nil) }

    session.refreshWindows { _ in Array(windows.dropFirst()) }

    #expect(session.machine.selection == .window(app: 0, window: 0))
    #expect(session.selectedWindow?.id == (onBackdrop ? nil : 202))
}
