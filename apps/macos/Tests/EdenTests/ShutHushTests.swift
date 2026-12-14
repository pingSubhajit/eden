import AppKit
import WebKit
import XCTest
@testable import Eden

/// Closing the last window stops the sound its tabs play: a video floated
/// out of the window plays on, and nothing is paused while a window is
/// still open. Nothing is shown.
@MainActor
final class ShutHushTests: XCTestCase {
    private var browser: Browser?

    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "shut-hush-\(getpid())", 1)
        }
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
    }

    override func tearDown() {
        browser?.shut = false
        browser?.closeAll()
        browser = nil
    }

    func testTheLastWindowClosedStopsItsSound() throws {
        let browser = try XCTUnwrap(browser)
        let playing = try page("https://example.com/video", in: browser)
        let quiet = try page("https://example.com/text", in: browser)
        playing.noisy = true
        XCTAssertTrue(browser.hushShut().isEmpty, "nothing while the window is open")
        browser.shut = true
        XCTAssertEqual(browser.hushShut().map(\.id), [playing.id])
        XCTAssertFalse(browser.hushesOnShut(quiet))
    }

    func testAVideoFloatedOutPlaysOn() throws {
        let browser = try XCTUnwrap(browser)
        let floated = try page("https://example.com/video", in: browser)
        floated.noisy = true
        floated.floating = true
        browser.shut = true
        XCTAssertTrue(browser.hushShut().isEmpty)
    }

    private func page(_ url: String, in browser: Browser) throws -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(try XCTUnwrap(URL(string: url)))
        _ = tab.web
        browser.prepare(tab)
        browser.insert(tab, at: browser.tabs.count)
        return tab
    }
}
