import AppKit
import Carbon
import CmdThatCore
import ServiceManagement
import SwiftUI
import os

private let appLog = Logger(subsystem: "com.sglavoie.cmdthat", category: "app")

// MARK: First-run permissions window

@MainActor
@Observable
final class PermissionsModel {
    var accessibility = Permissions.accessibility
    var screenRecording = Permissions.screenRecording
    /// Screen Recording granted while running: ScreenCaptureKit needs a relaunch to see it.
    var screenRecordingNeedsRelaunch = false

    func refresh() {
        accessibility = Permissions.accessibility
        let sr = Permissions.screenRecording
        if sr, !screenRecording { screenRecordingNeedsRelaunch = true }
        screenRecording = sr
    }
}

struct PermissionsView: View {
    let model: PermissionsModel
    let relaunch: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("CmdThat needs two permissions").font(.title2.weight(.semibold))
            row(
                title: "Accessibility",
                detail: "Required. Lets CmdThat see alt+tab and cmd+`, list windows, and raise, minimize or close them.",
                granted: model.accessibility
            ) {
                Permissions.requestAccessibility()
                Permissions.openSettings("Privacy_Accessibility")
            }
            row(
                title: "Screen Recording",
                detail: "Optional. Used only for window thumbnails in the cmd+` overview. Without it you see app icons.",
                granted: model.screenRecording
            ) {
                Permissions.requestScreenRecording()
                Permissions.openSettings("Privacy_ScreenCapture")
            }
            if model.screenRecordingNeedsRelaunch {
                HStack {
                    Text("Relaunch CmdThat to start using Screen Recording.").font(.callout)
                    Spacer()
                    Button("Relaunch", action: relaunch)
                }
            }
            HStack {
                Text("CmdThat lives in the menu bar.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(model.accessibility ? "Done" : "Later", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func row(title: String, detail: String, granted: Bool, grant: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(granted ? .green : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted { Button("Grant…", action: grant) }
        }
    }
}

