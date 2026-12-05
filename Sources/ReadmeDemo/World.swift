import CmdThatCore
import CoreGraphics

/// The pretend screen the demo runs on, in points: one 16:10 display.
enum Screen {
    static let size = CGSize(width: 1024, height: 640)
    static let frame = CGRect(origin: .zero, size: size)
    static let menuBarHeight: CGFloat = 24
    static let dockHeight: CGFloat = 64
    /// What tiling may use: no menu bar, no Dock (NSScreen.visibleFrame).
    static let visibleFrame = CGRect(
        x: 0, y: menuBarHeight, width: size.width, height: size.height - menuBarHeight - dockHeight
    )
}

enum AppKind: String {
    case browser, editor, terminal, notes, mail, music
}

struct DemoApp {
    let pid: Int32
    let name: String
    let kind: AppKind
}

struct DemoWindow {
    let id: UInt32
    let pid: Int32
    let title: String
    var frame: CGRect
    var isMinimized = false
}

/// The pretend desktop: apps, their windows front to back, and the order apps were last used in.
/// The switcher and overview read it the way CmdThat reads Accessibility, through the same
/// ordering code (`MRUOrder`, `WindowOrdering.currentSpace`).
struct World {
    let apps: [DemoApp]
    /// Every open window, frontmost first; minimized ones keep their place but are not drawn.
    private(set) var windows: [DemoWindow]
    private(set) var mru: MRUOrder<Int32>

    init(apps: [DemoApp], windows: [DemoWindow]) {
        self.apps = apps
        self.windows = windows
        var mru = MRUOrder<Int32>()
        // The frontmost window's app is the most recent, and so on down the stack.
        for w in windows.reversed() where !w.isMinimized { mru.touch(w.pid) }
        self.mru = mru
    }

    func app(_ pid: Int32) -> DemoApp { apps.first { $0.pid == pid }! }

    func window(_ id: UInt32) -> DemoWindow { windows.first { $0.id == id }! }

    var frontApp: DemoApp { app(mru.items.first!) }

    /// The frontmost window that is on screen.
    var frontWindow: DemoWindow? { windows.first { !$0.isMinimized } }

    /// Apps in most-recently-used order, as the switcher lists them.
    var appsInMRUOrder: [DemoApp] { mru.ordered(apps.map(\.pid)).map(app) }

    /// One app's windows as CmdThat lists them: on-screen ones front to back, then minimized.
    func windows(of pid: Int32) -> [DemoWindow] {
        var rank: [UInt32: Int] = [:]
        for (i, w) in windows.filter({ !$0.isMinimized }).enumerated() { rank[w.id] = i }
        let records = windows.filter { $0.pid == pid }.map {
            WindowRecord(id: $0.id, title: $0.title, isMinimized: $0.isMinimized)
        }
        return WindowOrdering.currentSpace(records, onscreenRank: rank, appIsHidden: false).map { window($0.id) }
    }

    // MARK: Actions, as WindowActions performs them

    /// Raises the window (un-minimizing it) and makes its app the frontmost.
    mutating func focus(_ id: UInt32) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        var w = windows.remove(at: i)
        w.isMinimized = false
        windows.insert(w, at: 0)
        mru.touch(w.pid)
    }

    mutating func minimize(_ id: UInt32) {
        guard let i = windows.firstIndex(where: { $0.id == id }) else { return }
        windows[i].isMinimized = true
    }

    mutating func close(_ id: UInt32) {
        windows.removeAll { $0.id == id }
    }

    /// Lays `ids` out with `layout` on the visible part of the screen, then raises them, `focus` last.
    mutating func tile(_ ids: [UInt32], layout: TileLayout, focus: UInt32?) {
        let frames = layout.frames(count: ids.count, in: Screen.visibleFrame, gap: 0)
        for (id, frame) in zip(ids, frames) {
            if let i = windows.firstIndex(where: { $0.id == id }) { windows[i].frame = frame }
        }
        for id in ids.reversed() where id != focus { self.focus(id) }
        if let focus { self.focus(focus) }
    }
}

extension World {
    /// The desktop the demo starts on: six apps, an editor in front.
    static let start: World = {
        let apps = [
            DemoApp(pid: 101, name: "Editor", kind: .editor),
            DemoApp(pid: 102, name: "Browser", kind: .browser),
            DemoApp(pid: 103, name: "Terminal", kind: .terminal),
            DemoApp(pid: 104, name: "Notes", kind: .notes),
            DemoApp(pid: 105, name: "Mail", kind: .mail),
            DemoApp(pid: 106, name: "Music", kind: .music),
        ]
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
        let windows = [
            DemoWindow(id: 11, pid: 101, title: "SessionController.swift — CmdThat", frame: r(150, 64, 600, 420)),
            DemoWindow(id: 21, pid: 102, title: "Swift Forums — Structured concurrency", frame: r(400, 92, 560, 400)),
            DemoWindow(id: 31, pid: 103, title: "~/dev/cmdthat — swift test", frame: r(40, 300, 460, 250)),
            DemoWindow(id: 12, pid: 101, title: "README.md — CmdThat", frame: r(250, 120, 520, 360)),
            DemoWindow(id: 22, pid: 102, title: "Issue #42 · Window pins", frame: r(470, 60, 500, 360)),
            DemoWindow(id: 41, pid: 104, title: "Release checklist", frame: r(700, 250, 300, 300)),
            DemoWindow(id: 23, pid: 102, title: "Hacker News", frame: r(90, 80, 520, 380)),
            DemoWindow(id: 32, pid: 103, title: "~ — htop", frame: r(560, 330, 420, 220)),
            DemoWindow(id: 24, pid: 102, title: "WWDC session — What's new in AppKit", frame: r(330, 150, 580, 390)),
            DemoWindow(id: 51, pid: 105, title: "Inbox — 3 unread", frame: r(30, 40, 560, 380)),
            DemoWindow(id: 61, pid: 106, title: "Focus playlist", frame: r(620, 40, 380, 300)),
            DemoWindow(id: 42, pid: 104, title: "Groceries", frame: r(60, 360, 280, 200)),
            DemoWindow(id: 33, pid: 103, title: "~/dev/docs — zsh", frame: r(520, 120, 440, 260)),
            DemoWindow(id: 25, pid: 102, title: "Sourdough, a recipe", frame: r(200, 100, 520, 380), isMinimized: true),
        ]
        return World(apps: apps, windows: windows)
    }()
}
