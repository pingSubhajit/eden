import AppKit
import XCTest
@testable import Eden

/// With the column folded away, the page hears none of the pointer's moves
/// on the edge that brings it out, nor while the column slides back in,
/// where a page's own menu along that edge opened for a column on its way.
/// Presses still reach the page there.
@MainActor
final class FoldEdgeTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "fold-edge-\(getpid())", 1)
        super.setUp()
    }

    func testTheEdgeHoldsBackMovesButNotPresses() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        defer { browser.closeAll() }
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        window.contentView = page
        browser.window = window
        let right = browser.prefs.sidePosition == .right
        let edge = NSPoint(x: right ? 998 : 2, y: 300)
        let middle = NSPoint(x: 500, y: 300)
        let inColumn = NSPoint(x: right ? 1000 - 100 : 100, y: 300)

        browser.folded = false
        XCTAssertFalse(browser.covers(page, at: edge), "beside the column, the edge is the page's")

        browser.folded = true
        XCTAssertTrue(browser.covers(page, at: edge), "folded: a move on the edge waits for the column")
        XCTAssertFalse(browser.covers(page, at: edge, press: true), "a press there is still the page's")
        XCTAssertFalse(browser.covers(page, at: middle))

        browser.peeking = true
        XCTAssertTrue(browser.covers(page, at: inColumn))
        XCTAssertTrue(browser.covers(page, at: inColumn, press: true), "out over the page, it takes presses")
        browser.peeking = false
        if !Motion.reduced {
            XCTAssertTrue(browser.covers(page, at: inColumn), "sliding back in, it still lies over the page")
            XCTAssertFalse(browser.covers(page, at: inColumn, press: true))
        }
        browser.columnGoneAt = 0
        XCTAssertFalse(browser.covers(page, at: inColumn), "gone, the page hears it again")
    }
}
