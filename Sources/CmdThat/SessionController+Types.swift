import AppKit
import CmdThatCore

extension SessionController {
    struct SwitcherSession {
        var token: SessionWord
        var machine: SwitcherMachine
        var apps: [AppSnapshot]
        var screen: NSScreen
        var shown = false
        var marks = SwitcherMarks()
        /// The pins as edited in this session (digits); they replace the real ones on release.
        var pins: PinBoard

        /// The highlighted window, once the list is entered; nil while the pointer rests on the backdrop.
        var selectedWindow: WindowSnapshot? {
            guard machine.hasSelection, case .window(let i, let w, _) = machine.selection else { return nil }
            return apps[i].windows[w]
        }

        mutating func refreshWindows(using windowsForApp: (AppSnapshot) -> [WindowSnapshot]) {
            var selectedWindowIndex: Int?
            for i in apps.indices {
                let windows = windowsForApp(apps[i])
                if case .window(let app, let row, _) = machine.selection, app == i {
                    let id = apps[i].windows[row].id
                    selectedWindowIndex = windows.firstIndex { $0.id == id }
                }
                apps[i].windows = windows
            }
            machine.updateWindowCounts(apps.map(\.windows.count), selectedWindowIndex: selectedWindowIndex)
        }

        /// The window T tags on the app row: the selected app's front window.
        var appFrontWindow: WindowSnapshot? {
            let windows = apps[machine.appIndex].windows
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
