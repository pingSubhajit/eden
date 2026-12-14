import XCTest
@testable import Eden

/// The pinned extensions' order on the address bar (Extensions.pinnedOrder):
/// carried to a new place, pinned at the end, kept apart from the order
/// they were installed in.
@available(macOS 15.4, *)
final class ExtensionPinOrderTests: XCTestCase {
    /// One pinned before there was an order, or left out of it, goes
    /// after those it names; an id named twice, or no longer pinned, is
    /// passed over.
    func testTheKeptOrderComesFirstAndTheRestAfterAsTheyCame() {
        XCTAssertEqual(Extensions.ordered(["a", "b", "c"], by: []), ["a", "b", "c"])
        XCTAssertEqual(Extensions.ordered(["a", "b", "c"], by: ["c", "a"]), ["c", "a", "b"])
        XCTAssertEqual(Extensions.ordered(["a", "b"], by: ["gone", "b", "b", "a"]), ["b", "a"])
    }

    func testCarriedOneTakesItsNewPlace() {
        let all = ["a", "b", "c", "d"]
        XCTAssertEqual(Extensions.moving("a", to: 2, shown: all, all: all), ["b", "c", "a", "d"])
        XCTAssertEqual(Extensions.moving("d", to: 0, shown: all, all: all), ["d", "a", "b", "c"])
    }

    /// One pinned with nothing to press right now isn't on the bar: the
    /// others move around it, and it keeps its place among them.
    func testOneNotOnTheBarKeepsItsPlace() {
        let all = ["a", "hidden", "b", "c"]
        let shown = ["a", "b", "c"]
        XCTAssertEqual(Extensions.moving("c", to: 0, shown: shown, all: all), ["c", "hidden", "a", "b"])
    }

    /// Where it is already, or a place there isn't, changes nothing.
    func testNoMoveLeavesTheOrderAsItIs() {
        let all = ["a", "b"]
        XCTAssertEqual(Extensions.moving("a", to: 0, shown: all, all: all), all)
        XCTAssertEqual(Extensions.moving("a", to: 5, shown: all, all: all), all)
        XCTAssertEqual(Extensions.moving("x", to: 1, shown: all, all: all), all)
    }

    func testPinnedGoesLastAndUnpinnedLeaves() {
        XCTAssertEqual(Extensions.pinning("c", true, pinned: ["a", "b"]), ["a", "b", "c"])
        XCTAssertEqual(Extensions.pinning("a", false, pinned: ["a", "b"]), ["b"])
        XCTAssertEqual(Extensions.pinning("a", true, pinned: ["a", "b"]), ["b", "a"])
    }

    /// The buttons sit 28 points apart, where the carry measures them.
    func testTheCellsAreTheButtonsOnTheBar() {
        let cells = PinnedExtensions.cells(3)
        XCTAssertEqual(cells.map(\.minX), [0, 28, 56])
        XCTAssertEqual(PinCarried.target(travel: CGSize(width: 30, height: 0), from: 0, cells: cells), 1)
        XCTAssertEqual(PinCarried.target(travel: CGSize(width: -60, height: 0), from: 2, cells: cells), 0)
    }
}
