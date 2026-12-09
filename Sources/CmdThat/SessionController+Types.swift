import AppKit
import CmdThatCore

extension SessionController {
    struct SwitcherSession {
        let token: SessionWord
        var machine: SwitcherMachine
        private(set) var apps: [AppSnapshot]
        private var offSpaceWindowIDs: Set<CGWindowID>
        private var rows: (top: [AppSnapshot], bottom: [AppSnapshot])
        let screen: NSScreen
        var shown = false
        var marks = SwitcherMarks()
        /// The pins as edited in this session (digits); they replace the real ones on release.
        var pins: PinBoard
        var removed: RemovedItems

        init?(token: SessionWord, apps: [AppSnapshot], screen: NSScreen, pins: PinBoard,
              removed: RemovedItems, reverse: Bool = false, frontmostPID: pid_t?,
              allWindows: (pid_t) -> [WindowSnapshot]) {
            let inventory = Self.inventory(apps, allWindows: allWindows)
            let rows = Self.split(inventory.apps, offSpace: inventory.offSpace, removed: removed)
            guard let machine = SwitcherMachine(
                windowCounts: rows.top.map(\.windows.count),
                bottomWindowCounts: rows.bottom.map(\.windows.count),
                reverse: reverse,
                frontmostInTopRow: rows.top.first?.pid == frontmostPID
            ) else { return nil }
            self.token = token
            self.machine = machine
            self.apps = inventory.apps
            offSpaceWindowIDs = inventory.offSpace
            self.rows = rows
            self.screen = screen
            self.pins = pins
            self.removed = removed
        }

        var activeRow: SwitcherRow { machine.selection.row }
        func apps(in row: SwitcherRow) -> [AppSnapshot] { row == .top ? rows.top : rows.bottom }
        var selectedApp: AppSnapshot { apps(in: activeRow)[machine.appIndex] }

        /// The highlighted window, once the list is entered; nil while the pointer rests on the backdrop.
        var selectedWindow: WindowSnapshot? {
            guard machine.hasSelection else { return nil }
            return listedWindow
        }

        private var listedWindow: WindowSnapshot? {
            guard case .window(_, let w, _) = machine.selection else { return nil }
            return selectedApp.windows[w]
        }

        mutating func toggleRemoval() -> SessionResponse {
            guard machine.hasSelection else { return .unchanged }
            let app = selectedApp
            if let window = selectedWindow {
                guard !removed.isRemoved(app: app.bundleID) else { NSSound.beep(); return .unchanged }
                removed.toggleWindow(id: window.id, pid: app.pid, title: window.title, bundleID: app.bundleID)
            } else if activeRow == .bottom {
                if let bundleID = app.bundleID {
                    removed.restoreApp(bundleID: bundleID)
                } else {
                    for (id, window) in removed.windows where window.pid == app.pid {
                        removed.restoreWindow(id: id)
                    }
                }
            } else {
                guard let bundleID = app.bundleID else { NSSound.beep(); return .unchanged }
                removed.toggleApp(bundleID: bundleID, name: app.name)
            }
            rebuildRows()
            return .changed
        }

        mutating func refreshApps(_ apps: [AppSnapshot], allWindows: (pid_t) -> [WindowSnapshot]) {
            (self.apps, offSpaceWindowIDs) = Self.inventory(apps, allWindows: allWindows)
            rebuildRows()
        }

        private mutating func rebuildRows() {
            let row = activeRow
            let pid = selectedApp.pid
            let windowID = listedWindow?.id
            let selection = machine.selection
            let hadSelection = machine.hasSelection
            rows = Self.split(apps, offSpace: offSpaceWindowIDs, removed: removed)
            machine.updateWindowCounts(rows.top.map(\.windows.count), bottomWindowCounts: rows.bottom.map(\.windows.count))
            guard let i = apps(in: row).firstIndex(where: { $0.pid == pid }) else { return }
            let windows = apps(in: row)[i].windows
            if let windowID, !windows.isEmpty, case .window(_, let oldIndex, _) = selection {
                let w = windows.firstIndex { $0.id == windowID } ?? min(oldIndex, windows.count - 1)
                _ = machine.point(at: .window(app: i, window: w, row: row))
            } else {
                _ = machine.point(at: .app(i, row: row))
            }
            if !hadSelection { _ = machine.point(at: nil) }
        }

        private static func inventory(_ apps: [AppSnapshot], allWindows: (pid_t) -> [WindowSnapshot])
            -> (apps: [AppSnapshot], offSpace: Set<CGWindowID>) {
            var offSpace: Set<CGWindowID> = []
            let full = apps.map { app in
                let current = Set(app.windows.map(\.id))
                let other = allWindows(app.pid).filter { !current.contains($0.id) }
                offSpace.formUnion(other.map(\.id))
                var app = app
                app.windows.append(contentsOf: other)
                return app
            }
            return (full, offSpace)
        }

        private static func split(_ apps: [AppSnapshot], offSpace: Set<CGWindowID>, removed: RemovedItems)
            -> (top: [AppSnapshot], bottom: [AppSnapshot]) {
            let rows = removed.split(apps.map { ($0.bundleID, $0.windows.map(\.id)) })
            func project(_ row: [RemovedItems.RowApp], excludingOffSpace: Bool) -> [AppSnapshot] {
                row.map { item in
                    var app = apps[item.appIndex]
                    app.windows = item.windowIndices.map { app.windows[$0] }
                    if excludingOffSpace { app.windows.removeAll { offSpace.contains($0.id) } }
                    return app
                }
            }
            return (project(rows.top, excludingOffSpace: true), project(rows.bottom, excludingOffSpace: false))
        }

        /// The window T tags on the app row: the selected app's front window.
        var appFrontWindow: WindowSnapshot? {
            let windows = selectedApp.windows
            return windows.first { !$0.isMinimized } ?? windows.first
        }

        /// The windows tagged to tile, in tag order, with their apps: those still open, of apps not quitting.
        var tiledWindows: [(window: WindowSnapshot, app: AppSnapshot)] {
            guard !marks.tiles.isEmpty else { return [] }
            var byID: [CGWindowID: (WindowSnapshot, AppSnapshot)] = [:]
            for app in apps where !marks.quitApps.contains(app.pid) {
                for w in app.windows { byID[w.id] = (w, app) }
            }
            return marks.tiles.order.compactMap { byID[$0] }
        }
    }

    struct OverviewSession {
        var token: SessionWord
        var machine: OverviewMachine
        var app: AppSnapshot
        var screen: NSScreen
        var cardWidth: CGFloat
        /// Whether the cards were sized to leave room for the tile preview.
        var roomForTiles = false
        /// The pins as edited in this session (digits); they replace the real ones on release.
        var pins: PinBoard
    }

    enum Session {
        case idle
        case switcher(SwitcherSession)
        case overview(OverviewSession)
    }
}
