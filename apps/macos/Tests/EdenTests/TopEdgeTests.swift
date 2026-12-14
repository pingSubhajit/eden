import AppKit
import WebKit
import XCTest
@testable import Eden

/// The top of the window: the band along the top of a page leaving what the
/// page has to press there to the page, the column's top moving the window
/// above and below back, forward and reload, and the window held still in
/// the title bar only over what a press there would pick up.
@MainActor
final class TopEdgeTests: XCTestCase {
    private func band() -> (NSView, DragStrip.Strip) {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let strip = DragStrip.Strip(frame: NSRect(x: 0, y: 588, width: 800, height: 12))
        strip.overPage = true
        root.addSubview(strip)
        return (root, strip)
    }

    func testTheBandIsTheWindowsOverEmptyPage() {
        let (root, strip) = band()
        XCTAssertTrue(root.hitTest(NSPoint(x: 600, y: 594)) === strip)
    }

    /// Where the page said it has a field, the press goes to the page.
    func testTheBandLeavesTheFieldToThePage() {
        let (root, strip) = band()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 592))
        root.addSubview(web, positioned: .below, relativeTo: strip)
        strip.passing = [NSRect(x: 0, y: 560, width: 360, height: 40)]
        XCTAssertTrue(root.hitTest(NSPoint(x: 120, y: 594)) === strip, "without the page's answer kept, still the window's")
        strip.page = web
        let over = root.hitTest(NSPoint(x: 120, y: 590))
        XCTAssertTrue(over.map { $0 === web || $0.isDescendant(of: web) } ?? false, "over the field the press is the page's")
        XCTAssertTrue(root.hitTest(NSPoint(x: 600, y: 594)) === strip, "beside it, still the window's")
        web.isHidden = true
        XCTAssertTrue(root.hitTest(NSPoint(x: 120, y: 590)) === strip, "a page no longer shown takes nothing")
    }

    /// A press while the page is still to answer for where the pointer is
    /// goes to the page: it may be a field the page hasn't named yet.
    func testThePressIsThePagesUntilItHasAnswered() {
        let (root, strip) = band()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 592))
        root.addSubview(web, positioned: .below, relativeTo: strip)
        strip.page = web
        strip.asking = true
        let over = root.hitTest(NSPoint(x: 600, y: 590))
        XCTAssertTrue(over.map { $0 === web || $0.isDescendant(of: web) } ?? false, "not answered yet: the page's")
        strip.asking = false
        XCTAssertTrue(root.hitTest(NSPoint(x: 600, y: 590)) === strip, "answered, nothing there: the window's")
    }

    /// A strip that isn't over a page (the column's) never keeps a page's
    /// answer.
    func testOnlyOverAPage() {
        let (_, strip) = band()
        strip.passing = [NSRect(x: 0, y: 560, width: 360, height: 40)]
        strip.overPage = false
        XCTAssertTrue(strip.passing.isEmpty)
    }

    func testThePagesScriptParses() {
        let script = PageUnder.script(x: 10, y: 5)
        XCTAssertTrue(script.contains("elementFromPoint(x, y)"))
        XCTAssertTrue(script.contains("/\\S/.test"), "the text test's pattern reaches the page unescaped")
        XCTAssertTrue(script.hasSuffix("})(10.0, 5.0)"))
    }

    /// Back, forward and reload keep only their own height of the column's
    /// top: above and below them the strip takes the press, to move the
    /// window, and a double-click there zooms rather than opening a tab.
    func testAboveAndBelowTheDoorsIsTitleBar() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 52))
        let strip = DragStrip.Strip(frame: root.bounds)
        strip.reserved = 90
        strip.band = 30
        root.addSubview(strip)
        XCTAssertFalse(root.hitTest(NSPoint(x: 40, y: 26)) === strip, "the doors' own")
        XCTAssertTrue(root.hitTest(NSPoint(x: 40, y: 4)) === strip, "below them")
        XCTAssertTrue(root.hitTest(NSPoint(x: 40, y: 48)) === strip, "above them")
        XCTAssertTrue(root.hitTest(NSPoint(x: 200, y: 26)) === strip, "past them")
        strip.band = nil
        XCTAssertFalse(root.hitTest(NSPoint(x: 40, y: 4)) === strip, "with no band, the run is theirs top to bottom")
    }

    /// The empty column's double-click opens a tab; over a reserved run,
    /// above or below its band, it is the title bar's.
    func testDoubleClickOpensATabOnlyPastTheReservedRun() {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 200),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let strip = DragStrip.Strip(frame: NSRect(x: 0, y: 0, width: 300, height: 52))
        window.contentView?.addSubview(strip)
        var opened = 0
        strip.onDoubleClick = { opened += 1 }
        strip.performDoubleClick(at: NSPoint(x: 150, y: 20))
        XCTAssertEqual(opened, 1)
        strip.reserved = 90
        strip.band = 30
        let saved = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")
        UserDefaults.standard.set("None", forKey: "AppleActionOnDoubleClick")
        defer { UserDefaults.standard.set(saved, forKey: "AppleActionOnDoubleClick") }
        strip.performDoubleClick(at: NSPoint(x: 40, y: 4))
        XCTAssertEqual(opened, 1, "over the doors' run is title bar, not empty column")
    }

    /// In the title bar over a page, the window is held where the page has
    /// something to press and until it has answered, and let go only where
    /// it said there is nothing.
    func testThePageInTheTitleBarHoldsUntilItHasAnswered() {
        var zone = DragStrip.Strip.Zone()
        let point = NSPoint(x: 100, y: 590)
        XCTAssertTrue(zone.holds(point), "not answered yet")
        zone.answered = point
        XCTAssertFalse(zone.holds(point), "answered: nothing there")
        zone.box = NSRect(x: 80, y: 580, width: 60, height: 20)
        XCTAssertTrue(zone.holds(point), "answered: a field there")
        XCTAssertTrue(zone.holds(NSPoint(x: 300, y: 590)), "elsewhere, not answered yet")
    }
}
