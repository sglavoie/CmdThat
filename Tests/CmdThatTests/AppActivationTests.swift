import AppKit
import CmdThatCore
import Testing
@testable import CmdThat

@Test func appTileActivationSkipsMarkedWindows() {
    let element = AXUIElementCreateApplication(10)
    let downloads = WindowSnapshot(id: 1, title: "Downloads", isMinimized: false, element: element)
    let documents = WindowSnapshot(id: 2, title: "Documents", isMinimized: false, element: element)
    let minimized = WindowSnapshot(id: 3, title: "Pictures", isMinimized: true, element: element)
    let app = AppSnapshot(pid: 10, bundleID: nil, name: "Finder", icon: NSImage(),
                          isHidden: false, windows: [downloads, documents, minimized])

    #expect(app.windowForActivation(excluding: [:])?.id == downloads.id)
    #expect(app.windowForActivation(excluding: [downloads.id: .minimize])?.id == documents.id)
    #expect(app.windowForActivation(excluding: [downloads.id: .minimize, documents.id: .close]) == nil)
}
