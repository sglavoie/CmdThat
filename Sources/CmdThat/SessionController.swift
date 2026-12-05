import AppKit
import CmdThatCore
import os

private let log = Logger(subsystem: "com.sglavoie.cmdthat", category: "session")

/// Runs alt+tab and alt+` sessions: turns tap events into state-machine steps, panels and actions.
@MainActor
final class SessionController {
    private struct SwitcherSession {
        var token: SessionWord
        var machine: SwitcherMachine
        var apps: [AppSnapshot]
        var screen: NSScreen
        var shown = false
        var marks = SwitcherMarks()

        /// The highlighted window, once the list is entered.
        var selectedWindow: WindowSnapshot? {
            guard case .window(let i, let w) = machine.selection else { return nil }
            return apps[i].windows[w]
        }
    }

    private struct OverviewSession {
        var token: SessionWord
        var machine: OverviewMachine
        var app: AppSnapshot
        var screen: NSScreen
        var cardWidth: CGFloat
    }

    private enum Session {
        case idle
        case switcher(SwitcherSession)
        case overview(OverviewSession)
    }

    private let store: WindowStore
    private let thumbnails: ThumbnailService
    private let tapState: TapState
    private let switcherPanel = HUDPanel(rootView: SwitcherView(state: SwitcherViewState()))
    private let overviewPanel = HUDPanel(rootView: OverviewView(state: OverviewViewState()))
    private var session: Session = .idle
    private var showWork: DispatchWorkItem?

    init(store: WindowStore, thumbnails: ThumbnailService, tapState: TapState) {
        self.store = store
        self.thumbnails = thumbnails
        self.tapState = tapState
        store.onChange = { [weak self] in self?.storeChanged() }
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
        case .altReleased(let token):
            guard token == currentToken else { return }
            commit()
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
        session = .switcher(SwitcherSession(token: token, machine: machine, apps: apps, screen: screen))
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
        state.selectedApp = app.pid
        state.quitApps = s.marks.quitApps
        state.marks = s.marks.windows
        // The selected app's windows are always listed; one is highlighted once the list is entered.
        if !app.windows.isEmpty {
            var selectedWindow: Int?
            if case .window(_, let w) = s.machine.selection { selectedWindow = w }
            let layout = switcherListLayout(rowCount: app.windows.count, tileWidth: tile, screen: s.screen)
            state.listFontSize = layout.fontSize
            state.listWidth = layout.width
            let range = GridNavigation.visibleRange(count: app.windows.count, selected: selectedWindow ?? 0, maxVisible: layout.maxVisibleRows)
            state.windows = app.windows[range].map { .init(id: $0.id, title: $0.title, isMinimized: $0.isMinimized) }
            state.selectedWindow = selectedWindow.map { app.windows[$0].id }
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
    private func switcherListLayout(rowCount: Int, tileWidth: CGFloat, screen: NSScreen) -> SwitcherListLayout {
        let listTop = switcherRowTop(tileWidth: tileWidth, screen: screen) + switcherTileHeight(tileWidth) + SwitcherView.rowToListSpacing
        let bottomMargin: CGFloat = 32 + SwitcherView.rowToListSpacing + (11 * Self.lineHeight).rounded(.up) // + the key hint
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

        // The panel fills the screen; the cards may use most of it.
        let frame = screen.frame
        let count = app.windows.count
        let spacing: CGFloat = 10, chrome: CGFloat = 12 // card padding on both sides
        let maxColumns = max(1, Int((frame.width * 0.9) / 220))
        let columns = GridNavigation.columns(forCount: count, maxColumns: maxColumns)
        let rows = max(1, (count + columns - 1) / columns)
        let byWidth = (frame.width * 0.9 - 32) / CGFloat(columns) - spacing - chrome
        let byHeight = ((frame.height * 0.85 - 90) / CGFloat(rows) - spacing - 30 - chrome) / 0.625
        let cardWidth = max(120, min(560, byWidth, byHeight)).rounded(.down)

        log.notice("overview open: \(count) windows, \(columns) columns")
        log.notice("overview screen: \(screen.localizedName, privacy: .public) \(NSStringFromRect(screen.frame), privacy: .public)")
        let s = OverviewSession(
            token: token, machine: OverviewMachine(isMinimized: app.windows.map(\.isMinimized), columns: columns),
            app: app, screen: screen, cardWidth: cardWidth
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
        state.selected = s.machine.selected
        state.cardWidth = s.cardWidth
        state.quitApp = s.machine.quitApp
        state.cards = s.app.windows.enumerated().map { i, w in
            .init(id: w.id, title: w.title, isMinimized: w.isMinimized, thumbnail: thumbnails.cached(w.id), mark: s.machine.marks[i])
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
            if key.isLetter {
                let app = s.apps[s.machine.appIndex]
                let target = s.selectedWindow.map { SwitcherMarks.Target(id: $0.id, isMinimized: $0.isMinimized) }
                if s.marks.handle(key, pid: app.pid, window: target) { response = .changed }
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
            let response = s.machine.handle(key)
            if response == .cancel { log.notice("overview cancelled"); return end() }
            session = .overview(s)
            if response == .changed { renderOverview(s) }
        }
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
            applyMarks(s)
            let app = s.apps[s.machine.appIndex]
            guard s.marks.shouldSwitch(pid: app.pid, window: s.selectedWindow?.id) else { return }
            if let window = s.selectedWindow {
                WindowActions.focus(window, pid: app.pid)
            } else {
                WindowActions.activate(app)
            }
        case .overview(let s):
            let plan = s.machine.plan()
            let windows = s.app.windows
            if plan.quitApp {
                log.info("quitting \(s.app.name, privacy: .public)")
                WindowActions.quit(pid: s.app.pid)
                return
            }
            plan.minimize.forEach { WindowActions.minimize(windows[$0]) }
            plan.close.forEach { WindowActions.close(windows[$0]) }
            if let r = plan.raise { WindowActions.focus(windows[r], pid: s.app.pid) }
        }
    }

    /// Quits, minimizes and closes what was marked in the switcher. Windows of a quitting app are left to the quit.
    private func applyMarks(_ s: SwitcherSession) {
        guard !s.marks.isEmpty else { return }
        log.notice("switcher marks: \(s.marks.windows.count) windows, \(s.marks.quitApps.count) quits")
        for app in s.apps {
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

    private func storeChanged() {
        guard case .switcher(var s) = session else { return }
        let onscreen = OnscreenWindows.current()
        for i in s.apps.indices {
            s.apps[i].windows = store.windows(for: s.apps[i].pid, appIsHidden: s.apps[i].isHidden, onscreen: onscreen)
        }
        s.machine.updateWindowCounts(s.apps.map(\.windows.count))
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
