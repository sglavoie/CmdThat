import AppKit
import ScreenCaptureKit

/// Window thumbnails via ScreenCaptureKit, with the last image of each window cached so that
/// minimized windows (which cannot be captured) still show what they looked like.
@MainActor
final class ThumbnailService {
    private var cache: [CGWindowID: NSImage] = [:]

    func cached(_ id: CGWindowID) -> NSImage? { cache[id] }

    /// Captures on-screen windows; `update` is called on the main actor as each image arrives.
    func capture(_ ids: [CGWindowID], maxPixels: CGFloat, update: @escaping @MainActor (CGWindowID, NSImage) -> Void) {
        guard Permissions.screenRecording, !ids.isEmpty else { return }
        let wanted = Set(ids)
        Task { @MainActor in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
            let windows = content.windows.filter { wanted.contains($0.windowID) }
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                for window in windows {
                    group.addTask { (window.windowID, await Self.shot(window, maxPixels: maxPixels)) }
                }
                for await (id, image) in group {
                    guard let image else { continue }
                    let ns = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    self.cache[id] = ns
                    update(id, ns)
                }
            }
        }
    }

    /// Drops images of windows that no longer exist.
    func prune(keeping ids: Set<CGWindowID>) {
        cache = cache.filter { ids.contains($0.key) }
    }

    private nonisolated static func shot(_ window: SCWindow, maxPixels: CGFloat) async -> CGImage? {
        let frame = window.frame
        guard frame.width > 1, frame.height > 1 else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let fit = min(1, maxPixels / (max(frame.width, frame.height) * scale))
        let config = SCStreamConfiguration()
        config.width = max(1, Int(frame.width * scale * fit))
        config.height = max(1, Int(frame.height * scale * fit))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
