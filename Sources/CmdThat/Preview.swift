import AppKit
import ScreenCaptureKit

/// `open -n -W --stdout F build/CmdThat.app --args --preview DIR`: shows the switcher, then the
/// overview, as alt+tab and alt+` would, prints each panel's frame (AppKit's and the window
/// server's) against its screen, and saves a screenshot of each to DIR. A third shot, "switcher-marks",
/// presses ↓ W ↓ M Q in the switcher to show its marks. Never acts on a window: nothing is committed.
/// Run as the bundle so the app's own Screen Recording grant applies.
extension SessionController {
    func preview(into dir: URL) async {
        for kind in ["switcher", "overview", "switcher-marks"] {
            guard let panel = previewOpen(kind == "switcher-marks" ? "switcher" : kind) else {
                print("\(kind): no session (nothing to show)")
                continue
            }
            if kind == "switcher-marks" { previewKeys([.down, .letter("w"), .down, .letter("m"), .letter("q")]) }
            try? await Task.sleep(for: .milliseconds(900))
            let screen = panel.screen
            print("\(kind): visible=\(panel.isVisible) level=\(panel.level.rawValue) frame=\(NSStringFromRect(panel.frame)) screen=\(screen.map { NSStringFromRect($0.frame) } ?? "-") fillsScreen=\(screen.map { panel.frame == $0.frame } ?? false)")
            let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(panel.windowNumber)) as? [[String: Any]] ?? []
            if let bounds = info.first?[kCGWindowBounds as String] { print("\(kind): window server bounds=\(bounds)") }
            await Self.shot(panel, to: dir.appendingPathComponent("\(kind).png"), kind: kind)
            previewClose()
        }
    }

    private static func shot(_ panel: NSWindow, to url: URL, kind: String) async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            // The whole display, as seen: the panel's blur shows what is behind it.
            let id = panel.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == id }) else {
                print("\(kind): screenshot: display not in shareable content")
                return
            }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = display.width
            config.height = display.height
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let rep = NSBitmapImageRep(cgImage: image)
            try rep.representation(using: .png, properties: [:])?.write(to: url)
            print("\(kind): screenshot \(image.width)x\(image.height) -> \(url.path)")
        } catch {
            print("\(kind): screenshot failed: \(error.localizedDescription)")
        }
    }
}
