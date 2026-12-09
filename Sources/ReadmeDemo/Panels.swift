import CmdThatCore
import CoreGraphics

/// Draws the ⌥⇥ switcher and the ⌘` overview over a blurred desktop. The sizes and positions
/// follow `SessionController.renderSwitcher`/`renderOverview` and `Views.swift`, so a change there
/// should be mirrored here (and `just readme-media` run again).
enum Panels {
    static let lh = TextMetrics.lineHeight
    static let rowToListSpacing: CGFloat = 10
    static let tilePreviewHeight: CGFloat = 96

    /// The full-screen backdrop: the desktop blurred and dimmed (NSVisualEffectView, fullScreenUI).
    static func backdrop(desk: String) -> String {
        "<use href=\"#\(desk)\" filter=\"url(#hud)\"/>" +
            SVG.rect(Screen.frame, fill: "#1e1e24", extra: "opacity=\"0.5\"") +
            SVG.rect(Screen.frame, fill: "#000", extra: "opacity=\"0.25\"")
    }

    // MARK: Switcher (⌥⇥)

    static func switcher(_ s: SwitcherState) -> String {
        let W = Screen.size.width, H = Screen.size.height
        let width = W * 0.92 - 28
        let minTile: CGFloat = 56
        let visible = GridNavigation.visibleRange(count: s.apps.count, selected: s.machine.appIndex, maxVisible: max(1, Int(width / minTile)))
        let tile = max(minTile, min(150, width / CGFloat(visible.count) - 4)).rounded(.down)
        let tileHeight = tile * 0.62 + 4 + (11 * lh).rounded(.up) + 12
        let rowTop = max(14, (H / 8 - tileHeight / 2).rounded(.down))

        let app = s.apps[s.machine.appIndex]
        let appWindows = s.windows(of: app.pid)
        var tiles: [UInt32: Int] = [:], appTiles: [Int32: Int] = [:]
        let tiled = s.tiledWindows
        for (n, t) in tiled.enumerated() {
            tiles[t.window.id] = n + 1
            if appTiles[t.app.pid] == nil { appTiles[t.app.pid] = n + 1 }
        }
        var appPins: [Int32: Int] = [:]
        for a in s.apps[visible] {
            if let n = s.windows(of: a.pid).compactMap({ s.pins.slot(of: $0.id, pid: a.pid) }).min() { appPins[a.pid] = n }
        }
        let layout = s.marks.tiles.layout(forCount: tiled.count)

        var out = ""
        var y = rowTop
        // The app row.
        let row = s.apps[visible]
        let rowWidth = CGFloat(row.count) * tile + CGFloat(row.count - 1) * 4
        var x = (W - rowWidth) / 2
        for a in row {
            out += appTile(a, at: CGPoint(x: x, y: y), tile: tile, height: tileHeight, selected: a.pid == app.pid,
                           quitting: s.marks.quitApps.contains(a.pid), windowCount: s.windows(of: a.pid).count,
                           tileNumber: appTiles[a.pid], pin: appPins[a.pid])
            x += tile + 4
        }
        y += tileHeight + rowToListSpacing

        // The selected app's windows.
        if !appWindows.isEmpty {
            var bottomMargin: CGFloat = 32 + rowToListSpacing + (11 * lh).rounded(.up)
            if layout != nil { bottomMargin += tilePreviewHeight + 20 + rowToListSpacing }
            let list = SwitcherListLayout(rowCount: appWindows.count, availableHeight: H - y - bottomMargin,
                                          maxWidth: (W * 0.8).rounded(.down), lineHeight: lh)
            var selectedIndex: Int?
            if case .window(_, let w, _) = s.machine.selection { selectedIndex = w }
            let range = GridNavigation.visibleRange(count: appWindows.count, selected: selectedIndex ?? 0, maxVisible: list.maxVisibleRows)
            let (drawn, height) = windowList(
                Array(appWindows[range]), appName: app.name, quitting: s.marks.quitApps.contains(app.pid),
                selected: selectedIndex.map { appWindows[$0].id }, marks: s.marks.windows, tiles: tiles,
                pins: s.pins, pid: app.pid, layout: list, top: y,
                hiddenAbove: range.lowerBound, hiddenBelow: appWindows.count - range.upperBound
            )
            out += drawn
            y += height + rowToListSpacing
        }

        if let layout {
            let (drawn, height) = tilePreview(layout, kinds: tiled.map(\.app.kind), align: .center(W / 2), top: y)
            out += drawn
            y += height + rowToListSpacing
        }
        out += SVG.text("M minimize   W close   T tile   1–9 pin   Q quit app   esc cancel   release ⌥ to apply",
                        x: W / 2, centeredIn: y, height: (11 * lh).rounded(.up), size: 11, fill: Palette.secondary, anchor: .middle,
                        extra: "xml:space=\"preserve\"")
        return out
    }

