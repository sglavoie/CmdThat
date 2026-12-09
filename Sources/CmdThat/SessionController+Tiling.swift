import AppKit
import CmdThatCore
import os

private let log = Logger(subsystem: "com.sglavoie.cmdthat", category: "session")

extension SessionController {
    // MARK: Tiling

    /// Points between tiled windows and around them: none, so they use every point of the screen.
    static let tileGap: CGFloat = 0
    static let tilePreviewHeight: CGFloat = TilePreview.height + 20 // + its padding

    /// Lays `windows` out on `screen` (its visible part: no menu bar or Dock), in order, then
    /// raises them all, ending with `focus`.
    func tile(_ windows: [(WindowSnapshot, pid_t)], layout: TileLayout, on screen: NSScreen, focus: CGWindowID?) {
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
    func tilePreview(_ layout: TileLayout, icons: [NSImage], screen: NSScreen) -> TilePreview {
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
}
