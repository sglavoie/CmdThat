import CoreGraphics
import Testing
@testable import CmdThatCore

@Suite struct KeyMapperTests {
    @Test func navigationKeys() {
        #expect(KeyMapper.map(keyCode: KeyCode.tab, shift: false, characters: "\t") == .tab(reverse: false))
        #expect(KeyMapper.map(keyCode: KeyCode.tab, shift: true, characters: nil) == .tab(reverse: true))
        #expect(KeyMapper.map(keyCode: KeyCode.up, shift: false, characters: nil) == .up)
        #expect(KeyMapper.map(keyCode: KeyCode.escape, shift: false, characters: nil) == .escape)
    }

    @Test func graveByPositionOrCharacter() {
        #expect(KeyMapper.map(keyCode: KeyCode.grave, shift: false, characters: nil) == .grave(reverse: false))
        #expect(KeyMapper.map(keyCode: 10, shift: true, characters: "`") == .grave(reverse: true))
        #expect(KeyMapper.isGrave(keyCode: 10, characters: "§") == false)
    }

    @Test func lettersFollowLayoutCharactersThenFallBackToPosition() {
        // Characters from the layout win over the key position (e.g. AZERTY puts W elsewhere).
        #expect(KeyMapper.map(keyCode: 6, shift: false, characters: "w") == .letter("w"))
        #expect(KeyMapper.map(keyCode: KeyCode.m, shift: true, characters: "M") == .letter("m"))
        // With no usable characters, the ANSI position decides.
        #expect(KeyMapper.map(keyCode: KeyCode.q, shift: false, characters: nil) == .letter("q"))
        #expect(KeyMapper.map(keyCode: KeyCode.q, shift: false, characters: "й") == .letter("q"))
        #expect(KeyMapper.map(keyCode: KeyCode.w, shift: false, characters: "∑") == .letter("w"))
        #expect(KeyMapper.map(keyCode: 99, shift: false, characters: nil) == .other)
    }

    @Test func dUsesPhysicalPosition() {
        #expect(KeyMapper.map(keyCode: KeyCode.d, shift: false, characters: "e") == .letter("d"))
    }

    @Test func dvorakPunctuationDoesNotTriggerQuitOrClose() {
        #expect(KeyMapper.map(keyCode: KeyCode.q, shift: false, characters: "'") == .other)
        #expect(KeyMapper.map(keyCode: KeyCode.w, shift: false, characters: ",") == .other)
    }

    @Test func lithuanianQuitAndCloseFollowTheLayout() {
        #expect(KeyMapper.map(keyCode: KeyCode.q, shift: false, characters: "ą") == .other)
        #expect(KeyMapper.map(keyCode: KeyCode.w, shift: false, characters: "ž") == .other)
        #expect(KeyMapper.map(keyCode: 42, shift: false, characters: "q") == .letter("q"))
        #expect(KeyMapper.map(keyCode: 30, shift: false, characters: "w") == .letter("w"))
    }

    @Test func vimKeysMoveLikeArrows() {
        #expect(KeyMapper.map(keyCode: KeyCode.h, shift: false, characters: "h") == .left)
        #expect(KeyMapper.map(keyCode: KeyCode.j, shift: false, characters: "j") == .down)
        #expect(KeyMapper.map(keyCode: KeyCode.k, shift: true, characters: "K") == .up)
        #expect(KeyMapper.map(keyCode: KeyCode.l, shift: false, characters: "l") == .right)
        // By position when the layout gives no usable character (alt turns h into ˙).
        #expect(KeyMapper.map(keyCode: KeyCode.h, shift: false, characters: "˙") == .left)
        #expect(KeyMapper.map(keyCode: KeyCode.l, shift: false, characters: nil) == .right)
        // H no longer minimizes in the overview; it moves.
        var m = OverviewMachine(isMinimized: [false, false], columns: 2, selected: 1)
        #expect(m.handle(KeyMapper.map(keyCode: KeyCode.h, shift: false, characters: "h")) == .changed)
        #expect(m.selected == 0 && m.marks.isEmpty)
        #expect(m.handle(.letter("h")) == .unchanged)
    }
}

@Suite struct SwitcherMachineTests {
    @Test func noAppsMeansNoSession() {
        #expect(SwitcherMachine(windowCounts: []) == nil)
    }

