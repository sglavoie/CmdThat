import AppKit
import CmdThatCore
import os

private let log = Logger(subsystem: "com.sglavoie.cmdthat", category: "session")

/// Runs alt+tab and cmd+` sessions: turns tap events into state-machine steps, panels and actions.
@MainActor
final class SessionController {
    private let store: WindowStore
    private let pins: PinService
    private let removed: RemovedService
    private let thumbnails: ThumbnailService
    private let tapState: TapState
    private let switcherPanel: HUDPanel<SwitcherView>?
    private let overviewPanel = HUDPanel(rootView: OverviewView(state: OverviewViewState()))
    private var session: Session = .idle
    private var showWork: DispatchWorkItem?
    var activeSwitcher: SwitcherSession? {
        guard case .switcher(let s) = session else { return nil }
        return s
    }

    /// When set, ending a session acts on this app's windows only: the self-test's synthetic keys
    /// must never minimize, close, quit, tile or focus anything of the user's.
    var onlyActOn: pid_t?

    private func mayAct(on pid: pid_t) -> Bool { onlyActOn.map { $0 == pid } ?? true }

    init(store: WindowStore, pins: PinService, removed: RemovedService, thumbnails: ThumbnailService, tapState: TapState,
         switcherPanel: HUDPanel<SwitcherView>?) {
        self.store = store
        self.pins = pins
        self.removed = removed
        self.thumbnails = thumbnails
        self.tapState = tapState
        self.switcherPanel = switcherPanel
        store.onChange = { [weak self] in self?.storeChanged() }
        switcherPanel?.onPointer = { [weak self] in self?.pointer($0) }
        switcherPanel?.onRightClick = { [weak self] in self?.pointer($0, rightClick: true) }
        overviewPanel.onPointer = { [weak self] in self?.pointer($0) }
        switcherPanel?.onScroll = { [weak self] in self?.scroll($0) }
        overviewPanel.onScroll = { [weak self] in self?.scroll($0) }
    }

    func handle(_ event: TapEvent) {
        switch event {
        case .openSwitcher(let reverse, let token):
            end()
            openSwitcher(reverse: reverse, token: token)
        case .openOverview(let token):
            end()
            openOverview(token: token)
        case .key(let key, let token):
            guard token == currentToken else { return }
            handleKey(key)
        case .modifierReleased(let token):
            guard token == currentToken else { return }
            commit()
        case .jumpToPin(let slot):
            // The tap sends these only while idle; a session opened since then wins.
            guard case .idle = session, let pin = pins.board[slot], mayAct(on: pin.pid) else { return }
            pins.jump(slot)
        }
    }

    private var currentToken: SessionWord? {
        switch session {
        case .idle: return nil
        case .switcher(let s): return s.token
        case .overview(let s): return s.token
        }
    }

    // MARK: Switcher

    private func openSwitcher(reverse: Bool, token: SessionWord) {
        let onscreen = OnscreenWindows.current()
        openSwitcher(reverse: reverse, token: token, apps: store.snapshot(onscreen: onscreen), screen: targetScreen(onscreen))
    }

