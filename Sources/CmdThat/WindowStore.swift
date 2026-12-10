import AppKit
import ApplicationServices
import CmdThatCore

struct WindowSnapshot {
    let id: CGWindowID
    let title: String
    let isMinimized: Bool
    let element: AXUIElement
}

struct AppSnapshot {
    let pid: pid_t
    let bundleID: String?
    let name: String
    let icon: NSImage
    let isHidden: Bool
    var windows: [WindowSnapshot]

    func windowForActivation(excluding marks: [CGWindowID: WindowMark]) -> WindowSnapshot? {
        windows.first { !$0.isMinimized && marks[$0.id] == nil }
    }
}

/// The windows currently on screen (current Space, all displays), front to back.
struct OnscreenWindows {
    var rank: [CGWindowID: Int] = [:]
    var bounds: [CGWindowID: CGRect] = [:]
    var frontByPid: [pid_t: CGWindowID] = [:]

    static func current() -> OnscreenWindows {
        var result = OnscreenWindows()
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return result
        }
        for (i, info) in list.enumerated() {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            result.rank[id] = i
            if let dict = info[kCGWindowBounds as String] as? NSDictionary,
               let rect = CGRect(dictionaryRepresentation: dict) {
                result.bounds[id] = rect
            }
            if result.frontByPid[pid] == nil { result.frontByPid[pid] = id }
        }
        return result
    }

    func frontBounds(pid: pid_t) -> CGRect? {
        frontByPid[pid].flatMap { bounds[$0] }
    }
}

/// Watches one app's windows through an AXObserver and asks the store to re-read them on change.
@MainActor
final class AppWatcher {
    let pid: pid_t
    private(set) var isRegistered = false
    private weak var store: WindowStore?
    private var observer: AXObserver?
    private let appElement: AXUIElement
    private var observedWindows = Set<CGWindowID>()

    private static let appNotifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXApplicationHiddenNotification, kAXApplicationShownNotification,
    ]
    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification, kAXTitleChangedNotification,
    ]

    init(pid: pid_t, store: WindowStore) {
        self.pid = pid
        self.store = store
        appElement = AXUIElementCreateApplication(pid)
        var obs: AXObserver?
        guard AXObserverCreate(pid, axObserverCallback, &obs) == .success, let obs else { return }
        observer = obs
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        // An app that is still launching refuses registration; the store retries later.
        isRegistered = Self.appNotifications.contains {
            AXObserverAddNotification(obs, appElement, $0 as CFString, refcon) == .success
        }
    }

    func observe(_ windows: [CachedWindow]) {
        guard let observer else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let current = Set(windows.map(\.record.id))
        for w in windows where !observedWindows.contains(w.record.id) {
            for n in Self.windowNotifications {
                AXObserverAddNotification(observer, w.element, n as CFString, refcon)
            }
        }
        observedWindows = current
    }

    func invalidate() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
    }

    fileprivate func changed() {
        store?.markDirty(pid)
    }
}

private func axObserverCallback(_: AXObserver, _: AXUIElement, _: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let watcher = Unmanaged<AppWatcher>.fromOpaque(refcon).takeUnretainedValue()
    // The observer's run loop source is on the main run loop.
    MainActor.assumeIsolated { watcher.changed() }
}

struct CachedWindow {
    let element: AXUIElement
    let record: WindowRecord
}

/// A cache of every regular app's windows, kept current by AX and workspace notifications,
/// so that opening a panel never waits on Accessibility calls to other apps.
@MainActor
final class WindowStore {
    private(set) var mru = MRUOrder<pid_t>()
    private var windowsByPid: [pid_t: [CachedWindow]]
    private var watchers: [pid_t: AppWatcher] = [:]
    private var dirty = Set<pid_t>()
    private var flushScheduled = false
    private var changeScheduled = false
    private var refreshTimer: Timer?
    private var stringsByPid: [pid_t: [String]] = [:]
    private var iconsByPath: [String: NSImage] = [:]
    private let axQueue = DispatchQueue(label: "cmdthat.ax", qos: .userInitiated)

    /// Called after any app's cached windows change.
    var onChange: (() -> Void)?

    init(windowsByPid: [pid_t: [CachedWindow]] = [:]) {
        self.windowsByPid = windowsByPid
    }

