import AppKit
import WebKit
import XCTest
@testable import Eden

/// Reload on a page whose process has stopped answering ends that process
/// and loads the page in a new one; one that answers is reloaded as before,
/// in its own process. Before, reloading a hung page did nothing, and only
/// quitting Eden brought it back. Nothing is shown.
@MainActor
final class HungPageReloadTests: XCTestCase {
    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "hung-page-reload-\(getpid())", 1)
        }
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        Web.responsiveInTest = nil
    }

    func testReloadOnAHungPageStartsANewProcess() async throws {
        try await withPage { tab in
            let first = try XCTUnwrap(self.process(tab))
            // Stuck for good, as a page in an endless loop is.
            _ = try await tab.web.evaluateJavaScript("setTimeout(function () { for (;;) {} }, 0); true;")
            try await Task.sleep(for: .milliseconds(300))
            var asked = 0
            Web.responsiveInTest = { _ in asked += 1; return false }
            tab.reload()
            XCTAssertEqual(asked, 1, "the reload asked whether the page answers")
            Web.responsiveInTest = nil
            // Asked nothing until the process is a new one: the stuck one
            // never answers.
            try await self.until("a new process") { self.process(tab).map { $0 != first } ?? false }
            try await self.until("the page is back") { await self.title(tab.web) == "loaded" }
            XCTAssertNotEqual(self.process(tab), first, "the page came back in a new process")
            XCTAssertNil(tab.failure)
            XCTAssertFalse(tab.endedOnPurpose(), "the end it reported was taken as the reload's, once")
            // The new process crashing a moment on is a crash like any other:
            // the page is brought back, or marked to be when shown.
            let second = try XCTUnwrap(self.process(tab))
            tab.web.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
            try await self.until("the crash is recovered from") {
                if tab.stale { return true }
                guard let now = self.process(tab), now != second else { return false }
                return await self.title(tab.web) == "loaded"
            }
        }
    }

    func testReloadOnAnAnsweringPageKeepsItsProcess() async throws {
        try await withPage { tab in
            let first = try XCTUnwrap(self.process(tab))
            _ = try await tab.web.evaluateJavaScript("document.title = 'changed'; true;")
            Web.responsiveInTest = { _ in true }
            tab.reload()
            try await self.until("the page is reloaded") { await self.title(tab.web) == "loaded" }
            XCTAssertEqual(self.process(tab), first, "a page that answers keeps its process")
            XCTAssertFalse(tab.endedOnPurpose())
        }
    }

    func testAViewWithNoProcessHasNothingToEnd() {
        let web = WKWebView()
        XCTAssertFalse(Web.endIfHung(web, responsive: { _ in false }))
    }

    private func withPage(_ body: (Tab) async throws -> Void) async throws {
        let server = try LocalPageServer(["/": .init(type: "text/html; charset=utf-8", body: "<title>loaded</title><p>hi</p>", uncached: true)])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        window.contentView = tab.web
        tab.go(to: server.url("/"))
        try await until("the page loads") { await self.title(tab.web) == "loaded" }
        try await body(tab)
    }

    private func process(_ tab: Tab) -> Int? {
        let id = tab.web.value(forKey: "_webProcessIdentifier") as? Int ?? 0
        return id > 0 ? id : nil
    }

    /// The page's title, or nil for a page that can't answer.
    private func title(_ web: WKWebView) async -> String? {
        await withCheckedContinuation { continuation in
            web.evaluateJavaScript("document.title") { value, error in
                continuation.resume(returning: error == nil ? value as? String : nil)
            }
        }
    }

    private func until(_ what: String, timeout: TimeInterval = 15, _ check: () async -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if await check() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("timed out waiting: \(what)")
        throw CancellationError()
    }
}