    func openSwitcher(reverse: Bool, token: SessionWord, apps: [AppSnapshot], screen: NSScreen) {
        log.notice("switcher open: \(apps.count) apps, \(apps.map(\.windows.count).reduce(0, +)) windows")
        let front = NSWorkspace.shared.frontmostApplication
        pins.reconcile(apps)
        guard let opened = SwitcherSession(
            token: token, apps: apps, screen: screen, pins: pins.board, removed: removed.items,
            reverse: reverse, frontmostPID: front?.processIdentifier, allWindows: store.allWindows(for:)
        ) else {
            tapState.end(token)
            return
        }
        log.notice("switcher screen: \(screen.localizedName, privacy: .public) \(NSStringFromRect(screen.frame), privacy: .public) front=\(front?.localizedName ?? "?", privacy: .public)")
        session = .switcher(opened)
        store.refreshAll() // live-updates window lists while the switcher is open
        // A quick alt+tab switches without the panel ever appearing.
        let work = DispatchWorkItem { [weak self] in self?.showSwitcher() }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Timing.quickTapThreshold, execute: work)
    }

    private func showSwitcher() {
        guard case .switcher(var s) = session else { return }
        showWork?.cancel()
        showWork = nil
        s.shown = true
        session = .switcher(s)
        renderSwitcher(s)
    }

    private func renderSwitcher(_ s: SwitcherSession) {
        guard let switcherPanel else { return }
        let width = s.screen.frame.width * 0.92 - 28
        let minTile: CGFloat = 56
        let capacity = max(1, Int(width / minTile))
        // Size from the unsplit snapshot so moving an app between rows leaves both rows anchored.
        let tile = max(minTile, min(150, width / CGFloat(min(s.apps.count, capacity)) - 4)).rounded(.down)

        var state = SwitcherViewState()
        state.tileWidth = tile
        state.activeRow = s.activeRow
        let app = s.selectedApp
        state.selectedApp = s.machine.hasSelection ? app.pid : nil
        state.listedApp = app.pid
        state.quitApps = s.marks.quitApps
        state.marks = s.marks.windows
        for w in app.windows {
            if let n = s.pins.slot(of: w.id, pid: app.pid) { state.pins[w.id] = n }
        }
        let tiled = s.tiledWindows
        let tileNumbers = Dictionary(uniqueKeysWithValues: tiled.enumerated().map { ($0.element.window.id, $0.offset + 1) })
        state.tiles = tileNumbers
        if let layout = s.marks.tiles.layout(forCount: tiled.count) {
            state.tilePreview = tilePreview(layout, icons: tiled.map(\.app.icon), screen: s.screen)
        }
        func visibleApps(in row: SwitcherRow) -> [SwitcherViewState.App] {
            let apps = s.apps(in: row)
            guard !apps.isEmpty else { return [] }
            let selected = row == s.activeRow ? s.machine.appIndex : 0
            let visible = GridNavigation.visibleRange(count: apps.count, selected: selected, maxVisible: capacity)
            return apps[visible].map { app in
                .init(id: app.pid, name: app.name, icon: app.icon, windowCount: app.windows.count, isHidden: app.isHidden,
                      pin: app.windows.compactMap { s.pins.slot(of: $0.id, pid: app.pid) }.min(),
                      tile: app.windows.compactMap { tileNumbers[$0.id] }.min())
            }
        }
        state.apps = visibleApps(in: .top)
        state.removedApps = visibleApps(in: .bottom)

        // The selected app's windows are always listed; one is highlighted once the list is entered.
        if !app.windows.isEmpty {
            var selectedWindow = 0
            if case .window(_, let w, _) = s.machine.selection { selectedWindow = w }
            let layout = switcherListLayout(rowCount: app.windows.count, tileWidth: tile, screen: s.screen,
                                            hasBottomRow: !state.removedApps.isEmpty, roomForTiles: state.tilePreview != nil)
            state.listFontSize = layout.fontSize
            state.listWidth = layout.width
            let range = GridNavigation.visibleRange(count: app.windows.count, selected: selectedWindow, maxVisible: layout.maxVisibleRows)
            let windows = app.windows[range].map { SwitcherViewState.Window(id: $0.id, title: $0.title, isMinimized: $0.isMinimized) }
            let opensUp = s.activeRow == .bottom
            let before = range.lowerBound
            let after = app.windows.count - range.upperBound
            state.windows = opensUp ? windows.reversed() : windows
            state.selectedWindow = s.selectedWindow?.id
            state.hiddenAbove = opensUp ? after : before
            state.hiddenBelow = opensUp ? before : after
            state.expandedAppName = app.name
        }
        state.rowTop = switcherRowTop(tileWidth: tile, screen: s.screen)
        switcherPanel.present(SwitcherView(state: state), on: s.screen)
    }


    private func openOverview(token: SessionWord) {
        guard let front = NSWorkspace.shared.frontmostApplication, WindowStore.isCandidate(front) else {
            tapState.end(token)
            return
        }
        store.refreshNow(front.processIdentifier)
        let onscreen = OnscreenWindows.current()
        let app = store.appSnapshot(front, onscreen: onscreen)
        let screen = targetScreen(onscreen)
        pins.reconcile([app])

        let count = app.windows.count
        let columns = GridNavigation.columns(forCount: count, maxColumns: max(1, Int((screen.frame.width * 0.9) / 220)))
        let cardWidth = overviewCardWidth(count: count, columns: columns, screen: screen, roomForTiles: false)

        log.notice("overview open: \(count) windows, \(columns) columns")
        log.notice("overview screen: \(screen.localizedName, privacy: .public) \(NSStringFromRect(screen.frame), privacy: .public)")
        let s = OverviewSession(
            token: token, machine: OverviewMachine(isMinimized: app.windows.map(\.isMinimized), columns: columns),
            app: app, screen: screen, cardWidth: cardWidth, pins: pins.board
        )
        session = .overview(s)
        renderOverview(s)

        let scale = screen.backingScaleFactor
        let live = app.windows.filter { !$0.isMinimized }.map(\.id)
        thumbnails.capture(live, maxPixels: cardWidth * scale * 1.2) { [weak self] _, _ in
            guard let self, case .overview(let current) = self.session, current.token == token else { return }
            self.renderOverview(current)
        }
    }

    private func renderOverview(_ s: OverviewSession) {
        var state = OverviewViewState()
        state.appName = s.app.name
        state.appIcon = s.app.icon
        state.columns = s.machine.columns
        state.selected = s.machine.hasSelection ? s.machine.selected : nil
        state.cardWidth = s.cardWidth
        state.quitApp = s.machine.quitApp
        let tiles = s.machine.tiles
        state.cards = s.app.windows.enumerated().map { i, w in
            .init(
                id: w.id, title: w.title, isMinimized: w.isMinimized, thumbnail: thumbnails.cached(w.id),
                mark: s.machine.marks[i], tile: tiles.number(of: i), pin: s.pins.slot(of: w.id, pid: s.app.pid)
            )
        }
        if let layout = tiles.layout(forCount: tiles.order.count) {
            state.tilePreview = tilePreview(layout, icons: tiles.order.map { _ in s.app.icon }, screen: s.screen)
        }
        overviewPanel.present(OverviewView(state: state), on: s.screen)
    }

    // MARK: Keys and commit

    private func handleKey(_ key: SessionKey) {
        switch session {
        case .idle:
            return
        case .switcher(var s):
            var response = s.machine.handle(key)
            // With nothing selected (the pointer on the backdrop), only ⇧T, which needs no target, acts.
            let targeted = s.machine.hasSelection || key == .letter("T")
            if key == .letter("d") {
                response = s.toggleRemoval()
            } else if targeted, case .digit(let n) = key, let window = s.selectedWindow ?? s.appFrontWindow {
                // On the app row, a digit pins the app's front window, as T tags it.
                if s.pins.toggle(n, window: Self.pinned(window, of: s.selectedApp)) { response = .changed }
            } else if targeted, key.isLetter {
                let app = s.selectedApp
                let target = s.selectedWindow.map { SwitcherMarks.Target(id: $0.id, isMinimized: $0.isMinimized) }
                // T on the app row tags the app's front window.
                let front = s.appFrontWindow.map { SwitcherMarks.Target(id: $0.id, isMinimized: $0.isMinimized) }
                if s.marks.handle(key, pid: app.pid, window: target, appWindow: front) { response = .changed }
            }
            log.debug("switcher key \(String(describing: key), privacy: .public) -> \(String(describing: s.machine.selection), privacy: .public)")
            if response == .cancel { log.notice("switcher cancelled"); return end() }
            session = .switcher(s)
            if !s.shown {
                showSwitcher() // any navigation shows the panel right away
            } else if response == .changed {
                renderSwitcher(s)
            }
        case .overview(var s):
            var response = s.machine.handle(key)
            if case .digit(let n) = key, s.machine.hasSelection, s.app.windows.indices.contains(s.machine.selected),
               s.pins.toggle(n, window: Self.pinned(s.app.windows[s.machine.selected], of: s.app)) {
                response = .changed
            }
            if response == .cancel { log.notice("overview cancelled"); return end() }
            if s.roomForTiles == s.machine.tiles.isEmpty {
                // The tile preview came or went: resize the cards around it.
                s.roomForTiles.toggle()
                s.cardWidth = overviewCardWidth(count: s.app.windows.count, columns: s.machine.columns, screen: s.screen, roomForTiles: s.roomForTiles)
            }
            session = .overview(s)
            if response == .changed { renderOverview(s) }
        }
    }

    // MARK: Mouse

    /// Follows the pointer: the app or window under it is selected, the backdrop selects nothing,
    /// and a gap between items leaves the selection alone.
    func pointer(_ hit: PointerHit<HoverTarget>, rightClick: Bool = false) {
        switch session {
        case .idle:
            return
        case .switcher(var s):
            guard s.shown else { return }
            let target: SwitcherSelection?
            switch hit {
            case .gap, .item(.window):
                return
            case .backdrop:
                guard !rightClick else { return }
                target = nil
            case .item(.app(let pid, let row)):
                guard let i = s.apps(in: row).firstIndex(where: { $0.pid == pid }) else { return }
                target = .app(i, row: row)
            case .item(.switcherWindow(let id, let row)):
                let i = s.machine.appIndex
                guard row == s.activeRow,
                      let w = s.selectedApp.windows.firstIndex(where: { $0.id == id }) else { return }
                target = .window(app: i, window: w, row: row)
            }
            let selectionChanged = s.machine.point(at: target) == .changed
            let removalChanged = rightClick && s.toggleRemoval() == .changed
            guard selectionChanged || removalChanged else { return }
            log.debug("switcher pointer -> \(String(describing: s.machine.selection), privacy: .public) selected=\(s.machine.hasSelection)")
            session = .switcher(s)
            renderSwitcher(s)
        case .overview(var s):
            let index: Int?
            switch hit {
            case .gap, .item(.app), .item(.switcherWindow):
                return
            case .backdrop:
                index = nil
            case .item(.window(let id)):
                guard let i = s.app.windows.firstIndex(where: { $0.id == id }) else { return }
                index = i
            }
            guard s.machine.point(at: index) == .changed else { return }
            session = .overview(s)
            renderOverview(s)
        }
    }

    /// Scrolling steps through the switcher's window list, or the overview's cards, like the arrow keys.
    private func scroll(_ steps: Int) {
        let key: SessionKey
        switch session {
        case .idle: return
        case .switcher: key = steps > 0 ? .down : .up
        case .overview: key = steps > 0 ? .right : .left
        }
        for _ in 0..<abs(steps) { handleKey(key) }
    }

    private func commit() {
        let finished = session
        if case .switcher(let s) = finished { log.notice("switcher commit: \(String(describing: s.machine.selection), privacy: .public) shown=\(s.shown)") }
        if case .overview(let s) = finished { log.notice("overview commit: \(String(describing: s.machine.plan()), privacy: .public)") }
        end()
        switch finished {
        case .idle:
            break
        case .switcher(let s):
            if !s.shown {
                let apps = s.apps(in: .top)
                let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
                let frontmostIndex = apps.firstIndex { $0.pid == frontmost }
                if let index = s.machine.quickTapAppIndex(frontmostAppIndex: frontmostIndex), mayAct(on: apps[index].pid) {
                    WindowActions.activate(apps[index], excluding: s.marks.windows)
                }
                return
            }
            pins.replace(with: s.pins)
            removed.replace(with: s.removed)
            applyMarks(s)
            let tiled = s.tiledWindows.filter { mayAct(on: $0.app.pid) }
            if let layout = s.marks.tiles.layout(forCount: tiled.count) {
                // A layout replaces the switch: the tiled windows come to the front instead.
                // Ending on an app (not in its list) focuses its tagged front window; ending on
                // nothing, window ①.
                let selected = s.machine.hasSelection ? (s.selectedWindow ?? s.appFrontWindow)?.id : nil
                let focus = s.marks.tiles.focusTarget(selected: selected)
                tile(tiled.map { ($0.window, $0.app.pid) }, layout: layout, on: s.screen, focus: focus)
                return
            }
            let app = s.selectedApp
            // Released with the pointer on the backdrop: the marks apply, focus stays where it was.
            guard s.machine.hasSelection, mayAct(on: app.pid), s.marks.shouldSwitch(pid: app.pid, window: s.selectedWindow?.id) else { return }
            if let window = s.selectedWindow {
                WindowActions.focus(window, pid: app.pid)
            } else {
                WindowActions.activate(app, excluding: s.marks.windows)
            }
        case .overview(let s):
            pins.replace(with: s.pins)
            guard mayAct(on: s.app.pid) else { return }
            let plan = s.machine.plan()
            let windows = s.app.windows
            if plan.quitApp {
                log.info("quitting \(s.app.name, privacy: .public)")
                WindowActions.quit(pid: s.app.pid)
                return
            }
            plan.minimize.forEach { WindowActions.minimize(windows[$0]) }
            plan.close.forEach { WindowActions.close(windows[$0]) }
            if let layout = plan.layout, !plan.tile.isEmpty {
                tile(plan.tile.map { (windows[$0], s.app.pid) }, layout: layout, on: s.screen, focus: plan.raise.map { windows[$0].id })
                return
            }
            if let r = plan.raise { WindowActions.focus(windows[r], pid: s.app.pid) }
        }
    }

    /// Quits, minimizes and closes what was marked in the switcher. Windows of a quitting app are left to the quit.
    private func applyMarks(_ s: SwitcherSession) {
        guard !s.marks.isEmpty else { return }
        log.notice("switcher marks: \(s.marks.windows.count) windows, \(s.marks.quitApps.count) quits, \(s.marks.tiles.order.count) tiles")
        for app in s.apps where mayAct(on: app.pid) {
            if s.marks.quitApps.contains(app.pid) {
                log.info("quitting \(app.name, privacy: .public)")
                WindowActions.quit(pid: app.pid)
                continue
            }
            for window in app.windows {
                switch s.marks.windows[window.id] {
                case .minimize: WindowActions.minimize(window)
                case .close: WindowActions.close(window)
                case nil: break
                }
            }
        }
    }

    /// Closes any open session and hands the keyboard back.
    private func end() {
        showWork?.cancel()
        showWork = nil
        if let token = currentToken { tapState.end(token) }
        session = .idle
        switcherPanel?.orderOut(nil)
        overviewPanel.orderOut(nil)
    }

    // MARK: Preview (`--preview`)

    /// Opens a session of `kind` ("switcher" or "overview") and shows its panel at once.
    func previewOpen(_ kind: String) -> NSPanel? {
        end()
        if kind == "switcher" {
            openSwitcher(reverse: false, token: tapState.begin(.switcher))
            showSwitcher()
            if case .switcher = session { return switcherPanel }
        } else {
            openOverview(token: tapState.begin(.overview))
            if case .overview = session { return overviewPanel }
        }
        return nil
    }

    /// Presses `keys` in the open preview session.
    func previewKeys(_ keys: [SessionKey]) { keys.forEach(handleKey) }

    /// Use the same app for each removal preview, even when the initial selection is windowless.
    func previewSelectRemovableApp() -> Bool {
        guard case .switcher(var s) = session else { return false }
        let apps = s.apps(in: .top)
        guard let index = apps.firstIndex(where: { $0.bundleID != nil && $0.windows.count > 1 })
            ?? apps.firstIndex(where: { $0.bundleID != nil && !$0.windows.isEmpty }) else { return false }
        _ = s.machine.point(at: .app(index))
        session = .switcher(s)
        renderSwitcher(s)
        return true
    }

    /// Closes the preview session without committing it.
    func previewClose() { end() }

    // MARK: Helpers

    private static func pinned(_ window: WindowSnapshot, of app: AppSnapshot) -> PinnedWindow {
        PinnedWindow(windowID: window.id, pid: app.pid, bundleID: app.bundleID, appName: app.name, title: window.title)
    }

    private func storeChanged() {
        removed.prune(using: store)
        guard case .switcher(var s) = session else { return }
        let apps = store.snapshot(onscreen: OnscreenWindows.current())
        guard !apps.isEmpty else { return end() }
        s.removed.prune(using: store)
        s.refreshApps(apps, allWindows: store.allWindows(for:))
        session = .switcher(s)
        if s.shown { renderSwitcher(s) }
    }

    /// The screen showing the frontmost app's frontmost window, else the one with the mouse.
    private func targetScreen(_ onscreen: OnscreenWindows) -> NSScreen {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return NSScreen.main ?? NSScreen() }
        if let front = NSWorkspace.shared.frontmostApplication,
           let bounds = onscreen.frontBounds(pid: front.processIdentifier) {
            let rect = ScreenGeometry.appKitRect(fromCG: bounds, primaryHeight: primary.frame.height)
            if let i = ScreenGeometry.bestScreen(for: rect, screens: screens.map(\.frame)) { return screens[i] }
        }
        let mouse = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(mouse) } ?? primary
    }
}
