import Foundation
import XCTest
@testable import EdenCore

/// Return on an address the grey ending finished goes to the row it was
/// finished from, at that row's own address: a site visited at its www,
/// finished without it, goes to the www, as a click on the row does.
@MainActor
final class FinishedPlaceTests: XCTestCase {
    private let www = URL(string: "https://www.tubefinish.example/")!

    private func row(_ url: URL, _ kind: Suggestion.Kind = .visited, tab: UUID? = nil) -> Suggestion {
        Suggestion(key: Address.editable(url), title: "Tube Finish", url: url, kind: kind, tab: tab)
    }

    func testFinishedFromAWwwVisitGoesToTheWww() {
        XCTAssertEqual(History.finishedPlace("tubefinish.example", among: [row(www)]), www)
        XCTAssertEqual(History.finishedPlace("TubeFinish.example", among: [row(www)]), www, "in any case, as it was typed")
        XCTAssertEqual(History.finishedPlace("www.tubefinish.example", among: [row(www)]), www)
    }

    func testAnAddressNoRowReadsAsIsTakenAsTyped() {
        XCTAssertNil(History.finishedPlace("tubefinish.example/other", among: [row(www)]))
        XCTAssertNil(History.finishedPlace("", among: [row(www)]))
        XCTAssertNil(History.finishedPlace("tubefinish.example", among: []))
    }

    /// A path is read in its case: the row the field was finished from,
    /// never one before it that differs only in case.
    func testAPathInAnotherCaseIsAnotherPage() {
        let upper = URL(string: "https://example.com/Foo")!
        let lower = URL(string: "https://example.com/foo")!
        XCTAssertEqual(History.finishedPlace("example.com/foo", among: [row(upper), row(lower)]), lower)
        XCTAssertEqual(History.finishedPlace("example.com/Foo", among: [row(upper), row(lower)]), upper)
        XCTAssertNil(History.finishedPlace("example.com/FOO", among: [row(upper), row(lower)]))
    }

    func testAnOpenTabOrAnotherDevicesPageIsNoPlace() {
        XCTAssertNil(History.finishedPlace("tubefinish.example", among: [row(www, .open, tab: UUID())]))
        XCTAssertNil(History.finishedPlace("tubefinish.example", among: [row(www, .search)]))
    }
}
