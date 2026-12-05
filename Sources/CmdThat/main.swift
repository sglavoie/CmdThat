import AppKit
import ServiceManagement

if CommandLine.arguments.contains("--dump") {
    // Prints the window model the switcher would use, then exits.
    print(WindowStore.dump(), terminator: "")
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--login-item") {
    // `open -W --stdout F ~/Applications/CmdThat.app --args --login-item on|off|status`
    // (SMAppService registers the app that calls it, so this must run as the bundle.)
    let action = CommandLine.arguments.dropFirst(i + 1).first ?? "status"
    do {
        switch action {
        case "on": try SMAppService.mainApp.register()
        case "off": try SMAppService.mainApp.unregister()
        default: break
        }
        let status = SMAppService.mainApp.status
        let names: [SMAppService.Status: String] = [.enabled: "enabled", .notRegistered: "not registered", .requiresApproval: "requires approval in System Settings", .notFound: "not found"]
        print("login item: \(names[status] ?? "unknown")")
        exit(0)
    } catch {
        print("login item error: \(error.localizedDescription)")
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
