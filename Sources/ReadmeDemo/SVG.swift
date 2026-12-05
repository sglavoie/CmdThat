import CoreGraphics
import Foundation

/// Small helpers for writing SVG by hand. Every number goes through `n`, so the output is the
/// same on every machine and `readme_media.sh --check` can compare it byte for byte.
enum SVG {
    /// A number with at most two decimals and no trailing zeros.
    static func n(_ x: CGFloat) -> String {
        let r = (x * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        var s = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(r))
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func rect(_ r: CGRect, rx: CGFloat = 0, fill: String, extra: String = "") -> String {
        let corner = rx > 0 ? " rx=\"\(n(rx))\"" : ""
        return "<rect x=\"\(n(r.minX))\" y=\"\(n(r.minY))\" width=\"\(n(r.width))\" height=\"\(n(r.height))\"\(corner) fill=\"\(fill)\"\(extra.isEmpty ? "" : " " + extra)/>"
    }

    static func circle(_ c: CGPoint, r: CGFloat, fill: String, extra: String = "") -> String {
        "<circle cx=\"\(n(c.x))\" cy=\"\(n(c.y))\" r=\"\(n(r))\" fill=\"\(fill)\"\(extra.isEmpty ? "" : " " + extra)/>"
    }

    enum Anchor: String { case start, middle, end }

    /// Text whose baseline sits at `y`.
    static func text(
        _ s: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: Int = 400, fill: String,
        anchor: Anchor = .start, mono: Bool = false, extra: String = ""
    ) -> String {
        var attrs = "x=\"\(n(x))\" y=\"\(n(y))\" font-size=\"\(n(size))\""
        if weight != 400 { attrs += " font-weight=\"\(weight)\"" }
        if anchor != .start { attrs += " text-anchor=\"\(anchor.rawValue)\"" }
        if mono { attrs += " class=\"mono\"" }
        if !extra.isEmpty { attrs += " " + extra }
        return "<text \(attrs) fill=\"\(fill)\">\(esc(s))</text>"
    }

    /// Text vertically centered in a band from `top` of `height`.
    static func text(
        _ s: String, x: CGFloat, centeredIn top: CGFloat, height: CGFloat, size: CGFloat, weight: Int = 400,
        fill: String, anchor: Anchor = .start, mono: Bool = false, extra: String = ""
    ) -> String {
        text(s, x: x, y: top + height / 2 + size * 0.35, size: size, weight: weight, fill: fill, anchor: anchor, mono: mono, extra: extra)
    }

    static func group(_ content: String, transform: String? = nil, extra: String = "") -> String {
        var attrs = ""
        if let transform { attrs += " transform=\"\(transform)\"" }
        if !extra.isEmpty { attrs += " " + extra }
        return "<g\(attrs)>\(content)</g>"
    }

    static func translate(_ x: CGFloat, _ y: CGFloat) -> String { "translate(\(n(x)) \(n(y)))" }

    /// A scale transform, with four decimals: two would visibly misplace large drawings.
    static func scale(_ k: CGFloat) -> String {
        "scale(\(String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), Double(k))))"
    }

    static func use(_ id: String, _ r: CGRect, extra: String = "") -> String {
        "<use href=\"#\(id)\" x=\"\(n(r.minX))\" y=\"\(n(r.minY))\" width=\"\(n(r.width))\" height=\"\(n(r.height))\"\(extra.isEmpty ? "" : " " + extra)/>"
    }
}

/// Estimates how wide the system font draws a string, for laying out badges and truncating
/// titles. SVG cannot measure text before it is drawn, and README viewers fall back to other
/// sans-serif fonts anyway, so a per-character table is close enough.
enum TextMetrics {
    /// The system font's line height per point of size (SF Pro's ascender minus descender).
    static let lineHeight: CGFloat = 1.193

    static func width(_ s: String, size: CGFloat, weight: Int = 400) -> CGFloat {
        var em: CGFloat = 0
        for c in s {
            switch c {
            case " ": em += 0.27
            case "i", "l", "j", "'", ".", ",", ":", ";", "|", "!", "·": em += 0.25
            case "f", "t", "r", "(", ")", "/", "-": em += 0.36
            case "m", "w": em += 0.85
            case "M", "W", "—", "…", "⌥", "⇥", "⇧", "⌘": em += 0.9
            case "A"..."Z": em += 0.64
            case "0"..."9": em += 0.6
            case "a"..."z": em += 0.52
            default: em += 0.62
            }
        }
        return em * size * (weight >= 600 ? 1.05 : 1)
    }

    /// `s`, shortened in the middle with an ellipsis until it fits `maxWidth`.
    static func truncateMiddle(_ s: String, maxWidth: CGFloat, size: CGFloat, weight: Int = 400) -> String {
        guard width(s, size: size, weight: weight) > maxWidth else { return s }
        var chars = Array(s)
        while chars.count > 2 {
            chars.remove(at: chars.count / 2)
            let half = chars.count / 2
            let candidate = String(chars[..<half]) + "…" + String(chars[half...])
            if width(candidate, size: size, weight: weight) <= maxWidth { return candidate }
        }
        return "…"
    }

    /// `s`, shortened at the end with an ellipsis until it fits `maxWidth`.
    static func truncateTail(_ s: String, maxWidth: CGFloat, size: CGFloat, weight: Int = 400) -> String {
        guard width(s, size: size, weight: weight) > maxWidth else { return s }
        var chars = Array(s)
        while !chars.isEmpty {
            chars.removeLast()
            let candidate = String(chars) + "…"
            if width(candidate, size: size, weight: weight) <= maxWidth { return candidate }
        }
        return "…"
    }
}

/// The colors SwiftUI uses in dark mode, which the panels always use.
enum Palette {
    static let accent = "#0a84ff"
    static let teal = "#40c8e0"
    static let indigo = "#5e5ce6"
    static let orange = "#ff9f0a"
    static let red = "#ff453a"
    static let primary = "#ffffff"
    static let secondary = "rgba(235,235,245,0.6)"
}

/// A deterministic pseudo-random sequence, so window contents look varied but never change.
struct Seeded {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }

    /// A value in `range`.
    mutating func value(_ range: ClosedRange<CGFloat>) -> CGFloat {
        range.lowerBound + CGFloat(next() % 10_000) / 10_000 * (range.upperBound - range.lowerBound)
    }

    mutating func pick<T>(_ items: [T]) -> T { items[Int(next() % UInt64(items.count))] }
}