    private static func appTile(
        _ app: DemoApp, at p: CGPoint, tile: CGFloat, height: CGFloat, selected: Bool, quitting: Bool,
        windowCount: Int, tileNumber: Int?, pin: Int?
    ) -> String {
        var s = ""
        if selected {
            s += SVG.rect(CGRect(x: p.x, y: p.y, width: tile, height: height), rx: 10, fill: "rgba(255,255,255,0.18)")
        }
        let icon = tile * 0.62
        let box = CGRect(x: p.x + (tile - icon) / 2, y: p.y + 6, width: icon, height: icon)
        s += Desktop.icon(app.kind, box, extra: quitting ? "opacity=\"0.35\"" : "")
        let badge = max(14, icon * 0.28)
        if quitting {
            let d = max(14, icon * 0.32)
            s += Symbols.powerCircle(center: CGPoint(x: box.midX, y: box.maxY - d / 2), diameter: d)
        } else if let n = tileNumber {
            s += Symbols.numberCircle(n, center: CGPoint(x: box.minX + badge / 2, y: box.maxY - badge / 2), diameter: badge, color: Palette.teal)
        }
        if let n = pin {
            s += Symbols.numberCircle(n, center: CGPoint(x: box.minX + badge / 2, y: box.minY + badge / 2), diameter: badge, color: Palette.indigo)
        }
        if windowCount > 1 {
            let text = "\(windowCount)"
            let w = TextMetrics.width(text, size: 10, weight: 700) + 10
            let r = CGRect(x: box.maxX - w, y: box.minY, width: w, height: 14)
            s += SVG.rect(r, rx: 7, fill: "rgba(0,0,0,0.55)")
            s += SVG.text(text, x: r.midX, centeredIn: r.minY, height: r.height, size: 10, weight: 700, fill: "#fff", anchor: .middle)
        }
        let name = TextMetrics.truncateTail(app.name, maxWidth: tile - 12, size: 11, weight: selected ? 600 : 400)
        s += SVG.text(name, x: p.x + tile / 2, centeredIn: box.maxY + 4, height: (11 * lh).rounded(.up), size: 11,
                      weight: selected ? 600 : 400, fill: "#fff", anchor: .middle, extra: selected ? "" : "opacity=\"0.75\"")
        return s
    }

