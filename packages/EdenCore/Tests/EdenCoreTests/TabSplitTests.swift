import Foundation
import XCTest
@testable import EdenCore

/// How a split's pages are laid: added beside and under one another, taken
/// out, carried whole onto another, and given room in a stage.
final class TabSplitTests: XCTestCase {
    private let size = CGSize(width: 1000, height: 600)
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    func testInsertMakesEvenAndStopsAtFour() {
        let ids = (0..<5).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]], sizes: [0.3, 0.7])
        XCTAssertTrue(split.insert(ids[2], beside: ids[0]))
        XCTAssertEqual(split.tabs, [ids[0], ids[2], ids[1]], "after the page it went beside")
        XCTAssertEqual(split.sizes, TabSplit.even(3), "each page coming in makes them even")
        XCTAssertTrue(split.insert(ids[3], beside: ids[0], before: true))
        XCTAssertEqual(split.tabs, [ids[3], ids[0], ids[2], ids[1]])
        XCTAssertTrue(split.isFull)
        XCTAssertFalse(split.insert(ids[4]), "no fifth")
        XCTAssertFalse(split.insert(ids[0]), "no page twice")
        XCTAssertEqual(split.tabs.count, TabSplit.most)
    }

    func testRemoveKeepsOrderAndSharesThenCollapses() {
        let ids = (0..<3).map { _ in UUID() }
        var split = TabSplit(tabs: ids, sizes: [0.5, 0.3, 0.2], focused: ids[1])
        XCTAssertTrue(split.remove(ids[1]), "two left is still a split")
        XCTAssertEqual(split.tabs, [ids[0], ids[2]])
        XCTAssertEqual(split.sizes[0], 0.5 / 0.7, accuracy: 0.0001, "its share goes to the others in proportion")
        XCTAssertEqual(split.sizes.reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertNil(split.focused, "the page that had the keys has gone")
        XCTAssertFalse(split.remove(ids[0]), "one alone is no split")
        XCTAssertEqual(split.tabs, [ids[2]])
    }

    func testClampKeepsEveryPageVisible() {
        let shares = TabSplit.clamp([0.9, 0.05, 0.05])
        XCTAssertEqual(shares.reduce(0, +), 1, accuracy: 0.0001)
        XCTAssertTrue(shares.allSatisfy { $0 >= TabSplit.least(3) - 0.0001 }, "\(shares)")
        let two = TabSplit.clamp([0.95, 0.05])
        XCTAssertEqual(two[0], 0.8, accuracy: 0.0001, "two as it always was")
        XCTAssertEqual(two[1], 0.2, accuracy: 0.0001)
    }

    func testBelowAPageOfTwoStacksItInItsColumn() {
        let ids = (0..<4).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]])
        XCTAssertTrue(split.isRow)
        XCTAssertTrue(split.insert(ids[2], beside: ids[1], on: .bottom))
        XCTAssertEqual(split.axis, .horizontal, "still columns")
        XCTAssertEqual(split.lanes, [1, 2], "the right column holds two")
        XCTAssertEqual(split.tabs, [ids[0], ids[1], ids[2]], "read column by column, top first")
        XCTAssertEqual(split.sizes, [0.5, 0.5], "the columns keep their room")
        XCTAssertEqual(split.across, [1, 0.5, 0.5], "the two in it even")
        XCTAssertFalse(split.isFlat)
        // Above the left page: a square of four.
        XCTAssertTrue(split.insert(ids[3], beside: ids[0], on: .top))
        XCTAssertEqual(split.lanes, [2, 2])
        XCTAssertEqual(split.tabs, [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertTrue(split.isFull)
    }

    func testBesideAStackedPageTakesAColumnOfItsOwn() {
        let ids = (0..<4).map { _ in UUID() }
        var split = TabSplit(tabs: [ids[0], ids[1]])
        split.insert(ids[2], beside: ids[1], on: .bottom)
        XCTAssertTrue(split.insert(ids[3], beside: ids[2], on: .right))
        XCTAssertEqual(split.lanes, [1, 2, 1], "a third column, after the stacked one")
        XCTAssertEqual(split.tabs, [ids[0], ids[1], ids[2], ids[3]])
        XCTAssertEqual(split.sizes, TabSplit.even(3), "the columns even")
    }

    func testRemovingFromAStackGivesItsRoomToTheOthersThere() {
        let ids = (0..<4).map { _ in UUID() }
        var split = TabSplit(tabs: ids, sizes: [0.6, 0.4], lanes: [1, 3], across: [1, 0.5, 0.3, 0.2])
        XCTAssertEqual(split.lanes, [1, 3])
        XCTAssertTrue(split.remove(ids[2]))
        XCTAssertEqual(split.lanes, [1, 2])
        XCTAssertEqual(split.sizes, [0.6, 0.4], "the columns as they were")
        XCTAssertEqual(split.across[1], 0.5 / 0.7, accuracy: 0.0001, "in proportion")
        XCTAssertEqual(split.across[2], 0.2 / 0.7, accuracy: 0.0001)
    }

    func testALayoutThatDoesNotAddUpIsARow() {
        let ids = (0..<3).map { _ in UUID() }
        let split = TabSplit(tabs: ids, lanes: [2, 2])
        XCTAssertEqual(split.lanes, [1, 1, 1], "a file's lanes that don't match its pages are let go of")
        XCTAssertTrue(split.isRow)
    }

    func testNoPageShorterThanItsLeastWhileThereIsRoom() {
        let ids = (0..<3).map { _ in UUID() }
        let split = TabSplit(tabs: ids, lanes: [1, 2], across: [1, 0.9, 0.1])
        let laid = split.geometry(in: size, gutter: 0, least: CGSize(width: 250, height: 160))
        XCTAssertEqual(laid.pages[2].height, 160, accuracy: 0.5)
        XCTAssertEqual(laid.pages[1].height, 440, accuracy: 0.5)
        XCTAssertTrue(split.fits(in: size, gutter: 7, least: CGSize(width: 250, height: 160)))
        XCTAssertFalse(split.fits(in: CGSize(width: 1000, height: 300), gutter: 7, least: CGSize(width: 250, height: 160)),
                       "two stacked need twice the least height")
    }

    func testOnTheSideOfAWholeSplitItTakesALaneThere() {
        var split = TabSplit(tabs: [a, b])
        XCTAssertTrue(split.insert(c, onWhole: .left))
        XCTAssertEqual(split.tabs, [c, a, b])
        XCTAssertTrue(split.isRow, "three side by side")
        XCTAssertEqual(split.sizes.map { ($0 * 100).rounded() }, [33, 33, 33])
    }

    func testAStackedSplitTakesOnlyTheEdgesAlongItsLanes() {
        // One on the left, two stacked on its right.
        let split = TabSplit(tabs: [a, b, c], lanes: [1, 2])
        XCTAssertTrue(split.takesWhole(.left) && split.takesWhole(.right))
        XCTAssertFalse(split.takesWhole(.top) || split.takesWhole(.bottom), "that would need a third level")
        let full = TabSplit(tabs: [a, b, c, d])
        XCTAssertTrue(TabSplit.Edge.allCases.allSatisfy { !full.takesWhole($0) }, "four is the most")
    }

    func testTwoSplitsSideBySideMakeOneRow() throws {
        let both = try XCTUnwrap(TabSplit.combine(TabSplit(tabs: [a, b]), TabSplit(tabs: [c, d]), on: .right))
        XCTAssertEqual(both.tabs, [a, b, c, d])
        XCTAssertTrue(both.isRow)
    }

    func testCarryingAResizedSplitPreservesItsDivider() throws {
        let pair = TabSplit(tabs: [a, b], sizes: [0.7, 0.3])
        let page = TabSplit(tabs: [c])
        let row = try XCTUnwrap(TabSplit.combine(page, pair, on: .left))
        XCTAssertEqual(row.sizes[0] / (row.sizes[0] + row.sizes[1]), 0.7, accuracy: 0.0001)
        XCTAssertEqual(row.sizes[2], 1.0 / 3, accuracy: 0.0001)
        let stack = try XCTUnwrap(TabSplit.combine(page, pair, on: .bottom))
        XCTAssertEqual(stack.sizes, [0.5, 0.5])
        XCTAssertEqual(stack.across, [1] + pair.sizes)
    }

    func testASplitUnderAPageKeepsItsPagesSideBySide() throws {
        let both = try XCTUnwrap(TabSplit.combine(TabSplit(tabs: [a]), TabSplit(tabs: [b, c]), on: .bottom))
        XCTAssertEqual(both.axis, .vertical)
        XCTAssertEqual(both.lanes, [1, 2], "the page across the top, the two side by side under it")
        XCTAssertEqual(both.tabs, [a, b, c])
        XCTAssertNil(TabSplit.combine(TabSplit(tabs: [a, b, c]), TabSplit(tabs: [b, d]), on: .left), "a page in both")
        XCTAssertNil(TabSplit.combine(TabSplit(tabs: [a, b, c]), TabSplit(tabs: [d, UUID()]), on: .left), "five")
        XCTAssertNil(TabSplit.combine(TabSplit(tabs: [a, b, c], lanes: [1, 2]), TabSplit(tabs: [d]), on: .top),
                     "three deep")
    }

    func testADividerSharesOnlyItsOwnTwoSidesAndSettlesAtEven() {
        let least = CGSize(width: 200, height: 160)
        let row = TabSplit(tabs: [a, b, c])
        func moved(_ split: TabSplit, _ seam: TabSplit.Seam, _ distance: CGFloat) -> (pages: [CGRect], isEven: Bool) {
            let moved = split.moving(seam, by: distance, in: size, gutter: 0, least: least, snap: 15)
            return (moved.split.geometry(in: size, gutter: 0, least: least).pages, moved.isEven)
        }
        let past = moved(row, .lanes(0), 500)
        XCTAssertEqual(past.pages[1].width, 200, accuracy: 0.5, "never under its least")
        XCTAssertEqual(past.pages[2].width, 1000 / 3, accuracy: 0.5, "the third keeps its room")
        let stack = TabSplit(tabs: [a, b, c], lanes: [1, 2], across: [1, 0.6, 0.4])
        let near = moved(stack, .pages(lane: 1, index: 0), -50)
        XCTAssertTrue(near.isEven)
        XCTAssertEqual(near.pages[1].height, 300, accuracy: 0.5)
        XCTAssertEqual(near.pages[0].width, 500, accuracy: 0.5, "the lanes stay as they were")
    }
}
