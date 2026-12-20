import AppKit
import XCTest
@testable import Eden

@MainActor
final class FoldGlassTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "fold-glass-\(getpid())", 1)
        super.setUp()
    }

    func testColumnEdgeBesideAPageAndOverIt() {
        XCTAssertFalse(SideBar.edgeLine(onFrame: false, onGlass: true))
        XCTAssertTrue(SideBar.edgeLine(onFrame: false, onGlass: false))
        XCTAssertFalse(SideBar.edgeLine(onFrame: true, onGlass: false))
        XCTAssertFalse(SideBar.edgeLine(onFrame: true, onGlass: true))
    }

    func testTheColumnKeepsTheGlassUntilItHasGone() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let previous = (prefs.glass, Motion.instant, Motion.testReduceMotion)
        defer {
            (prefs.glass, Motion.instant, Motion.testReduceMotion) = previous
            browser.closeAll()
        }
        browser.reduceTransparency = false
        prefs.glass = true
        Motion.instant = false
        Motion.testReduceMotion = false
        browser.folded = false
        XCTAssertTrue(browser.glassUnder)
        XCTAssertFalse(browser.columnGround, "at rest on glass: no ground of its own")

        browser.toggleFold()
        XCTAssertTrue(browser.folded)
        XCTAssertTrue(browser.columnGlass, "leaving: the glass comes along")
        XCTAssertFalse(browser.columnGround, "leaving: no opaque ground mid-slide")

        try await Task.sleep(for: .seconds(Motion.columnAway + 0.4))
        XCTAssertFalse(browser.columnGlass)
        XCTAssertTrue(browser.columnGround, "gone: the folded column's own ground, for when it comes out over the page")

        // Out over the page: opaque, as before.
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        XCTAssertFalse(browser.columnGlass)
        XCTAssertFalse(browser.columnGround)

        // A peek cancels the departing pane.
        browser.toggleFold()
        browser.peek(true)
        XCTAssertFalse(browser.columnGlass, "a peek is the opaque folded column, as before")

        // Without glass, nothing changes.
        prefs.glass = false
        browser.peeking = false
        browser.folded = false
        browser.toggleFold()
        XCTAssertFalse(browser.columnGlass)
        XCTAssertTrue(browser.columnGround)

        prefs.glass = true
        Motion.testReduceMotion = true
        browser.toggleFold()
        browser.toggleFold()
        XCTAssertTrue(browser.columnGround)
        XCTAssertFalse(browser.columnGlass)
    }
}
