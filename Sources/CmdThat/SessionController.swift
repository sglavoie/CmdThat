import AppKit
import CmdThatCore
import os

private let log = Logger(subsystem: "com.sglavoie.cmdthat", category: "session")

/// Runs alt+tab and cmd+` sessions: turns tap events into state-machine steps, panels and actions.
@MainActor
final class SessionController {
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
            guard machine.hasSelection, case .window(let i, let w) = machine.selection else { return nil }
            return apps[i].windows[w]
        }

        mutating func refreshWindows(using windowsForApp: (AppSnapshot) -> [WindowSnapshot]) {
            var selectedWindowIndex: Int?
            for i in apps.indices {
                let windows = windowsForApp(apps[i])
                if case .window(let app, let row) = machine.selection, app == i {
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

    private struct OverviewSession {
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

    private enum Session {
        case idle
        case switcher(SwitcherSession)
        case overview(OverviewSession)
    }

    private let store: WindowStore
    private let pins: PinService
    private let thumbnails: ThumbnailService
    private let tapState: TapState
    private let switcherPanel = HUDPanel(rootView: SwitcherView(state: SwitcherViewState()))
    private let overviewPanel = HUDPanel(rootView: OverviewView(state: OverviewViewState()))
    private var session: Session = .idle
    private var showWork: DispatchWorkItem?
    /// When set, ending a session acts on this app's windows only: the self-test's synthetic keys
    /// must never minimize, close, quit, tile or focus anything of the user's.
    var onlyActOn: pid_t?

    private func mayAct(on pid: pid_t) -> Bool { onlyActOn.map { $0 == pid } ?? true }

    init(store: WindowStore, pins: PinService, thumbnails: ThumbnailService, tapState: TapState) {
        self.store = store
        self.pins = pins
        self.thumbnails = thumbnails
        self.tapState = tapState
        store.onChange = { [weak self] in self?.storeChanged() }
        switcherPanel.onPointer = { [weak self] in self?.pointer($0) }
        overviewPanel.onPointer = { [weak self] in self?.pointer($0) }
        switcherPanel.onScroll = { [weak self] in self?.scroll($0) }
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
        let apps = store.snapshot(onscreen: onscreen)
        log.notice("switcher open: \(apps.count) apps, \(apps.map(\.windows.count).reduce(0, +)) windows")
        guard let machine = SwitcherMachine(windowCounts: apps.map(\.windows.count), reverse: reverse) else {
            tapState.end(token)
            return
        }
        let screen = targetScreen(onscreen)
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        log.notice("switcher screen: \(screen.localizedName, privacy: .public) \(NSStringFromRect(screen.frame), privacy: .public) front=\(front, privacy: .public)")
        pins.reconcile(apps)
        session = .switcher(SwitcherSession(token: token, machine: machine, apps: apps, screen: screen, pins: pins.board))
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
        // The panel fills the screen; the tiles may use most of its width.
        let width = s.screen.frame.width * 0.92 - 28
        let minTile: CGFloat = 56
        let visible = GridNavigation.visibleRange(count: s.apps.count, selected: s.machine.appIndex, maxVisible: max(1, Int(width / minTile)))
        let tile = max(minTile, min(150, width / CGFloat(visible.count) - 4)).rounded(.down)

        var state = SwitcherViewState()
        state.tileWidth = tile
        state.apps = s.apps[visible].map {
            .init(id: $0.pid, name: $0.name, icon: $0.icon, windowCount: $0.windows.count, isHidden: $0.isHidden)
        }
        let app = s.apps[s.machine.appIndex]
        state.selectedApp = s.machine.hasSelection ? app.pid : nil
        state.listedApp = app.pid
        state.quitApps = s.marks.quitApps
        state.marks = s.marks.windows
        for a in s.apps[visible] {
            if let n = a.windows.compactMap({ s.pins.slot(of: $0.id, pid: a.pid) }).min() { state.appPins[a.pid] = n }
        }
        for w in app.windows {
            if let n = s.pins.slot(of: w.id, pid: app.pid) { state.pins[w.id] = n }
        }
        let tiled = s.tiledWindows
        for (n, t) in tiled.enumerated() {
            state.tiles[t.window.id] = n + 1
            if state.appTiles[t.app.pid] == nil { state.appTiles[t.app.pid] = n + 1 }
        }
        if let layout = s.marks.tiles.layout(forCount: tiled.count) {
            state.tilePreview = tilePreview(layout, icons: tiled.map(\.app.icon), screen: s.screen)
        }
        // The selected app's windows are always listed; one is highlighted once the list is entered.
        if !app.windows.isEmpty {
            // The list keeps its place while nothing is selected, so the rows stay under the pointer.
            var selectedWindow: Int?
            if case .window(_, let w) = s.machine.selection { selectedWindow = w }
            let layout = switcherListLayout(rowCount: app.windows.count, tileWidth: tile, screen: s.screen, roomForTiles: state.tilePreview != nil)
            state.listFontSize = layout.fontSize
            state.listWidth = layout.width
            let range = GridNavigation.visibleRange(count: app.windows.count, selected: selectedWindow ?? 0, maxVisible: layout.maxVisibleRows)
            state.windows = app.windows[range].map { .init(id: $0.id, title: $0.title, isMinimized: $0.isMinimized) }
            state.selectedWindow = s.selectedWindow?.id
            state.hiddenAbove = range.lowerBound
            state.hiddenBelow = app.windows.count - range.upperBound
            state.expandedAppName = app.name
        }
        state.rowTop = switcherRowTop(tileWidth: tile, screen: s.screen)
        switcherPanel.present(SwitcherView(state: state), on: s.screen)
    }

    /// The tile row's estimated height: icon, name line and padding, as `SwitcherView.tile` draws them.
    private func switcherTileHeight(_ tileWidth: CGFloat) -> CGFloat {
        tileWidth * 0.62 + 4 + (11 * Self.lineHeight).rounded(.up) + 12
    }

    /// Where the tile row starts: centered in the top quarter of the screen.
    private func switcherRowTop(tileWidth: CGFloat, screen: NSScreen) -> CGFloat {
        max(14, (screen.frame.height / 8 - switcherTileHeight(tileWidth) / 2).rounded(.down))
    }

    /// The list's font, width and row count for the room between the tile row and the screen's bottom.
    private func switcherListLayout(rowCount: Int, tileWidth: CGFloat, screen: NSScreen, roomForTiles: Bool) -> SwitcherListLayout {
        let listTop = switcherRowTop(tileWidth: tileWidth, screen: screen) + switcherTileHeight(tileWidth) + SwitcherView.rowToListSpacing
        var bottomMargin: CGFloat = 32 + SwitcherView.rowToListSpacing + (11 * Self.lineHeight).rounded(.up) // + the key hint
        if roomForTiles { bottomMargin += Self.tilePreviewHeight + SwitcherView.rowToListSpacing }
        return SwitcherListLayout(
            rowCount: rowCount,
            availableHeight: screen.frame.height - listTop - bottomMargin,
            maxWidth: (screen.frame.width * 0.8).rounded(.down),
            lineHeight: Self.lineHeight
        )
    }

    /// The system font's line height per point of size.
    private static let lineHeight: CGFloat = {
        let f = NSFont.systemFont(ofSize: 100)
        return (f.ascender - f.descender + f.leading) / 100
    }()

    // MARK: Overview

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

    /// The overview's card width: as large as lets every card fit on the screen, with room for
    /// the tile preview below the grid when asked.
    private func overviewCardWidth(count: Int, columns: Int, screen: NSScreen, roomForTiles: Bool) -> CGFloat {
        // The panel fills the screen; the cards may use most of it.
        let frame = screen.frame
        let spacing: CGFloat = 10, chrome: CGFloat = 12 // card padding on both sides
        let rows = max(1, (count + columns - 1) / columns)
        let reserved: CGFloat = roomForTiles ? Self.tilePreviewHeight + 12 : 0
        let byWidth = (frame.width * 0.9 - 32) / CGFloat(columns) - spacing - chrome
        let byHeight = ((frame.height * 0.85 - 90 - reserved) / CGFloat(rows) - spacing - 30 - chrome) / 0.625
        return max(120, min(560, byWidth, byHeight)).rounded(.down)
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
            if targeted, case .digit(let n) = key, let window = s.selectedWindow ?? s.appFrontWindow {
                // On the app row, a digit pins the app's front window, as T tags it.
                if s.pins.toggle(n, window: Self.pinned(window, of: s.apps[s.machine.appIndex])) { response = .changed }
            }
            if targeted, key.isLetter {
                let app = s.apps[s.machine.appIndex]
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
    private func pointer(_ hit: PointerHit<HoverTarget>) {
        switch session {
        case .idle:
            return
        case .switcher(var s):
            guard s.shown else { return }
            let target: SwitcherSelection?
            switch hit {
            case .gap:
                return
            case .backdrop:
                target = nil
            case .item(.app(let pid)):
                guard let i = s.apps.firstIndex(where: { $0.pid == pid }) else { return }
                target = .app(i)
            case .item(.window(let id)):
                let i = s.machine.appIndex
                guard let w = s.apps[i].windows.firstIndex(where: { $0.id == id }) else { return }
                target = .window(app: i, window: w)
            }
            guard s.machine.point(at: target) == .changed else { return }
            log.debug("switcher pointer -> \(String(describing: s.machine.selection), privacy: .public) selected=\(s.machine.hasSelection)")
            session = .switcher(s)
            renderSwitcher(s)
        case .overview(var s):
            let index: Int?
            switch hit {
            case .gap, .item(.app):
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
            pins.replace(with: s.pins)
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
            let app = s.apps[s.machine.appIndex]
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

    // MARK: Tiling

    /// Points between tiled windows and around them: none, so they use every point of the screen.
    static let tileGap: CGFloat = 0
    private static let tilePreviewHeight: CGFloat = TilePreview.height + 20 // + its padding

    /// Lays `windows` out on `screen` (its visible part: no menu bar or Dock), in order, then
    /// raises them all, ending with `focus`.
    private func tile(_ windows: [(WindowSnapshot, pid_t)], layout: TileLayout, on screen: NSScreen, focus: CGWindowID?) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let area = ScreenGeometry.cgRect(fromAppKit: screen.visibleFrame, primaryHeight: primaryHeight)
        let frames = layout.frames(count: windows.count, in: area, gap: Self.tileGap)
        log.notice("tiling \(windows.count) windows as \(layout.rawValue, privacy: .public) on \(screen.localizedName, privacy: .public)")
        for ((window, pid), frame) in zip(windows, frames) {
            let placed = WindowActions.place(window, pid: pid, in: frame)
            log.info("tile \(window.id) -> \(NSStringFromRect(frame), privacy: .public) placed=\(placed)")
        }
        // Each focus raises one window above the rest; the focused one goes last, on top.
        for (window, pid) in windows.reversed() where window.id != focus {
            WindowActions.focus(window, pid: pid)
        }
        if let (window, pid) = windows.first(where: { $0.0.id == focus }) {
            WindowActions.focus(window, pid: pid)
        }
    }

    /// The miniature of `screen` showing `layout` with one cell per icon.
    private func tilePreview(_ layout: TileLayout, icons: [NSImage], screen: NSScreen) -> TilePreview {
        let area = screen.visibleFrame
        let h = TilePreview.height
        let w = (h * area.width / max(1, area.height)).rounded()
        let frames = layout.frames(count: icons.count, in: CGRect(x: 0, y: 0, width: w, height: h), gap: 2) // a hairline, only so the cells read apart
        return TilePreview(
            name: layout.name,
            cells: zip(frames, icons).enumerated().map { .init(id: $0.offset + 1, frame: $0.element.0, icon: $0.element.1) },
            size: CGSize(width: w, height: h),
            canCycle: TileLayout.options(for: icons.count).count > 1
        )
    }

    /// Closes any open session and hands the keyboard back.
    private func end() {
        showWork?.cancel()
        showWork = nil
        if let token = currentToken { tapState.end(token) }
        session = .idle
        switcherPanel.orderOut(nil)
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

    /// Closes the preview session without committing it.
    func previewClose() { end() }

    // MARK: Helpers

    private static func pinned(_ window: WindowSnapshot, of app: AppSnapshot) -> PinnedWindow {
        PinnedWindow(windowID: window.id, pid: app.pid, bundleID: app.bundleID, appName: app.name, title: window.title)
    }

    private func storeChanged() {
        guard case .switcher(var s) = session else { return }
        let onscreen = OnscreenWindows.current()
        s.refreshWindows { store.windows(for: $0.pid, appIsHidden: $0.isHidden, onscreen: onscreen) }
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
