import CoreGraphics

/// Draws the pretend desktop: wallpaper, windows, menu bar and Dock, all in vector.
enum Desktop {
    // MARK: Shared definitions

    /// Gradients and the app icons, each a 100×100 symbol drawn with `SVG.use`.
    static let defs: String = {
        var s = """
        <linearGradient id="wall" x1="0" y1="0" x2="1" y2="1">\
        <stop offset="0" stop-color="#1b1446"/><stop offset="0.5" stop-color="#3a1f63"/><stop offset="1" stop-color="#0f4c5c"/>\
        </linearGradient>\
        <radialGradient id="glow1" cx="0.78" cy="0.25" r="0.5"><stop offset="0" stop-color="#e0568a" stop-opacity="0.55"/><stop offset="1" stop-color="#e0568a" stop-opacity="0"/></radialGradient>\
        <radialGradient id="glow2" cx="0.15" cy="0.85" r="0.55"><stop offset="0" stop-color="#2fb4c8" stop-opacity="0.5"/><stop offset="1" stop-color="#2fb4c8" stop-opacity="0"/></radialGradient>\
        <linearGradient id="g-browser" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5ac8fa"/><stop offset="1" stop-color="#0a64d8"/></linearGradient>\
        <linearGradient id="g-editor" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3b4a6b"/><stop offset="1" stop-color="#1b2338"/></linearGradient>\
        <linearGradient id="g-terminal" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4a4a4f"/><stop offset="1" stop-color="#1c1c1e"/></linearGradient>\
        <linearGradient id="g-notes" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fffdf5"/><stop offset="1" stop-color="#ece6d2"/></linearGradient>\
        <linearGradient id="g-mail" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6fd0ff"/><stop offset="1" stop-color="#1c7cf0"/></linearGradient>\
        <linearGradient id="g-music" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ff6b8b"/><stop offset="1" stop-color="#e3244a"/></linearGradient>\
        <filter id="shadow" x="-10%" y="-10%" width="120%" height="130%"><feDropShadow dx="0" dy="8" stdDeviation="10" flood-color="#000" flood-opacity="0.45"/></filter>\
        <filter id="hud" filterUnits="userSpaceOnUse" x="0" y="0" width="\(SVG.n(Screen.size.width))" height="\(SVG.n(Screen.size.height))"><feGaussianBlur stdDeviation="18" edgeMode="duplicate"/></filter>
        """
        for kind in [AppKind.browser, .editor, .terminal, .notes, .mail, .music] {
            s += "<symbol id=\"icon-\(kind.rawValue)\" viewBox=\"0 0 100 100\">\(icon(kind))</symbol>"
        }
        return s
    }()

    private static func icon(_ kind: AppKind) -> String {
        let base = "<rect x=\"6\" y=\"6\" width=\"88\" height=\"88\" rx=\"20\" fill=\"url(#g-\(kind.rawValue))\"/>"
        switch kind {
        case .browser:
            return base + """
            <circle cx="50" cy="50" r="28" fill="none" stroke="#fff" stroke-width="4"/>\
            <ellipse cx="50" cy="50" rx="12" ry="28" fill="none" stroke="#fff" stroke-width="3.5"/>\
            <path d="M22 50h56M27 36h46M27 64h46" stroke="#fff" stroke-width="3.5" fill="none"/>
            """
        case .editor:
            return base + """
            <path d="M38 34L22 50l16 16M62 34l16 16-16 16" stroke="#7ee0ff" stroke-width="7" fill="none" stroke-linecap="round" stroke-linejoin="round"/>\
            <path d="M55 28L45 72" stroke="#ffd166" stroke-width="7" stroke-linecap="round"/>
            """
        case .terminal:
            return base + """
            <rect x="14" y="14" width="72" height="72" rx="10" fill="#0b0b0d"/>\
            <path d="M26 38l14 12-14 12" stroke="#5ef08a" stroke-width="7" fill="none" stroke-linecap="round" stroke-linejoin="round"/>\
            <path d="M48 64h24" stroke="#5ef08a" stroke-width="7" stroke-linecap="round"/>
            """
        case .notes:
            return base + """
            <path d="M6 26V26a20 20 0 0 1 20-20h48a20 20 0 0 1 20 20v4H6z" fill="#ffcc33"/>\
            <path d="M22 46h56M22 60h56M22 74h36" stroke="#c9c2ad" stroke-width="4" stroke-linecap="round"/>
            """
        case .mail:
            return base + """
            <rect x="22" y="32" width="56" height="38" rx="6" fill="#fff"/>\
            <path d="M24 35l26 20 26-20" stroke="#1c7cf0" stroke-width="4" fill="none" stroke-linejoin="round"/>
            """
        case .music:
            return base + """
            <path d="M42 66V32l30-7v34" stroke="#fff" stroke-width="6" fill="none" stroke-linejoin="round"/>\
            <ellipse cx="35" cy="67" rx="9" ry="7" fill="#fff"/><ellipse cx="65" cy="60" rx="9" ry="7" fill="#fff"/>
            """
        }
    }

