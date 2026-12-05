import CoreGraphics

/// Sizes the switcher's window list: the largest title font, between `minFont` and `maxFont`,
/// at which every window fits in the height available below the app row. When even the
/// smallest font cannot fit them all, the list shows as many rows as fit and scrolls.
///
/// Every dimension of the list scales with the title font; at `minFont` it matches the
/// original fixed design (13pt titles, 11pt header, 460pt wide).
public struct SwitcherListLayout: Equatable {
    public static let minFont: CGFloat = 13
    public static let maxFont: CGFloat = 32
    static let baseWidth: CGFloat = 460

    /// Title font size, in points.
    public let fontSize: CGFloat
    /// How many window rows are shown at once.
    public let maxVisibleRows: Int
    /// List width, in points.
    public let width: CGFloat

    /// The ratio of every list dimension to the original 13pt design.
    public var scale: CGFloat { fontSize / Self.minFont }

    /// - Parameters:
    ///   - rowCount: windows the selected app has.
    ///   - availableHeight: room for the list, header included.
    ///   - maxWidth: the widest the list may be.
    ///   - lineHeight: a text line's height per point of font size (the font's ascender,
    ///     descender and leading over its size).
    public init(rowCount: Int, availableHeight: CGFloat, maxWidth: CGFloat, lineHeight: CGFloat) {
        let n = max(0, rowCount)
        var font = Self.maxFont
        while font > Self.minFont, Self.height(rows: n, moreLines: 0, font: font, lineHeight: lineHeight) > availableHeight {
            font -= 0.5
        }
        font = max(Self.minFont, font)
        var rows = n
        if Self.height(rows: n, moreLines: 0, font: font, lineHeight: lineHeight) > availableHeight {
            // Scrolling: leave room for the "more" lines above and below.
            rows = 1
            while rows < n, Self.height(rows: rows + 1, moreLines: 2, font: font, lineHeight: lineHeight) <= availableHeight {
                rows += 1
            }
        }
        fontSize = font
        maxVisibleRows = rows
        width = min(maxWidth, (Self.baseWidth * font / Self.minFont).rounded(.down))
    }

    /// The list's height, mirroring `SwitcherView.windowList`: 2pt stack spacing between
    /// items; a header in 11/13 of the title font with 2pt (scaled) below it; rows of the
    /// title font with 5pt (scaled) above and below; "more" lines like the header.
    public static func height(rows: Int, moreLines: Int, font: CGFloat, lineHeight: CGFloat) -> CGFloat {
        let s = font / minFont
        let small = (11 * s * lineHeight).rounded(.up)
        let header = small + 2 * s
        let row = (font * lineHeight).rounded(.up) + 10 * s
        let items = 1 + rows + moreLines
        return header + CGFloat(rows) * row + CGFloat(moreLines) * small + CGFloat(max(0, items - 1)) * 2
    }
}
