import AppKit
import XCTest
@testable import Eden

/// Dragging the floating window: it stops flush at a screen's edges, gives
/// a little past them and springs back, and goes over to a display that
/// lies past the edge it is pushed at. On the geometry only.
final class FloatDragTests: XCTestCase {
    func testDraggingStopsFlushAgainstTheScreensEdges() {
        let area = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let size = NSSize(width: 440, height: 247)
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            Float.kept(NSRect(origin: NSPoint(x: x, y: y), size: size), in: area)
        }
        // Inside, it goes where it is pulled.
        XCTAssertEqual(at(300, 200), NSPoint(x: 300, y: 200))
        // Past each side, it stops flush against it, and still slides along it.
        XCTAssertEqual(at(1200, 200), NSPoint(x: 1000, y: 200))
        XCTAssertEqual(at(-150, 300), NSPoint(x: 0, y: 300))
        XCTAssertEqual(at(300, 800), NSPoint(x: 300, y: 628))
        XCTAssertEqual(at(300, -90), NSPoint(x: 300, y: 0))
        // Into a corner, flush with both sides.
        XCTAssertEqual(at(2000, -400), NSPoint(x: 1000, y: 0))
        // Too big for the screen: its top left stays in view.
        let huge = Float.kept(NSRect(x: 50, y: 50, width: 1600, height: 1000), in: area)
        XCTAssertEqual(huge, NSPoint(x: 0, y: -125))
    }

    func testEachDisplayHasItsOwnEdgesAndTheDockIsNoWall() {
        // A display with its menu bar 30 tall and a Dock 77 tall along the
        // bottom, and a laptop to its right with a menu bar 32 tall.
        let main = Float.room(frame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
                              visible: NSRect(x: 0, y: 77, width: 1920, height: 973))
        let laptop = Float.room(frame: NSRect(x: 1920, y: 0, width: 1512, height: 982),
                                visible: NSRect(x: 1920, y: 0, width: 1512, height: 950))
        XCTAssertEqual(main, NSRect(x: 6, y: 6, width: 1908, height: 1038))
        XCTAssertEqual(laptop, NSRect(x: 1926, y: 6, width: 1500, height: 938))

        let size = NSSize(width: 360, height: 202)
        // Down over the Dock, to the bottom of the screen, a margin in.
        XCTAssertEqual(Float.kept(NSRect(origin: NSPoint(x: 800, y: -40), size: size), in: main), NSPoint(x: 800, y: 6))
        // Under the menu bar.
        XCTAssertEqual(Float.kept(NSRect(origin: NSPoint(x: 800, y: 1000), size: size), in: main), NSPoint(x: 800, y: 842))
        // The same place, held by whichever display the pointer is on.
        let moved = NSRect(origin: NSPoint(x: 1700, y: -30), size: size)
        XCTAssertEqual(Float.kept(moved, in: main), NSPoint(x: 1554, y: 6))
        XCTAssertEqual(Float.kept(moved, in: laptop), NSPoint(x: 1926, y: 6))
    }

    func testPulledPastAnEdgeItGivesLessAndLess() {
        XCTAssertEqual(Float.stretch(0), 0)
        let small = Float.stretch(10), more = Float.stretch(100), far = Float.stretch(10_000)
        XCTAssertGreaterThan(small, 0)
        XCTAssertLessThan(small, 10)
        XCTAssertLessThan(more - small, 90)
        XCTAssertLessThanOrEqual(far, 28)
        XCTAssertEqual(Float.stretch(-100), -more)
    }

    // Two displays side by side, the second a little lower.
    private let left = NSRect(x: 0, y: 0, width: 1512, height: 982)
    private let right = NSRect(x: 1512, y: -200, width: 1920, height: 1080)

    func testPushingAtTheSideWithADisplayPastItGoesOver() {
        let moved = NSRect(x: 1300, y: 300, width: 440, height: 247)
        let spot = NSPoint(x: 1512 - 6 - 440, y: 300)
        XCTAssertTrue(Float.crossing(moved, kept: spot, from: left, toward: [left, right]))
        // And back the other way.
        let back = NSRect(x: 1400, y: 300, width: 440, height: 247)
        XCTAssertTrue(Float.crossing(back, kept: NSPoint(x: 1518, y: 300), from: right, toward: [left, right]))
    }

    func testPushingAtASideWithNothingPastItIsHeld() {
        // The left display's left side, and its top: nothing beyond either.
        let off = NSRect(x: -60, y: 300, width: 440, height: 247)
        XCTAssertFalse(Float.crossing(off, kept: NSPoint(x: 6, y: 300), from: left, toward: [left, right]))
        let up = NSRect(x: 300, y: 900, width: 440, height: 247)
        XCTAssertFalse(Float.crossing(up, kept: NSPoint(x: 300, y: 700), from: left, toward: [left, right]))
        // Alone, nothing is ever past an edge.
        let side = NSRect(x: 1300, y: 300, width: 440, height: 247)
        XCTAssertFalse(Float.crossing(side, kept: NSPoint(x: 1066, y: 300), from: left, toward: [left]))
        // Not pushed at all.
        XCTAssertFalse(Float.crossing(side, kept: side.origin, from: left, toward: [left, right]))
    }

    func testOnlyTheStretchOfEdgeTheWindowIsAlongCounts() {
        // The second display reaches only up to y = -200 + 1080 = 880 on the
        // right; a window pushed right above that has nothing past it.
        let high = NSRect(x: 1300, y: 900, width: 440, height: 60)
        XCTAssertFalse(Float.crossing(high, kept: NSPoint(x: 1066, y: 900), from: left, toward: [left, right]))
    }
}
