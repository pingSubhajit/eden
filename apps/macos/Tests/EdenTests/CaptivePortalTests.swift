import EdenCore
import WebKit
import XCTest
@testable import Eden

/// Probe responses, time and path changes are supplied here. None of
/// these tests watch the real network or contact either check address.
@MainActor
final class CaptivePortalTests: XCTestCase {
    override class func setUp() {
        if ProcessInfo.processInfo.environment["EDEN_PROBE"] == nil {
            setenv("EDEN_PROBE", "wifi-sign-in-\(getpid())", 1)
        }
        super.setUp()
    }

    func testGatewayFailures() {
        XCTAssertTrue(CaptivePortal.looksLikeGateway(NSURLErrorTimedOut))
        XCTAssertTrue(CaptivePortal.looksLikeGateway(NSURLErrorServerCertificateUntrusted))
        XCTAssertTrue(CaptivePortal.looksLikeGateway(NSURLErrorSecureConnectionFailed))
        XCTAssertFalse(CaptivePortal.looksLikeGateway(NSURLErrorBadServerResponse))
        XCTAssertFalse(CaptivePortal.looksLikeGateway(NSURLErrorUnsupportedURL))
        XCTAssertFalse(CaptivePortal.looksLikeGateway(NSURLErrorCancelled))
    }

    func testOnlyPublicNamesAreAskedAbout() {
        let portal = CaptivePortal.shared
        XCTAssertTrue(portal.mayBeIntercepted("www.example.com"))
        XCTAssertTrue(portal.mayBeIntercepted("Example.COM"))
        for host in ["router", "printer.local", "192.168.1.1", "localhost", "app.localhost",
                     "storage.LAN.", "home.home.arpa", "db.internal", "site.test", "[::1]", "8.8.8.8"] {
            XCTAssertFalse(portal.mayBeIntercepted(host), host)
        }
    }

    func testTheFallbackPagesOwnNameStillGetsTheQuestion() {
        let portal = CaptivePortal.shared
        XCTAssertTrue(portal.isPortalHost("captive.apple.com"))
        XCTAssertFalse(portal.mayBeIntercepted("captive.apple.com"))
    }

