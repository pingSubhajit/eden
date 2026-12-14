import AppKit
import WebKit
import XCTest
@testable import Eden

/// The last window closed: its tabs go to sleep one after another, not all
/// at once, and the window back stops the rest. Nothing is shown.
@MainActor
final class SleepShutOrderTests: XCTestCase {
    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "sleep-shut-order-\(getpid())", 1)
        }
        super.setUp()
    }

    private var browser: Browser?
    /// The four pages made here; the browser may have a tab of its own too.
    private var pages: [Tab] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.prefs.sleepsTabs = true
        browser.prefs.keepsSitesAwake = false
        for n in 0..<4 {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let tab = Tab(configuration: configuration)
            let address = try XCTUnwrap(URL(string: "https://site\(n).example/"))
            tab.setAddressOptimistically(address)
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            pages.append(tab)
            tab.web.loadHTMLString("<title>Page \(n)</title><p>\(n)</p>", baseURL: address)
        }
        // Built and loaded, so each is pictured as it sleeps, as a real tab is.
        for _ in 0..<50 where pages.contains(where: { $0.loading || $0.web.isLoading }) {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    override func tearDown() {
        browser?.shut = false
        browser?.closeAll()
        browser = nil
        pages = []
    }

    func testOneAtATimeAndASecondCallAddsNothingTwice() async throws {
        let browser = try XCTUnwrap(browser)
        browser.shut = true
        browser.sleepShut(again: false)
        let queued = try XCTUnwrap(browser.shutting, "going one at a time")
        XCTAssertTrue(pages.allSatisfy { page in queued.contains { $0 === page } }, "every page waits its turn")
        XCTAssertEqual(pages.filter(\.asleep).count, 0, "none asleep in the same moment")
        browser.sleepShut(again: false)
        let again = try XCTUnwrap(browser.shutting)
        XCTAssertEqual(Set(again.map(ObjectIdentifier.init)).count, again.count,
                       "a second call queues none twice, the one going to sleep included")
        XCTAssertTrue(again.first === queued.first, "the one going stays first")
        for _ in 0..<150 where browser.shutting != nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(browser.shutting)
        XCTAssertEqual(pages.filter(\.asleep).count, pages.count, "in the end, every page asleep")
    }

    func testTheWindowBackStopsTheRest() async throws {
        let browser = try XCTUnwrap(browser)
        browser.shut = true
        browser.sleepShut(again: false)
        XCTAssertNotNil(browser.shutting)
        browser.shut = false
        try await Task.sleep(for: .seconds(3.5))
        XCTAssertNil(browser.shutting, "stopped at the next turn, nothing more put to sleep")
        XCTAssertLessThan(pages.filter(\.asleep).count, pages.count)
    }
}
