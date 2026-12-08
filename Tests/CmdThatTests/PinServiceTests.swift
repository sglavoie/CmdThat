import AppKit
import CmdThatCore
import Testing
@testable import CmdThat

@MainActor
@Test func openingPanelOnAnotherSpacePreservesPin() {
    let pid: pid_t = 10
    let element = AXUIElementCreateApplication(pid)
    let windows = [UInt32(101), 202].map { id in
        CachedWindow(element: element, record: WindowRecord(id: id, title: "Downloads", isMinimized: false))
    }
    let store = WindowStore(windowsByPid: [pid: windows])
    let service = PinService(store: store, tapState: TapState(), persists: false)
    let pin = PinnedWindow(windowID: 101, pid: pid, bundleID: "com.apple.finder", appName: "Finder", title: "Downloads")
    var board = PinBoard()
    board.toggle(1, window: pin)
    service.replace(with: board)

    let desktopTwo = OnscreenWindows(rank: [202: 0])
    let visible = store.windows(for: pid, appIsHidden: false, onscreen: desktopTwo)
    #expect(visible.map(\.id) == [202])
    service.reconcile([AppSnapshot(pid: pid, bundleID: pin.bundleID, name: pin.appName,
                                   icon: NSImage(), isHidden: false, windows: visible)])

    #expect(service.board[1] == pin)
}
