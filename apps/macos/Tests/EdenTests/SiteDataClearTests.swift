import WebKit
import XCTest
@testable import Eden

/// Clear Site Data and Reload… (SiteDataClear): which site a page is, which
/// data is that site's, and that only its data goes.
@MainActor
final class SiteDataClearTests: XCTestCase {
    func testTheSiteIsTheRegistrableDomainOfAWebPage() {
        XCTAssertEqual(SiteDataClear.site(of: URL(string: "https://mail.example.com/inbox")), "example.com")
        XCTAssertEqual(SiteDataClear.site(of: URL(string: "https://www.bbc.co.uk/news")), "bbc.co.uk")
        XCTAssertEqual(SiteDataClear.site(of: URL(string: "http://127.0.0.1:8080/")), "127.0.0.1")
        XCTAssertEqual(SiteDataClear.site(of: URL(string: "http://[::1]:3000/")), "::1")
    }

    func testNothingButAWebPageHasASite() {
        XCTAssertNil(SiteDataClear.site(of: nil))
        XCTAssertNil(SiteDataClear.site(of: URL(string: "about:blank")))
        XCTAssertNil(SiteDataClear.site(of: URL(fileURLWithPath: "/tmp/page.html")))
        XCTAssertNil(SiteDataClear.site(of: URL(string: "eden://history")))
    }

    /// A record or a cookie for any name under the site is the site's,
    /// written with a leading dot or not; a name that only ends the same
    /// way, or another site under the same suffix, isn't.
    func testWhatIsTheSitesData() {
        XCTAssertTrue(SiteDataClear.includes("example.com", in: "example.com"))
        XCTAssertTrue(SiteDataClear.includes(".accounts.example.com", in: "example.com"))
        XCTAssertTrue(SiteDataClear.includes("EXAMPLE.com.", in: "example.com"))
        XCTAssertFalse(SiteDataClear.includes("notexample.com", in: "example.com"))
        XCTAssertFalse(SiteDataClear.includes("example.org", in: "example.com"))
        XCTAssertFalse(SiteDataClear.includes("itv.co.uk", in: "bbc.co.uk"))
    }

    private func cookie(_ name: String, _ domain: String) throws -> HTTPCookie {
        try XCTUnwrap(HTTPCookie(properties: [.domain: domain, .path: "/", .name: name, .value: "v"]))
    }

    /// The site's cookies go, every name under it; another site's stay.
    func testClearingTakesOnlyTheSitesData() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        try await store.httpCookieStore.setCookie(cookie("sid", ".example.com"))
        try await store.httpCookieStore.setCookie(cookie("auth", "accounts.example.com"))
        try await store.httpCookieStore.setCookie(cookie("kept", ".example.org"))

        await SiteDataClear.clear("example.com", in: store)

        let left = await store.httpCookieStore.allCookies().map(\.name)
        XCTAssertEqual(left, ["kept"])
    }
}