    static func icon(_ kind: AppKind, _ r: CGRect, extra: String = "") -> String {
        SVG.use("icon-\(kind.rawValue)", r, extra: extra)
    }

    // MARK: The whole desktop

    static func draw(_ world: World) -> String {
        var s = SVG.rect(Screen.frame, fill: "url(#wall)")
        s += SVG.rect(Screen.frame, fill: "url(#glow1)")
        s += SVG.rect(Screen.frame, fill: "url(#glow2)")
        let front = world.frontWindow?.id
        for w in world.windows.reversed() where !w.isMinimized {
            s += SVG.group(window(w, kind: world.app(w.pid).kind, active: w.id == front), transform: SVG.translate(w.frame.minX, w.frame.minY), extra: "filter=\"url(#shadow)\"")
        }
        s += menuBar(world)
        s += dock(world)
        return s
    }

    private static func menuBar(_ world: World) -> String {
        let h = Screen.menuBarHeight
        var s = SVG.rect(CGRect(x: 0, y: 0, width: Screen.size.width, height: h), fill: "rgba(20,16,40,0.55)")
        // The Apple menu's place holds a plain dot: no logo.
        s += SVG.circle(CGPoint(x: 20, y: h / 2), r: 5, fill: "#fff")
        var x: CGFloat = 38
        s += SVG.text(world.frontApp.name, x: x, centeredIn: 0, height: h, size: 13, weight: 700, fill: "#fff")
        x += TextMetrics.width(world.frontApp.name, size: 13, weight: 700) + 18
        for menu in ["File", "Edit", "View", "Window", "Help"] {
            s += SVG.text(menu, x: x, centeredIn: 0, height: h, size: 13, fill: "#fff")
            x += TextMetrics.width(menu, size: 13) + 18
        }
        // CmdThat's own menu bar icon, then the clock.
        let right = Screen.size.width - 12
        s += SVG.text("Sat Dec 5  9:41", x: right, centeredIn: 0, height: h, size: 13, fill: "#fff", anchor: .end)
        let ix = right - TextMetrics.width("Sat Dec 5  9:41", size: 13) - 30
        s += SVG.rect(CGRect(x: ix, y: 6, width: 16, height: 12), rx: 3, fill: "none", extra: "stroke=\"#fff\" stroke-width=\"1.5\"")
        s += SVG.text("⌥", x: ix + 8, centeredIn: 6, height: 12, size: 9, weight: 700, fill: "#fff", anchor: .middle)
        return s
    }

    private static func dock(_ world: World) -> String {
        let icon: CGFloat = 46, pad: CGFloat = 6
        let minimized = world.windows.filter(\.isMinimized)
        let slots = CGFloat(world.apps.count + minimized.count)
        let separator: CGFloat = minimized.isEmpty ? 0 : 14
        let width = slots * (icon + pad) + pad + separator
        let frame = CGRect(x: (Screen.size.width - width) / 2, y: Screen.size.height - Screen.dockHeight + 4, width: width, height: icon + 12)
        var s = SVG.rect(frame, rx: 16, fill: "rgba(255,255,255,0.16)", extra: "stroke=\"rgba(255,255,255,0.22)\" stroke-width=\"1\"")
        var x = frame.minX + pad
        for app in world.apps {
            s += Self.icon(app.kind, CGRect(x: x, y: frame.minY + 4, width: icon, height: icon))
            s += SVG.circle(CGPoint(x: x + icon / 2, y: frame.maxY - 3), r: 1.8, fill: "rgba(255,255,255,0.8)")
            x += icon + pad
        }
        if !minimized.isEmpty {
            s += SVG.rect(CGRect(x: x + separator / 2 - pad / 2 - 0.5, y: frame.minY + 8, width: 1, height: icon - 8), fill: "rgba(255,255,255,0.3)")
            x += separator
            for w in minimized {
                let box = CGRect(x: x, y: frame.minY + 6, width: icon, height: icon - 4)
                s += thumbnail(w, kind: world.app(w.pid).kind, in: box)
                s += Self.icon(world.app(w.pid).kind, CGRect(x: box.maxX - 18, y: box.maxY - 18, width: 20, height: 20))
                x += icon + pad
            }
        }
        return s
    }