    func testOffByDefaultAndListedUnderPrivacy() throws {
        let id = "network.captivePortal"
        let key = Preferences.captivePortalKey
        let stored = [key, id].map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (name, value) in stored { Store.settings.set(value, forKey: name) } }
        Store.settings.removeObject(forKey: key)
        // The older bundle's switch might have been carried over.
        Store.settings.set(true, forKey: id)
        XCTAssertFalse(Preferences().detectsCaptivePortals)
        XCTAssertNil(Store.settings.object(forKey: key))
        Store.settings.set(true, forKey: key)
        XCTAssertTrue(Preferences().detectsCaptivePortals)
        let item = try XCTUnwrap(SettingsIndex.item(id))
        XCTAssertEqual(item.page, .privacy)
        XCTAssertEqual(item.keys, [key])
        for term in ["captive portal", "wifi", "hotspot"] {
            XCTAssertTrue(SettingsIndex.find(term).contains { $0.id == id }, term)
        }
    }

    func testOffAndNonWiFiPathsNeverProbe() async {
        var starts = 0
        var checks = 0
        let portal = CaptivePortal(makeMonitor: { starts += 1; return nil }) {
            checks += 1
            return .unreachable
        }
        portal.setEnabled(false)
        portal.pathChanged(wifi: true)
        _ = await portal.confirm()
        XCTAssertEqual(starts, 0)
        portal.setEnabled(true)
        portal.setEnabled(true)
        portal.pathChanged(wifi: false)
        _ = await portal.confirm()
        XCTAssertEqual(starts, 1)
        portal.pathChanged(wifi: true)
        portal.setEnabled(false)
        _ = await portal.confirm()
        XCTAssertNil(portal.portalURL)
        XCTAssertEqual(checks, 0)
    }

    func testPrivateTabsAndLocalFailuresDoNotStartChecks() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let shy = Eden.Tab(shy: true, configuration: config)
        let regular = WKWebViewConfiguration()
        regular.websiteDataStore = Store.websites
        let ordinary = Eden.Tab(configuration: regular)
        defer { shy.close(); ordinary.close() }
        var checks = 0
        let portal = CaptivePortal(makeMonitor: { nil }) {
            checks += 1
            return .online
        }
        portal.setEnabled(true)
        portal.pathChanged(wifi: true)
        let remote = try XCTUnwrap(URL(string: "https://example.com"))
        XCTAssertFalse(portal.shouldConfirm("example.com", in: shy))
        XCTAssertTrue(portal.shouldConfirm("example.com", in: ordinary))
        portal.pageFailed(in: shy, at: remote, code: NSURLErrorCannotFindHost)
        portal.pageFailed(in: ordinary, at: URL(string: "http://app.local"), code: NSURLErrorTimedOut)
        portal.pageFailed(in: ordinary, at: remote, code: NSURLErrorCancelled)
        await Task.yield()
        XCTAssertEqual(checks, 0)
        portal.pageFailed(in: ordinary, at: remote, code: NSURLErrorCannotConnectToHost)
        _ = await portal.confirm()
        XCTAssertEqual(checks, 1)
        portal.setEnabled(false)
    }

    func testDismissalLastsUntilOnlineOrAChangeOfNetwork() async throws {
        let target = try XCTUnwrap(URL(string: "https://wifi.example.com/login"))
        var now = Date()
        var result = PortalProbe.Outcome.portal(target)
        var checks = 0
        let portal = CaptivePortal(makeMonitor: { nil }, now: { now }) {
            checks += 1
            return result
        }
        portal.setEnabled(true)
        portal.pathChanged(wifi: true)
        _ = await portal.confirm()
        _ = await portal.confirm()
        XCTAssertEqual(checks, 1)
        XCTAssertEqual(portal.portalURL, target)
        XCTAssertFalse(portal.mayBeIntercepted("WIFI.example.com"))
        portal.dismiss()
        now.addTimeInterval(3)
        _ = await portal.confirm()
        XCTAssertNil(portal.portalURL)
        result = .online
        now.addTimeInterval(3)
        _ = await portal.confirm()
        XCTAssertTrue(portal.mayBeIntercepted("wifi.example.com"))
        result = .portal(target)
        now.addTimeInterval(3)
        _ = await portal.confirm()
        XCTAssertEqual(portal.portalURL, target)
        portal.pathChanged(wifi: true)
        XCTAssertNil(portal.portalURL)
        XCTAssertTrue(portal.mayBeIntercepted("wifi.example.com"))
        portal.setEnabled(false)
    }

    func testLateAnswerFromAnotherNetworkIsDiscarded() async throws {
        let old = try XCTUnwrap(URL(string: "https://old.example.com/"))
        weak var changing: CaptivePortal?
        let portal = CaptivePortal(makeMonitor: { nil }) {
            changing?.pathChanged(wifi: false)
            return .portal(old)
        }
        changing = portal
        portal.setEnabled(true)
        portal.pathChanged(wifi: true)
        let confirmed = await portal.confirm()
        XCTAssertFalse(confirmed)
        XCTAssertNil(portal.portalURL)
        XCTAssertFalse(portal.isPortalHost("old.example.com"))
    }

    func testOnlyFixedChecksWithoutCookiesCacheOrSavedCredentials() {
        XCTAssertEqual(PortalProbe.plain?.absoluteString, "http://captive.apple.com/hotspot-detect.html")
        XCTAssertEqual(PortalProbe.secure?.absoluteString, "https://8.8.8.8/")
        let config = PortalProbe.configuration()
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertNil(config.urlCredentialStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertFalse(config.waitsForConnectivity)
    }

    func testGatewayAnswersAndRedirects() throws {
        let url = try XCTUnwrap(PortalProbe.plain)
        func answer(_ status: Int, _ body: String = "", headers: [String: String]? = nil) throws -> PortalProbe.Leg {
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
            return PortalProbe.plainAnswer(response, body: Array(body.utf8))
        }
        let login = try XCTUnwrap(URL(string: "http://router.lan/login"))
        XCTAssertEqual(try answer(302, headers: ["Location": login.absoluteString]), .redirected(login))
        XCTAssertEqual(try answer(301, headers: ["Location": "https://captive.apple.com/"]), .silent)
        XCTAssertEqual(try answer(200, "<HTML>Success</HTML>"), .clear)
        XCTAssertEqual(try answer(200, "<form>Join this Wi-Fi</form>"), .wrongAnswer)
        XCTAssertEqual(try answer(511), .wrongAnswer)
        XCTAssertEqual(try answer(503), .silent)
        XCTAssertEqual(PortalProbe.outcome(http: .redirected(login), https: .intercepted), .portal(login))
        XCTAssertEqual(PortalProbe.outcome(http: .clear, https: .intercepted), .portal(try XCTUnwrap(PortalProbe.secure)))
        XCTAssertEqual(PortalProbe.outcome(http: .wrongAnswer, https: .clear), .portal(try XCTUnwrap(PortalProbe.fallback)))
        XCTAssertEqual(PortalProbe.outcome(http: .clear, https: .silent), .online)
        XCTAssertEqual(PortalProbe.outcome(http: .silent, https: .silent), .unreachable)
    }

    func testNetworkCannotOfferAnAppFileOrCredentials() throws {
        for value in ["file:///tmp/page", "eden://settings", "javascript:void(0)", "https://user@example.com/"] {
            let url = try XCTUnwrap(URL(string: value))
            XCTAssertNil(PortalProbe.signInURL(url), value)
            XCTAssertEqual(PortalProbe.outcome(http: .redirected(url), https: .silent), .unreachable)
        }
    }
}
