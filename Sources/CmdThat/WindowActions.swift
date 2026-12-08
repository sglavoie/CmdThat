import AppKit
import ApplicationServices
import CmdThatCore

/// Focusing a specific window of another app from a background agent.
///
/// Since macOS 14, `NSRunningApplication.activate()` from an app that is not active is only a
/// request and is often ignored. The window-server calls below (the same ones AltTab and
/// Hammerspoon use) bring a process and one of its windows to the front reliably. They are
/// looked up at runtime so that a missing symbol degrades to the public API instead of crashing.
enum SkyLight {
    private typealias SetFrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias GetPSNFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private static let setFront: SetFrontFn? = symbol(handle, "_SLPSSetFrontProcessWithOptions")
    private static let postEvent: PostEventFn? = symbol(handle, "SLPSPostEventRecordTo")
    private static let getPSN: GetPSNFn? = symbol(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID") // RTLD_DEFAULT

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer?, _ name: String) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    private static let userGenerated: UInt32 = 0x200

    /// Brings `pid` to the front with `windowID` as its key window. Returns false if unavailable.
    static func focus(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let setFront, let getPSN else { return false }
        var psn = ProcessSerialNumber()
        guard getPSN(pid, &psn) == noErr else { return false }
        guard setFront(&psn, windowID, userGenerated) == .success else { return false }
        if windowID != 0 { makeKey(psn: &psn, windowID: windowID) }
        return true
    }

    /// Posts the synthetic "make key window" event records the window server expects.
    private static func makeKey(psn: inout ProcessSerialNumber, windowID: CGWindowID) {
        guard let postEvent else { return }
        var bytes = [UInt8](repeating: 0, count: 0xF8)
        bytes[0x04] = 0xF8
        bytes[0x3A] = 0x10
        withUnsafeBytes(of: windowID) { raw in
            for (i, b) in raw.enumerated() { bytes[0x3C + i] = b }
        }
        for i in 0x20..<0x30 { bytes[i] = 0xFF }
        bytes[0x08] = 0x01
        _ = bytes.withUnsafeMutableBufferPointer { postEvent(&psn, $0.baseAddress!) }
        bytes[0x08] = 0x02
        _ = bytes.withUnsafeMutableBufferPointer { postEvent(&psn, $0.baseAddress!) }
    }
}

enum WindowActions {
    /// Raises one window, un-minimizing it and unhiding its app as needed.
    static func focus(_ window: WindowSnapshot, pid: pid_t) {
        let app = NSRunningApplication(processIdentifier: pid)
        if app?.isHidden == true { app?.unhide() }
        if window.element.attribute(kAXMinimizedAttribute) as Bool? == true {
            window.element.set(kAXMinimizedAttribute, kCFBooleanFalse)
        }
        if !SkyLight.focus(pid: pid, windowID: window.id) {
            app?.activate()
        }
        window.element.set(kAXMainAttribute, kCFBooleanTrue)
        window.element.perform(kAXRaiseAction)
    }

    /// Activates an app the way cmd+tab does: its frontmost visible window, never un-minimizing.
    static func activate(_ app: AppSnapshot, excluding marks: [CGWindowID: WindowMark] = [:]) {
        let running = NSRunningApplication(processIdentifier: app.pid)
        if running?.isHidden == true { running?.unhide() }
        if let front = app.windowForActivation(excluding: marks) {
            focus(front, pid: app.pid)
        } else if !SkyLight.focus(pid: app.pid, windowID: 0) {
            running?.activate()
        }
    }

    static func minimize(_ window: WindowSnapshot) {
        window.element.set(kAXMinimizedAttribute, kCFBooleanTrue)
    }

    static func close(_ window: WindowSnapshot) {
        if let button: AXUIElement = window.element.attribute(kAXCloseButtonAttribute) {
            button.perform(kAXPressAction)
        }
    }

    /// Moves and resizes a window to `frame`, in Accessibility's coordinates (top-left origin on
    /// the primary display), un-minimizing it and unhiding its app first. Full-screen windows are
    /// left alone. Returns whether the window took the frame.
    @discardableResult
    static func place(_ window: WindowSnapshot, pid: pid_t, in frame: CGRect) -> Bool {
        let running = NSRunningApplication(processIdentifier: pid)
        if running?.isHidden == true { running?.unhide() }
        let element = window.element
        if element.attribute("AXFullScreen") as Bool? == true { return false }
        if element.attribute(kAXMinimizedAttribute) as Bool? == true {
            element.set(kAXMinimizedAttribute, kCFBooleanFalse)
        }
        // With enhanced UI on (VoiceOver, some window managers) apps animate each AX change and
        // drop the later ones; turn it off for the move, as Rectangle does.
        let app = AXUIElementCreateApplication(pid)
        let enhanced = app.attribute("AXEnhancedUserInterface") as Bool? == true
        if enhanced { app.set("AXEnhancedUserInterface", kCFBooleanFalse) }
        defer { if enhanced { app.set("AXEnhancedUserInterface", kCFBooleanTrue) } }

        var origin = frame.origin, size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin), let extent = AXValueCreate(.cgSize, &size) else { return false }
        // Position, size, position: a window moving to a smaller display is clamped by the one it
        // left until it is resized, and a resize may nudge it back.
        element.set(kAXPositionAttribute, position)
        element.set(kAXSizeAttribute, extent)
        return element.set(kAXPositionAttribute, position)
    }

    static func quit(pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.terminate()
    }
}