    @Test func startsOnPreviousAppOrLastWhenReversed() {
        #expect(SwitcherMachine(windowCounts: [1, 2, 3], bottomWindowCounts: [1])!.selection == .app(1))
        #expect(SwitcherMachine(windowCounts: [1, 2, 3], reverse: true)!.selection == .app(2))
        #expect(SwitcherMachine(windowCounts: [1])!.selection == .app(0))
    }

    @Test func startsAtTheTopRowHeadWhenTheFrontmostAppWasRemoved() {
        for reverse in [false, true] {
            let m = SwitcherMachine(windowCounts: [1, 2, 3], bottomWindowCounts: [1],
                                    reverse: reverse, frontmostInTopRow: false)!
            #expect(m.selection == .app(0))
        }
    }

    @Test func startsInTheBottomRowWhenEveryAppWasRemoved() {
        let counts = [1, 2, 3]
        let forward = SwitcherMachine(windowCounts: [], bottomWindowCounts: counts, frontmostInTopRow: false)!
        let reverse = SwitcherMachine(windowCounts: [], bottomWindowCounts: counts, reverse: true,
                                      frontmostInTopRow: false)!
        #expect(forward.selection == .app(1, row: .bottom))
        #expect(reverse.selection == .app(2, row: .bottom))
    }

    @Test func quickTapUsesTheMostRecentEligibleTopRowApp() {
        let mixed = SwitcherMachine(windowCounts: [1, 2, 3], bottomWindowCounts: [1],
                                    frontmostInTopRow: false)!
        #expect(mixed.quickTapAppIndex(frontmostAppIndex: nil) == 0)
        #expect(mixed.quickTapAppIndex(frontmostAppIndex: 0) == 1)
        #expect(mixed.quickTapAppIndex(frontmostAppIndex: 1) == 0)
        let reverse = SwitcherMachine(windowCounts: [1, 2, 3], bottomWindowCounts: [1], reverse: true)!
        #expect(reverse.quickTapAppIndex(frontmostAppIndex: 0) == 2)
        #expect(reverse.quickTapAppIndex(frontmostAppIndex: nil) == 0)
        let onlyFrontmost = SwitcherMachine(windowCounts: [1], bottomWindowCounts: [1])!
        #expect(onlyFrontmost.quickTapAppIndex(frontmostAppIndex: 0) == nil)
        let allRemoved = SwitcherMachine(windowCounts: [], bottomWindowCounts: [1])!
        #expect(allRemoved.quickTapAppIndex(frontmostAppIndex: nil) == nil)
    }

    @Test func tabWrapsBothWays() {
        var m = SwitcherMachine(windowCounts: [1, 1, 1])!
        #expect(m.handle(.tab(reverse: false)) == .changed)
        #expect(m.selection == .app(2))
        _ = m.handle(.tab(reverse: false))
        #expect(m.selection == .app(0))
        _ = m.handle(.tab(reverse: true))
        #expect(m.selection == .app(2))
    }

    @Test func drillDownAndBackUp() {
        var m = SwitcherMachine(windowCounts: [1, 3])!
        _ = m.handle(.down)
        #expect(m.selection == .window(app: 1, window: 0))
        _ = m.handle(.down); _ = m.handle(.down)
        #expect(m.selection == .window(app: 1, window: 2))
        #expect(m.handle(.down) == .unchanged)
        _ = m.handle(.up); _ = m.handle(.up)
        #expect(m.selection == .window(app: 1, window: 0))
        _ = m.handle(.up)
        #expect(m.selection == .app(1))
        #expect(m.handle(.up) == .unchanged)
    }

    @Test func downOnWindowlessAppDoesNothing() {
        var m = SwitcherMachine(windowCounts: [1, 0])!
        #expect(m.handle(.down) == .unchanged)
        #expect(m.selection == .app(1))
    }

    @Test func leftRightKeepTheListOpenWhenPossible() {
        var m = SwitcherMachine(windowCounts: [2, 3, 0, 1])!
        _ = m.handle(.down); _ = m.handle(.down)
        #expect(m.selection == .window(app: 1, window: 1))
        _ = m.handle(.left)
        #expect(m.selection == .window(app: 0, window: 0))
        _ = m.handle(.left) // wraps to app 3, which has a window
        #expect(m.selection == .window(app: 3, window: 0))
        _ = m.handle(.left) // app 2 has no windows: falls back to the app row
        #expect(m.selection == .app(2))
        _ = m.handle(.right) // collapsed now, so stays at app level
        #expect(m.selection == .app(3))
    }

