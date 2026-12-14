import AppKit
import XCTest
@testable import Eden

/// With the column folded away, the page hears none of the pointer's moves
/// on the edge that brings it out, nor while the column slides back in,
/// where a page's own menu along that edge opened for a column on its way.
/// Presses still reach the page there. And ⌘S itself: from the column out
/// over the page, and what a page grown by it has yet to draw.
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

    /// ⌘S with the column out over the folded page keeps it where it is,
    /// beside the page, rather than putting it away and bringing it back.
    func testFoldFromAPeekKeepsTheColumnOut() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        defer { browser.closeAll() }
        browser.folded = true
        browser.peeking = true
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        XCTAssertFalse(browser.peeking)
    }

    /// What a page grown by ⌘S has yet to draw: past its old width, and
    /// below its old height, which a flipped view counts from its top.
    func testWhatAGrownPageHasYetToDraw() {
        let page = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        XCTAssertEqual(Browser.undrawn(page, old: CGSize(width: 760, height: 700)),
                       [CGRect(x: 760, y: 0, width: 240, height: 700)])
        XCTAssertEqual(Browser.undrawn(page, old: CGSize(width: 1000, height: 700)), [])
        XCTAssertEqual(Browser.undrawn(page, old: CGSize(width: 1000, height: 650)),
                       [CGRect(x: 0, y: 0, width: 1000, height: 50)])
        final class Flipped: NSView { override var isFlipped: Bool { true } }
        let flipped = Flipped(frame: page.frame)
        XCTAssertEqual(Browser.undrawn(flipped, old: CGSize(width: 1000, height: 650)),
                       [CGRect(x: 0, y: 650, width: 1000, height: 50)])
    }
}