    private static func windowList(
        _ windows: [DemoWindow], appName: String, quitting: Bool, selected: UInt32?, marks: [UInt32: WindowMark],
        tiles: [UInt32: Int], pins: PinBoard, pid: Int32, layout: SwitcherListLayout, top: CGFloat,
        hiddenAbove: Int, hiddenBelow: Int
    ) -> (String, CGFloat) {
        let s = layout.scale, f = layout.fontSize
        let x0 = (Screen.size.width - layout.width) / 2
        var out = ""
        var y = top
        let small = 11 * s * lh
        out += SVG.text(quitting ? "\(appName) — quits on release" : appName, x: x0 + 8 * s, centeredIn: y, height: small,
                        size: 11 * s, weight: 600, fill: quitting ? Palette.red : Palette.secondary)
        y += small + 2 * s + 2
        if hiddenAbove > 0 {
            out += SVG.text("⋯ \(hiddenAbove) more", x: x0 + 8 * s, centeredIn: y, height: small, size: 11 * s, fill: Palette.secondary)
            y += small + 2
        }
        let rowHeight = f * lh + 10 * s
        for w in windows {
            let isSelected = w.id == selected
            let mark = marks[w.id]
            let rowRect = CGRect(x: x0, y: y, width: layout.width, height: rowHeight)
            var row = ""
            if isSelected { row += SVG.rect(rowRect, rx: 7 * s, fill: Palette.accent) }
            // Badges, right to left.
            var right = rowRect.maxX - 8 * s
            var badges = ""
            func place(_ text: String, _ glyph: Symbols.Glyph, _ color: String) {
                let size = Symbols.measureCapsule(text, fontSize: 11 * s, hpad: 7 * s, vpad: 2 * s, glyph: glyph)
                let (d, _) = Symbols.capsule(text, glyph: glyph, color: color, fontSize: 11 * s, hpad: 7 * s, vpad: 2 * s,
                                             at: CGPoint(x: right - size.width, y: rowRect.midY - size.height / 2))
                badges += d
                right -= size.width + 8 * s
            }
            if let mark {
                switch mark {
                case .minimize: place("Minimize", .minimize, Palette.orange)
                case .close: place("Close", .close, Palette.red)
                }
            } else if let n = tiles[w.id] {
                place("Tile", .tile(n), Palette.teal)
            } else if w.isMinimized {
                let text = "minimized"
                badges += SVG.text(text, x: right, centeredIn: rowRect.minY, height: rowRect.height, size: 11 * s,
                                   fill: isSelected ? "rgba(255,255,255,0.8)" : Palette.secondary, anchor: .end)
                right -= TextMetrics.width(text, size: 11 * s) + 8 * s
            }
            if let n = pins.slot(of: w.id, pid: pid) {
                place("⌥\(n)", .pin, Palette.indigo)
            }
            let iconBox = CGRect(x: x0 + 8 * s, y: rowRect.midY - f * 0.5, width: 16 * s, height: f)
            row += Symbols.window(minimized: w.isMinimized, in: iconBox, color: "#fff")
            let titleX = iconBox.maxX + 8 * s
            let title = TextMetrics.truncateMiddle(w.title, maxWidth: right - 12 * s - titleX + 8 * s, size: f)
            var extra = mark == .close ? "text-decoration=\"line-through\"" : ""
            if !extra.isEmpty { extra += " " }
            row += SVG.text(title, x: titleX, centeredIn: rowRect.minY, height: rowRect.height, size: f, fill: "#fff", extra: extra.trimmingCharacters(in: .whitespaces))
            row += badges
            out += w.isMinimized && !isSelected ? SVG.group(row, extra: "opacity=\"0.6\"") : row
            y += rowHeight + 2
        }
        if hiddenBelow > 0 {
            out += SVG.text("⋯ \(hiddenBelow) more", x: x0 + 8 * s, centeredIn: y, height: small, size: 11 * s, fill: Palette.secondary)
            y += small + 2
        }
        return (out, y - 2 - top)
    }

    /// The miniature of the screen showing where tagged windows go (`TilePreviewView`).
    enum Alignment {
        case center(CGFloat)
        case leading(CGFloat)
    }

    private static func tilePreview(_ layout: TileLayout, kinds: [AppKind], align: Alignment, top: CGFloat) -> (String, CGFloat) {
        let area = Screen.visibleFrame
        let h = tilePreviewHeight
        let w = (h * area.width / area.height).rounded()
        let canCycle = TileLayout.options(for: kinds.count).count > 1
        let count = kinds.count == 1 ? "1 window" : "\(kinds.count) windows"
        let textWidth = max(TextMetrics.width(layout.name, size: 13, weight: 600), TextMetrics.width(count, size: 11),
                            canCycle ? TextMetrics.width("⇧T next layout", size: 11) : 0)
        let total = CGSize(width: 10 + w + 14 + textWidth + 10, height: h + 20)
        let x: CGFloat = switch align {
        case .center(let mid): (mid - total.width / 2).rounded()
        case .leading(let left): left
        }
        let origin = CGPoint(x: x, y: top)
        var s = SVG.rect(CGRect(origin: origin, size: total), rx: 12, fill: "rgba(0,0,0,0.25)")
        let mini = CGRect(x: origin.x + 10, y: origin.y + 10, width: w, height: h)
        s += SVG.rect(mini.insetBy(dx: 0.5, dy: 0.5), rx: 6, fill: "rgba(0,0,0,0.35)", extra: "stroke=\"rgba(255,255,255,0.25)\" stroke-width=\"1\"")
        let frames = layout.frames(count: kinds.count, in: CGRect(origin: .zero, size: CGSize(width: w, height: h)), gap: 2)
        for (i, (frame, kind)) in zip(frames, kinds).enumerated() {
            let cell = frame.offsetBy(dx: mini.minX, dy: mini.minY)
            s += SVG.rect(cell, rx: 4, fill: Palette.teal, extra: "fill-opacity=\"0.55\"")
            let side = min(cell.width, cell.height) * 0.55
            s += Desktop.icon(kind, CGRect(x: cell.midX - side / 2, y: cell.midY - side / 2, width: side, height: side))
            s += SVG.text("\(i + 1)", x: cell.minX + 4, y: cell.minY + 13, size: 10, weight: 700, fill: "#fff")
        }
        let tx = mini.maxX + 14
        let lines = canCycle ? 3 : 2
        var ty = origin.y + total.height / 2 - CGFloat(lines) * 8.5
        s += SVG.text(layout.name, x: tx, y: ty + 12, size: 13, weight: 600, fill: "#fff")
        ty += 18
        s += SVG.text(count, x: tx, y: ty + 11, size: 11, fill: Palette.secondary)
        ty += 16
        if canCycle { s += SVG.text("⇧T next layout", x: tx, y: ty + 11, size: 11, fill: Palette.secondary) }
        return (s, total.height)
    }

