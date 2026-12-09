import CmdThatCore
import CoreGraphics

/// An ⌥⇥ session over the pretend desktop, stepped and committed the way `SessionController`
/// does it: the same machines, marks and pins, and the same rules on release.
struct SwitcherState {
    let apps: [DemoApp]
    private let snapshot: [Int32: [DemoWindow]]
    private(set) var machine: SwitcherMachine
    private(set) var marks = SwitcherMarks()
    private(set) var pins: PinBoard

    init(world: World, pins: PinBoard, reverse: Bool = false) {
        let apps = world.appsInMRUOrder
        let snapshot = Dictionary(uniqueKeysWithValues: apps.map { ($0.pid, world.windows(of: $0.pid)) })
        self.apps = apps
        self.snapshot = snapshot
        machine = SwitcherMachine(windowCounts: apps.map { snapshot[$0.pid]!.count }, reverse: reverse)!
        self.pins = pins
    }

    func windows(of pid: Int32) -> [DemoWindow] { snapshot[pid] ?? [] }

    var selectedWindow: DemoWindow? {
        guard case .window(let i, let w, _) = machine.selection else { return nil }
        return windows(of: apps[i].pid)[w]
    }

    /// What T and digits act on from the app row: the app's front window.
    var appFrontWindow: DemoWindow? {
        let windows = windows(of: apps[machine.appIndex].pid)
        return windows.first { !$0.isMinimized } ?? windows.first
    }

    var tiledWindows: [(window: DemoWindow, app: DemoApp)] {
        var byID: [UInt32: (DemoWindow, DemoApp)] = [:]
        for app in apps where !marks.quitApps.contains(app.pid) {
            for w in windows(of: app.pid) { byID[w.id] = (w, app) }
        }
        return marks.tiles.order.compactMap { byID[$0] }
    }

    mutating func press(_ key: SessionKey) {
        _ = machine.handle(key)
        let app = apps[machine.appIndex]
        if case .digit(let n) = key, let w = selectedWindow ?? appFrontWindow {
            pins.toggle(n, window: PinnedWindow(windowID: w.id, pid: app.pid, bundleID: nil, appName: app.name, title: w.title))
        }
        if key.isLetter {
            let target = selectedWindow.map { SwitcherMarks.Target(id: $0.id, isMinimized: $0.isMinimized) }
            let front = appFrontWindow.map { SwitcherMarks.Target(id: $0.id, isMinimized: $0.isMinimized) }
            _ = marks.handle(key, pid: app.pid, window: target, appWindow: front)
        }
    }

    /// Releasing ⌥: marks first, then tiles, else the switch.
    func commit(_ world: inout World, pins board: inout PinBoard) {
        board = pins
        for app in apps where !marks.quitApps.contains(app.pid) {
            for w in windows(of: app.pid) {
                switch marks.windows[w.id] {
                case .minimize: world.minimize(w.id)
                case .close: world.close(w.id)
                case nil: break
                }
            }
        }
        let tiled = tiledWindows
        if let layout = marks.tiles.layout(forCount: tiled.count) {
            let focus = marks.tiles.focusTarget(selected: (selectedWindow ?? appFrontWindow)?.id)
            world.tile(tiled.map(\.window.id), layout: layout, focus: focus)
            return
        }
        let app = apps[machine.appIndex]
        guard marks.shouldSwitch(pid: app.pid, window: selectedWindow?.id) else { return }
        if let w = selectedWindow ?? world.windows(of: app.pid).first(where: { !$0.isMinimized }) {
            world.focus(w.id)
        }
    }
}

/// An ⌘` session over the front app's windows.
struct OverviewState {
    let app: DemoApp
    let windows: [DemoWindow]
    private(set) var machine: OverviewMachine
    private(set) var pins: PinBoard

    init(world: World, pins: PinBoard) {
        app = world.frontApp
        windows = world.windows(of: app.pid)
        let columns = GridNavigation.columns(forCount: windows.count, maxColumns: max(1, Int((Screen.size.width * 0.9) / 220)))
        machine = OverviewMachine(isMinimized: windows.map(\.isMinimized), columns: columns)
        self.pins = pins
    }

    mutating func press(_ key: SessionKey) {
        _ = machine.handle(key)
        if case .digit(let n) = key, windows.indices.contains(machine.selected) {
            let w = windows[machine.selected]
            pins.toggle(n, window: PinnedWindow(windowID: w.id, pid: app.pid, bundleID: nil, appName: app.name, title: w.title))
        }
    }

    func commit(_ world: inout World, pins board: inout PinBoard) {
        board = pins
        let plan = machine.plan()
        plan.minimize.forEach { world.minimize(windows[$0].id) }
        plan.close.forEach { world.close(windows[$0].id) }
        if let layout = plan.layout, !plan.tile.isEmpty {
            world.tile(plan.tile.map { windows[$0].id }, layout: layout, focus: plan.raise.map { windows[$0].id })
            return
        }
        if let r = plan.raise { world.focus(windows[r].id) }
    }
}

