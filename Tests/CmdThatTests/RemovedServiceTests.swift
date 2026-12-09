import AppKit
import CmdThatCore
import Testing
@testable import CmdThat

@Suite @MainActor struct RemovedServiceTests {
    @Test func disabledPersistenceSkipsLoadAndSave() throws {
        let suite = "CmdThatTests.RemovedService.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let seed = Data(#"{"apps":{"original":"Original"}}"#.utf8)
        defaults.set(seed, forKey: "removed.v1")

        let service = RemovedService(persists: false, defaults: defaults)
        #expect(service.items == RemovedItems())
        var items = RemovedItems()
        items.toggleApp(bundleID: "test", name: "Test")
        service.replace(with: items)

        #expect(service.items == items)
        #expect(defaults.data(forKey: "removed.v1") == seed)
    }

    @Test func enabledPersistenceRecoversFromInvalidDataAndStoresAppsOnly() throws {
        let suite = "CmdThatTests.RemovedService.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("invalid JSON".utf8), forKey: "removed.v1")

        let service = RemovedService(defaults: defaults)
        #expect(service.items == RemovedItems())
        var items = RemovedItems()
        items.toggleApp(bundleID: "editor", name: "Editor")
        items.toggleWindow(id: 101, pid: 10, title: "Draft", bundleID: "editor")
        items.toggleWindow(id: 201, pid: 20, title: "Page", bundleID: "browser")
        service.replace(with: items)

        let reloaded = RemovedService(defaults: defaults)
        #expect(reloaded.items.apps == ["editor": "Editor"])
        #expect(reloaded.items.windows.isEmpty)
        service.restoreApp(bundleID: "editor")
        #expect(Set(service.items.windows.keys) == [201])
        #expect(RemovedService(defaults: defaults).items.apps.isEmpty)
        service.restoreWindow(id: 201)
        #expect(service.items.windows.isEmpty)
        service.replace(with: items)
        service.restoreAll()
        #expect(service.items == RemovedItems())
        #expect(RemovedService(defaults: defaults).items == RemovedItems())
    }

    @Test func pruningKeepsWindowsOnOtherSpaces() {
        let pid: pid_t = 10
        let window = CachedWindow(
            element: AXUIElementCreateApplication(pid),
            record: WindowRecord(id: 101, title: "Other Space", isMinimized: false)
        )
        let store = WindowStore(windowsByPid: [pid: [window]])
        let service = RemovedService(persists: false)
        var items = RemovedItems()
        items.toggleWindow(id: 101, pid: pid, title: "Other Space")
        items.toggleWindow(id: 102, pid: pid, title: "Closed")
        #expect(store.windows(for: pid, appIsHidden: false, onscreen: OnscreenWindows()).isEmpty)

        service.replace(with: items)
        service.prune(using: store)
        #expect(Set(service.items.windows.keys) == [101])
    }
}
