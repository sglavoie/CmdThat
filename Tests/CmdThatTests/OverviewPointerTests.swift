import SwiftUI
import Testing
@testable import CmdThat

@MainActor
@Test func emptyOverviewCellIsBackdrop() throws {
    var state = OverviewViewState()
    state.columns = 3
    state.cards = (1...5).map { id in
        .init(id: UInt32(id), title: "Window \(id)", isMinimized: false,
              thumbnail: nil, mark: nil, tile: nil, pin: nil)
    }
    var regions: [HoverRegion] = []
    let host = NSHostingView(rootView: FullScreenHUD(content: OverviewView(state: state)) { regions = $0 })
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    window.layoutIfNeeded()

    func card(_ id: UInt32) throws -> CGRect {
        try #require(regions.first { $0.kind == .item(.window(id)) }?.frame)
    }
    let topMiddle = try card(2), topRight = try card(3)
    let bottomLeft = try card(4), bottomMiddle = try card(5)
    let emptyCell = CGPoint(x: topRight.midX, y: bottomMiddle.midY)
    let betweenColumns = CGPoint(x: (bottomLeft.maxX + bottomMiddle.minX) / 2, y: bottomMiddle.midY)
    let betweenRows = CGPoint(x: topMiddle.midX, y: (topMiddle.maxY + bottomMiddle.minY) / 2)
    #expect(HoverRegion.hit(emptyCell, in: regions) == .backdrop)
    #expect(HoverRegion.hit(betweenColumns, in: regions) == .gap)
    #expect(HoverRegion.hit(betweenRows, in: regions) == .gap)
}