/// One still of the animation: what the screen shows, the keys just pressed, and a caption.
struct Frame {
    var desk: String
    var panel: String?
    var keys: [String]
    /// The modifier the band shows: ⌥, or ⌘ around an overview.
    var modifier: String
    var held: Bool
    var caption: String
    var milliseconds: Int
}

/// The scripted session the README animation shows.
struct Story {
    private(set) var frames: [Frame] = []
    private var world = World.start
    private var pins = PinBoard()
    /// The window each ⌥n jumped from, for jumping back with the same ⌥n.
    private var jumpedFrom: [Int: UInt32] = [:]

    private mutating func add(_ panel: String?, _ keys: [String], held: Bool, modifier: String = "⌥", _ caption: String, _ ms: Int) {
        frames.append(Frame(desk: Desktop.draw(world), panel: panel, keys: keys, modifier: modifier, held: held, caption: caption, milliseconds: ms))
    }

    mutating func desktop(keys: [String] = [], modifier: String = "⌥", _ caption: String, ms: Int) {
        add(nil, keys, held: false, modifier: modifier, caption, ms)
    }

    mutating func switcher(_ steps: [(SessionKey?, String, String, Int)], release caption: String, ms: Int) {
        var s = SwitcherState(world: world, pins: pins)
        for (key, label, text, time) in steps {
            if let key { s.press(key) }
            add(Panels.switcher(s), [label], held: true, text, time)
        }
        s.commit(&world, pins: &pins)
        desktop(keys: ["release ⌥"], caption, ms: ms)
    }

    mutating func overview(_ steps: [(SessionKey?, String, String, Int)], release caption: String, ms: Int) {
        var s = OverviewState(world: world, pins: pins)
        for (key, label, text, time) in steps {
            if let key { s.press(key) }
            add(Panels.overview(s), [label], held: true, modifier: "⌘", text, time)
        }
        s.commit(&world, pins: &pins)
        desktop(keys: ["release ⌘"], modifier: "⌘", caption, ms: ms)
    }

    /// ⌥n with no panel open: to the pinned window, or back where it came from (`PinService.jump`).
    mutating func jump(_ slot: Int, _ caption: String, ms: Int) {
        guard let pin = pins[slot] else { return }
        if world.frontWindow?.id == pin.windowID, let back = jumpedFrom[slot] {
            world.focus(back)
            jumpedFrom[slot] = nil
        } else {
            jumpedFrom[slot] = world.frontWindow?.id
            world.focus(pin.windowID)
        }
        add(nil, ["⌥\(slot)"], held: false, caption, ms)
    }

    static func readme() -> Story {
        var story = Story()
        story.desktop("Six apps, fourteen windows. CmdThat waits in the menu bar.", ms: 2600)
        story.switcher([
            (nil, "⌥⇥", "Hold ⌥, press ⇥: apps in recent order, the selected one's windows below", 2800),
            (.tab(reverse: false), "⇥", "⇥ moves to the next app", 1400),
            (.digit(1), "1", "1 pins Terminal's front window to slot 1", 2000),
            (.tab(reverse: true), "⇧⇥", "⇧⇥ goes back", 1100),
            (.down, "↓", "↓ (or J) enters the window list", 1300),
            (.down, "↓", "↓ (or J) enters the window list", 700),
            (.letter("w"), "W", "W marks a window to close…", 1500),
            (.down, "↓", "W marks a window to close…", 700),
            (.letter("m"), "M", "…M one to minimize. Nothing happens until ⌥ is released", 2200),
            (.up, "↑", "↑ back up to the window to raise", 700),
            (.up, "↑", "↑ back up to the window to raise", 1200),
        ], release: "Release ⌥: one window closed, one minimized, the chosen one in front", ms: 2600)
        story.overview([
            (nil, "⌘`", "Hold ⌘, press `: the current app's windows, as live thumbnails", 2600),
            (.right, "→", "→ (or L) picks another window", 1500),
        ], release: "Release ⌘ to raise it", ms: 1800)
        story.jump(1, "⌥1, from anywhere: straight to the window pinned to 1", ms: 2400)
        story.jump(1, "⌥1 again: back where you were", ms: 2000)
        story.switcher([
            (nil, "⌥⇥", "Tile marks: tag windows of any app with T", 1800),
            (.tab(reverse: false), "⇥", "Tile marks: tag windows of any app with T", 900),
            (.letter("t"), "T", "T tags Editor's front window as tile 1", 1700),
            (.tab(reverse: true), "⇧⇥", "T tags Editor's front window as tile 1", 800),
            (.letter("t"), "T", "Terminal becomes tile 2", 1200),
            (.tab(reverse: true), "⇧⇥", "Terminal becomes tile 2", 800),
            (.letter("t"), "T", "Browser is tile 3: the miniature shows where each goes", 2000),
            (.letter("T"), "⇧T", "⇧T cycles the layouts", 1300),
            (.letter("T"), "⇧T", "⇧T cycles the layouts", 1100),
            (.letter("T"), "⇧T", "⇧T cycles the layouts", 1300),
        ], release: "Release ⌥: the tagged windows share the screen", ms: 4000)
        return story
    }
}