    @Test func tabCollapsesTheWindowList() {
        var m = SwitcherMachine(windowCounts: [2, 2, 2])!
        _ = m.handle(.down)
        _ = m.handle(.tab(reverse: false))
        #expect(m.selection == .app(2))
    }

    @Test func graveTogglesRowsWithoutSteppingWindows() {
        for reverse in [false, true] {
            let grave = SessionKey.grave(reverse: reverse)
            var m = SwitcherMachine(windowCounts: [3, 3], bottomWindowCounts: [3])!
            #expect(m.handle(grave) == .changed)
            #expect(m.selection == .app(0, row: .bottom))
            #expect(m.handle(grave) == .changed)
            #expect(m.selection == .app(0))

            _ = m.handle(.down)
            #expect(m.selection == .window(app: 0, window: 0))
            #expect(m.handle(grave) == .changed)
            #expect(m.selection == .app(0, row: .bottom))
            _ = m.handle(.up)
            #expect(m.selection == .window(app: 0, window: 0, row: .bottom))
            #expect(m.handle(grave) == .changed)
            #expect(m.selection == .app(0))

            var singleRow = SwitcherMachine(windowCounts: [1, 3])!
            #expect(singleRow.handle(grave) == .unchanged)
            #expect(singleRow.selection == .app(1))
            _ = singleRow.handle(.down)
            #expect(singleRow.handle(grave) == .unchanged)
            #expect(singleRow.selection == .window(app: 1, window: 0))
            _ = singleRow.point(at: nil)
            #expect(singleRow.handle(grave) == .unchanged)
            #expect(!singleRow.hasSelection && singleRow.selection == .window(app: 1, window: 0))
        }
    }

    @Test func bottomRowMirrorsVerticalNavigationAndKeepsHorizontalNavigation() {
        var m = SwitcherMachine(windowCounts: [], bottomWindowCounts: [2, 2])!
        #expect(m.handle(.grave(reverse: false)) == .unchanged)
        #expect(m.handle(.down) == .unchanged)
        _ = m.handle(.up)
        #expect(m.selection == .window(app: 1, window: 0, row: .bottom))
        _ = m.handle(.up)
        #expect(m.selection == .window(app: 1, window: 1, row: .bottom))
        #expect(m.handle(.up) == .unchanged)
        _ = m.handle(.down)
        #expect(m.selection == .window(app: 1, window: 0, row: .bottom))
        _ = m.handle(.left)
        #expect(m.selection == .window(app: 0, window: 0, row: .bottom))
        _ = m.handle(.right)
        #expect(m.selection == .window(app: 1, window: 0, row: .bottom))
        _ = m.handle(.down)
        #expect(m.selection == .app(1, row: .bottom))
        _ = m.handle(.up)
        _ = m.handle(.tab(reverse: false))
        #expect(m.selection == .app(0, row: .bottom))
        _ = m.handle(.tab(reverse: true))
        #expect(m.selection == .app(1, row: .bottom))
    }

    @Test func escapeCancelsAndOtherKeysAreIgnored() {
        var m = SwitcherMachine(windowCounts: [1, 1])!
        #expect(m.handle(.letter("w")) == .unchanged)
        #expect(m.handle(.escape) == .cancel)
    }

    @Test func liveWindowCountUpdatesClampSelection() {
        var m = SwitcherMachine(windowCounts: [1, 3])!
        _ = m.handle(.down); _ = m.handle(.down); _ = m.handle(.down)
        m.updateWindowCounts([1, 2])
        #expect(m.selection == .window(app: 1, window: 1))
        m.updateWindowCounts([1, 0])
        #expect(m.selection == .app(1))
    }

