import AppKit
import XCTest
@testable import Eden

/// In full screen on a screen faster than 60 Hz the window doesn't say it is
/// opaque, so the Mac keeps drawing it with everything else and its own
/// animations go on. With glass off the colour of the ground
/// is the same either way. Nothing is shown.
@MainActor
final class GroundOpacityTests: XCTestCase {
    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "ground-opacity-\(getpid())", 1)
        }
        super.setUp()
    }

    func testBackingForGlassAndFullScreen() {
        XCTAssertFalse(Browser.opaqueGround(glassy: true, fullScreen: false, maxRefreshRate: 60))
        XCTAssertTrue(Browser.opaqueGround(fullScreen: false, maxRefreshRate: 120))
        XCTAssertTrue(Browser.opaqueGround(fullScreen: true, maxRefreshRate: 60))
        XCTAssertFalse(Browser.opaqueGround(fullScreen: true, maxRefreshRate: 120))
    }

    func testTheWindowFollowsFullScreenWithTheSameGround() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let previous = (browser.prefs.glass, browser.prefs.glassPages)
        defer {
            (browser.prefs.glass, browser.prefs.glassPages) = previous
            browser.closeAll()
        }
        browser.reduceTransparency = false
        browser.prefs.glass = false
        let window = NSWindow(contentRect: NSRect(x: -30_000, y: -30_000, width: 900, height: 600),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        browser.fullScreen = false
        browser.paintGround(window, maxRefreshRate: 120)
        XCTAssertTrue(window.isOpaque)
        XCTAssertNotEqual(window.backgroundColor, .clear)

        browser.freshBlankTab()
        browser.prefs.glass = true
        browser.prefs.glassPages = false
        browser.paintGround(window)
        XCTAssertFalse(window.isOpaque)
        XCTAssertEqual(window.backgroundColor, .clear)
        XCTAssertFalse(browser.pagesOnGlass)
        browser.prefs.glassPages = true
        XCTAssertTrue(browser.pagesOnGlass)
        browser.reduceTransparency = true
        browser.paintGround(window)
        XCTAssertFalse(browser.glassy)
        XCTAssertFalse(browser.pagesOnGlass)
        XCTAssertTrue(window.isOpaque)
        XCTAssertNotEqual(window.backgroundColor, .clear)
        browser.reduceTransparency = false
        browser.fullScreen = true
        XCTAssertFalse(browser.glassy)
        XCTAssertFalse(browser.pagesOnGlass)
        browser.paintGround(window, maxRefreshRate: 120)
        XCTAssertFalse(window.isOpaque, "full screen at 120 Hz: drawn with everything else")
        XCTAssertEqual(window.backgroundColor, Palette.NS.ground, "the page's own ground, edge to edge")

        browser.paintGround(window, maxRefreshRate: 60)
        XCTAssertTrue(window.isOpaque, "a 60 Hz screen is as before")

        browser.fullScreen = false
        browser.paintGround(window, maxRefreshRate: 120)
        XCTAssertFalse(window.isOpaque)
        XCTAssertTrue(browser.pagesOnGlass)
        browser.newShyTab()
        XCTAssertFalse(browser.pagesOnGlass)
        browser.prefs.glass = false
        browser.paintGround(window, maxRefreshRate: 120)
        XCTAssertTrue(window.isOpaque)
    }
}