    // MARK: Overview (⌘`)

    static func overview(_ s: OverviewState) -> String {
        let W = Screen.size.width, H = Screen.size.height
        let windows = s.windows
        let columns = s.machine.columns
        let roomForTiles = !s.machine.tiles.isEmpty
        let rows = max(1, (windows.count + columns - 1) / columns)
        let reserved: CGFloat = roomForTiles ? tilePreviewHeight + 20 + 12 : 0
        let byWidth = (W * 0.9 - 32) / CGFloat(columns) - 10 - 12
        let byHeight = ((H * 0.85 - 90 - reserved) / CGFloat(rows) - 10 - 30 - 12) / 0.625
        let cw = max(120, min(560, byWidth, byHeight)).rounded(.down)
        let ch = (cw * 0.625).rounded()
        let titleLine = (12 * lh).rounded(.up)
        let cardSize = CGSize(width: cw + 12, height: 6 + ch + 6 + titleLine + 6)
        let gridWidth = CGFloat(columns) * cardSize.width + CGFloat(columns - 1) * 10
        let gridHeight = CGFloat(rows) * cardSize.height + CGFloat(rows - 1) * 10
        let footer = "←→↑↓ / hjkl select   M minimize   W close   T tile   1–9 pin   Q quit app   esc cancel   release ⌘ to apply"
        let footerWidth = TextMetrics.width(footer, size: 11)
        let showTiles = roomForTiles && !s.machine.quitApp
        let contentWidth = max(gridWidth, footerWidth)
        let contentHeight = 22 + 12 + gridHeight + (showTiles ? 12 + tilePreviewHeight + 20 : 0) + 12 + (11 * lh).rounded(.up)
        let origin = CGPoint(x: ((W - contentWidth) / 2).rounded(), y: ((H - contentHeight) / 2).rounded())

        var out = ""
        // Header: icon, name, and the quit badge.
        out += Desktop.icon(s.app.kind, CGRect(x: origin.x, y: origin.y, width: 22, height: 22))
        out += SVG.text(s.app.name, x: origin.x + 30, centeredIn: origin.y, height: 22, size: 14, weight: 600, fill: "#fff")
        if s.machine.quitApp {
            let size = Symbols.measureCapsule("Quits on release", fontSize: 12, hpad: 8, vpad: 3, glyph: .power)
            out += Symbols.capsule("Quits on release", glyph: .power, color: Palette.red, fontSize: 12, hpad: 8, vpad: 3,
                                   at: CGPoint(x: origin.x + contentWidth - size.width, y: origin.y + 11 - size.height / 2)).0
        }
        var y = origin.y + 22 + 12
        var grid = ""
        for (i, w) in windows.enumerated() {
            let p = CGPoint(x: origin.x + CGFloat(i % columns) * (cardSize.width + 10), y: y + CGFloat(i / columns) * (cardSize.height + 10))
            grid += card(w, s: s, index: i, at: p, cardWidth: cw, cardHeight: ch, size: cardSize)
        }
        out += s.machine.quitApp ? SVG.group(grid, extra: "opacity=\"0.45\"") : grid
        y += gridHeight + 12
        if showTiles, let layout = s.machine.tiles.layout(forCount: s.machine.tiles.order.count) {
            // Leading-aligned, like the rest of the overview's VStack.
            let (drawn, height) = tilePreview(layout, kinds: s.machine.tiles.order.map { _ in s.app.kind }, align: .leading(origin.x), top: y)
            out += drawn
            y += height + 12
        }
        out += SVG.text(footer, x: origin.x, centeredIn: y, height: (11 * lh).rounded(.up), size: 11, fill: Palette.secondary, extra: "xml:space=\"preserve\"")
        return out
    }

