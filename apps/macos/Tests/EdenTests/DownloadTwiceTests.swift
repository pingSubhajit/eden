import XCTest
@testable import Eden

/// The same file asked for again: what counts as the same.
@MainActor
final class DownloadTwiceTests: XCTestCase {
    private let me = UUID()
    private var url: URL { URL(string: "https://files.example/report.pdf?v=1") ?? URL(fileURLWithPath: "/") }

    private func going(_ url: URL?, profile: UUID? = nil) -> FetchEntry {
        let entry = FetchEntry(name: "report.pdf", request: url.map { URLRequest(url: $0) }, webView: nil)
        entry.profile = profile ?? me
        return entry
    }

    private func kept(_ address: String?, path: String = "/Downloads/report.pdf") -> Keep {
        Keep(name: "report.pdf", from: "files.example", path: path, date: Date(), address: address, profile: me)
    }

    private func twice(entries: [FetchEntry] = [], kept: [Keep] = [], besides: FetchEntry? = nil,
                       of asked: URL? = nil, exists: Bool = true) -> Fetches.Twice? {
        Fetches.twice(of: asked ?? url, profile: me, besides: besides, entries: entries, kept: kept, exists: { _ in exists })
    }

    func testOneStillComingInIsFound() {
        let first = going(url)
        guard case let .underWay(found)? = twice(entries: [first]) else { return XCTFail("the one under way is found") }
        XCTAssertTrue(found === first)
    }

    func testTheDownloadAskingIsNeverItsOwnTwin() {
        let asking = going(url)
        XCTAssertNil(twice(entries: [asking], besides: asking))
    }

    func testAnotherProfilesDownloadIsNotATwin() {
        XCTAssertNil(twice(entries: [going(url, profile: UUID())]))
    }

    func testOneWhoseAddressWentWithTheHistoryIsNotMatched() {
        let first = going(url)
        first.addressForgotten = true
        XCTAssertNil(twice(entries: [first]))
    }

    func testAnotherAddressIsNotATwin() {
        XCTAssertNil(twice(entries: [going(URL(string: "https://files.example/report.pdf?v=2"))],
                           kept: [kept("https://files.example/report.pdf?v=2")]))
    }

    func testAFileDownloadedBeforeAndStillThereIsFound() {
        guard case let .kept(keep)? = twice(kept: [kept(url.absoluteString)]) else { return XCTFail("the kept file is found") }
        XCTAssertEqual(keep.path, "/Downloads/report.pdf")
    }

    func testAFileGoneFromWhereItWasSavedIsNotAsked() {
        XCTAssertNil(twice(kept: [kept(url.absoluteString)], exists: false))
    }

    func testAKeptFileWithNoAddressIsNotMatched() {
        XCTAssertNil(twice(kept: [kept(nil)]))
    }

    func testAPasswordInTheAddressIsMatchedWithoutIt() {
        let signed = URL(string: "https://me:secret@files.example/report.pdf?v=1")
        XCTAssertNotNil(twice(kept: [kept(url.absoluteString)], of: signed))
    }

    func testABlobOrDataAddressIsNeverMatched() {
        let blob = URL(string: "blob:https://files.example/1234")
        XCTAssertNil(twice(entries: [going(blob)], of: blob))
        XCTAssertNil(twice(kept: [kept(nil)], of: URL(string: "data:text/plain,hi")))
    }

    func testOneUnderWayComesBeforeOneKept() {
        guard case .underWay? = twice(entries: [going(url)], kept: [kept(url.absoluteString)]) else {
            return XCTFail("still coming in is the answer, not asked about")
        }
    }

    func testAFileFromAnotherProfileDoesNotPrompt() {
        var other = kept(url.absoluteString)
        other.profile = UUID()
        XCTAssertNil(twice(kept: [other]))
    }

    func testCancellingDoesNotBlockAReplacement() {
        let first = going(url)
        first.pendingStop = .cancel
        XCTAssertNil(twice(entries: [first]))
    }

    func testOnlyTheLaterRequestCanYield() {
        let a = going(url), b = going(url)
        XCTAssertNil(twice(entries: [a, b], besides: a))
        XCTAssertNotNil(twice(entries: [a, b], besides: b))
    }
}
