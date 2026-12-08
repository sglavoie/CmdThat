import SwiftUI
import Testing
@testable import CmdThat

@MainActor
@Test func emptySpaceBesideSwitcherAppsIsBackdrop() throws {
    var state = SwitcherViewState()
    let icon = NSImage(size: NSSize(width: 32, height: 32))
    state.apps = [
        .init(id: 1, name: "TextEdit", icon: icon, windowCount: 1, isHidden: false),
        .init(id: 2, name: "Finder", icon: icon, windowCount: 1, isHidden: false),
    ]
    state.selectedApp = 2
    state.listedApp = 2
    state.expandedAppName = "Finder"
    state.windows = [.init(id: 3, title: "Downloads", isMinimized: false)]

    var regions: [HoverRegion] = []
    let host = NSHostingView(rootView: FullScreenHUD(content: SwitcherView(state: state)) { regions = $0 })
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    window.layoutIfNeeded()

    let left = try #require(regions.first { $0.kind == .item(.app(1)) }?.frame)
    let right = try #require(regions.first { $0.kind == .item(.app(2)) }?.frame)
    let row = try #require(regions.first { $0.kind == .item(.window(3)) }?.frame)
    try #require(right.maxX < row.maxX)
    let besideApps = CGPoint(x: (right.maxX + row.maxX) / 2, y: right.midY)
    let betweenApps = CGPoint(x: (left.maxX + right.minX) / 2, y: right.midY)
    let belowApps = CGPoint(x: right.midX, y: right.maxY + SwitcherView.rowToListSpacing / 2)
    #expect(HoverRegion.hit(besideApps, in: regions) == .backdrop)
    #expect(HoverRegion.hit(betweenApps, in: regions) == .gap)
    #expect(HoverRegion.hit(belowApps, in: regions) == .gap)
}
