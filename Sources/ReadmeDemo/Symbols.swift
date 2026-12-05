import CoreGraphics

/// Vector stand-ins for the SF Symbols the panels use (SVG cannot draw SF Symbols).
enum Symbols {
    /// `n.circle.fill`: a filled circle with a white number.
    static func numberCircle(_ n: Int, center c: CGPoint, diameter d: CGFloat, color: String) -> String {
        SVG.circle(c, r: d / 2, fill: color) +
            SVG.text("\(n)", x: c.x, centeredIn: c.y - d / 2, height: d, size: d * 0.62, weight: 700, fill: "#fff", anchor: .middle)
    }

    /// `power.circle.fill` in white on red.
    static func powerCircle(center c: CGPoint, diameter d: CGFloat) -> String {
        let r = d * 0.24
        let start = CGPoint(x: c.x - r * 0.62, y: c.y - r * 0.78)
        let end = CGPoint(x: c.x + r * 0.62, y: c.y - r * 0.78)
        return SVG.circle(c, r: d / 2 + 1, fill: "#fff") + SVG.circle(c, r: d / 2, fill: Palette.red) +
            "<path d=\"M\(SVG.n(start.x)) \(SVG.n(start.y))A\(SVG.n(r)) \(SVG.n(r)) 0 1 0 \(SVG.n(end.x)) \(SVG.n(end.y))M\(SVG.n(c.x)) \(SVG.n(c.y - r * 1.25))v\(SVG.n(r * 1.1))\" stroke=\"#fff\" stroke-width=\"\(SVG.n(d * 0.1))\" fill=\"none\" stroke-linecap=\"round\"/>"
    }

    /// `macwindow` (or `minus.rectangle` when minimized), in a box about one em square.
    static func window(minimized: Bool, in box: CGRect, color: String) -> String {
        let r = CGRect(x: box.minX + box.width * 0.06, y: box.midY - box.height * 0.36, width: box.width * 0.88, height: box.height * 0.72)
        let stroke = SVG.n(max(1, box.height * 0.08))
        var s = SVG.rect(r, rx: box.height * 0.12, fill: "none", extra: "stroke=\"\(color)\" stroke-width=\"\(stroke)\"")
        if minimized {
            s += "<path d=\"M\(SVG.n(r.minX + r.width * 0.3)) \(SVG.n(r.midY))h\(SVG.n(r.width * 0.4))\" stroke=\"\(color)\" stroke-width=\"\(stroke)\" stroke-linecap=\"round\"/>"
        } else {
            // The title bar's three dots.
            for i in 0..<3 {
                s += SVG.circle(CGPoint(x: r.minX + r.height * (0.2 + 0.13 * CGFloat(i)), y: r.minY + r.height * 0.2), r: max(0.6, r.height * 0.05), fill: color)
            }
        }
        return s
    }

    /// `minus.rectangle.fill`, the minimized mark on an overview card.
    static func minimizedFill(in box: CGRect, color: String) -> String {
        let r = CGRect(x: box.minX, y: box.midY - box.height * 0.38, width: box.width, height: box.height * 0.76)
        return SVG.rect(r, rx: box.height * 0.14, fill: color) +
            SVG.rect(CGRect(x: r.minX + r.width * 0.28, y: r.midY - 1, width: r.width * 0.44, height: 2), rx: 1, fill: "#000", extra: "opacity=\"0.55\"")
    }

    enum Glyph { case pin, tile(Int), minimize, close, power }

    /// A glyph about one em tall at `size`, its left edge at `x`, centered on `cy`, drawn in white
    /// on a capsule of `color` (the cut-outs show the capsule's color). Returns the drawing and its width.
    static func glyph(_ glyph: Glyph, x: CGFloat, cy: CGFloat, size: CGFloat, color: String) -> (String, CGFloat) {
        let d = size * 1.02
        let c = CGPoint(x: x + d / 2, y: cy)
        switch glyph {
        case .tile(let n):
            return (SVG.circle(c, r: d / 2, fill: "#fff") +
                SVG.text("\(n)", x: c.x, centeredIn: cy - d / 2, height: d, size: d * 0.66, weight: 800, fill: color, anchor: .middle), d)
        case .minimize:
            return (SVG.circle(c, r: d / 2, fill: "#fff") +
                SVG.rect(CGRect(x: c.x - d * 0.26, y: c.y - d * 0.06, width: d * 0.52, height: d * 0.12), rx: d * 0.06, fill: color), d)
        case .close:
            let k = d * 0.2
            return (SVG.circle(c, r: d / 2, fill: "#fff") +
                "<path d=\"M\(SVG.n(c.x - k)) \(SVG.n(c.y - k))l\(SVG.n(2 * k)) \(SVG.n(2 * k))m0 -\(SVG.n(2 * k))l-\(SVG.n(2 * k)) \(SVG.n(2 * k))\" stroke=\"\(color)\" stroke-width=\"\(SVG.n(d * 0.12))\" stroke-linecap=\"round\"/>", d)
        case .power:
            return (powerCircle(center: c, diameter: d), d)
        case .pin:
            // A push pin leaning right: round head, a collar, and the needle.
            let w = size * 0.72
            let px = x + w / 2
            let top = cy - size * 0.5
            let s = "<g fill=\"#fff\">" +
                SVG.rect(CGRect(x: px - w * 0.32, y: top, width: w * 0.64, height: size * 0.42), rx: w * 0.12, fill: "#fff") +
                SVG.rect(CGRect(x: px - w * 0.5, y: top + size * 0.4, width: w, height: size * 0.14), rx: size * 0.07, fill: "#fff") +
                SVG.rect(CGRect(x: px - size * 0.04, y: top + size * 0.5, width: size * 0.08, height: size * 0.45), fill: "#fff") +
                "</g>"
            return (s, w)
        }
    }

    /// A SwiftUI `Label(text, systemImage:)` on a capsule, as the panels' badges draw it.
    /// - Returns: the drawing, with its top-left corner at `origin`, and its size.
    static func capsule(
        _ text: String, glyph: Glyph, color: String, fontSize f: CGFloat,
        hpad: CGFloat, vpad: CGFloat, at origin: CGPoint
    ) -> (String, CGSize) {
        let size = measureCapsule(text, fontSize: f, hpad: hpad, vpad: vpad, glyph: glyph)
        let frame = CGRect(origin: origin, size: size)
        var s = SVG.rect(frame, rx: size.height / 2, fill: color)
        let (g, gw) = Symbols.glyph(glyph, x: origin.x + hpad, cy: frame.midY, size: f, color: color)
        s += g
        s += SVG.text(text, x: origin.x + hpad + gw + f * 0.36, centeredIn: frame.minY, height: frame.height, size: f, weight: 600, fill: "#fff")
        return (s, size)
    }

    static func measureCapsule(_ text: String, fontSize f: CGFloat, hpad: CGFloat, vpad: CGFloat, glyph: Glyph) -> CGSize {
        let gw: CGFloat = if case .pin = glyph { f * 0.72 } else { f * 1.02 }
        let width = hpad + gw + f * 0.36 + TextMetrics.width(text, size: f, weight: 600) + hpad
        return CGSize(width: width.rounded(), height: (f * TextMetrics.lineHeight + 2 * vpad).rounded())
    }
}
