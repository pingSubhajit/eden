import EdenCore
import XCTest
@testable import Eden

@MainActor
final class SiteSearchTests: XCTestCase {
    func testKeywordSiteShortcutCanBeOfferedByItsKeyword() throws {
        let keyword = Keyword(keyword: "grk", template: "https://grok.com/?q=%s")

        let site = try XCTUnwrap(SiteSearch.match("gr", learnedToo: false, keywords: [keyword]))

        XCTAssertEqual(site.name, "Grok")
        XCTAssertEqual(site.host, "grok.com")
        XCTAssertEqual(site.template, keyword.template)
        XCTAssertEqual(site.aliases, ["grk"])
    }

    func testPathSearchKeepsAnEncodedSlash() throws {
        let url = try XCTUnwrap(URL(string: "https://music.example/search/AC%2FDC"))
        XCTAssertEqual(SearchHistory.words(in: url, searchedOn: music), "AC/DC")
    }

    func testPathSearchDecodesAnEncodedSpace() throws {
        let url = try XCTUnwrap(URL(string: "https://music.example/search/daft%20punk"))
        XCTAssertEqual(SearchHistory.words(in: url, searchedOn: music), "daft punk")
    }

    func testPathSearchRejectsASubpage() throws {
        let url = try XCTUnwrap(URL(string: "https://music.example/search/a/b"))
        XCTAssertNil(SearchHistory.words(in: url, searchedOn: music))
    }

    /// Two projects on one host, on other ports: a search on one is never
    /// read as the other's. A port the scheme has anyway is no port.
    func testSearchesAreKeptApartByPort() throws {
        let local = SearchSite(name: "Docs", host: "localhost:3000", template: "http://localhost:3000/search?q=%s")
        let same = try XCTUnwrap(URL(string: "http://localhost:3000/search?q=ports"))
        let other = try XCTUnwrap(URL(string: "http://localhost:5173/search?q=ports"))
        XCTAssertEqual(SearchHistory.words(in: same, searchedOn: local), "ports")
        XCTAssertNil(SearchHistory.words(in: other, searchedOn: local))
        let plain = SearchSite(name: "Plain", host: "plain.example", template: "https://plain.example/?q=%s")
        let spelled = try XCTUnwrap(URL(string: "https://plain.example:443/?q=ports"))
        XCTAssertEqual(SearchHistory.words(in: spelled, searchedOn: plain), "ports")
    }

    private let music = SearchSite(name: "Music", host: "music.example", template: "https://music.example/search/%s")
}
