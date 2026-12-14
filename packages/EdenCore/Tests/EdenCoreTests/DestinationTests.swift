import Foundation
import XCTest
import EdenCore

/// Where what was typed in the address field goes (Address.destination),
/// on the Mac and on iPhone and iPad alike.
final class DestinationTests: XCTestCase {
    private let google = Engine.google.template(custom: "")

    func testAnAddressGoesThere() {
        XCTAssertEqual(Address.destination(for: "example.com", engine: google)?.absoluteString, "https://example.com")
        XCTAssertEqual(Address.destination(for: "http://localhost:8080/a", engine: google)?.absoluteString,
                       "http://localhost:8080/a")
    }

    func testWordsAreSearched() throws {
        let url = try XCTUnwrap(Address.destination(for: "eden browser", engine: google))
        XCTAssertEqual(url.host(), "www.google.com")
        XCTAssertTrue(url.absoluteString.contains("eden%20browser") || url.absoluteString.contains("eden+browser"),
                      url.absoluteString)
    }

    func testASitesShortcutSearchesThatSite() throws {
        let keywords = [Keyword(keyword: "yt", template: "https://www.youtube.com/results?search_query=%s")]
        let url = try XCTUnwrap(Address.destination(for: "yt cats", engine: google, keywords: keywords))
        XCTAssertEqual(url.host(), "www.youtube.com")
        XCTAssertTrue(url.absoluteString.hasSuffix("search_query=cats"), url.absoluteString)
    }

    func testAFileOnlyWhereFilesAreAllowed() {
        XCTAssertEqual(Address.destination(for: "/etc/hosts", engine: google, files: true)?.isFileURL, true)
        XCTAssertNotEqual(Address.destination(for: "/etc/hosts", engine: google)?.isFileURL, true)
    }

    /// A local name in any case, and the names a home network's router hands
    /// out, go over plain http, as .local always did; a website whose name
    /// merely starts or ends alike does not.
    func testLocalNamesInAnyCaseAndHomeNetworkNamesGoOverHTTP() {
        for typed in ["LOCALHOST:3000/Status?item=ABC#Top", "Dev.LocalHost:3000/Dashboard", "Printer.LOCAL:8080/Status",
                      "umbrel.lan", "nas.home:5000", "router.home.arpa", "pi.localdomain", "wiki.internal/x"] {
            XCTAssertEqual(Address.url(from: typed)?.absoluteString, "http://" + typed, typed)
        }
        XCTAssertEqual(Address.url(from: "https://LOCALHOST:3000")?.absoluteString, "https://LOCALHOST:3000")
        for typed in ["Example.COM/Status", "lan.example.com", "homework.com", "local.dev", "internal.io"] {
            XCTAssertEqual(Address.url(from: typed)?.absoluteString, "https://" + typed, typed)
        }
    }
}