    @Test func liveWindowCountUpdatesUseTheSelectedRow() {
        var m = SwitcherMachine(windowCounts: [1, 3], bottomWindowCounts: [0, 3])!
        _ = m.point(at: .window(app: 1, window: 2, row: .bottom))
        m.updateWindowCounts([1, 4], bottomWindowCounts: [0, 2])
        #expect(m.selection == .window(app: 1, window: 1, row: .bottom))
        _ = m.point(at: nil)
        m.updateWindowCounts([1, 4], bottomWindowCounts: [0, 2], selectedWindowIndex: 0)
        #expect(!m.hasSelection && m.selection == .window(app: 1, window: 0, row: .bottom))
        m.updateWindowCounts([1, 5], bottomWindowCounts: [0])
        #expect(m.selection == .app(0, row: .bottom))
        m.updateWindowCounts([1, 5])
        #expect(m.selection == .app(0))
    }

    @Test func removingTheSelectedAppKeepsTheNearestAppInTheSameRow() {
        var m = SwitcherMachine(windowCounts: [1, 2, 3], bottomWindowCounts: [1], reverse: true)!
        #expect(m.selection == .app(2))
        m.updateWindowCounts([1, 2], bottomWindowCounts: [1, 3])
        #expect(m.selection == .app(1))
    }
}

@Suite struct SwitcherMarksTests {
    private let win = SwitcherMarks.Target(id: 7, isMinimized: false)

    private func step(_ m: inout SwitcherMarks, _ key: SessionKey, pid: Int32, window: SwitcherMarks.Target?) -> Bool {
        m.handle(key, pid: pid, window: window)
    }

    @Test func windowMarksToggleAndReplace() {
        var m = SwitcherMarks()
        #expect(step(&m, .letter("w"), pid: 1, window: win))
        #expect(m.windows == [7: .close])
        #expect(step(&m, .letter("m"), pid: 1, window: win))
        #expect(m.windows == [7: .minimize])
        #expect(step(&m, .letter("m"), pid: 1, window: win))
        #expect(m.isEmpty)
    }

    @Test func windowMarksNeedAHighlightedWindow() {
        var m = SwitcherMarks()
        #expect(!step(&m, .letter("w"), pid: 1, window: nil))
        #expect(!step(&m, .letter("m"), pid: 1, window: nil))
        #expect(!step(&m, .letter("m"), pid: 1, window: .init(id: 8, isMinimized: true)))
        #expect(step(&m, .letter("w"), pid: 1, window: .init(id: 8, isMinimized: true)))
        #expect(!step(&m, .letter("x"), pid: 1, window: win))
    }

    @Test func quitTogglesPerAppFromRowOrList() {
        var m = SwitcherMarks()
        #expect(step(&m, .letter("q"), pid: 1, window: nil))
        #expect(step(&m, .letter("q"), pid: 2, window: win))
        #expect(m.quitApps == [1, 2])
        #expect(step(&m, .letter("q"), pid: 1, window: nil))
        #expect(m.quitApps == [2])
    }

    @Test func releaseSwitchesOnlyToAnUnmarkedSelection() {
        var m = SwitcherMarks()
        #expect(m.shouldSwitch(pid: 1, window: 7))
        _ = m.handle(.letter("w"), pid: 1, window: win)
        #expect(!m.shouldSwitch(pid: 1, window: 7))
        #expect(m.shouldSwitch(pid: 1, window: 9))
        #expect(m.shouldSwitch(pid: 1, window: nil))
        _ = m.handle(.letter("q"), pid: 2, window: nil)
        #expect(!m.shouldSwitch(pid: 2, window: nil))
    }
}

@Suite struct OverviewMachineTests {
    @Test func marksToggleAndReplace() {
        var m = OverviewMachine(isMinimized: [false, false], columns: 2)
        _ = m.handle(.letter("m"))
        #expect(m.marks == [0: .minimize])
        _ = m.handle(.letter("m")) // same action again unmarks
        #expect(m.marks.isEmpty)
        _ = m.handle(.letter("w"))
        #expect(m.marks == [0: .close])
        _ = m.handle(.letter("m")) // different action replaces
        #expect(m.marks == [0: .minimize])
    }

    @Test func minimizeIgnoredOnMinimizedWindow() {
        var m = OverviewMachine(isMinimized: [true], columns: 1)
        #expect(m.handle(.letter("m")) == .unchanged)
        #expect(m.handle(.letter("w")) == .changed)
    }

