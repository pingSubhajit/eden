import AppKit
import EdenCore
import WebKit
import XCTest
@testable import Eden

/// Developer Mode site by site (DevMode.swift): on by itself for a site on
/// this Mac only, a choice by hand kept per site and dropped once it says
/// what the site would do by itself, private tabs keeping nothing.
@MainActor
final class DevModeTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "dev-mode-\(getpid())", 1)
        super.setUp()
    }

    private func mode(local: Bool = true) throws -> (DevMode, UserDefaults) {
        let suite = "devmode.tests.\(UUID().uuidString)"
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { store.removePersistentDomain(forName: suite) }
        let mode = DevMode(store: store)
        mode.localOverride = local
        return (mode, store)
    }

    func testLocalHosts() {
        for host in ["localhost", "LOCALHOST", "127.0.0.1", "127.1.2.3", "::1", "[::1]", "app.localhost",
                     "shop.test", "0.0.0.0", "localhost."] {
            XCTAssertTrue(DevMode.isLocal(host), host)
        }
        for host in ["example.com", "localhost.com", "mytest", "test.example.com", "127.0.0.1.example.com",
                     "128.0.0.1", "127.0.0", "127.0.0.256", "10.0.0.1", "testing", "contest"] {
            XCTAssertFalse(DevMode.isLocal(host), host)
        }
    }

    func testOnByItselfForLocalSitesOnly() throws {
        let (mode, _) = try mode()
        XCTAssertTrue(mode.isOn(URL(string: "http://localhost:3000/"), shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "http://[::1]:8080/a?b=c"), shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "https://app.test/"), shy: true))
        XCTAssertFalse(mode.isOn(URL(string: "https://example.com/"), shy: false))
        // Not a web page: never.
        XCTAssertFalse(mode.isOn(URL(string: "file:///tmp/a.html"), shy: false))
        XCTAssertFalse(mode.isOn(nil, shy: false))

        let (off, _) = try self.mode(local: false)
        XCTAssertFalse(off.isOn(URL(string: "http://localhost:3000/"), shy: false))
    }

    func testChoicesKeptPerSiteAndDroppedWhenDefault() throws {
        let (mode, store) = try mode()
        let local = try XCTUnwrap(URL(string: "http://localhost:5173/"))
        let site = try XCTUnwrap(URL(string: "https://staging.example.com/x"))

        mode.set(true, for: site, shy: false)
        XCTAssertTrue(mode.isOn(site, shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "https://staging.example.com/other"), shy: false))
        XCTAssertEqual(store.dictionary(forKey: DevMode.sitesKey) as? [String: Bool], ["staging.example.com": true])

        mode.set(false, for: local, shy: false)
        XCTAssertFalse(mode.isOn(local, shy: false))
        XCTAssertEqual(store.dictionary(forKey: DevMode.sitesKey)?["localhost"] as? Bool, false)

        let reopened = DevMode(store: store)
        reopened.localOverride = true
        XCTAssertFalse(reopened.isOn(local, shy: false))
        XCTAssertTrue(reopened.isOn(URL(string: "http://STAGING.example.com:8080/"), shy: false))
        XCTAssertFalse(reopened.isOn(URL(string: "https://example.com/"), shy: false))

        // Back to what each does by itself: nothing kept.
        mode.set(true, for: local, shy: false)
        mode.set(false, for: site, shy: false)
        XCTAssertNil(store.object(forKey: DevMode.sitesKey))
        XCTAssertTrue(mode.isOn(local, shy: false))
        XCTAssertFalse(mode.isOn(site, shy: false))
    }

    func testPrivateTabsKeepNothing() throws {
        let (mode, store) = try mode()
        let site = try XCTUnwrap(URL(string: "https://example.org/"))
        mode.set(true, for: site, shy: true)
        XCTAssertTrue(mode.isOn(site, shy: true))
        XCTAssertFalse(mode.isOn(site, shy: false))
        XCTAssertNil(store.object(forKey: DevMode.sitesKey))
        XCTAssertFalse(DevMode(store: store).isOn(site, shy: true))

        mode.set(true, for: site, shy: false)
        mode.set(false, for: site, shy: true)
        XCTAssertFalse(mode.isOn(site, shy: true))
        XCTAssertTrue(mode.isOn(site, shy: false))
        XCTAssertTrue(DevMode(store: store).isOn(site, shy: true))
    }

    func testCacheOffPerSite() throws {
        let (mode, store) = try mode()
        let page = try XCTUnwrap(URL(string: "http://localhost:3000/a"))
        XCTAssertFalse(mode.skipsCache(page))
        mode.setSkipsCache(true, for: page)
        XCTAssertTrue(mode.skipsCache(URL(string: "http://localhost:3000/b")))
        XCTAssertFalse(mode.skipsCache(URL(string: "https://example.com/")))
        XCTAssertFalse(DevMode(store: store).skipsCache(page))
        mode.setSkipsCache(false, for: page)
        XCTAssertFalse(mode.skipsCache(page))
    }

    func testShortcutAndSettings() throws {
        let command = try XCTUnwrap(Command.named("view.developerMode"))
        XCTAssertEqual(command.defaultKey?.display, "⌥⇧⌘I")
        XCTAssertEqual(Command.named("view.inspector")?.defaultKey?.display, "⌥⌘I")
        XCTAssertEqual(Command.named("view.reloadOrigin")?.defaultKey?.display, "⌥⌘R")
        XCTAssertTrue(SettingsIndex.find("localhost").contains { $0.id == DevMode.localKey })
        let saved = Store.settings.object(forKey: DevMode.localKey)
        defer { Store.settings.set(saved, forKey: DevMode.localKey) }
        let prefs = Preferences()
        prefs.developerLocal = true
        XCTAssertTrue(Preferences().developerLocal)
        prefs.developerLocal = false
        XCTAssertFalse(Preferences().developerLocal)
    }

    func testReloadSpinBelongsToTheClickedPane() throws {
        let (mode, _) = try mode()
        let first = UUID(), second = UUID()
        mode.spinReload(first)
        mode.spinReload(second)
        mode.spinReload(first)
        XCTAssertEqual(mode.reloadSpins[first]?.count, 2)
        XCTAssertEqual(mode.reloadSpins[second]?.count, 1)
    }

    func testReloadRequestsBypassCacheOnceOrUntilSwitchedOff() async throws {
        _ = NSApplication.shared
        // Both reloads can send no-cache for the document. Only a reload
        // from origin should fetch its still-fresh script again.
        let server = try LocalPageServer([
            "/dev": .init(type: "text/html", body: "<title>dev</title><script src='/code.js'></script>"),
            "/code.js": .init(type: "text/javascript", body: "window.loaded = true;",
                              headers: ["Cache-Control": "max-age=3600"])
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        let url = server.url("/dev")
        let tab = browser.benchOpen(url)
        browser.activeID = tab.id
        let mode = DevMode.shared
        let wasOff = mode.skipsCache(url)
        let wasOn = mode.isOn(tab)
        defer {
            mode.setSkipsCache(wasOff, for: url)
            mode.set(wasOn, for: url, shy: false)
            browser.closeAll()
        }

        func loaded(after generation: UInt64) async throws {
            let deadline = Date().addingTimeInterval(10)
            while tab.documentGeneration == generation || tab.web.isLoading {
                guard Date() < deadline else { throw URLError(.timedOut) }
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try await loaded(after: 0)
        XCTAssertEqual(tab.restAddress, url)
        XCTAssertTrue(AddressCommand.menu("view.developerMode").available(in: browser))
        try XCTUnwrap(Command.named("view.developerMode")).run(browser)
        XCTAssertEqual(mode.isOn(tab), !wasOn)

        func scriptRequests() -> Int { server.requests.filter { $0 == "/code.js" }.count }
        XCTAssertEqual(scriptRequests(), 1)
        func reload(_ command: String, bypass: Bool) async throws {
            let generation = tab.documentGeneration
            let before = scriptRequests()
            try XCTUnwrap(Command.named(command)).run(browser)
            try await loaded(after: generation)
            XCTAssertEqual(scriptRequests() - before, bypass ? 1 : 0, command)
        }
        mode.setSkipsCache(false, for: url)
        try await reload("view.reloadOrigin", bypass: true)
        try await reload("view.reload", bypass: false)
        mode.setSkipsCache(true, for: url)
        try await reload("view.reload", bypass: true)
        mode.setSkipsCache(false, for: url)
        try await reload("view.reload", bypass: false)
    }

    /// The bar's address: the host it emphasises is the one the address
    /// really goes to, whole, and the three pieces are the copied address.
    func testBarAddressHost() throws {
        func parts(_ raw: String) throws -> DevAddress { DevAddress(try XCTUnwrap(URL(string: raw))) }
        XCTAssertEqual(try parts("https://paypal.com.evil.example/login?next=/#x"),
                       DevAddress(lead: "https://", host: "paypal.com.evil.example", rest: "/login?next=/#x"))
        // A name before an @ is not the site, and is not shown at all.
        XCTAssertEqual(try parts("https://paypal.com@evil.example/"),
                       DevAddress(lead: "https://", host: "evil.example", rest: "/"))
        XCTAssertEqual(try parts("https://user:pw@evil.example:8443/a"),
                       DevAddress(lead: "https://", host: "evil.example:8443", rest: "/a"))
        XCTAssertEqual(try parts("https://:pw@evil.example/").lead, "https://")
        XCTAssertEqual(try parts("https://a:b@c.example:1/d?e#f").joined, "https://c.example:1/d?e#f")
        XCTAssertEqual(try parts("http://localhost:5173").host, "localhost:5173")
        XCTAssertEqual(try parts("http://localhost:5173"),
                       DevAddress(lead: "http://", host: "localhost:5173", rest: ""))
        XCTAssertEqual(try parts("http://[::1]:8080/a").host, "[::1]:8080")
        XCTAssertEqual(try parts("http://[::1]/a").host, "[::1]")
        // An IDN stays as WebKit has it, punycode, never prettified here.
        XCTAssertEqual(try parts("https://xn--pypal-4ve.com/").host, "xn--pypal-4ve.com")
        XCTAssertEqual(try parts("https://shop.test?q=a/b").host, "shop.test")
        // Without a user name, the shown address is the copied one exactly.
        for raw in ["https://paypal.com.evil.example/login?next=/#x", "https://c.example:1/d?e#f",
                    "http://[::1]:8080/a", "https://xn--pypal-4ve.com/", "http://localhost:5173",
                    "https://example.com/" + String(repeating: "long/", count: 80)] {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertEqual(DevAddress(url).joined, url.absoluteString, raw)
        }
    }
}
