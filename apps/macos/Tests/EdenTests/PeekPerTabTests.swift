import AppKit
import WebKit
import XCTest
@testable import Eden

/// Each tab keeps its own peek: another tab sets it aside, coming back puts
/// it up again as it was, and it goes with its tab.
@MainActor
final class PeekPerTabTests: XCTestCase {
    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "peek-per-tab-\(getpid())", 1)
        }
        super.setUp()
    }

    private static let tall = LocalPageServer.Page(
        type: "text/html; charset=utf-8",
        body: "<!doctype html><title>Tall</title><div style='height:6000px'>tall</div>")

    private func start(_ extra: [String: LocalPageServer.Page] = [:]) throws -> (LocalPageServer, Browser) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let pages = ["/": Self.tall, "/one": Self.tall, "/two": Self.tall].merging(extra) { $1 }
        return (try LocalPageServer(pages), Browser(record: WindowRecord()))
    }

    /// A tab of the row with its page on, in front.
    private func open(_ url: URL, in browser: Browser) -> Eden.Tab? {
        browser.newTab()
        browser.active?.go(to: url)
        return browser.active
    }

    func testEachTabKeepsItsOwnPeekAndGetsItBack() async throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let first = try XCTUnwrap(browser.peekTab)
        XCTAssertTrue(browser.peekInFront)
        XCTAssertTrue(browser.peekPage(for: a) === first)

        // Another tab: A's peek waits on it, and nothing is up over B.
        let b = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertNil(browser.peekTab)
        XCTAssertTrue(browser.peekWaits(first))
        XCTAssertTrue(browser.peekPage(for: a) === first, "still A's, for its row's mark")
        XCTAssertNil(browser.peekPage(for: b))

        // A peek of B's own: A's isn't lost.
        browser.peek(server.url("/two"), from: b)
        let second = try XCTUnwrap(browser.peekTab)
        XCTAssertFalse(first === second)
        XCTAssertTrue(browser.peekPage(for: a) === first)
        XCTAssertTrue(browser.peekPage(for: b) === second)
        XCTAssertNotNil(first.built, "A's peek is still open")

        // Back on A, A's comes back and B's waits.
        browser.select(a)
        XCTAssertTrue(browser.peekTab === first)
        XCTAssertEqual(browser.peekFrom, a.id)
        XCTAssertTrue(browser.peekInFront)
        XCTAssertTrue(browser.peekWaits(second))

        browser.select(b)
        XCTAssertTrue(browser.peekTab === second)
        XCTAssertTrue(browser.peekWaits(first))
        XCTAssertEqual(browser.allPeekPages.count, 2)
    }

    /// The page that comes back is the one left: not loaded again, and
    /// scrolled where it was.
    func testAPeekComesBackAsItWasLeft() async throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the peek loads") { await self.title(peek.web) == "Tall" && !peek.web.isLoading }
        _ = try await peek.web.evaluateJavaScript("window.scrollTo(0, 1500); window.left = 'here'; 0")
        let asked = server.requests.filter { $0 == "/one" }.count

        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        browser.select(a)
        XCTAssertTrue(browser.peekTab === peek)

        let left = try await peek.web.evaluateJavaScript("window.left")
        XCTAssertEqual(left as? String, "here", "the same page, not loaded again")
        let scrolled = try await peek.web.evaluateJavaScript("window.scrollY")
        XCTAssertEqual(scrolled as? Double, 1500)
        XCTAssertEqual(server.requests.filter { $0 == "/one" }.count, asked)
    }

    /// Out of sight, a peek still loading stops; up again, it loads.
    func testAWaitingPeekDoesNotKeepLoading() async throws {
        let (server, browser) = try start(["/slow": .init(type: "text/html", body: "", hangs: true)])
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/slow"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the peek is asking") { server.requests.contains("/slow") && peek.web.isLoading }

        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        try await until("set aside, it stops loading") { !peek.web.isLoading }

        browser.select(a)
        try await until("up again, it asks again") { server.requests.filter { $0 == "/slow" }.count == 2 }
    }

    /// A peek whose load is still waiting its turn (LoadTurns) when it is
    /// set aside doesn't load out of sight once a turn is free; up again,
    /// it does.
    func testAWaitingPeekWhoseLoadWasQueuedDoesNotLoadOutOfSight() async throws {
        let (server, browser) = try start()
        let turns = LoadTurns.shared.at
        defer { LoadTurns.shared.at = turns; server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        try await until("the tab loads") { server.requests.contains("/") }
        LoadTurns.shared.at = 0
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        _ = peek.web
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(server.requests.contains("/one"), "queued, with no turn free")

        _ = try XCTUnwrap(open(server.url("/two"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        // A turn free, and something else asking for one, runs the queue.
        LoadTurns.shared.at = turns
        _ = browser.benchOpen(server.url("/"))
        try await until("the queue moves on") { server.requests.contains("/two") }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(server.requests.contains("/one"), "not loaded out of sight")

        browser.select(a)
        XCTAssertTrue(browser.peekTab === peek)
        try await until("up again, it loads") { server.requests.contains("/one") }
    }

    /// The same for a reload of a page that had arrived, still waiting its
    /// turn as the peek is set aside.
    func testAWaitingPeekWhoseReloadWasQueuedDoesNotReloadOutOfSight() async throws {
        let (server, browser) = try start()
        let turns = LoadTurns.shared.at
        defer { LoadTurns.shared.at = turns; server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        try await until("the peek loads") { await self.title(peek.web) == "Tall" && !peek.loading && !peek.web.isLoading }
        let asked = server.requests.filter { $0 == "/one" }.count

        LoadTurns.shared.at = 0
        peek.reload()
        XCTAssertTrue(LoadTurns.shared.waits(peek.web), "queued, with no turn free")
        _ = try XCTUnwrap(open(server.url("/two"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        LoadTurns.shared.at = turns
        _ = browser.benchOpen(server.url("/"))
        try await until("the queue moves on") { server.requests.contains("/two") }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(server.requests.filter { $0 == "/one" }.count, asked, "not reloaded out of sight")

        browser.select(a)
        try await until("up again, it loads") { server.requests.filter { $0 == "/one" }.count > asked }
    }

    /// A waiting peek's own page going elsewhere by itself (a script, a
    /// refresh) doesn't load out of sight: it goes there when it is back.
    func testAWaitingPeekGoesWhereItsPageAskedOnlyWhenBack() async throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        try await until("the peek loads") { await self.title(peek.web) == "Tall" && !peek.loading && !peek.web.isLoading }
        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))

        _ = try await peek.web.evaluateJavaScript("location.href = '/two'; 0")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(server.requests.contains("/two"), "not loaded out of sight")
        XCTAssertEqual(peek.web.url?.path, "/one")

        browser.select(a)
        XCTAssertTrue(browser.peekTab === peek)
        try await until("back, it goes where its page asked") { server.requests.contains("/two") && peek.web.url?.path == "/two" }

        // A step back asked for while waiting isn't made into a new visit.
        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        _ = try await peek.web.evaluateJavaScript("history.back(); 0")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(peek.web.url?.path, "/two", "not stepped back out of sight")
        browser.select(a)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(peek.web.url?.path, "/two")
        XCTAssertEqual(peek.web.backForwardList.backList.count, 1, "and no new page on top of the history")
    }

    /// Set aside on its way from one page to another, a peek goes on to the
    /// page it was going to when it is back, not the one it left.
    func testAPeekLeftOnItsWayGoesOnWhenBack() async throws {
        let (server, browser) = try start(["/slow": .init(type: "text/html", body: "", hangs: true)])
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the peek loads") { await self.title(peek.web) == "Tall" && !peek.loading && !peek.web.isLoading }
        _ = try await peek.web.evaluateJavaScript("location.href = '/slow'; 0")
        try await until("on its way") { server.requests.contains("/slow") && peek.web.isLoading }

        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        try await until("set aside, it stops") { !peek.web.isLoading }
        let left = server.requests.filter { $0 == "/one" }.count

        browser.select(a)
        try await until("back, it goes on") { server.requests.filter { $0 == "/slow" }.count == 2 }
        XCTAssertEqual(server.requests.filter { $0 == "/one" }.count, left, "not the page it left")
    }

    /// A reload under way as the peek is set aside is stopped, not left to
    /// bring a new document in out of sight; it loads when back.
    func testAReloadUnderWayStopsWhenSetAside() async throws {
        let (server, browser) = try start(["/stall": .init(type: "text/html", body: "<!doctype html><title>Stall</title>")])
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/stall"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the peek loads") { await self.title(peek.web) == "Stall" && !peek.web.isLoading }
        server.stop()
        let hanging = try LocalPageServer(["/stall": .init(type: "text/html", body: "", hangs: true)], port: server.port)
        defer { hanging.stop() }
        peek.web.reload()
        try await until("the reload is under way") { hanging.requests.contains("/stall") && peek.arriving }

        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        try await until("set aside, it stops") { !peek.web.isLoading }
        XCTAssertFalse(peek.arriving)

        browser.select(a)
        try await until("back, it loads again") { hanging.requests.filter { $0 == "/stall" }.count == 2 }
    }

    /// A form on its way as the peek is set aside is stopped, and the page
    /// it was sent from comes back as it was, still filled in, not loaded
    /// again.
    func testAFormOnItsWayLeavesItsPageFilledIn() async throws {
        let (server, browser) = try start([
            "/form": .init(type: "text/html", body: "<!doctype html><title>Form</title><form method=post action=/send><input name=q></form>"),
            "/send": .init(type: "text/html", body: "", hangs: true),
        ])
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/form"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the form loads") { await self.title(peek.web) == "Form" && !peek.web.isLoading }
        _ = try await peek.web.evaluateJavaScript("document.forms[0].q.value = 'typed'; document.forms[0].submit(); 0")
        try await until("the form is on its way") { server.requests.contains("/send") && peek.arriving }

        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        try await until("set aside, it stops") { !peek.web.isLoading }
        browser.select(a)
        try await Task.sleep(for: .milliseconds(500))
        let typed = try await peek.web.evaluateJavaScript("document.forms[0].q.value")
        XCTAssertEqual(typed as? String, "typed")
        XCTAssertEqual(server.requests.filter { $0 == "/form" }.count, 1, "not loaded again")
        XCTAssertEqual(server.requests.filter { $0 == "/send" }.count, 1, "nor sent again")
    }

    /// A page that has arrived, still fetching a picture, isn't stopped and
    /// loaded again on the way back: what is in it stays.
    func testAnArrivedPeekStillFetchingIsNotLoadedAgain() async throws {
        let (server, browser) = try start([
            "/img": .init(type: "text/html", body: "<!doctype html><title>Img</title><img src=/never>"),
            "/never": .init(type: "image/png", body: "", hangs: true),
        ])
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/img"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the page arrives, its picture still coming") {
            await self.title(peek.web) == "Img" && server.requests.contains("/never")
        }
        _ = try await peek.web.evaluateJavaScript("window.typed = 'kept'; 0")

        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))
        browser.select(a)
        try await Task.sleep(for: .milliseconds(500))
        let typed = try await peek.web.evaluateJavaScript("window.typed")
        XCTAssertEqual(typed as? String, "kept")
        XCTAssertEqual(server.requests.filter { $0 == "/img" }.count, 1, "not loaded again")
    }

    func testClosingATabClosesItsWaitingPeekAndNoOther() async throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let first = try XCTUnwrap(browser.peekTab)
        let b = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/two"), from: b)
        let second = try XCTUnwrap(browser.peekTab)

        browser.close(a)
        XCTAssertFalse(browser.peekWaits(first))
        XCTAssertNil(first.built, "its page is let go")
        XCTAssertTrue(browser.peekTab === second, "B's peek stays up")

        browser.close(b)
        XCTAssertNil(browser.peekTab)
        XCTAssertNil(second.built)
        XCTAssertTrue(browser.allPeekPages.isEmpty)
    }

    /// Put to sleep, a tab lets its waiting peek go with its page.
    func testATabPutToSleepLetsItsPeekGo() async throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        try await until("the tab loads") { await self.title(a.web) == "Tall" && !a.loading }
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        try await until("the peek loads") { await self.title(peek.web) == "Tall" && !peek.loading }
        _ = try XCTUnwrap(open(server.url("/"), in: browser))
        XCTAssertTrue(browser.peekWaits(peek))

        var outcome: String?
        browser.sleep(a) { outcome = $0 }
        try await until("the tab is put to sleep") { outcome != nil }
        XCTAssertEqual(outcome, "asleep")
        XCTAssertTrue(a.asleep)
        XCTAssertNil(browser.peekPage(for: a))
        XCTAssertNil(peek.built)
    }

    /// Left waiting as long as a tab sleeps after, a peek goes; one just
    /// set aside stays.
    func testAPeekLeftWaitingLongEnoughGoes() async throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let peek = try XCTUnwrap(browser.peekTab)
        try await until("the peek loads") { await self.title(peek.web) == "Tall" && !peek.loading }
        _ = try XCTUnwrap(open(server.url("/"), in: browser))

        browser.dropIdlePeeks(waiting: 3600)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(browser.peekWaits(peek), "not yet")

        browser.dropIdlePeeks(waiting: 0)
        try await until("let go") { !browser.peekWaits(peek) }
        XCTAssertNil(browser.peekPage(for: a))
        XCTAssertNil(peek.built)
    }

    /// The window closing, or another space, lets every peek go.
    func testClosingAllLetsEveryPeekGo() throws {
        let (server, browser) = try start()
        defer { server.stop(); browser.closeAll() }
        let a = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/one"), from: a)
        let first = try XCTUnwrap(browser.peekTab)
        let b = try XCTUnwrap(open(server.url("/"), in: browser))
        browser.peek(server.url("/two"), from: b)
        let second = try XCTUnwrap(browser.peekTab)

        browser.closeAllPeeks()
        XCTAssertTrue(browser.allPeekPages.isEmpty)
        XCTAssertNil(first.built)
        XCTAssertNil(second.built)
    }

    private func hold(_ web: WKWebView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = web
        return window
    }

    private func title(_ web: WKWebView) async -> String? {
        try? await web.evaluateJavaScript("document.title") as? String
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
