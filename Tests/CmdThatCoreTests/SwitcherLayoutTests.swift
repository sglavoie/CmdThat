import CmdThatCore
import CoreGraphics
import Testing

struct SwitcherLayoutTests {
    let line: CGFloat = 1.2

    @Test func fewWindowsGetTheLargestFont() {
        let l = SwitcherListLayout(rowCount: 2, availableHeight: 800, maxWidth: 2000, lineHeight: line)
        #expect(l.fontSize == SwitcherListLayout.maxFont)
        #expect(l.maxVisibleRows == 2)
    }

    @Test func fontShrinksAsWindowsAreAdded() {
        let sizes = [4, 8, 16, 24].map {
            SwitcherListLayout(rowCount: $0, availableHeight: 800, maxWidth: 2000, lineHeight: line).fontSize
        }
        #expect(sizes == sizes.sorted(by: >))
        #expect(sizes.first! > sizes.last!)
    }

    @Test func everyWindowShowsWhileTheMinimumFontFits() {
        let l = SwitcherListLayout(rowCount: 20, availableHeight: 800, maxWidth: 2000, lineHeight: line)
        #expect(l.maxVisibleRows == 20)
        #expect(l.fontSize >= SwitcherListLayout.minFont)
    }

    @Test func tooManyWindowsScrollAtTheMinimumFont() {
        let l = SwitcherListLayout(rowCount: 200, availableHeight: 800, maxWidth: 2000, lineHeight: line)
        #expect(l.fontSize == SwitcherListLayout.minFont)
        #expect(l.maxVisibleRows > 12)
        #expect(l.maxVisibleRows < 200)
    }

    @Test func atLeastOneRowEvenWithNoRoom() {
        let l = SwitcherListLayout(rowCount: 5, availableHeight: 10, maxWidth: 2000, lineHeight: line)
        #expect(l.maxVisibleRows == 1)
    }

    @Test func widthScalesWithFontAndIsCapped() {
        let small = SwitcherListLayout(rowCount: 200, availableHeight: 800, maxWidth: 2000, lineHeight: line)
        #expect(small.width == 460)
        let big = SwitcherListLayout(rowCount: 1, availableHeight: 800, maxWidth: 2000, lineHeight: line)
        #expect(big.width > 1000)
        let capped = SwitcherListLayout(rowCount: 1, availableHeight: 800, maxWidth: 700, lineHeight: line)
        #expect(capped.width == 700)
    }
}
