import AppKit
import EdenCore
import WebKit
import XCTest
@testable import Eden

/// The Mac keeps its stores' session cookies (SessionCookies): the store a
/// tab is given has its session written down, sealed, and Clear Website
/// Data takes it.
@MainActor
final class SessionCookiesWiringTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "session-cookies-\(getpid())", 1)
        super.setUp()
    }

    private var saved: URL { Store.file("Session cookies") }

    func testATabsStoreHasItsSessionWrittenDownAndClearWebsiteDataTakesIt() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let store = Spaces.store(for: browser.spaceID)
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .domain: ".wiring.example", .path: "/", .name: "wide", .value: "1",
        ]))
        await store.httpCookieStore.setCookie(cookie)
        try await Task.sleep(for: .milliseconds(100))
        await SessionCookies.shared.flush()
        let files = try FileManager.default.contentsOfDirectory(atPath: saved.path)
        XCTAssertFalse(files.isEmpty, "the session written down")

        // Pages wait for nothing once it is back.
        var went = false
        SessionCookies.shared.whenRestored(store) { went = true }
        XCTAssertTrue(went)

        browser.clearSites()
        await SessionCookies.shared.flush()
        let left = (try? FileManager.default.contentsOfDirectory(atPath: saved.path)) ?? []
        XCTAssertTrue(left.isEmpty, "gone with the site data")
    }

    // An existing file puts the store on the real restore queue. Stay on
    // the main actor until the navigation and any Stop have both run.
    private func withRestoringSession(from page: InternalPage? = nil, shouldLoad: Bool,
                                      _ start: (Tab, URL) -> Void) async throws {
        _ = NSApplication.shared
        let name = UUID().uuidString
        try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        try Data().write(to: saved.appendingPathComponent(name + ".sealed"))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        if let page { tab.show(page) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let view = tab.web
        window.contentView = view
        let store = view.configuration.websiteDataStore
        SessionCookies.shared.keep(store, as: name, restoring: true)
        defer {
            SessionCookies.shared.forget(named: name)
            tab.close()
            window.close()
        }
        let url = try XCTUnwrap(URL(string: "data:text/html,hello"))
        start(tab, url)
        XCTAssertFalse(view.isLoading)
        XCTAssertNil(view.url)
        await withCheckedContinuation { finished in
            SessionCookies.shared.whenRestored(store) { finished.resume() }
        }
        XCTAssertEqual(view.isLoading || view.url == url, shouldLoad)
    }

    func testCurrentLoadStartsWhenTheSessionReturns() async throws {
        try await withRestoringSession(shouldLoad: true) { tab, url in tab.go(to: url) }
    }

    func testStopCancelsNavigationWaitingForTheSession() async throws {
        try await withRestoringSession(shouldLoad: false) { tab, url in
            tab.go(to: url)
            tab.stop()
        }
    }

    func testBackToHistoryWhileWaitingForTheSession() async throws {
        let history = InternalPage(.history)
        try await withRestoringSession(from: history, shouldLoad: false) { tab, url in
            tab.go(to: url)
            XCTAssertTrue(tab.canGoBack)
            tab.back()
            XCTAssertEqual(tab.page, history)
        }
    }

    func testStopCancelsWakeWaitingForTheSession() async throws {
        try await withRestoringSession(shouldLoad: false) { tab, url in
            tab.restore(url: url, title: "Saved")
            XCTAssertTrue(tab.wake())
            tab.stop()
        }
    }

    func testAPrivateTabsStoreIsNeverKept() {
        var went = false
        SessionCookies.shared.whenRestored(.nonPersistent()) { went = true }
        XCTAssertTrue(went, "nothing to wait for, and nothing written")
    }
}