    /// A window drawn to fit `box`, keeping its proportions (a thumbnail).
    static func thumbnail(_ w: DemoWindow, kind: AppKind, in box: CGRect, active: Bool = false) -> String {
        let scale = min(box.width / w.frame.width, box.height / w.frame.height)
        let x = box.minX + (box.width - w.frame.width * scale) / 2
        let y = box.minY + (box.height - w.frame.height * scale) / 2
        return SVG.group(window(w, kind: kind, active: active), transform: "\(SVG.translate(x, y)) \(SVG.scale(scale))")
    }

    // MARK: Windows

    static let titleBar: CGFloat = 28

    /// One window at the origin: frame, title bar and its app's kind of content.
    static func window(_ w: DemoWindow, kind: AppKind, active: Bool) -> String {
        let size = w.frame.size
        let full = CGRect(origin: .zero, size: size)
        let dark = kind != .notes
        let body = dark ? "#1f2027" : "#fbfaf6"
        var s = SVG.rect(full, rx: 10, fill: body, extra: "stroke=\"rgba(255,255,255,0.14)\" stroke-width=\"1\"")
        let bar = dark ? "#2b2c34" : "#ece9e0"
        s += "<path d=\"M0 10a10 10 0 0 1 10-10h\(SVG.n(size.width - 20))a10 10 0 0 1 10 10v\(SVG.n(titleBar - 10))h-\(SVG.n(size.width))z\" fill=\"\(bar)\"/>"
        let lights = active ? ["#ff5f57", "#febc2e", "#28c840"] : Array(repeating: dark ? "#55565e" : "#c9c5b9", count: 3)
        for (i, c) in lights.enumerated() {
            s += SVG.circle(CGPoint(x: 16 + CGFloat(i) * 19, y: titleBar / 2), r: 6, fill: c)
        }
        let titleColor = dark ? (active ? "#e8e8ec" : "#9a9ba3") : (active ? "#3a3a3c" : "#8e8e93")
        let title = TextMetrics.truncateMiddle(w.title, maxWidth: size.width - 150, size: 12, weight: 600)
        s += SVG.text(title, x: size.width / 2, centeredIn: 0, height: titleBar, size: 12, weight: 600, fill: titleColor, anchor: .middle)
        let content = CGRect(x: 0, y: titleBar, width: size.width, height: size.height - titleBar)
        var rng = Seeded(UInt64(w.id))
        switch kind {
        case .browser: s += browser(content, w, &rng)
        case .editor: s += editor(content, &rng)
        case .terminal: s += terminal(content, w)
        case .notes: s += notes(content, w, &rng)
        case .mail: s += mail(content, &rng)
        case .music: s += music(content, &rng)
        }
        return s
    }

    private static func lines(_ x: CGFloat, _ y: CGFloat, width: CGFloat, count: Int, step: CGFloat, height: CGFloat = 6, fill: String, _ rng: inout Seeded) -> String {
        var s = ""
        for i in 0..<count {
            let w = width * (i == count - 1 ? rng.value(0.35...0.6) : rng.value(0.8...1))
            s += SVG.rect(CGRect(x: x, y: y + CGFloat(i) * step, width: w, height: height), rx: height / 2, fill: fill)
        }
        return s
    }