    nonisolated static func isCandidate(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular && !app.isTerminated && app.processIdentifier != getpid()
    }

    func start() {
        let ws = NSWorkspace.shared
        let apps = ws.runningApplications.filter(Self.isCandidate)
        mru = MRUOrder(apps.map(\.processIdentifier))
        if let front = ws.frontmostApplication { mru.touch(front.processIdentifier) }
        for app in apps { addApp(app.processIdentifier) }

        let nc = ws.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated {
                guard let self, Self.isCandidate(app) else { return }
                self.addApp(pid)
                // Launching apps often refuse AX at first and create windows late.
                for delay in [0.5, 1.5, 4.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.markDirty(pid) }
                }
            }
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated { self?.removeApp(pid) }
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = app.processIdentifier
            MainActor.assumeIsolated {
                guard let self, Self.isCandidate(app) else { return }
                self.mru.touch(pid)
                if self.watchers[pid] == nil { self.addApp(pid) } else { self.markDirty(pid) }
            }
        }
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                MainActor.assumeIsolated { self?.markDirty(pid) }
            }
        }
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAll() }
        }

        // A safety net for anything the notifications miss.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAll() }
        }
    }

    /// Re-creates observers, e.g. once Accessibility permission has been granted.
    func resetWatchers() {
        for w in watchers.values { w.invalidate() }
        watchers.removeAll()
        for app in NSWorkspace.shared.runningApplications where Self.isCandidate(app) {
            addApp(app.processIdentifier)
        }
    }

    func refreshAll() {
        for pid in watchers.keys { markDirty(pid) }
    }

    func markDirty(_ pid: pid_t) {
        dirty.insert(pid)
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.flush() }
    }

    /// Re-reads one app's windows synchronously (used for the frontmost app on cmd+`).
    func refreshNow(_ pid: pid_t) {
        apply(pid, Self.readWindows(pid: pid))
    }

    private func addApp(_ pid: pid_t, refresh: Bool = true) {
        watchers[pid]?.invalidate()
        watchers[pid] = AppWatcher(pid: pid, store: self)
        if refresh { markDirty(pid) }
    }

    private func removeApp(_ pid: pid_t) {
        watchers.removeValue(forKey: pid)?.invalidate()
        windowsByPid.removeValue(forKey: pid)
        stringsByPid.removeValue(forKey: pid)
        mru.remove(pid)
        notifyChange()
    }

    /// Coalesces a burst of per-app updates (e.g. after refreshAll) into one onChange call.
    private func notifyChange() {
        guard !changeScheduled else { return }
        changeScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.changeScheduled = false
            self?.onChange?()
        }
    }

    private func flush() {
        flushScheduled = false
        let pids = dirty
        dirty.removeAll()
        for pid in pids {
            // Registration fails while an app is launching: retry once per refresh, never in a loop.
            if let w = watchers[pid], !w.isRegistered { addApp(pid, refresh: false) }
            axQueue.async { [weak self] in
                let windows = Self.readWindows(pid: pid)
                DispatchQueue.main.async { self?.apply(pid, windows) }
            }
        }
    }

    private func apply(_ pid: pid_t, _ windows: [CachedWindow]) {
        guard watchers[pid] != nil else { return } // terminated meanwhile
        let changed = windowsByPid[pid]?.map(\.record) != windows.map(\.record)
        windowsByPid[pid] = windows
        watchers[pid]?.observe(windows)
        if changed { notifyChange() }
    }

    nonisolated static func readWindows(pid: pid_t) -> [CachedWindow] {
        let app = AXUIElementCreateApplication(pid)
        guard let elements: [AXUIElement] = app.attribute(kAXWindowsAttribute) else { return [] }
        return elements.compactMap { el in
            guard let id = el.windowID,
                  WindowFilter.isSwitchable(role: el.attribute(kAXRoleAttribute), subrole: el.attribute(kAXSubroleAttribute))
            else { return nil }
            let title: String = el.attribute(kAXTitleAttribute) ?? ""
            let minimized: Bool = el.attribute(kAXMinimizedAttribute) ?? false
            return CachedWindow(element: el, record: WindowRecord(id: id, title: title, isMinimized: minimized))
        }
    }

    // MARK: Snapshots

    func snapshot(onscreen: OnscreenWindows) -> [AppSnapshot] {
        let running = NSWorkspace.shared.runningApplications.filter(Self.isCandidate)
        let byPid = Dictionary(running.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        return mru.ordered(running.map(\.processIdentifier)).compactMap { pid in
            byPid[pid].map { appSnapshot($0, onscreen: onscreen) }
        }
    }

    func appSnapshot(_ app: NSRunningApplication, onscreen: OnscreenWindows) -> AppSnapshot {
        AppSnapshot(
            pid: app.processIdentifier,
            bundleID: app.bundleIdentifier,
            name: app.localizedName ?? "App \(app.processIdentifier)",
            icon: customIcon(app.processIdentifier) ?? app.icon ?? NSWorkspace.shared.icon(for: .application),
            isHidden: app.isHidden,
            windows: windows(for: app.processIdentifier, appIsHidden: app.isHidden, onscreen: onscreen)
        )
    }

    /// The icon of the first `iconRules` entry matching the app's arguments or environment, if any.
    private func customIcon(_ pid: pid_t) -> NSImage? {
        let rules = IconRule.parse(UserDefaults.standard.array(forKey: "iconRules"))
        guard !rules.isEmpty else { return nil }
        let strings = stringsByPid[pid] ?? Self.processStrings(pid: pid)
        stringsByPid[pid] = strings
        guard let path = IconRule.icon(for: strings, rules: rules) else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        if let image = iconsByPath[expanded] { return image }
        // A missing file falls back to the app's own icon; it is retried on the next snapshot.
        guard let image = NSImage(contentsOfFile: expanded) else { return nil }
        iconsByPath[expanded] = image
        return image
    }

    nonisolated static func processStrings(pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return IconRule.strings(fromProcArgs: Array(buffer.prefix(size)))
    }

    func windows(for pid: pid_t, appIsHidden: Bool, onscreen: OnscreenWindows) -> [WindowSnapshot] {
        let cached = windowsByPid[pid] ?? []
        let elements = Dictionary(cached.map { ($0.record.id, $0.element) }, uniquingKeysWith: { a, _ in a })
        return WindowOrdering.currentSpace(cached.map(\.record), onscreenRank: onscreen.rank, appIsHidden: appIsHidden)
            .compactMap { r in
                elements[r.id].map { WindowSnapshot(id: r.id, title: r.title, isMinimized: r.isMinimized, element: $0) }
            }
    }

    /// Every cached window of `pid`, on any Space, minimized ones included, in Accessibility's order.
    func allWindows(for pid: pid_t) -> [WindowSnapshot] {
        (windowsByPid[pid] ?? []).map {
            WindowSnapshot(id: $0.record.id, title: $0.record.title, isMinimized: $0.record.isMinimized, element: $0.element)
        }
    }

    // MARK: Debug dump (milestone 2): `CmdThat --dump`

    nonisolated static func dump() -> String {
        var out = "Accessibility trusted: \(AXIsProcessTrusted())\n"
        out += "Screen Recording granted: \(CGPreflightScreenCaptureAccess())\n"
        let onscreen = OnscreenWindows.current()
        var apps = NSWorkspace.shared.runningApplications.filter(isCandidate)
        if let front = NSWorkspace.shared.frontmostApplication, let i = apps.firstIndex(of: front) {
            apps.insert(apps.remove(at: i), at: 0)
        }
        for app in apps {
            let records = readWindows(pid: app.processIdentifier).map(\.record)
            let ordered = WindowOrdering.currentSpace(records, onscreenRank: onscreen.rank, appIsHidden: app.isHidden)
            let hidden = app.isHidden ? " [hidden]" : ""
            out += "\n\(app.localizedName ?? "?") (pid \(app.processIdentifier))\(hidden): \(ordered.count) on this Space, \(records.count) via AX\n"
            for w in ordered {
                let flag = w.isMinimized ? " [minimized]" : (onscreen.rank[w.id] != nil ? "" : " [hidden]")
                out += "  #\(w.id) \(w.title.isEmpty ? "(untitled)" : w.title)\(flag)\n"
            }
        }
        return out
    }
}