    @Test func planSkipsMarkedSelection() {
        var m = OverviewMachine(isMinimized: [false, false, false], columns: 3)
        _ = m.handle(.letter("w"))
        _ = m.handle(.right)
        _ = m.handle(.letter("m"))
        _ = m.handle(.right)
        #expect(m.plan() == OverviewPlan(minimize: [1], close: [0], raise: 2))
        _ = m.handle(.letter("w"))
        #expect(m.plan() == OverviewPlan(minimize: [1], close: [0, 2], raise: nil))
    }

    @Test func quitOverridesEverythingAndToggles() {
        var m = OverviewMachine(isMinimized: [false], columns: 1)
        _ = m.handle(.letter("w"))
        _ = m.handle(.letter("q"))
        #expect(m.plan() == OverviewPlan(quitApp: true))
        _ = m.handle(.letter("q"))
        #expect(m.plan() == OverviewPlan(close: [0], raise: nil))
    }

    @Test func graveCyclesAndEscapeCancels() {
        var m = OverviewMachine(isMinimized: [false, false, false], columns: 3)
        _ = m.handle(.grave(reverse: true))
        #expect(m.selected == 2)
        _ = m.handle(.grave(reverse: false))
        #expect(m.selected == 0)
        #expect(m.handle(.escape) == .cancel)
    }

    @Test func emptyOverviewOnlyAllowsQuit() {
        var m = OverviewMachine(isMinimized: [], columns: 1)
        #expect(m.handle(.right) == .unchanged)
        #expect(m.handle(.letter("w")) == .unchanged)
        #expect(m.handle(.letter("q")) == .changed)
        #expect(OverviewMachine(isMinimized: [], columns: 1).plan() == OverviewPlan())
    }
}

@Suite struct GridNavigationTests {
    // 0 1 2
    // 3 4 5
    // 6 7
    @Test func movesInAGrid() {
        #expect(GridNavigation.move(4, count: 8, columns: 3, key: .up) == 1)
        #expect(GridNavigation.move(1, count: 8, columns: 3, key: .up) == 1)
        #expect(GridNavigation.move(4, count: 8, columns: 3, key: .down) == 7)
        #expect(GridNavigation.move(5, count: 8, columns: 3, key: .down) == 7) // short last row
        #expect(GridNavigation.move(7, count: 8, columns: 3, key: .down) == 7)
        #expect(GridNavigation.move(3, count: 8, columns: 3, key: .left) == 2)
        #expect(GridNavigation.move(7, count: 8, columns: 3, key: .right) == 7)
        #expect(GridNavigation.move(0, count: 0, columns: 3, key: .right) == 0)
    }

    @Test func columnsAreOneRowThenSquare() {
        #expect(GridNavigation.columns(forCount: 0, maxColumns: 5) == 1)
        #expect(GridNavigation.columns(forCount: 3, maxColumns: 5) == 3)
        #expect(GridNavigation.columns(forCount: 4, maxColumns: 5) == 2)
        #expect(GridNavigation.columns(forCount: 10, maxColumns: 5) == 4)
        #expect(GridNavigation.columns(forCount: 50, maxColumns: 5) == 5)
        #expect(GridNavigation.columns(forCount: 3, maxColumns: 2) == 2)
    }

    @Test func visibleRangeFollowsSelection() {
        #expect(GridNavigation.visibleRange(count: 5, selected: 4, maxVisible: 10) == 0..<5)
        #expect(GridNavigation.visibleRange(count: 20, selected: 0, maxVisible: 6) == 0..<6)
        #expect(GridNavigation.visibleRange(count: 20, selected: 10, maxVisible: 6) == 7..<13)
        #expect(GridNavigation.visibleRange(count: 20, selected: 19, maxVisible: 6) == 14..<20)
    }
}

@Suite struct ModelTests {
    @Test func mruOrder() {
        var mru = MRUOrder([1, 2, 3, 2])
        #expect(mru.items == [1, 2, 3])
        mru.touch(3)
        #expect(mru.ordered([1, 2, 3, 9]) == [3, 1, 2, 9])
        mru.remove(1)
        #expect(mru.ordered([1, 2, 3]) == [3, 2, 1])
    }

