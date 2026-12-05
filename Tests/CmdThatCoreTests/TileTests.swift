import CoreGraphics
import Testing
@testable import CmdThatCore

@Suite struct TileLayoutTests {
    let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)

    @Test func everyLayoutGivesOneFrameEachInsideTheRectWithoutOverlap() {
        for count in 1...TileMarks<Int>.maxCount {
            for layout in TileLayout.allCases {
                let frames = layout.frames(count: count, in: screen, gap: 8)
                #expect(frames.count == count, "\(layout) × \(count)")
                for (i, f) in frames.enumerated() {
                    #expect(screen.contains(f) && f.width > 0 && f.height > 0, "\(layout) × \(count) #\(i)")
                    for g in frames[(i + 1)...] {
                        #expect(f.intersection(g).isNull || f.intersection(g).isEmpty, "\(layout) × \(count) overlaps")
                    }
                }
            }
        }
    }

    @Test func halvesAndMainStack() {
        #expect(TileLayout.columns.frames(count: 2, in: screen) == [
            CGRect(x: 0, y: 0, width: 600, height: 800), CGRect(x: 600, y: 0, width: 600, height: 800),
        ])
        #expect(TileLayout.mainStack.frames(count: 3, in: screen) == [
            CGRect(x: 0, y: 0, width: 600, height: 800),
            CGRect(x: 600, y: 0, width: 600, height: 400), CGRect(x: 600, y: 400, width: 600, height: 400),
        ])
        #expect(TileLayout.center.frames(count: 1, in: screen) == [CGRect(x: 200, y: 0, width: 800, height: 800)])
    }

    @Test func gapsSurroundAndSeparateWindows() {
        let f = TileLayout.columns.frames(count: 2, in: screen, gap: 10)
        #expect(f == [CGRect(x: 10, y: 10, width: 585, height: 780), CGRect(x: 605, y: 10, width: 585, height: 780)])
    }

    @Test func gridStretchesAShortLastRowAndFollowsTheRectsOrigin() {
        let origin = CGRect(x: 100, y: -800, width: 1200, height: 800)
        let f = TileLayout.grid.frames(count: 5, in: origin)
        #expect(f.map(\.width) == [400, 400, 400, 600, 600])
        #expect(f.map(\.minY) == [-800, -800, -800, -400, -400])
        #expect(f[0].minX == 100)
    }

    @Test func optionsPerCount() {
        #expect(TileLayout.options(for: 0).isEmpty)
        #expect(TileLayout.options(for: 1).first == .maximize)
        #expect(TileLayout.options(for: 2).first == .columns)
        #expect(TileLayout.options(for: 3).first == .mainStack)
        #expect(TileLayout.options(for: 4).first == .grid)
    }
}

@Suite struct TileMarksTests {
    @Test func tagsInOrderAndRenumbersOnUntag() {
        var t = TileMarks<Int>()
        let tagged = t.toggle(7) && t.toggle(3) && t.toggle(9)
        #expect(tagged)
        #expect(t.number(of: 3) == 2)
        let untagged = t.toggle(7)
        #expect(untagged)
        #expect(t.order == [3, 9] && t.number(of: 9) == 2 && t.number(of: 7) == nil)
    }

    @Test func stopsAtTheLimit() {
        var t = TileMarks<Int>()
        for i in 0..<TileMarks<Int>.maxCount { t.toggle(i) }
        let overflow = t.toggle(99)
        #expect(overflow == false)
        #expect(t.order.count == TileMarks<Int>.maxCount)
    }

    @Test func cyclesLayoutsAndTaggingResetsToTheDefault() {
        var t = TileMarks<Int>()
        let empty = t.cycleLayout()
        #expect(empty == false) // nothing tagged
        t.toggle(1); t.toggle(2)
        #expect(t.layout(forCount: 2) == .columns)
        t.cycleLayout()
        #expect(t.layout(forCount: 2) == .rows)
        t.cycleLayout(); t.cycleLayout()
        #expect(t.layout(forCount: 2) == .columns) // wraps
        t.cycleLayout()
        t.toggle(3)
        #expect(t.layout(forCount: 3) == .mainStack)
    }

    @Test func focusesTheSelectedTileElseTheFirst() {
        var t = TileMarks<Int>()
        #expect(t.focusTarget(selected: 1) == nil)
        t.toggle(4); t.toggle(5)
        #expect(t.focusTarget(selected: 5) == 5)
        #expect(t.focusTarget(selected: 8) == 4)
        #expect(t.focusTarget(selected: nil) == 4)
    }
}

@Suite struct TileKeyTests {
    @Test func shiftTIsItsOwnCommandButOtherShiftedLettersAreNot() {
        #expect(KeyMapper.map(keyCode: KeyCode.t, shift: false, characters: "t") == .letter("t"))
        #expect(KeyMapper.map(keyCode: KeyCode.t, shift: true, characters: "T") == .letter("T"))
        #expect(KeyMapper.map(keyCode: KeyCode.t, shift: true, characters: nil) == .letter("T"))
        #expect(KeyMapper.map(keyCode: KeyCode.m, shift: true, characters: "M") == .letter("m"))
    }

    @Test func switcherTagsTheHighlightedWindowOrTheAppsFrontWindow() {
        var marks = SwitcherMarks()
        let a = SwitcherMarks.Target(id: 10, isMinimized: false)
        let b = SwitcherMarks.Target(id: 20, isMinimized: true)
        let fromRow = marks.handle(.letter("t"), pid: 1, window: nil, appWindow: a)
        let minimized = marks.handle(.letter("t"), pid: 2, window: b, appWindow: a) // minimized windows tile too
        #expect(fromRow && minimized)
        #expect(marks.tiles.order == [10, 20])
        let cycled = marks.handle(.letter("T"), pid: 2, window: b)
        #expect(cycled)
        #expect(marks.tiles.layout(forCount: 2) == .rows)
        #expect(!marks.isEmpty)
        let nothing = marks.handle(.letter("t"), pid: 1, window: nil, appWindow: nil)
        #expect(nothing == false)
    }

    @Test func switcherTileAndMinimizeOrCloseReplaceEachOther() {
        var marks = SwitcherMarks()
        let a = SwitcherMarks.Target(id: 10, isMinimized: false)
        _ = marks.handle(.letter("w"), pid: 1, window: a)
        _ = marks.handle(.letter("t"), pid: 1, window: a)
        #expect(marks.windows[10] == nil && marks.tiles.order == [10])
        _ = marks.handle(.letter("m"), pid: 1, window: a)
        #expect(marks.windows[10] == .minimize && marks.tiles.isEmpty)
    }

    @Test func overviewPlanTilesInTagOrderAndRaisesATile() {
        var m = OverviewMachine(isMinimized: [false, false, true], columns: 3)
        _ = m.handle(.letter("w")) // close 0
        _ = m.handle(.right); _ = m.handle(.right)
        let tag2 = m.handle(.letter("t"))
        #expect(tag2 == .changed)
        _ = m.handle(.left)
        _ = m.handle(.letter("t")) // tag 1
        _ = m.handle(.letter("T"))
        _ = m.handle(.left)
        #expect(m.plan() == OverviewPlan(close: [0], tile: [2, 1], layout: .rows, raise: 2))
        _ = m.handle(.letter("t")) // tagging the closing window replaces its mark
        #expect(m.marks.isEmpty)
        #expect(m.plan() == OverviewPlan(tile: [2, 1, 0], layout: .mainStack, raise: 0))
        _ = m.handle(.letter("q"))
        #expect(m.plan() == OverviewPlan(quitApp: true))
    }
}
