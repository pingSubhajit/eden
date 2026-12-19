import EdenCore
import XCTest
@testable import Eden

@MainActor
final class PinLinkWayTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "pin-link-way-\(getpid())", 1)
        super.setUp()
    }

    func testOffByDefaultAndFindable() {
        let key = "pins.linksNewTab"
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertFalse(prefs.pinLinksOpenTabs)
        XCTAssertTrue(SettingsIndex.find("links from pinned tabs").contains { $0.id == key })
        XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
        XCTAssertTrue(Preferences().pinLinksOpenTabs)
    }

    func testPlainLinksAndRedirectsOutOfAPin() throws {
        let page = try XCTUnwrap(URL(string: "https://news.example.com/story"))
        let same = try XCTUnwrap(URL(string: "https://news.example.com/next"))
        let mobile = try XCTUnwrap(URL(string: "https://mobile.example.com/next"))
        let other = try XCTUnwrap(URL(string: "https://example.org/article"))
        for link in [same, mobile, other] {
            XCTAssertEqual(Browser.pinWay(link, from: page, newWindow: false, linksNewTab: true), .tab)
        }
        XCTAssertEqual(Browser.pinWay(same, from: page, newWindow: false, linksNewTab: false), .stays)
        XCTAssertEqual(Browser.pinWay(mobile, from: page, newWindow: false, linksNewTab: false), .stays)
        XCTAssertEqual(Browser.pinWay(other, from: page, newWindow: false, linksNewTab: false), .peek)
    }

    func testJumpsSignInsAndNonWebLinksStayInThePin() throws {
        let page = try XCTUnwrap(URL(string: "https://news.example.com/story#top"))
        for address in ["https://news.example.com/story#reply", "https://news.example.com/story",
                        "https://accounts.example.org/start", "https://example.org/user/login.html",
                        "https://example.org/OAuth2/authorize", "mailto:reader@example.org", "about:blank"] {
            let link = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(Browser.pinWay(link, from: page, newWindow: false, linksNewTab: true), .stays, address)
        }
    }

    func testTargetBlankAndWindowOpenUseTheSettingWithoutAnOpenerURL() throws {
        let redirect = try XCTUnwrap(URL(string: "https://short.example.org/abc"))
        let blank = try XCTUnwrap(URL(string: "about:blank"))
        XCTAssertEqual(Browser.pinWay(redirect, from: nil, newWindow: true, linksNewTab: true), .tab)
        XCTAssertEqual(Browser.pinWay(redirect, from: nil, newWindow: true, linksNewTab: false), .peek)
        for on in [false, true] {
            XCTAssertEqual(Browser.pinWay(blank, from: nil, newWindow: true, linksNewTab: on), .tab)
        }
    }
}