    private static func browser(_ c: CGRect, _ w: DemoWindow, _ rng: inout Seeded) -> String {
        var s = SVG.rect(CGRect(x: c.minX, y: c.minY, width: c.width, height: 30), fill: "#2b2c34")
        let field = CGRect(x: c.minX + 70, y: c.minY + 5, width: c.width - 140, height: 20)
        s += SVG.rect(field, rx: 6, fill: "#3a3b45")
        let host = ["forums.swift.org", "github.com", "news.ycombinator.com", "developer.apple.com", "breadbook.example"][Int(w.id) % 5]
        s += SVG.text(host, x: field.midX, centeredIn: field.minY, height: field.height, size: 11, fill: "#b8b9c2", anchor: .middle)
        let page = CGRect(x: c.minX + 28, y: c.minY + 50, width: c.width - 56, height: c.height - 60)
        let accent = rng.pick(["#ff9f0a", "#5ac8fa", "#ff6b8b", "#5ef08a", "#bf8cff"])
        s += SVG.rect(CGRect(x: page.minX, y: page.minY, width: page.width * 0.55, height: 14), rx: 4, fill: "#e8e8ec")
        if page.height > 160 {
            let hero = CGRect(x: page.minX, y: page.minY + 30, width: page.width, height: min(120, page.height * 0.35))
            s += SVG.rect(hero, rx: 8, fill: accent, extra: "opacity=\"0.75\"")
            s += SVG.circle(CGPoint(x: hero.midX, y: hero.midY), r: min(26, hero.height * 0.3), fill: "rgba(255,255,255,0.85)")
            s += "<path d=\"M\(SVG.n(hero.midX - 7)) \(SVG.n(hero.midY - 10))l18 10-18 10z\" fill=\"\(accent)\"/>"
            let top = hero.maxY + 18
            s += lines(page.minX, top, width: page.width, count: max(1, min(8, Int((page.maxY - top) / 16))), step: 16, fill: "#5a5b66", &rng)
        } else {
            s += lines(page.minX, page.minY + 28, width: page.width, count: max(1, Int((page.height - 28) / 16)), step: 16, fill: "#5a5b66", &rng)
        }
        return s
    }

    private static func editor(_ c: CGRect, _ rng: inout Seeded) -> String {
        let side: CGFloat = min(150, c.width * 0.26)
        var s = SVG.rect(CGRect(x: c.minX, y: c.minY, width: side, height: c.height), fill: "#191a20")
        s += lines(c.minX + 16, c.minY + 16, width: side - 40, count: max(1, Int((c.height - 24) / 20)), step: 20, height: 5, fill: "#4a4c58", &rng)
        let colors = ["#ff7ab2", "#7ee0ff", "#ffd166", "#b4f0a8", "#c3a6ff", "#8c8fa1"]
        var y = c.minY + 18
        var indent: CGFloat = 0
        while y < c.maxY - 14 {
            var x = c.minX + side + 18 + indent
            s += SVG.rect(CGRect(x: c.minX + side + 4, y: y, width: 8, height: 5), rx: 2.5, fill: "#3c3e4a")
            for _ in 0..<Int(rng.value(1...4.9)) {
                let w = rng.value(18...70)
                guard x + w < c.maxX - 16 else { break }
                s += SVG.rect(CGRect(x: x, y: y, width: w, height: 6), rx: 3, fill: rng.pick(colors))
                x += w + 7
            }
            y += 17
            indent = rng.pick([0, 18, 18, 36, indent])
        }
        return s
    }

    private static func terminal(_ c: CGRect, _ w: DemoWindow) -> String {
        var s = SVG.rect(c.insetBy(dx: 0.5, dy: 0), fill: "#0d0e12")
        let script: [(String, String)] = switch w.id {
        case 31: [
            ("$ swift test", "#e8e8ec"), ("Building for debugging...", "#8c8fa1"),
            ("✔ Suite SwitcherMachineTests passed", "#5ef08a"), ("✔ Suite TileLayoutTests passed", "#5ef08a"),
            ("✔ Suite PinBoardTests passed", "#5ef08a"), ("✔ 81 tests passed after 0.004 seconds", "#5ef08a"),
            ("$ just release minor", "#e8e8ec"), ("Release v0.2.0 (minor after v0.1.0)", "#8c8fa1"), ("$ ▌", "#e8e8ec"),
        ]
        case 32: [
            ("  PID  COMMAND      %CPU  MEM", "#7ee0ff"), ("  412  WindowServer  9.1  1.2G", "#e8e8ec"),
            ("  733  Browser      6.4  2.3G", "#e8e8ec"), ("  901  Editor       3.2  880M", "#e8e8ec"),
            ("  644  CmdThat      0.0  31M", "#5ef08a"), ("  577  Music        0.8  210M", "#e8e8ec"),
        ]
        default: [
            ("$ git log --oneline -3", "#e8e8ec"), ("f81fc64 feat: pin windows to slots", "#ffd166"),
            ("45858bc feat: tile tagged windows", "#ffd166"), ("ffade98 build: add a justfile", "#ffd166"), ("$ ▌", "#e8e8ec"),
        ]
        }
        var y = c.minY + 22
        for (line, color) in script where y < c.maxY - 6 {
            let text = TextMetrics.truncateTail(line, maxWidth: (c.width - 28) * 1.55, size: 12)
            s += SVG.text(text, x: c.minX + 14, y: y, size: 12, fill: color, mono: true)
            y += 18
        }
        return s
    }

