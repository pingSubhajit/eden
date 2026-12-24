import CryptoKit
import WebKit
import XCTest
@testable import EdenCore

/// A site's session cookies kept across a quit (SessionCookies): written
/// sealed a moment after they change, put back before a page loads, gone
/// with a fresh start or the store's site data.
@MainActor
final class SessionCookiesTests: XCTestCase {
    private var folder: URL!
    private let key = SymmetricKey(size: .bits256)

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("session-cookies-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func keeper() -> SessionCookies {
        let key = key
        return SessionCookies(folder: folder, key: { key })
    }

    private func cookie(_ name: String, expires: Date? = nil) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .domain: ".youtube.example", .path: "/", .name: name, .value: "secret-\(name)", .secure: "TRUE",
        ]
        if let expires { properties[.expires] = expires }
        return HTTPCookie(properties: properties)!
    }

    private func names(_ store: WKWebsiteDataStore) async -> [String] {
        await store.httpCookieStore.allCookies().map(\.name).sorted()
    }

    /// WebKit can report a change after the operation returns, even after
    /// a flush. When checking what the flush leaves pending, let the store
    /// report each change before asking for the flush.
    private func change(_ jar: WKHTTPCookieStore, _ edit: () async -> Void) async {
        let observer = CookieChange()
        jar.add(observer)
        defer { jar.remove(observer) }
        await edit()
        await fulfillment(of: [observer.reported], timeout: 5)
    }

    func testASessionCookieComesBackInTheNextRunAndALastingOneIsLeftToWebKit() async throws {
        let before = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(before, as: "space", restoring: true)
        await before.httpCookieStore.setCookie(cookie("wide"))
        await before.httpCookieStore.setCookie(cookie("PREF", expires: Date().addingTimeInterval(86_400)))
        try await Task.sleep(for: .milliseconds(100))
        await first.flush()

        let sealed = try Data(contentsOf: folder.appendingPathComponent("space.sealed"))
        XCTAssertNil(sealed.range(of: Data("secret-wide".utf8)), "sealed, not written in the clear")

        // The next run: a store with nothing in it, as WebKit leaves one.
        let after = WKWebsiteDataStore.nonPersistent()
        let second = keeper()
        second.keep(after, as: "space", restoring: true)
        let back = expectation(description: "back before a page loads")
        second.whenRestored(after) { back.fulfill() }
        await fulfillment(of: [back], timeout: 5)
        let names = await names(after)
        XCTAssertEqual(names, ["wide"], "the session cookie back; the lasting one is WebKit's to keep")
        let restored = await after.httpCookieStore.allCookies()
        let wide = try XCTUnwrap(restored.first)
        XCTAssertTrue(wide.isSessionOnly)
        XCTAssertTrue(wide.isSecure)
        XCTAssertEqual(wide.value, "secret-wide")
    }

    func testAFreshStartForgetsThem() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(cookie("wide"))
        try await Task.sleep(for: .milliseconds(100))
        await first.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("space.sealed").path))

        let fresh = WKWebsiteDataStore.nonPersistent()
        let next = keeper()
        next.keep(fresh, as: "space", restoring: false)
        await next.flush()
        let names = await names(fresh)
        XCTAssertEqual(names, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("space.sealed").path))
    }

    func testForgettingAStoreTakesItsFile() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(cookie("wide"))
        try await Task.sleep(for: .milliseconds(100))
        await keeper.flush()
        keeper.forget(store)
        await keeper.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("space.sealed").path))
        keeper.forget(named: "another")
    }

    func testAWrongKeyPutsNothingBack() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(cookie("wide"))
        try await Task.sleep(for: .milliseconds(100))
        await first.flush()

        let other = SymmetricKey(size: .bits256)
        let stranger = SessionCookies(folder: folder, key: { other })
        let after = WKWebsiteDataStore.nonPersistent()
        stranger.keep(after, as: "space", restoring: true)
        let back = expectation(description: "done, with nothing")
        stranger.whenRestored(after) { back.fulfill() }
        await fulfillment(of: [back], timeout: 5)
        let names = await names(after)
        XCTAssertEqual(names, [])
    }

    func testClearingWhileTheyAreComingBackPutsNothingBack() async throws {
        let before = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(before, as: "space", restoring: true)
        await before.httpCookieStore.setCookie(cookie("wide"))
        try await Task.sleep(for: .milliseconds(100))
        await first.flush()

        // Clear Website Data opening a space's store, and so its restore,
        // and clearing it at once.
        let after = WKWebsiteDataStore.nonPersistent()
        let second = keeper()
        second.keep(after, as: "space", restoring: true)
        second.cleared(after)
        var went = false
        second.whenRestored(after) { went = true }
        XCTAssertTrue(went, "nothing to wait for once cleared")
        try await Task.sleep(for: .milliseconds(300))
        await second.flush()
        let names = await names(after)
        XCTAssertEqual(names, [], "what was cleared stays cleared")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("space.sealed").path))
    }

    func testAFlushWaitsForTheWriteAlreadyUnderWay() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let writing = expectation(description: "the first write asked for its key")
        let gate = Gate()
        gate.close()
        let lock = Lock(key: key)
        let keeper = SessionCookies(folder: folder, key: {
            if let key = lock.key { return key }
            writing.fulfill()
            gate.pass()
            return nil
        })
        keeper.keep(store, as: "space", restoring: true)
        let jar = store.httpCookieStore
        await change(jar) { await jar.setCookie(cookie("wide")) }
        await fulfillment(of: [writing], timeout: 5)
        XCTAssertTrue(keeper.unwritten)

        // Queue the flush before the first write reports its failure.
        // Only the second write has a key and can finish the job.
        lock.open()
        Task { gate.open() }
        await keeper.flush()
        XCTAssertFalse(keeper.unwritten)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("space.sealed").path))
    }

    func testWithTheDeviceLockedTheyWaitForItToOpen() async throws {
        let before = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(before, as: "space", restoring: true)
        await before.httpCookieStore.setCookie(cookie("wide"))
        try await Task.sleep(for: .milliseconds(100))
        await first.flush()

        // Launched in the background before the first unlock: no key yet.
        let lock = Lock(key: key)
        let locked = SessionCookies(folder: folder, key: { lock.key })
        locked.protectedData(open: false)
        let after = WKWebsiteDataStore.nonPersistent()
        locked.keep(after, as: "space", restoring: true)
        var went = false
        locked.whenRestored(after) { went = true }
        await locked.flush()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(went, "pages wait rather than load signed out")

        lock.open()
        locked.protectedData(open: true)
        let back = expectation(description: "back once it opens")
        locked.whenRestored(after) { back.fulfill() }
        await fulfillment(of: [back], timeout: 5)
        XCTAssertTrue(went)
        let names = await names(after)
        XCTAssertEqual(names, ["wide"])
    }

    func testAStoreNotKeptLoadsAtOnce() {
        var went = false
        keeper().whenRestored(.nonPersistent()) { went = true }
        XCTAssertTrue(went)
    }

    // MARK: - never beside a newer one

    private func made(
        _ name: String, value: String = "v", domain: String = ".site.test", path: String = "/", expires: Date? = nil
    ) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [.domain: domain, .path: path, .name: name, .value: value]
        if let expires { properties[.expires] = expires }
        return HTTPCookie(properties: properties)!
    }

    private func spelled(_ cookies: [HTTPCookie]) -> [String] {
        cookies.map { "\($0.name)@\($0.domain)\($0.path)" }
    }

    /// A site renewed its sign-in this run, or WebKit kept it with an
    /// expiry: the session copy kept last run, older, isn't put back beside
    /// it, where both went out and the site took the old one for a stale
    /// session.
    func testASavedCookieIsNeverPutBackBesideANewerOneOfTheSameName() async throws {
        let before = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(before, as: "space", restoring: true)
        await before.httpCookieStore.setCookie(made("SID", value: "old"))
        await before.httpCookieStore.setCookie(made("cart", value: "3"))
        try await Task.sleep(for: .milliseconds(100))
        await first.flush()

        // The next run: the site's newer one already in the jar, under
        // another spelling of the same site.
        let after = WKWebsiteDataStore.nonPersistent()
        await after.httpCookieStore.setCookie(made("SID", value: "new", domain: "www.site.test", expires: .now + 86_400))
        let second = keeper()
        second.keep(after, as: "space", restoring: true)
        let back = expectation(description: "back")
        second.whenRestored(after) { back.fulfill() }
        await fulfillment(of: [back], timeout: 5)
        let jar = await after.httpCookieStore.allCookies()
        XCTAssertEqual(jar.filter { $0.name == "SID" }.map(\.value), ["new"], "the newer one alone")
        XCTAssertEqual(jar.filter { $0.name == "cart" }.map(\.value), ["3"], "what the jar has none of comes back")
    }

    /// Synthetic names and values only: every spelling of the same site,
    /// and every path a page would send it with, counts as the jar's own.
    func testAStaleCopyNeverGoesOutBesideTheJarsOwn() {
        let later = Date.now + 400 * 86_400
        let present = [
            made("ROT", domain: ".video.test", expires: later),
            made("ROTCC", domain: ".accounts.test", expires: later),
            made("pref", domain: "shop.test", expires: later),
        ]
        let back = [
            made("ROT", domain: "video.test"),                       // the same site without its dot
            made("ROT", domain: "www.video.test"),                   // a host under it
            made("ROTCC", domain: ".accounts.test", path: "/signin"), // a path under the jar's
            made("ROTCC", domain: ".ACCOUNTS.test"),                 // case
            made("pref", domain: "shop.test", path: "/cart"),        // under / on the same host
            made("ROT", domain: "othervideo.test"),                  // another site
            made("pref", domain: "shop.test.example"),               // not under shop.test
            made("visit", domain: ".video.test"),                    // a name the jar hasn't
        ]
        XCTAssertEqual(spelled(SessionCookies.missing(back, from: present)),
                       ["ROT@othervideo.test/", "pref@shop.test.example/", "visit@.video.test/"])
        XCTAssertEqual(SessionCookies.missing(back, from: []).count, back.count, "an empty jar takes everything back")
    }

    /// Paths side by side are two cookies; one under the other is one.
    func testCookiesGoOutTogetherOnlyWhereTheyOverlap() {
        XCTAssertFalse(SessionCookies.sentTogether(made("a", path: "/one"), made("a", path: "/two")))
        XCTAssertFalse(SessionCookies.sentTogether(made("a", path: "/app"), made("a", path: "/application")),
                       "/application isn't under /app")
        XCTAssertTrue(SessionCookies.sentTogether(made("a", path: "/app"), made("a", path: "/app/inbox")))
        XCTAssertTrue(SessionCookies.sentTogether(made("a", domain: "a.b.test"), made("a", domain: ".test")))
        XCTAssertFalse(SessionCookies.sentTogether(made("a", domain: "b.test"), made("a", domain: "ab.test")))
    }

    // MARK: - partitioned

    /// A cookie a site set in a frame of another can't be put back in its
    /// partition: it isn't kept, or it would follow the frame to every site.
    func testAPartitionedCookieIsNeverKept() throws {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: "p", .value: "v", .domain: "frame.test", .path: "/"]
        properties[HTTPCookiePropertyKey("StoragePartition")] = "site.test"
        let partitioned = try XCTUnwrap(HTTPCookie(properties: properties))
        XCTAssertNotNil(partitioned.properties?[HTTPCookiePropertyKey("StoragePartition")], "HTTPCookie keeps the partition")
        XCTAssertNil(SessionCookies.Saved(partitioned))
        XCTAssertNil(SessionCookies.Saved(made("lasting", expires: .now + 86_400)), "WebKit's own to keep")
        XCTAssertEqual(SessionCookies.keeping([partitioned, made("b"), made("a")]).map(\.name), ["a", "b"],
                       "the rest, in an order of their own")
    }

    // MARK: - a network process started over

    /// WebKit's network process ended, and its session cookies with it: a
    /// write meanwhile never saves the emptied jar over the file, and the
    /// next page waits for them to be put back.
    func testANetworkProcessStartedOverHasItsSessionsPutBack() async throws {
        let process = NetworkProcess(pid: 100)
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = SessionCookies(folder: folder, key: { [key] in key }, networkProcess: { _ in process.pid })
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(cookie("wide"))
        try await Task.sleep(for: .milliseconds(100))
        await keeper.flush()
        let written = try Data(contentsOf: folder.appendingPathComponent("space.sealed"))

        // Ended and started again, with none of them.
        for gone in await store.httpCookieStore.allCookies() { await store.httpCookieStore.deleteCookie(gone) }
        process.pid = 200
        await keeper.flush()
        let after = try Data(contentsOf: folder.appendingPathComponent("space.sealed"))
        XCTAssertEqual(after, written, "the emptied jar never written over them")

        let back = expectation(description: "the page after them")
        keeper.whenRestored(store) { back.fulfill() }
        await fulfillment(of: [back], timeout: 5)
        let names = await names(store)
        XCTAssertEqual(names, ["wide"])
    }

    /// The network process ended while they were being put back, and took
    /// them with it: they are put back again in the next one before the
    /// page goes.
    func testAProcessThatEndsWhileTheyGoInHasThemPutBackAgain() async throws {
        let before = WKWebsiteDataStore.nonPersistent()
        let first = keeper()
        first.keep(before, as: "space", restoring: true)
        let wide = cookie("wide")
        await before.httpCookieStore.setCookie(wide)
        await first.flush()

        let after = WKWebsiteDataStore.nonPersistent()
        let ended = expectation(description: "the first process ended")
        let gate = Gate()
        var asked = 0
        let keeper = SessionCookies(folder: folder, key: { [key] in gate.pass(); return key }, networkProcess: { _ in
            asked += 1
            // Hold the next read of the file until the old jar is empty.
            // Otherwise the retry can still see the cookie about to go.
            if asked == 2 {
                gate.close()
                ended.fulfill()
            }
            return asked >= 2 ? 200 : 100
        })
        keeper.keep(after, as: "space", restoring: true)
        let back = expectation(description: "back")
        var went = false
        keeper.whenRestored(after) { went = true; back.fulfill() }
        await fulfillment(of: [ended], timeout: 5)
        let firstJar = await names(after)
        XCTAssertEqual(firstJar, ["wide"])
        await after.httpCookieStore.deleteCookie(wide)
        let empty = await names(after)
        XCTAssertEqual(empty, [])
        XCTAssertFalse(went, "the page still waits for the replacement process")
        gate.open()
        await fulfillment(of: [back], timeout: 5)
        let names = await names(after)
        XCTAssertEqual(names, ["wide"])
    }

    /// A write that failed is tried again by itself, nobody asking.
    func testAFailedWriteIsTriedAgainByItself() async throws {
        try Data().write(to: folder)
        let store = WKWebsiteDataStore.nonPersistent()
        var onRead: (() -> Void)?
        let keeper = SessionCookies(folder: folder, key: { [key] in key }, networkProcess: { _ in
            onRead?()
            return 100
        })
        // Still longer than the half-second settling timer. The backoff
        // schedule itself is checked separately.
        let delay = Duration.milliseconds(800)
        keeper.retryDelay = { attempt in
            XCTAssertEqual(attempt, 1)
            return delay
        }
        keeper.keep(store, as: "space", restoring: true)
        let jar = store.httpCookieStore
        await change(jar) { await jar.setCookie(cookie("wide")) }

        // WebKit reports a change just after the flush read the jar.
        // Its settling timer mustn't beat the retry to the disk.
        onRead = { keeper.cookiesDidChange(in: jar) }
        let start = ContinuousClock.now
        await keeper.flush()
        // Measure the next read itself. Polling for the file can report
        // it well after a premature write.
        var firstRead: Duration?
        onRead = { if firstRead == nil { firstRead = start.duration(to: .now) } }
        XCTAssertTrue(keeper.unwritten, "a try waits")
        try FileManager.default.removeItem(at: folder)
        let file = folder.appendingPathComponent("space.sealed")
        let saved = NSPredicate { _, _ in FileManager.default.fileExists(atPath: file.path) }
        await fulfillment(of: [XCTNSPredicateExpectation(predicate: saved, object: nil)], timeout: 8)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "written by the retry")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(firstRead), delay)
    }

    /// The same process all along: a page goes at once.
    func testTheSameNetworkProcessHoldsNothingUp() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = SessionCookies(folder: folder, key: { [key] in key }, networkProcess: { _ in 100 })
        keeper.keep(store, as: "space", restoring: true)
        var went = false
        keeper.whenRestored(store) { went = true }
        XCTAssertTrue(went)
    }

    // MARK: - while in use, and a disk that fails

    func testAStoreIsReadForAMinuteAfterUse() {
        let start = Date(timeIntervalSince1970: 1_000)
        var polls = SessionCookies.Polls()
        XCTAssertTrue(polls.idle)
        polls.arm("a", at: start)
        XCTAssertEqual(polls.due(at: start + 30), ["a"])
        polls.arm("b", at: start + 30)
        polls.arm("a", at: start - 10)
        XCTAssertEqual(polls.due(at: start + 61), ["b"], "a's minute is up; arming it earlier doesn't shorten it")
        XCTAssertEqual(polls.due(at: start + 91), [])
        XCTAssertTrue(polls.idle, "left alone, nothing is read")
        polls.arm("c", at: start)
        polls.disarm("c")
        XCTAssertTrue(polls.idle)
    }

    /// A hundred scroll events a second count once a second.
    func testAScrollCountsOnceASecond() {
        let start = Date(timeIntervalSince1970: 1_000)
        var polls = SessionCookies.Polls()
        XCTAssertTrue(polls.scrolls(at: start))
        XCTAssertFalse(polls.scrolls(at: start + 0.01))
        XCTAssertFalse(polls.scrolls(at: start + 0.99))
        XCTAssertTrue(polls.scrolls(at: start + 1))
        XCTAssertTrue(polls.scrolls(at: start - 60), "a clock set back doesn't stop it for a minute")
    }

    /// Five seconds, twice as long each time, five minutes at most.
    func testFailedWritesBackOff() {
        let delays = (1...10).map(SessionCookies.Backoff.delay(after:))
        XCTAssertEqual(Array(delays.prefix(4)), [.seconds(5), .seconds(10), .seconds(20), .seconds(40)])
        XCTAssertEqual(delays.last, .seconds(300))
        XCTAssertEqual(delays, delays.sorted(), "never sooner than the try before")
        XCTAssertEqual(SessionCookies.Backoff.delay(after: 10_000), .seconds(300), "no overflow however long it fails")
        XCTAssertEqual(SessionCookies.Backoff.delay(after: 0), .zero)
    }

    /// A write that failed isn't taken as written: it waits to be tried
    /// again, and the next look writes it once the disk takes it.
    func testAFailedWriteIsTriedAgain() async throws {
        // A file where the folder goes: nothing can be written in it.
        try Data().write(to: folder)
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        let jar = store.httpCookieStore
        await change(jar) { await jar.setCookie(cookie("wide")) }
        await keeper.flush()
        XCTAssertTrue(keeper.unwritten, "a try waits")

        try FileManager.default.removeItem(at: folder)
        await keeper.flush()
        XCTAssertFalse(keeper.unwritten)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("space.sealed").path))
        let after = await putBack()
        XCTAssertEqual(after, ["wide@.youtube.example/"])
    }

    /// A flush retries a failed write. A cookie set after it read the jar
    /// needs its own write, even though the retry is still pending.
    func testAChangeDuringARetryGetsItsOwnWrite() async throws {
        let lock = Lock(key: key)
        let gate = Gate()
        gate.close()
        let saving = expectation(description: "the flush is saving the first cookie")
        let again = expectation(description: "the change started another write")
        let file = folder.appendingPathComponent("space.sealed")
        let keeper = SessionCookies(folder: folder, key: {
            guard let key = lock.key else { return nil }
            if FileManager.default.fileExists(atPath: file.path) {
                again.fulfill()
            } else {
                saving.fulfill()
                gate.pass()
            }
            return key
        })
        let store = WKWebsiteDataStore.nonPersistent()
        keeper.keep(store, as: "space", restoring: true)
        let jar = store.httpCookieStore
        await change(jar) { await jar.setCookie(cookie("wide")) }
        await keeper.flush()
        XCTAssertTrue(keeper.unwritten)

        lock.open()
        let flush = Task { await keeper.flush() }
        await fulfillment(of: [saving], timeout: 5)
        await change(jar) { await jar.setCookie(cookie("later")) }
        gate.open()
        await flush.value
        await fulfillment(of: [again], timeout: 5)
        await keeper.flush()
        let after = await putBack()
        XCTAssertEqual(after, ["later@.youtube.example/", "wide@.youtube.example/"])
        XCTAssertFalse(keeper.unwritten)
    }

    /// Signed out of the last of them: a file that couldn't be removed
    /// isn't taken as gone, or it would put the sign-in back next launch.
    func testAFileThatWontGoIsTriedAgain() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        let jar = store.httpCookieStore
        await change(jar) { await jar.setCookie(cookie("wide")) }
        await keeper.flush()
        let file = folder.appendingPathComponent("space.sealed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        for gone in await jar.allCookies() { await change(jar) { await jar.deleteCookie(gone) } }
        // A folder nothing can be removed from.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        await keeper.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(keeper.unwritten, "a try waits")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        await keeper.flush()
        XCTAssertFalse(keeper.unwritten)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    /// Clear Website Data with a file that wouldn't go: a try waits by
    /// itself, nothing in the file is put back meanwhile, even once the
    /// network process starts over, and the try removes it once it can.
    func testAClearedFileThatWontGoIsTriedAgain() async throws {
        let process = NetworkProcess(pid: 100)
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = SessionCookies(folder: folder, key: { [key] in key }, networkProcess: { _ in process.pid })
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(cookie("wide"))
        await keeper.flush()
        let file = folder.appendingPathComponent("space.sealed")

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        keeper.cleared(store)
        for gone in await store.httpCookieStore.allCookies() { await store.httpCookieStore.deleteCookie(gone) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(keeper.unwritten, "a try waits, asked by nobody")

        process.pid = 200
        let went = expectation(description: "the page after the restart")
        keeper.whenRestored(store) { went.fulfill() }
        await fulfillment(of: [went], timeout: 5)
        let names = await names(store)
        XCTAssertEqual(names, [], "what was cleared isn't put back")

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        await keeper.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: - one site cleared

    /// What a later run puts back from the file in `folder` under "space".
    private func putBack() async -> [String] {
        let after = WKWebsiteDataStore.nonPersistent()
        let next = keeper()
        next.keep(after, as: "space", restoring: true)
        let back = expectation(description: "back")
        next.whenRestored(after) { back.fulfill() }
        await fulfillment(of: [back], timeout: 5)
        return spelled(await after.httpCookieStore.allCookies()).sorted()
    }

    /// Clear Site Data: the site's session cookies leave the file as well
    /// as the store, before WebKit is done, and the other sites' stay kept.
    /// A write asked for meanwhile, a quit's among them, never puts the
    /// site's back in the file.
    func testClearingASiteTakesOnlyItsCookiesFromTheFile() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        let jar = store.httpCookieStore
        await change(jar) { await jar.setCookie(made("sid", domain: ".site.test")) }
        await change(jar) { await jar.setCookie(made("auth", domain: "accounts.site.test")) }
        await change(jar) { await jar.setCookie(made("other", domain: ".elsewhere.test")) }
        await keeper.flush()

        var during: [String] = []
        await keeper.clearing(store, matching: { $0.hasSuffix("site.test") }) {
            await keeper.flush()
            during = await putBack()
            for cookie in await jar.allCookies() where cookie.domain.hasSuffix("site.test") {
                await change(jar) { await jar.deleteCookie(cookie) }
            }
        }
        XCTAssertEqual(during, ["other@.elsewhere.test/"], "gone from the file before WebKit is done")
        await keeper.flush()
        let after = await putBack()
        XCTAssertEqual(after, ["other@.elsewhere.test/"])
        XCTAssertFalse(keeper.unwritten, "nothing left waiting to be tried again")
    }

    /// A site whose cookies were all the file held: the file goes.
    func testClearingTheOnlySiteTakesTheFile() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(made("sid", domain: ".site.test"))
        await keeper.flush()
        let file = folder.appendingPathComponent("space.sealed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        await keeper.clearing(store, matching: { $0.hasSuffix("site.test") }) {
            for cookie in await store.httpCookieStore.allCookies() { await store.httpCookieStore.deleteCookie(cookie) }
        }
        await keeper.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    /// A write of the jar already on its way to the disk, the site's cookie
    /// in it, when the site is cleared: the file is read after it, as it
    /// is, not as this run last wrote it, and the cookie leaves it.
    func testClearingASiteReadsTheFileAfterAWriteUnderWay() async throws {
        let gate = Gate()
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = SessionCookies(folder: folder, key: { [key] in gate.pass(); return key })
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(made("other", domain: ".elsewhere.test"))
        await keeper.flush()

        gate.close()
        await store.httpCookieStore.setCookie(made("sid", domain: ".site.test"))
        keeper.loaded(store)
        try await Task.sleep(for: .milliseconds(800))
        let clearing = Task {
            await keeper.clearing(store, matching: { $0.hasSuffix("site.test") }) {
                for cookie in await store.httpCookieStore.allCookies() where cookie.domain.hasSuffix("site.test") {
                    await store.httpCookieStore.deleteCookie(cookie)
                }
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        gate.open()
        let kept = await clearing.value
        XCTAssertTrue(kept)
        await keeper.flush()
        let after = await putBack()
        XCTAssertEqual(after, ["other@.elsewhere.test/"])
    }

    /// Two sites cleared at once in one store go one after the other: the
    /// second never writes back the file the first had taken its site from.
    func testTwoSitesClearedAtOnceGoInTurn() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(made("a", domain: ".one.test"))
        await store.httpCookieStore.setCookie(made("b", domain: ".two.test"))
        await store.httpCookieStore.setCookie(made("other", domain: ".elsewhere.test"))
        await keeper.flush()

        func remove(_ site: String) async {
            for cookie in await store.httpCookieStore.allCookies() where cookie.domain.hasSuffix(site) {
                await store.httpCookieStore.deleteCookie(cookie)
            }
        }
        var steps: [String] = []
        var duringSecond: [String] = []
        let first = Task {
            await keeper.clearing(store, matching: { $0.hasSuffix("one.test") }) {
                steps.append("one began")
                await remove("one.test")
                try? await Task.sleep(for: .milliseconds(200))
                steps.append("one done")
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        let second = Task {
            await keeper.clearing(store, matching: { $0.hasSuffix("two.test") }) {
                steps.append("two began")
                await remove("two.test")
                await keeper.flush()
                duringSecond = await self.putBack()
            }
        }
        let firstKept = await first.value
        let secondKept = await second.value
        XCTAssertTrue(firstKept && secondKept)
        XCTAssertEqual(steps, ["one began", "one done", "two began"])
        XCTAssertEqual(duringSecond, ["other@.elsewhere.test/"])
        await keeper.flush()
        let after = await putBack()
        XCTAssertEqual(after, ["other@.elsewhere.test/"])
    }

    /// WebKit's network process starting over while a site is cleared, its
    /// file not yet filtered: the restore that follows reads the file as it
    /// was, and puts back the other sites' cookies, never the cleared one's.
    func testARestartWhileASiteIsClearedNeverPutsItBack() async throws {
        let gate = Gate()
        let process = NetworkProcess(pid: 100)
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = SessionCookies(folder: folder, key: { [key] in gate.pass(); return key },
                                    networkProcess: { _ in process.pid })
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(made("sid", domain: ".site.test"))
        await store.httpCookieStore.setCookie(made("other", domain: ".elsewhere.test"))
        await keeper.flush()

        gate.close()
        let clearing = Task {
            await keeper.clearing(store, matching: { $0.hasSuffix("site.test") }) {
                for cookie in await store.httpCookieStore.allCookies() where cookie.domain.hasSuffix("site.test") {
                    await store.httpCookieStore.deleteCookie(cookie)
                }
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        // The process started over, its jar emptied, and a page loading.
        for cookie in await store.httpCookieStore.allCookies() { await store.httpCookieStore.deleteCookie(cookie) }
        process.pid = 200
        let went = expectation(description: "the page after the restart")
        keeper.whenRestored(store) { went.fulfill() }
        gate.open()
        let kept = await clearing.value
        await fulfillment(of: [went], timeout: 5)
        XCTAssertTrue(kept)
        let names = await names(store)
        XCTAssertEqual(names, ["other"])
        await keeper.flush()
        let after = await putBack()
        XCTAssertEqual(after, ["other@.elsewhere.test/"])
    }

    /// A file that couldn't be changed: the clear says so, and the site's
    /// cookies still in it aren't put back after a restart, until a write
    /// without them reaches the disk.
    func testAFileThatCantBeChangedKeepsTheClearedSiteOut() async throws {
        let process = NetworkProcess(pid: 100)
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = SessionCookies(folder: folder, key: { [key] in key }, networkProcess: { _ in process.pid })
        keeper.keep(store, as: "space", restoring: true)
        await store.httpCookieStore.setCookie(made("sid", domain: ".site.test"))
        await store.httpCookieStore.setCookie(made("other", domain: ".elsewhere.test"))
        await keeper.flush()

        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let kept = await keeper.clearing(store, matching: { $0.hasSuffix("site.test") }) {
            for cookie in await store.httpCookieStore.allCookies() where cookie.domain.hasSuffix("site.test") {
                await store.httpCookieStore.deleteCookie(cookie)
            }
        }
        XCTAssertFalse(kept, "said, so the sign-in coming back isn't a surprise")

        for cookie in await store.httpCookieStore.allCookies() { await store.httpCookieStore.deleteCookie(cookie) }
        process.pid = 200
        let went = expectation(description: "the page after the restart")
        keeper.whenRestored(store) { went.fulfill() }
        await fulfillment(of: [went], timeout: 5)
        let names = await names(store)
        XCTAssertEqual(names, ["other"])

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        await keeper.flush()
        let after = await putBack()
        XCTAssertEqual(after, ["other@.elsewhere.test/"])
    }

    /// The store forgotten, its space deleted, while one clear runs and two
    /// more wait their turn: every one of them still clears and returns.
    func testClearsWaitingTheirTurnGoOnOnceTheStoreIsForgotten() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let keeper = keeper()
        keeper.keep(store, as: "space", restoring: true)
        var cleared: [String] = []
        let ended = expectation(description: "all three ended")
        ended.expectedFulfillmentCount = 3
        Task {
            await keeper.clearing(store, matching: { _ in false }) {
                try? await Task.sleep(for: .milliseconds(200))
                cleared.append("one")
            }
            ended.fulfill()
        }
        try await Task.sleep(for: .milliseconds(50))
        for site in ["two", "three"] {
            Task {
                await keeper.clearing(store, matching: { _ in false }) { cleared.append(site) }
                ended.fulfill()
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        keeper.forget(store)
        await fulfillment(of: [ended], timeout: 5)
        XCTAssertEqual(Set(cleared), ["one", "two", "three"])
    }

    /// A store not kept here, a private window's: only WebKit's data goes.
    func testClearingAStoreNotKeptOnlyClears() async {
        var cleared = false
        await keeper().clearing(.nonPersistent(), matching: { _ in true }) { cleared = true }
        XCTAssertTrue(cleared)
    }
}

private final class CookieChange: NSObject, WKHTTPCookieStoreObserver {
    let reported = XCTestExpectation(description: "WebKit reported the cookie change")

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) { reported.fulfill() }
}

/// A network process whose pid a test changes, as WebKit's starting over.
@MainActor
private final class NetworkProcess {
    var pid: Int32
    init(pid: Int32) { self.pid = pid }
}

/// A disk held up: the key, asked for on the disk's queue, waits while it
/// is closed, and everything queued after it waits too.
private final class Gate: @unchecked Sendable {
    private let token = DispatchSemaphore(value: 1)

    func pass() {
        token.wait()
        token.signal()
    }

    func close() { token.wait() }
    func open() { token.signal() }
}

/// A key not to be had until the device is unlocked.
private final class Lock: @unchecked Sendable {
    private let unlocked: SymmetricKey
    private let state = NSLock()
    private var isOpen = false

    init(key: SymmetricKey) { unlocked = key }

    var key: SymmetricKey? {
        state.lock()
        defer { state.unlock() }
        return isOpen ? unlocked : nil
    }

    func open() {
        state.lock()
        isOpen = true
        state.unlock()
    }
}
