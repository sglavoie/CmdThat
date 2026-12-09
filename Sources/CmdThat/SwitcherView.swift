import AppKit
import CmdThatCore
import SwiftUI

// MARK: Switcher (alt+tab)

struct SwitcherViewState {
    struct App: Identifiable {
        let id: pid_t
        let name: String
        let icon: NSImage
        let windowCount: Int
        let isHidden: Bool
    }

    struct Window: Identifiable {
        let id: CGWindowID
        let title: String
        let isMinimized: Bool
    }

    var apps: [App] = []
    /// The selected app; nil when the pointer rests on the backdrop and nothing is selected.
    var selectedApp: pid_t?
    /// The app whose windows are listed: the selected one, or the last one selected.
    var listedApp: pid_t?
    /// Apps marked to quit on release (Q).
    var quitApps: Set<pid_t> = []
    /// Windows marked to minimize or close on release (M, W), by window ID.
    var marks: [CGWindowID: WindowMark] = [:]
    /// Windows tagged to tile (T), by window ID: their place in the layout, from 1.
    var tiles: [CGWindowID: Int] = [:]
    /// The lowest tile number among each app's tagged windows, for the app row.
    var appTiles: [pid_t: Int] = [:]
    /// Pinned windows of the selected app, by window ID: their slot (1–9).
    var pins: [CGWindowID: Int] = [:]
    /// The lowest slot pinned to each app's windows, for the app row.
    var appPins: [pid_t: Int] = [:]
    var tilePreview: TilePreview?
    var tileWidth: CGFloat = 100
    /// The selected app's windows (a visible slice of them); nil when it has none.
    var windows: [Window]?
    /// The highlighted window, once the list is entered; nil while the app itself is selected.
    var selectedWindow: CGWindowID?
    var hiddenAbove = 0
    var hiddenBelow = 0
    var expandedAppName = ""
    /// The tile row's distance from the top of the screen.
    var rowTop: CGFloat = 14
    /// The window titles' font size; the rest of the list scales with it.
    var listFontSize: CGFloat = SwitcherListLayout.minFont
    var listWidth: CGFloat = 460
}

struct SwitcherView: View {
    static let rowToListSpacing: CGFloat = 10
    var state: SwitcherViewState

    var body: some View {
        // The tile row sits in the top quarter of the screen, so the list below it has room
        // to grow: its font is as large as lets every window fit (see SwitcherListLayout).
        VStack(spacing: Self.rowToListSpacing) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(state.apps) { tile($0) }
                }
                .fixedSize()
                .pointerRegion(.group)
                if let windows = state.windows {
                    windowList(windows)
                        .fixedSize()
                        .padding(.top, Self.rowToListSpacing)
                        .pointerRegion(.group)
                }
            }
            if let preview = state.tilePreview {
                TilePreviewView(preview: preview).fixedSize()
            }
            Text("M minimize   W close   T tile   1–9 pin   Q quit app   esc cancel   release ⌥ to apply")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.top, state.rowTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The ratio of the list's dimensions to its 13pt base design.
    private var s: CGFloat { state.listFontSize / SwitcherListLayout.minFont }

    private func tile(_ app: SwitcherViewState.App) -> some View {
        let selected = app.id == state.selectedApp
        let quitting = state.quitApps.contains(app.id)
        let icon = state.tileWidth * 0.62
        return VStack(spacing: 4) {
            Image(nsImage: app.icon)
                .resizable()
                .frame(width: icon, height: icon)
                .opacity(quitting ? 0.35 : (app.isHidden ? 0.55 : 1))
                .overlay(alignment: .bottom) {
                    if quitting {
                        Image(systemName: "power.circle.fill")
                            .font(.system(size: max(14, icon * 0.32), weight: .semibold))
                            .foregroundStyle(.white, .red)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let n = state.appTiles[app.id], !quitting {
                        Image(systemName: "\(n).circle.fill")
                            .font(.system(size: max(14, icon * 0.28), weight: .semibold))
                            .foregroundStyle(.white, .teal)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let n = state.appPins[app.id] {
                        Image(systemName: "\(n).circle.fill")
                            .font(.system(size: max(14, icon * 0.28), weight: .semibold))
                            .foregroundStyle(.white, PinBadge.color)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if app.windowCount > 1 {
                        Text("\(app.windowCount)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(.black.opacity(0.55)))
                            .foregroundStyle(.white)
                    }
                }
            Text(app.name)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .opacity(selected ? 1 : 0.75)
        }
        .frame(width: state.tileWidth - 12)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Color.white.opacity(0.18) : .clear))
        .pointerRegion(.item(.app(app.id)))
    }

    private func windowList(_ windows: [SwitcherViewState.Window]) -> some View {
        let quitting = state.quitApps.contains(state.listedApp ?? -1)
        return VStack(alignment: .leading, spacing: 2) {
            Text(quitting ? "\(state.expandedAppName) — quits on release" : state.expandedAppName)
                .font(.system(size: 11 * s, weight: .semibold))
                .foregroundStyle(quitting ? Color.red : .secondary)
                .padding(.horizontal, 8 * s)
                .padding(.bottom, 2 * s)
            if state.hiddenAbove > 0 { more(state.hiddenAbove) }
            ForEach(windows) { w in
                let selected = w.id == state.selectedWindow
                let mark = state.marks[w.id]
                HStack(spacing: 8 * s) {
                    Image(systemName: w.isMinimized ? "minus.rectangle" : "macwindow")
                        .frame(width: 16 * s)
                    Text(w.title.isEmpty ? "Untitled window" : w.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .strikethrough(mark == .close)
                    Spacer(minLength: 12 * s)
                    if let n = state.pins[w.id] {
                        PinBadge(slot: n, scale: s)
                    }
                    if let mark {
                        markBadge(mark)
                    } else if let n = state.tiles[w.id] {
                        TileBadge(number: n, scale: s)
                    } else if w.isMinimized {
                        Text("minimized").font(.system(size: 11 * s)).foregroundStyle(selected ? .white.opacity(0.8) : .secondary)
                    }
                }
                .font(.system(size: state.listFontSize))
                .opacity(w.isMinimized && !selected ? 0.6 : 1)
                .padding(.horizontal, 8 * s).padding(.vertical, 5 * s)
                .foregroundStyle(selected ? .white : .primary)
                .background(RoundedRectangle(cornerRadius: 7 * s, style: .continuous).fill(selected ? Color.accentColor : .clear))
                .pointerRegion(.item(.window(w.id)))
            }
            if state.hiddenBelow > 0 { more(state.hiddenBelow) }
        }
        .frame(width: state.listWidth)
    }

    private func markBadge(_ mark: WindowMark) -> some View {
        let (text, symbol, color): (String, String, Color) = switch mark {
        case .minimize: ("Minimize", "minus.circle.fill", .orange)
        case .close: ("Close", "xmark.circle.fill", .red)
        }
        return Label(text, systemImage: symbol)
            .font(.system(size: 11 * s, weight: .semibold))
            .padding(.horizontal, 7 * s).padding(.vertical, 2 * s)
            .background(Capsule().fill(color.opacity(0.9)))
            .foregroundStyle(.white)
    }

    private func more(_ n: Int) -> some View {
        Text("⋯ \(n) more").font(.system(size: 11 * s)).foregroundStyle(.secondary).padding(.horizontal, 8 * s)
    }
}