    private static func card(_ w: DemoWindow, s: OverviewState, index i: Int, at p: CGPoint, cardWidth cw: CGFloat, cardHeight ch: CGFloat, size: CGSize) -> String {
        let selected = i == s.machine.selected
        let mark = s.machine.marks[i]
        var out = ""
        if selected {
            let r = CGRect(origin: p, size: size)
            out += SVG.rect(r, rx: 11, fill: "rgba(255,255,255,0.12)")
            out += SVG.rect(r.insetBy(dx: 1.5, dy: 1.5), rx: 9.5, fill: "none", extra: "stroke=\"\(Palette.accent)\" stroke-width=\"3\"")
        }
        let thumb = CGRect(x: p.x + 6, y: p.y + 6, width: cw, height: ch)
        var t = SVG.rect(thumb, rx: 8, fill: "rgba(0,0,0,0.25)")
        if !w.isMinimized {
            t += Desktop.thumbnail(w, kind: s.app.kind, in: thumb.insetBy(dx: 4, dy: 4))
        } else {
            let side = ch * 0.4
            t += Desktop.icon(s.app.kind, CGRect(x: thumb.midX - side / 2, y: thumb.midY - side / 2, width: side, height: side), extra: "opacity=\"0.7\"")
            if mark == nil {
                t += Symbols.minimizedFill(in: CGRect(x: thumb.maxX - 6 - 17, y: thumb.minY + 6, width: 17, height: 17), color: "rgba(255,255,255,0.85)")
            }
        }
        let opacity: CGFloat? = mark != nil ? 0.35 : (w.isMinimized ? 0.7 : nil)
        out += opacity.map { SVG.group(t, extra: "opacity=\"\(SVG.n($0))\"") } ?? t
        if let mark {
            let (text, glyph, color): (String, Symbols.Glyph, String) = switch mark {
            case .minimize: ("Minimize", .minimize, Palette.orange)
            case .close: ("Close", .close, Palette.red)
            }
            let size = Symbols.measureCapsule(text, fontSize: 13, hpad: 10, vpad: 5, glyph: glyph)
            out += Symbols.capsule(text, glyph: glyph, color: color, fontSize: 13, hpad: 10, vpad: 5,
                                   at: CGPoint(x: thumb.midX - size.width / 2, y: thumb.midY - size.height / 2)).0
        }
        let k: CGFloat = 1.15
        if let n = s.machine.tiles.number(of: i) {
            out += Symbols.capsule("Tile", glyph: .tile(n), color: Palette.teal, fontSize: 11 * k, hpad: 7 * k, vpad: 2 * k,
                                   at: CGPoint(x: thumb.minX + 8, y: thumb.minY + 8)).0
        }
        if let n = s.pins.slot(of: w.id, pid: s.app.pid) {
            let size = Symbols.measureCapsule("⌥\(n)", fontSize: 11 * k, hpad: 7 * k, vpad: 2 * k, glyph: .pin)
            out += Symbols.capsule("⌥\(n)", glyph: .pin, color: Palette.indigo, fontSize: 11 * k, hpad: 7 * k, vpad: 2 * k,
                                   at: CGPoint(x: thumb.minX + 8, y: thumb.maxY - 8 - size.height)).0
        }
        let title = TextMetrics.truncateMiddle(w.title, maxWidth: cw, size: 12, weight: selected ? 600 : 400)
        out += SVG.text(title, x: thumb.minX, centeredIn: thumb.maxY + 6, height: (12 * lh).rounded(.up), size: 12,
                        weight: selected ? 600 : 400, fill: "#fff", extra: mark == .close ? "text-decoration=\"line-through\"" : "")
        return out
    }
}