// MARK: Menu bar item

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let tapRunning: () -> Bool
    private let showPermissions: () -> Void
    private let pins: PinService
    private let removed: RemovedService
    private var secureInputOn = false

    init(tapRunning: @escaping () -> Bool, showPermissions: @escaping () -> Void, pins: PinService, removed: RemovedService) {
        self.tapRunning = tapRunning
        self.showPermissions = showPermissions
        self.pins = pins
        self.removed = removed
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        updateIcon()
    }

    /// Secure input (password fields, some terminals) hides keys from every event tap.
    func setSecureInput(_ on: Bool) {
        guard on != secureInputOn else { return }
        secureInputOn = on
        appLog.notice("secure input \(on ? "on: hotkeys paused" : "off: hotkeys active", privacy: .public)")
        updateIcon()
    }

    func updateIcon() {
        let problem = secureInputOn || !tapRunning()
        let name = problem ? "exclamationmark.triangle" : "rectangle.stack"
        if item.button?.image?.accessibilityDescription != name {
            appLog.notice("menu bar icon: \(name, privacy: .public)")
        }
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: name)
        item.button?.toolTip = secureInputOn
            ? "CmdThat: hotkeys paused while secure input is on"
            : (tapRunning() ? "CmdThat" : "CmdThat: needs Accessibility permission")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: "CmdThat", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let status: String
        if !tapRunning() {
            status = "Hotkeys off: Accessibility not granted"
        } else if secureInputOn {
            status = "Hotkeys paused: secure input is on (a password field or an app is holding the keyboard)"
        } else {
            status = "⌥⇥ switch apps · ⌘` app windows · ⌥1–9 pins"
        }
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        menu.addItem(.separator())
        addPins(to: menu)
        menu.addItem(.separator())
        addRemoved(to: menu)
        menu.addItem(.separator())

        if !Permissions.accessibility || !Permissions.screenRecording {
            menu.addItem(withTitle: "Permissions…", action: #selector(openPermissions), keyEquivalent: "").target = self
        }
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit CmdThat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    /// One line per pin, to jump to it; holding ⌥ turns each into "Unpin".
    private func addPins(to menu: NSMenu) {
        let board = pins.board
        guard !board.isEmpty else {
            let hint = NSMenuItem(title: "No pins: press 1–9 in ⌥⇥ or ⌘` to pin a window", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
            return
        }
        let header = NSMenuItem(title: "Pins (hold ⌥ to unpin)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for slot in board.pins.keys.sorted() {
            guard let pin = board[slot] else { continue }
            let label = pin.title.isEmpty ? pin.appName : "\(pin.appName): \(pin.title)"
            let short = label.count > 60 ? String(label.prefix(59)) + "…" : label
            let go = NSMenuItem(title: "⌥\(slot)  \(short)", action: #selector(jumpToPin(_:)), keyEquivalent: "")
            go.target = self
            go.tag = slot
            menu.addItem(go)
            let unpin = NSMenuItem(title: "Unpin ⌥\(slot)  \(short)", action: #selector(unpin(_:)), keyEquivalent: "")
            unpin.target = self
            unpin.tag = slot
            unpin.isAlternate = true
            unpin.keyEquivalentModifierMask = .option
            menu.addItem(unpin)
        }
        menu.addItem(withTitle: "Unpin All", action: #selector(unpinAll), keyEquivalent: "").target = self
    }

    @objc private func jumpToPin(_ sender: NSMenuItem) { pins.jump(sender.tag) }
    @objc private func unpin(_ sender: NSMenuItem) { pins.unpin(sender.tag) }
    @objc private func unpinAll() { pins.clear() }

    private func addRemoved(to menu: NSMenu) {
        let items = removed.items
        let empty = items.apps.isEmpty && items.windows.isEmpty
        let title = empty ? "Removed from ⌥⇥: nothing removed" : "Removed from ⌥⇥"
        let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        guard !empty else { return }

        for (bundleID, name) in items.apps.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
            let item = menu.addItem(withTitle: name, action: #selector(restoreRemovedApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = bundleID
        }
        let windows = items.windows.map { id, window in
            let name = NSRunningApplication(processIdentifier: window.pid)?.localizedName ?? "App \(window.pid)"
            return (id: id, label: "\(name): \(window.title)")
        }
        for window in windows.sorted(by: { ($0.label, $0.id) < ($1.label, $1.id) }) {
            let item = menu.addItem(withTitle: window.label, action: #selector(restoreRemovedWindow(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(window.id)
        }
        menu.addItem(withTitle: "Restore All", action: #selector(restoreAllRemoved), keyEquivalent: "").target = self
    }

    @objc private func restoreRemovedApp(_ sender: NSMenuItem) {
        if let bundleID = sender.representedObject as? String { removed.restoreApp(bundleID: bundleID) }
    }

    @objc private func restoreRemovedWindow(_ sender: NSMenuItem) {
        removed.restoreWindow(id: UInt32(sender.tag))
    }

    @objc private func restoreAllRemoved() { removed.restoreAll() }

    @objc private func openPermissions() { showPermissions() }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.informativeText = "Open at Login works when CmdThat is in /Applications or ~/Applications."
            NSApp.activate()
            alert.runModal()
        }
    }
}

// MARK: App delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = WindowStore()
    private let thumbnails = ThumbnailService()
    private let tapState = TapState()
    private var controller: SessionController!
    private var pins: PinService!
    private var removed: RemovedService!
    private var tap: EventTap!
    private var statusItem: StatusItemController!
    private let permissions = PermissionsModel()
    private var permissionsWindow: NSWindow?
    private var pollTimer: Timer?
    private var monitor = PermissionMonitor(trustedAtLaunch: Permissions.accessibility)

    func applicationDidFinishLaunching(_: Notification) {
        // A hung app must not stall a refresh: cap every AX call.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)

        appLog.notice("launched: accessibility=\(Permissions.accessibility) screenRecording=\(Permissions.screenRecording)")
        // Scripted runs start from an empty board and removal list.
        let previewIndex = CommandLine.arguments.firstIndex(of: "--preview")
        let selfTestIndex = previewIndex == nil ? CommandLine.arguments.firstIndex(of: "--selftest-switcher") : nil
        let persists = selfTestIndex == nil && previewIndex == nil
        pins = PinService(store: store, tapState: tapState, persists: persists)
        let testSuiteName = "com.sglavoie.cmdthat.selftest.\(UUID().uuidString)"
        var testDefaults: UserDefaults?
        if selfTestIndex != nil {
            guard let defaults = UserDefaults(suiteName: testSuiteName) else {
                print("selftest: cannot create defaults suite \(testSuiteName)")
                exit(1)
            }
            var seed = RemovedItems()
            seed.toggleApp(bundleID: "com.sglavoie.cmdthat.selftest.seed", name: "Self-test seed")
            guard let data = try? JSONEncoder().encode(seed) else {
                print("selftest: cannot encode removals for defaults suite \(testSuiteName)")
                exit(1)
            }
            defaults.set(data, forKey: RemovedService.defaultsKey)
            testDefaults = defaults
        }
        removed = RemovedService(persists: persists, defaults: testDefaults ?? .standard)
        controller = SessionController(store: store, pins: pins, removed: removed, thumbnails: thumbnails, tapState: tapState,
                                       switcherPanel: HUDPanel(rootView: SwitcherView(state: SwitcherViewState())))
        tap = EventTap(state: tapState) { [weak self] event in
            DispatchQueue.main.async { self?.controller.handle(event) }
        }
        statusItem = StatusItemController(
            tapRunning: { [weak self] in self?.tap.isRunning ?? false },
            showPermissions: { [weak self] in self?.showPermissionsWindow() },
            pins: pins,
            removed: removed
        )
        store.start()
        if let i = previewIndex {
            let dir = URL(fileURLWithPath: CommandLine.arguments.dropFirst(i + 1).first ?? NSTemporaryDirectory())
            Task { @MainActor in
                await controller.preview(into: dir)
                exit(0)
            }
            return
        }
        if let i = selfTestIndex, let testDefaults {
            let report = URL(fileURLWithPath: CommandLine.arguments.dropFirst(i + 1).first ?? NSTemporaryDirectory() + "cmdthat-selftest.txt")
            controller.onlyActOn = -1 // nothing, until the dummy is running
            startTapIfPossible()
            Task { @MainActor in
                let passed = await SelfTest.run(store: store, controller: controller, report: report, tapRunning: tap.isRunning,
                                                removed: removed, defaults: testDefaults, suiteName: testSuiteName)
                testDefaults.removePersistentDomain(forName: testSuiteName)
                exit(passed ? 0 : 1)
            }
            return
        }
        startTapIfPossible()
        statusItem.updateIcon()

        if !Permissions.accessibility || !Permissions.screenRecording { showPermissionsWindow() }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        permissions.refresh()
        let trusted = Permissions.accessibility
        if trusted, !monitor.wasTrusted { appLog.notice("accessibility granted while running") }
        for action in monitor.poll(trusted: trusted, tapRunning: tap.isRunning) {
            switch action {
            case .resetWatchers: store.resetWatchers()
            case .startTap: startTapIfPossible()
            }
        }
        statusItem.setSecureInput(IsSecureEventInputEnabled())
        statusItem.updateIcon()
    }

    private func startTapIfPossible() {
        guard Permissions.accessibility, !tap.isRunning else { return }
        let started = tap.start()
        appLog.notice("event tap start: \(started ? "running" : "failed", privacy: .public)")
    }

    private func showPermissionsWindow() {
        if permissionsWindow == nil {
            let view = PermissionsView(
                model: permissions,
                relaunch: { [weak self] in self?.relaunch() },
                close: { [weak self] in self?.permissionsWindow?.close() }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "CmdThat"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            permissionsWindow = window
        }
        NSApp.activate()
        permissionsWindow?.makeKeyAndOrderFront(nil)
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