    @Test func windowFilter() {
        #expect(WindowFilter.isSwitchable(role: "AXWindow", subrole: "AXStandardWindow"))
        #expect(WindowFilter.isSwitchable(role: "AXWindow", subrole: "AXDialog"))
        #expect(!WindowFilter.isSwitchable(role: "AXWindow", subrole: "AXFloatingWindow"))
        #expect(!WindowFilter.isSwitchable(role: "AXSheet", subrole: nil))
    }

    @Test func currentSpaceOrdering() {
        let a = WindowRecord(id: 1, title: "a", isMinimized: false)
        let b = WindowRecord(id: 2, title: "b", isMinimized: false)
        let other = WindowRecord(id: 3, title: "other space", isMinimized: false)
        let mini = WindowRecord(id: 4, title: "mini", isMinimized: true)
        let ranks: [UInt32: Int] = [1: 7, 2: 3]
        #expect(WindowOrdering.currentSpace([mini, a, other, b], onscreenRank: ranks, appIsHidden: false) == [b, a, mini])
        // A hidden app has nothing on screen, so its windows are kept in AX order.
        #expect(WindowOrdering.currentSpace([a, mini, b], onscreenRank: [:], appIsHidden: true) == [a, b, mini])
    }

    @Test func geometry() {
        let cg = CGRect(x: 10, y: 20, width: 100, height: 50)
        #expect(ScreenGeometry.appKitRect(fromCG: cg, primaryHeight: 1000) == CGRect(x: 10, y: 930, width: 100, height: 50))
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 1000), CGRect(x: 1000, y: 0, width: 1000, height: 1000)]
        #expect(ScreenGeometry.bestScreen(for: CGRect(x: 900, y: 0, width: 300, height: 10), screens: screens) == 1)
        #expect(ScreenGeometry.bestScreen(for: CGRect(x: 5000, y: 0, width: 10, height: 10), screens: screens) == nil)
        #expect(ScreenGeometry.centered(size: CGSize(width: 200, height: 2000), in: screens[0]) == CGRect(x: 400, y: 0, width: 200, height: 1000))
    }

    @Test func sessionWordPacking() {
        let w = SessionWord(generation: 41, mode: .overview)
        #expect(SessionWord(raw: w.raw) == w)
        #expect(w.next(.switcher) == SessionWord(generation: 42, mode: .switcher))
        #expect(w.ended == SessionWord(generation: 41, mode: .idle))
        #expect(SessionWord(raw: 0).mode == .idle)
    }
}

@Suite struct PointerTests {
    @Test func switcherFollowsThePointer() {
        var m = SwitcherMachine(windowCounts: [2, 3, 0], bottomWindowCounts: [1, 1])!
        #expect(m.point(at: .app(2)) == .changed)
        #expect(m.selection == .app(2) && m.hasSelection)
        #expect(m.point(at: .window(app: 1, window: 2)) == .changed)
        #expect(m.selection == .window(app: 1, window: 2))
        #expect(m.point(at: .window(app: 1, window: 2)) == .unchanged)
        // Targets that no longer exist are ignored.
        #expect(m.point(at: .window(app: 2, window: 0)) == .unchanged)
        #expect(m.point(at: .app(3)) == .unchanged)
        #expect(m.point(at: .app(2, row: .bottom)) == .unchanged)
        #expect(m.point(at: .window(app: 1, window: 2, row: .bottom)) == .unchanged)
        #expect(m.point(at: .window(app: 1, window: 0, row: .bottom)) == .changed)
        #expect(m.selection == .window(app: 1, window: 0, row: .bottom))
        #expect(m.point(at: .app(0, row: .bottom)) == .changed)
        #expect(m.selection == .app(0, row: .bottom))
        #expect(m.point(at: .app(0)) == .changed)
        #expect(m.selection == .app(0))
    }

    @Test func switcherBackdropClearsAndKeysResumeFromTheLastItem() {
        var m = SwitcherMachine(windowCounts: [2, 3])!
        _ = m.point(at: .window(app: 1, window: 1))
        #expect(m.point(at: nil) == .changed)
        #expect(!m.hasSelection && m.selection == .window(app: 1, window: 1))
        #expect(m.point(at: nil) == .unchanged)
        // Letters and digits do not bring the selection back.
        #expect(m.handle(.letter("m")) == .unchanged)
        #expect(m.handle(.digit(1)) == .unchanged)
        #expect(!m.hasSelection)
        // A move resumes from where it was.
        #expect(m.handle(.down) == .changed)
        #expect(m.hasSelection && m.selection == .window(app: 1, window: 2))
        // Even a move that goes nowhere brings the selection back.
        _ = m.point(at: nil)
        #expect(m.handle(.down) == .changed)
        #expect(m.hasSelection && m.selection == .window(app: 1, window: 2))
        #expect(m.handle(.escape) == .cancel)
    }

