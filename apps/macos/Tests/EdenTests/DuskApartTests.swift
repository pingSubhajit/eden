import AppKit
import XCTest
@testable import Eden

/// Darken pages looks after the peek's page as it does a tab's: the first
/// page of a site not seen yet is looked at as it is drawn, in a tab found by
/// the page's view. The peek is no tab of the row's, and wasn't found, so it
/// was never looked at and stayed light. A small window's page the same.
@MainActor
final class DuskApartTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "dusk-apart-\(getpid())", 1)
        super.setUp()
    }

    func testThePeeksPageIsFoundAndLookedAfter() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        defer { browser.closeAll() }
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: try XCTUnwrap(URL(string: "https://under.example/")))
        browser.peek(try XCTUnwrap(URL(string: "https://peek.example/story")), from: tab)
        let peek = try XCTUnwrap(browser.peekTab)
        let page = peek.web  // made as the peek is drawn

        XCTAssertNil(browser.anyTab(for: page), "no tab of the row's: why it was missed")
        XCTAssertTrue(browser.popupTab(for: page) === peek, "found as its page draws and comes in")
        XCTAssertTrue(browser.shownApart.contains { $0 === peek }, "and when the setting or the look changes")
        XCTAssertFalse(browser.shownApart.contains { $0 === tab }, "a tab of the row's isn't counted twice")

        browser.closePeek()
        XCTAssertFalse(browser.shownApart.contains { $0 === peek }, "gone with the peek")
    }

    func testASmallWindowsPageIsLookedAfterByItsBrowser() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let other = Browser(record: WindowRecord())
        defer { browser.closeAll(); other.closeAll() }
        LittleWindow.show(try XCTUnwrap(URL(string: "about:blank")), for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        defer { little.close() }
        _ = little.tab.web
        XCTAssertTrue(browser.popupTab(for: little.tab.web) === little.tab)
        XCTAssertTrue(browser.shownApart.contains { $0 === little.tab })
        XCTAssertFalse(other.shownApart.contains { $0 === little.tab }, "only the browser it was opened for")
    }
}
