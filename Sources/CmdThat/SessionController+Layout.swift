import AppKit
import CmdThatCore

extension SessionController {
    /// The tile row's estimated height: icon, name line and padding, as `SwitcherView.tile` draws them.
    func switcherTileHeight(_ tileWidth: CGFloat) -> CGFloat {
        tileWidth * 0.62 + 4 + (11 * Self.lineHeight).rounded(.up) + 12
    }

    /// Where the tile row starts: centered in the top quarter of the screen.
    func switcherRowTop(tileWidth: CGFloat, screen: NSScreen) -> CGFloat {
        max(14, (screen.frame.height / 8 - switcherTileHeight(tileWidth) / 2).rounded(.down))
    }

    /// The list's font, width and row count for the room between the tile row and the screen's bottom.
    func switcherListLayout(rowCount: Int, tileWidth: CGFloat, screen: NSScreen, roomForTiles: Bool) -> SwitcherListLayout {
        let listTop = switcherRowTop(tileWidth: tileWidth, screen: screen) + switcherTileHeight(tileWidth) + SwitcherView.rowToListSpacing
        var bottomMargin: CGFloat = 32 + SwitcherView.rowToListSpacing + (11 * Self.lineHeight).rounded(.up) // + the key hint
        if roomForTiles { bottomMargin += Self.tilePreviewHeight + SwitcherView.rowToListSpacing }
        return SwitcherListLayout(
            rowCount: rowCount,
            availableHeight: screen.frame.height - listTop - bottomMargin,
            maxWidth: (screen.frame.width * 0.8).rounded(.down),
            lineHeight: Self.lineHeight
        )
    }

    /// The system font's line height per point of size.
    static let lineHeight: CGFloat = {
        let f = NSFont.systemFont(ofSize: 100)
        return (f.ascender - f.descender + f.leading) / 100
    }()


    /// The overview's card width: as large as lets every card fit on the screen, with room for
    /// the tile preview below the grid when asked.
    func overviewCardWidth(count: Int, columns: Int, screen: NSScreen, roomForTiles: Bool) -> CGFloat {
        // The panel fills the screen; the cards may use most of it.
        let frame = screen.frame
        let spacing: CGFloat = 10, chrome: CGFloat = 12 // card padding on both sides
        let rows = max(1, (count + columns - 1) / columns)
        let reserved: CGFloat = roomForTiles ? Self.tilePreviewHeight + 12 : 0
        let byWidth = (frame.width * 0.9 - 32) / CGFloat(columns) - spacing - chrome
        let byHeight = ((frame.height * 0.85 - 90 - reserved) / CGFloat(rows) - spacing - 30 - chrome) / 0.625
        return max(120, min(560, byWidth, byHeight)).rounded(.down)
    }
}