    @Test func overviewFollowsThePointer() {
        var m = OverviewMachine(isMinimized: [false, false, false], columns: 3)
        #expect(m.point(at: 2) == .changed)
        #expect(m.selected == 2)
        #expect(m.point(at: 5) == .unchanged)
        #expect(m.point(at: nil) == .changed)
        #expect(!m.hasSelection && m.selected == 2)
        #expect(m.handle(.left) == .changed)
        #expect(m.hasSelection && m.selected == 1)
    }

    @Test func overviewWithNothingSelectedAppliesMarksButRaisesNothing() {
        var m = OverviewMachine(isMinimized: [false, false, false], columns: 3)
        _ = m.handle(.letter("w"))
        _ = m.point(at: 1)
        _ = m.handle(.letter("t"))
        _ = m.point(at: nil)
        // M, W and T need a target; ⇧T and Q do not.
        #expect(m.handle(.letter("m")) == .unchanged)
        #expect(m.handle(.letter("w")) == .unchanged)
        #expect(m.handle(.letter("t")) == .unchanged)
        #expect(m.marks == [0: .close] && m.tiles.order == [1])
        let plan = m.plan()
        #expect(plan.close == [0] && plan.tile == [1] && plan.raise == 1) // tiles focus window ①
        #expect(m.handle(.letter("q")) == .changed)
        #expect(m.plan().quitApp)
    }

    @Test func overviewWithNothingSelectedAndNoTilesRaisesNothing() {
        var m = OverviewMachine(isMinimized: [false, false], columns: 2)
        _ = m.point(at: nil)
        #expect(m.plan() == OverviewPlan())
    }
}

@Suite struct PointerRegionTests {
    let regions: [PointerRegion<Int>] = [
        .init(.group, frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
        .init(.item(1), frame: CGRect(x: 0, y: 0, width: 40, height: 20)),
        .init(.item(2), frame: CGRect(x: 50, y: 0, width: 40, height: 20)),
    ]

    @Test func itemsWinOverTheirGroup() {
        #expect(PointerRegion.hit(CGPoint(x: 10, y: 10), in: regions) == .item(1))
        #expect(PointerRegion.hit(CGPoint(x: 60, y: 10), in: regions) == .item(2))
    }

    @Test func gapsInsideAGroupAndTheBackdropOutside() {
        #expect(PointerRegion.hit(CGPoint(x: 45, y: 10), in: regions) == .gap)
        #expect(PointerRegion.hit(CGPoint(x: 50, y: 80), in: regions) == .gap)
        #expect(PointerRegion.hit(CGPoint(x: 150, y: 10), in: regions) == .backdrop)
        #expect(PointerRegion<Int>.hit(.zero, in: []) == .backdrop)
    }
}

@Suite struct ScrollStepperTests {
    @Test func wheelNotchIsOneStep() {
        var s = ScrollStepper()
        #expect(s.steps(deltaY: -3, precise: false) == 1)
        #expect(s.steps(deltaY: 1, precise: false) == -1)
        #expect(s.steps(deltaY: 0, precise: false) == 0)
    }

    @Test func trackpadTravelAddsUp() {
        var s = ScrollStepper()
        #expect(s.steps(deltaY: -10, precise: true) == 0)
        #expect(s.steps(deltaY: -10, precise: true) == 0)
        #expect(s.steps(deltaY: -10, precise: true) == 1)
        #expect(s.steps(deltaY: -50, precise: true) == 2)
        // Turning back drops what was left over in the other direction.
        #expect(s.steps(deltaY: 20, precise: true) == 0)
        #expect(s.steps(deltaY: 4, precise: true) == -1)
        s.reset()
        #expect(s.steps(deltaY: 23, precise: true) == 0)
    }
}
