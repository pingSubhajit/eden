import AppKit
import WebKit
import XCTest
@testable import Eden

/// A video in full screen, listed by screen-share pickers: WebKit's
/// full-screen window takes the page's title, and the window server has that
/// name (what a call's picker reads, kCGWindowName). Real full screen can't
/// be entered in a test run; a window never ordered in stands in for
/// WebKit's own.
@MainActor
final class FullScreenTitleTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "full-screen-title-\(getpid())", 1)
        super.setUp()
    }

    func testTheLabelIsThePagesTitleOrItsSite() {
        let url = URL(string: "https://video.example/watch?v=x")
        XCTAssertEqual(FullScreenTitle.label(title: "A short film", url: url), "A short film")
        XCTAssertEqual(FullScreenTitle.label(title: "  ", url: url), "video.example")
        XCTAssertEqual(FullScreenTitle.label(title: nil, url: nil), "Eden")
    }

    /// WebKit's full-screen window is borderless with no title: named, the
    /// window server lists it under the page's title, and it stays out of
    /// the Window menu.
    func testTheWindowServerListsTheFullScreenWindowByName() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 80, height: 60),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        XCTAssertEqual(window.title, "")
        FullScreenTitle.name(window, title: "A short film", url: nil)
        XCTAssertEqual(window.title, "A short film")
        XCTAssertTrue(window.isExcludedFromWindowsMenu)
        let listed = (CGWindowListCopyWindowInfo([.optionAll], 0) as? [[String: Any]])?
            .first { ($0[kCGWindowNumber as String] as? Int) == window.windowNumber }
        XCTAssertEqual(listed?[kCGWindowName as String] as? String, "A short film")
        // The title changes in full screen: so does the name.
        FullScreenTitle.name(window, title: "The next film", url: nil)
        XCTAssertEqual(window.title, "The next film")
    }

    /// A page not in full screen renames nothing, nor a browser's own window.
    func testAPageNotInFullScreenRenamesNothing() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let before = browser.window?.title
        let page = WKWebView(frame: .zero)
        browser.window?.contentView?.addSubview(page)
        defer { page.removeFromSuperview() }
        FullScreenTitle.follow(page)
        XCTAssertEqual(browser.window?.title, before)
    }
}
