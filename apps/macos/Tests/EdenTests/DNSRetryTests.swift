import AppKit
import WebKit
import XCTest
@testable import Eden

/// A site that couldn't be found is tried again by itself: after 1, 3 and
/// 8 seconds while its tab is in sight, never for a form or a POST, never
/// for an address that was only a guess at what was typed, and no more once
/// you go elsewhere.
@MainActor
final class DNSRetryTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "dns-retry-\(getpid())", 1)
        super.setUp()
    }

    private let site = URL(string: "https://emoji.example.com/")!

    // MARK: the policy

    func testBacksOffOneThreeEightThenStops() {
        XCTAssertEqual(DNSRetryPolicy.delays, [1, 3, 8])
        XCTAssertEqual(DNSRetryPolicy.delay(after: 0), 1)
        XCTAssertEqual(DNSRetryPolicy.delay(after: 1), 3)
        XCTAssertEqual(DNSRetryPolicy.delay(after: 2), 8)
        XCTAssertNil(DNSRetryPolicy.delay(after: 3))
        XCTAssertNil(DNSRetryPolicy.delay(after: 10))
    }

    func testOnlyLookupFailuresCount() {
        XCTAssertTrue(DNSRetryPolicy.isLookupFailure(NSURLErrorCannotFindHost))
        XCTAssertTrue(DNSRetryPolicy.isLookupFailure(NSURLErrorDNSLookupFailed))
        XCTAssertFalse(DNSRetryPolicy.isLookupFailure(NSURLErrorTimedOut))
        XCTAssertFalse(DNSRetryPolicy.isLookupFailure(NSURLErrorCannotConnectToHost))
        XCTAssertFalse(DNSRetryPolicy.isLookupFailure(NSURLErrorCancelled))
    }

    func testAPlainGetOfAWebAddressIsRetried() throws {
        XCTAssertTrue(DNSRetryPolicy.mayRetry(site, method: "GET", form: false, guessed: false, known: false))
        XCTAssertTrue(DNSRetryPolicy.mayRetry(site, method: nil, form: false, guessed: false, known: false))
        let deep = try XCTUnwrap(URL(string: "http://a.b.example.org/x?y"))
        XCTAssertTrue(DNSRetryPolicy.mayRetry(deep, method: "get", form: false, guessed: false, known: false))
    }

    func testPostAndFormsAreNeverRetried() {
        XCTAssertFalse(DNSRetryPolicy.mayRetry(site, method: "POST", form: false, guessed: false, known: true))
        XCTAssertFalse(DNSRetryPolicy.mayRetry(site, method: "PUT", form: false, guessed: false, known: true))
        // A GET form sent, or sent again, is still a form.
        XCTAssertFalse(DNSRetryPolicy.mayRetry(site, method: "GET", form: true, guessed: false, known: true))
    }

    func testTyposAndNamesWithNoDotAreNotRetried() throws {
        // No dot: never a site the field takes, a machine's name on some network.
        let intranet = try XCTUnwrap(URL(string: "http://intranet/"))
        let dotted = try XCTUnwrap(URL(string: "http://intranet./"))
        XCTAssertFalse(DNSRetryPolicy.mayRetry(intranet, method: "GET", form: false, guessed: false, known: true))
        XCTAssertFalse(DNSRetryPolicy.mayRetry(dotted, method: "GET", form: false, guessed: false, known: true))
        // Typed with no scheme to a site never visited: a typo, most likely.
        let typo = try XCTUnwrap(URL(string: "https://exmaple.cmo/"))
        XCTAssertFalse(DNSRetryPolicy.mayRetry(typo, method: "GET", form: false, guessed: true, known: false))
        // The same guess at a site you've been to is worth another go.
        XCTAssertTrue(DNSRetryPolicy.mayRetry(site, method: "GET", form: false, guessed: true, known: true))
        // Not the web.
        let files = try XCTUnwrap(URL(string: "ftp://files.example.com/"))
        XCTAssertFalse(DNSRetryPolicy.mayRetry(files, method: "GET", form: false, guessed: false, known: true))
    }

    func testWordingNoLongerSaysTheSiteDoesNotExist() {
        XCTAssertEqual(DNSRetryPolicy.trying, "Couldn't find this site. Trying again…")
        XCTAssertTrue(DNSRetryPolicy.gaveUp.hasPrefix("Couldn't find this site.\n"))
        XCTAssertTrue(DNSRetryPolicy.gaveUp.contains("Check the address or your connection."))
        XCTAssertFalse(DNSRetryPolicy.gaveUp.contains("No site"))
    }

    // MARK: a tab's tries

    private final class Counter {
        var loads = 0
        var inSight = true
    }

    private var made: [Eden.Tab] = []

    override func tearDown() {
        made.forEach { $0.close() }
        made = []
        super.tearDown()
    }

    private func tab(inSight: Bool = true) -> (Eden.Tab, DNSRetry, Counter) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(shy: true, configuration: configuration)
        made.append(tab)
        let retry = tab.dnsRetry
        let counter = Counter()
        counter.inSight = inSight
        retry.sight = { _ in counter.inSight }
        retry.load = { _ in counter.loads += 1 }
        return (tab, retry, counter)
    }

    /// What Browser.fail does with a lookup failure.
    private func fail(_ tab: Eden.Tab, _ url: URL, known: Bool = false) {
        tab.failedToArrive(tab.dnsRetry.failed(url) { _ in known }, at: url)
    }

    func testTriesThreeTimesWithBackoffThenGivesUp() {
        let (tab, retry, counter) = tab()
        retry.going(to: site, method: "GET", form: false)
        fail(tab, site)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.trying)
        XCTAssertEqual(tab.failedVisit, site)
        XCTAssertEqual(retry.nextWait, 1)
        XCTAssertTrue(retry.pending)
        for (n, wait) in [(1, 3.0), (2, 8.0)] {
            retry.fire()
            XCTAssertEqual(counter.loads, n)
            retry.going(to: site, method: "GET", form: false)   // the try itself
            fail(tab, site)
            XCTAssertEqual(tab.failure, DNSRetryPolicy.trying)
            XCTAssertEqual(retry.nextWait, wait)
        }
        retry.fire()
        XCTAssertEqual(counter.loads, 3)
        fail(tab, site)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.gaveUp)
        XCTAssertNil(retry.nextWait)
        XCTAssertFalse(retry.pending)
        XCTAssertEqual(retry.done, 3)
    }

    func testAPageThatArrivesEndsTheTries() {
        let (tab, retry, counter) = tab()
        fail(tab, site)
        XCTAssertTrue(retry.pending)
        tab.failure = nil   // the page came (Browser's didCommit)
        XCTAssertFalse(retry.pending)
        retry.fire()
        XCTAssertEqual(counter.loads, 0)
    }

    func testGoingElsewhereEndsTheTries() throws {
        let (tab, retry, counter) = tab()
        fail(tab, site)
        retry.going(to: try XCTUnwrap(URL(string: "https://example.com/")), method: "GET", form: false)
        XCTAssertFalse(retry.pending)
        retry.fire()
        XCTAssertEqual(counter.loads, 0)
    }

    func testAPostIsNotTried() {
        let (tab, retry, counter) = tab()
        retry.going(to: site, method: "POST", form: true)
        fail(tab, site)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.gaveUp)
        XCTAssertFalse(retry.pending)
        retry.fire()
        XCTAssertEqual(counter.loads, 0)
    }

    func testATypedGuessIsTriedOnlyForASiteYouKnow() throws {
        let typo = try XCTUnwrap(URL(string: "https://exmaple.cmo/"))
        let (tab, retry, _) = tab()
        retry.typedGuess(typo)
        retry.going(to: typo, method: "GET", form: false)
        fail(tab, typo, known: false)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.gaveUp)

        let (known, knownRetry, _) = self.tab()
        knownRetry.typedGuess(site)
        knownRetry.going(to: site, method: "GET", form: false)
        fail(known, site, known: true)
        XCTAssertEqual(known.failure, DNSRetryPolicy.trying)
    }

    /// A guess once typed is not carried into an address typed out in
    /// full for the same site after it.
    func testAnAddressTypedAfterAGuessIsNoGuess() {
        let (tab, retry, _) = tab()
        retry.typedGuess(site)
        retry.going(to: site, method: "GET", form: false)
        fail(tab, site, known: false)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.gaveUp)
        retry.typedGuess(nil)
        tab.failure = nil
        retry.going(to: site, method: "GET", form: false)
        fail(tab, site, known: false)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.trying)
    }

    /// A guess belongs to the load it began: the same site opened again
    /// another way, after it failed, is tried again as any page is.
    func testAGuessIsOnlyTheLoadItBegan() {
        let (tab, retry, _) = tab()
        retry.typedGuess(site)
        retry.going(to: site, method: "GET", form: false)
        fail(tab, site, known: false)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.gaveUp)
        tab.failure = nil
        retry.going(to: site, method: "GET", form: false)   // a pin or a link, not the field
        fail(tab, site, known: false)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.trying)
    }

    func testABackgroundTabWaitsToBeLookedAt() {
        let (tab, retry, counter) = tab(inSight: false)
        fail(tab, site)
        XCTAssertEqual(tab.failure, DNSRetryPolicy.trying)
        XCTAssertTrue(retry.waitingForSight)
        retry.fire()   // the time came, nobody looking
        XCTAssertEqual(counter.loads, 0)
        XCTAssertTrue(retry.waitingForSight)
        counter.inSight = true
        retry.fire()   // looked at (DNSRetry.shown)
        XCTAssertEqual(counter.loads, 1)
        XCTAssertFalse(retry.waitingForSight)
    }

    /// A window uncovered or brought out of the Dock: the tab in it is
    /// looked at again, and a try waiting for that goes.
    func testAWindowComingIntoSightTriesWhatWaited() {
        let (tab, retry, counter) = tab(inSight: false)
        fail(tab, site)
        XCTAssertTrue(retry.waitingForSight)
        DNSRetry.windowsMoved()
        XCTAssertEqual(counter.loads, 0, "still out of sight")
        XCTAssertTrue(retry.waitingForSight)
        counter.inSight = true
        DNSRetry.windowsMoved()
        XCTAssertEqual(counter.loads, 1)
        XCTAssertFalse(retry.waitingForSight)
    }

    func testANetworkChangeTriesAtOnce() {
        let (tab, retry, counter) = tab()
        fail(tab, site)
        XCTAssertEqual(counter.loads, 0)
        DNSRetry.networkChanged()
        XCTAssertEqual(counter.loads, 1)
        XCTAssertFalse(retry.pending)
    }

    func testTheTimerFiresByItself() {
        let (tab, _, counter) = tab()
        fail(tab, site)
        let tried = expectation(description: "tried after a second")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            XCTAssertEqual(counter.loads, 1)
            tried.fulfill()
        }
        wait(for: [tried], timeout: 3)
    }
}
