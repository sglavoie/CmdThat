import Foundation
import Testing
@testable import CmdThatCore

@Suite struct RemovedTests {
    @Test func codingRoundTripKeepsOnlyApps() throws {
        var items = RemovedItems()
        items.toggleApp(bundleID: "editor", name: "Editor")
        items.toggleWindow(id: 101, pid: 10, title: "Document", bundleID: "editor")

        let data = try JSONEncoder().encode(items)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["apps"])
        let decoded = try JSONDecoder().decode(RemovedItems.self, from: data)
        #expect(decoded.apps == ["editor": "Editor"])
        #expect(decoded.windows.isEmpty)
    }

    @Test func togglingWholeAppBackRestoresItsWindowsAcrossProcesses() {
        var items = RemovedItems()
        items.toggleWindow(id: 101, pid: 10, title: "Draft", bundleID: "editor")
        items.toggleWindow(id: 201, pid: 20, title: "Notes", bundleID: "editor")
        items.toggleWindow(id: 301, pid: 30, title: "Page", bundleID: "browser")
        items.toggleApp(bundleID: "editor", name: "Editor")
        #expect(items.isRemoved(app: "editor"))
        #expect(items.windows[101]?.title == "Draft")
        #expect(items.windows[101]?.pid == 10)

        items.toggleApp(bundleID: "editor", name: "Editor")
        #expect(!items.isRemoved(app: "editor"))
        #expect(Set(items.windows.keys) == [301])
    }

    @Test func restoringAppWithOnlyIndividualWindowRemovals() {
        var items = RemovedItems()
        items.toggleWindow(id: 101, pid: 10, title: "Draft", bundleID: "editor")
        items.toggleWindow(id: 201, pid: 20, title: "Page", bundleID: "browser")
        items.restoreApp(bundleID: "editor")
        #expect(Set(items.windows.keys) == [201])
        items.toggleWindow(id: 201, pid: 20, title: "Page", bundleID: "browser")
        #expect(items.windows.isEmpty)
    }

    @Test func pruneAndRestoreAll() {
        var items = RemovedItems()
        items.toggleApp(bundleID: "editor", name: "Editor")
        items.toggleWindow(id: 101, pid: 10, title: "Closed")
        items.toggleWindow(id: 102, pid: 10, title: "Open")

        items.pruneWindows(keeping: [102])
        #expect(!items.isRemoved(window: 101))
        #expect(items.isRemoved(window: 102))
        #expect(items.isRemoved(app: "editor"))

        items.restoreAll()
        #expect(items == RemovedItems())
    }

    @Test func splitPreservesMRUAndWindowOrder() {
        var items = RemovedItems()
        items.toggleApp(bundleID: "front", name: "Front")
        items.toggleApp(bundleID: "quit", name: "Quit")
        for id: UInt32 in [12, 23, 24, 26, 31] {
            items.toggleWindow(id: id, pid: 10, title: "Window")
        }

        let rows = items.split([
            ("front", [11, 12]), // Frontmost app removed as a whole.
            ("partial", [25, 23, 22, 24, 21, 26]),
            ("all-windows", [31]),
            ("kept", [41]),
            ("windowless", []),
        ])
        #expect(rows.top.map(\.appIndex) == [1, 2, 3, 4])
        #expect(rows.top.map(\.windowIndices) == [[0, 2, 4], [], [0], []])
        #expect(rows.bottom.map(\.appIndex) == [0, 1, 2])
        #expect(rows.bottom.map(\.windowIndices) == [[0, 1], [1, 3, 5], [0]])
    }

    @Test func appWithoutBundleIDStaysInTopRow() {
        var items = RemovedItems()
        items.toggleWindow(id: 101, pid: 10, title: "Window")
        #expect(!items.isRemoved(app: nil))

        let rows = items.split([(nil, [101])])
        #expect(rows.top.map(\.appIndex) == [0])
        #expect(rows.top.map(\.windowIndices) == [[]])
        #expect(rows.bottom.map(\.appIndex) == [0])
        #expect(rows.bottom.map(\.windowIndices) == [[0]])
    }

    @Test func allAppsRemoved() {
        var items = RemovedItems()
        items.toggleApp(bundleID: "editor", name: "Editor")
        items.toggleApp(bundleID: "browser", name: "Browser")

        let rows = items.split([("editor", []), ("browser", [201])])
        #expect(rows.top.isEmpty)
        #expect(rows.bottom.map(\.appIndex) == [0, 1])
        #expect(rows.bottom.map(\.windowIndices) == [[], [0]])
    }

    @Test func nothingRemoved() {
        let rows = RemovedItems().split([("editor", [101, 102]), ("browser", [])])
        #expect(rows.top.map(\.appIndex) == [0, 1])
        #expect(rows.top.map(\.windowIndices) == [[0, 1], []])
        #expect(rows.bottom.isEmpty)
    }
}
