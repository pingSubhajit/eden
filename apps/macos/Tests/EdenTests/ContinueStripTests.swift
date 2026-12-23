import XCTest
@testable import Eden

final class ContinueStripTests: XCTestCase {
    func testOneDeviceStaysCompactAndFitsANarrowPane() {
        let single = ContinueStrip.Layout(width: 750, count: 1)
        XCTAssertEqual(single.cardWidth, 400)
        XCTAssertFalse(single.scrolls)
        XCTAssertEqual(ContinueStrip.Layout(width: 285, count: 1).cardWidth, 285)
    }

    func testCardsShareTheRowAndLeaveAPeekOnlyForOverflow() {
        for (width, columns) in [(420, 1), (560, 2), (682, 3), (750, 3)] {
            for count in 2...5 {
                let layout = ContinueStrip.Layout(width: CGFloat(width), count: count)
                let visible = min(count, columns)
                let used = layout.cardWidth * CGFloat(visible) + CGFloat(visible - 1) * 10
                XCTAssertEqual(layout.scrolls, count > columns)
                XCTAssertEqual(used, CGFloat(width - (layout.scrolls ? 36 : 0)), accuracy: 0.01)
            }
        }
    }
}