    private static func notes(_ c: CGRect, _ w: DemoWindow, _ rng: inout Seeded) -> String {
        var s = SVG.text(w.title, x: c.minX + 22, y: c.minY + 34, size: 17, weight: 700, fill: "#2c2c2e")
        let items = w.id == 41
            ? ["Tag v0.1.0", "Notarize the app", "Update the cask", "Record the demo", "Write release notes"]
            : ["Flour", "Butter", "Coffee beans", "Lemons"]
        var y = c.minY + 62
        for (i, item) in items.enumerated() where y < c.maxY - 10 {
            let done = w.id == 41 && i < 2
            s += SVG.circle(CGPoint(x: c.minX + 30, y: y - 4), r: 6.5, fill: done ? "#ffcc33" : "none", extra: "stroke=\"\(done ? "#e0a800" : "#b8b3a3")\" stroke-width=\"1.5\"")
            s += SVG.text(item, x: c.minX + 46, y: y, size: 13, fill: done ? "#9a968a" : "#2c2c2e", extra: done ? "text-decoration=\"line-through\"" : "")
            y += 26
        }
        _ = rng.next()
        return s
    }

    private static func mail(_ c: CGRect, _ rng: inout Seeded) -> String {
        let list = min(230, c.width * 0.42)
        var s = SVG.rect(CGRect(x: c.minX + list, y: c.minY, width: 1, height: c.height), fill: "#33343d")
        var y = c.minY + 12
        var i = 0
        while y < c.maxY - 50 {
            if i == 0 { s += SVG.rect(CGRect(x: c.minX + 6, y: y - 6, width: list - 12, height: 54), rx: 6, fill: "#0a84ff", extra: "opacity=\"0.85\"") }
            if i < 3 { s += SVG.circle(CGPoint(x: c.minX + 16, y: y + 6), r: 4, fill: i == 0 ? "#fff" : "#0a84ff") }
            s += SVG.rect(CGRect(x: c.minX + 28, y: y + 2, width: rng.value(60...110), height: 7), rx: 3.5, fill: "#e8e8ec")
            s += lines(c.minX + 28, y + 18, width: list - 50, count: 2, step: 12, height: 5, fill: i == 0 ? "rgba(255,255,255,0.6)" : "#5a5b66", &rng)
            y += 60
            i += 1
        }
        s += SVG.rect(CGRect(x: c.minX + list + 24, y: c.minY + 22, width: (c.width - list) * 0.5, height: 12), rx: 4, fill: "#e8e8ec")
        s += lines(c.minX + list + 24, c.minY + 52, width: c.width - list - 48, count: max(1, Int((c.height - 70) / 16)), step: 16, fill: "#5a5b66", &rng)
        return s
    }

    private static func music(_ c: CGRect, _ rng: inout Seeded) -> String {
        var s = ""
        let art = min(c.height - 90, c.width * 0.45)
        let box = CGRect(x: c.minX + 22, y: c.minY + 22, width: art, height: art)
        s += SVG.rect(box, rx: 8, fill: "url(#g-music)")
        s += SVG.circle(CGPoint(x: box.midX, y: box.midY), r: art * 0.28, fill: "rgba(0,0,0,0.25)")
        s += SVG.circle(CGPoint(x: box.midX, y: box.midY), r: art * 0.06, fill: "#fff")
        let tx = box.maxX + 22
        s += SVG.text("Deep Focus", x: tx, y: box.minY + 20, size: 15, weight: 700, fill: "#e8e8ec")
        s += SVG.text("Lo-fi beats · 2h 14m", x: tx, y: box.minY + 40, size: 11, fill: "#8c8fa1")
        s += lines(tx, box.minY + 64, width: c.maxX - tx - 22, count: max(1, Int((art - 64) / 18)), step: 18, height: 5, fill: "#4a4c58", &rng)
        let bar = CGRect(x: c.minX + 22, y: c.maxY - 34, width: c.width - 44, height: 4)
        s += SVG.rect(bar, rx: 2, fill: "#3a3b45")
        s += SVG.rect(CGRect(x: bar.minX, y: bar.minY, width: bar.width * 0.38, height: 4), rx: 2, fill: "#ff6b8b")
        return s
    }
}
