import Foundation
import XCTest
@testable import EdenCore

final class FuzzyTests: XCTestCase {
    private func nearly(_ query: String, _ text: String) -> Bool {
        Fuzzy.nearly(Array(query.utf8), in: text)
    }

    func testTypoLimitsCountLetters() {
        XCTAssertFalse(nearly("서울", "서운"))
        XCTAssertFalse(nearly("한글날", "한글달"))
        XCTAssertFalse(nearly("e\u{301}té", "été"))
        XCTAssertTrue(nearly("café", "cafe"))
        XCTAssertTrue(nearly("cafe\u{301}", "cafe"))
        XCTAssertFalse(nearly("대한민국", "대한사회"))
        XCTAssertFalse(nearly("一二三四五六七", "一二甲四乙六七"))
        XCTAssertTrue(nearly("一二三四五六七八", "一二甲四乙六七八"))
    }

    func testSwapsAcrossScriptsAndFieldBoundaries() {
        let address = "https://example.org/notes/1234"
        XCTAssertTrue(nearly("대한국민", "대한민국 기사 " + address))
        XCTAssertTrue(nearly("대한국민", address + " " + "한대국민".decomposedStringWithCanonicalMapping))
        XCTAssertFalse(nearly("대한국민", address + " x대한민국"))
        XCTAssertTrue(nearly("기차시간", "예매・기차간시"))
        XCTAssertTrue(nearly("カタカナ", "カカタナ"))
        XCTAssertTrue(nearly("école", "archive e\u{301}cloe " + address))
        XCTAssertTrue(nearly("e\u{301}cole", "écloe"))
        XCTAssertTrue(nearly("a한글날", address + " a한날글"))
        XCTAssertTrue(nearly("여행ab", "여행ba " + address))
        XCTAssertTrue(nearly("a한글날", "한a글날"))
        XCTAssertTrue(nearly("한a글날", "a한글날"))
    }

    func testMixedQueriesAgainstASCIIOnlyPages() {
        let text = "cafe notes.example"
        let initials = Fuzzy.Initials(text)
        func match(_ query: String) -> Int? {
            Fuzzy.match([Fuzzy.Word(Array(query.utf8))], in: text, initials: initials)
        }
        XCTAssertEqual(match("ca字e"), 0)
        XCTAssertEqual(match("cafe\u{301}"), 0)
        XCTAssertNil(match("càfé"))
        XCTAssertNil(match("çafe"))
        XCTAssertNil(match("café字"))
    }

    func testAllWordsMustMatchAndExactHitsKeepTheirScore() {
        let words = ["대한국민", "notes", "서울"].map { Fuzzy.Word(Array($0.utf8)) }
        func match(_ text: String) -> Int? {
            Fuzzy.match(words, in: text, initials: Fuzzy.Initials(text))
        }
        XCTAssertEqual(match("대한국민 서울 example.org/notes"), 1)
        XCTAssertEqual(match("대한민국 서울 example.org/notes"), 0)
        XCTAssertEqual(match("한대국민 서울 example.org/notes"), 0)
        XCTAssertNil(match("대한민국 서운 example.org/notes"))
        XCTAssertNil(match("대한민국 서울"))
    }

    func testOnlyTheMisspelledWordNeedsToStartAWord() {
        let words = ["대한국민", "여행안내"].map { Fuzzy.Word(Array($0.utf8)) }
        func hasTypo(_ text: String) -> Bool {
            Fuzzy.hasTypo(words, in: text, initials: Fuzzy.Initials(text))
        }
        XCTAssertTrue(hasTypo("국내여행안내 대한민국"))
        XCTAssertTrue(hasTypo("국내여행안내 한대국민"))
        XCTAssertFalse(hasTypo("국내여행안내 대한국민"))
        XCTAssertFalse(hasTypo("국내여행안내 x대한민국"))
    }

    func testSlipsAtTheEdgesOfTheDistanceBand() {
        XCTAssertTrue(nearly("abcdefgh", "abefgh"))
        XCTAssertTrue(nearly("abcdefgh", "a12bcdefgh"))
        XCTAssertTrue(nearly("abcdefgh", "axxxx a1bcedfgh"))
        XCTAssertFalse(nearly("abcdefgh", "abcxxx abcxxxzzz abcdxxxx"))
        let prefix = String(repeating: "x", count: 1024)
        XCTAssertTrue(nearly(prefix + "ab", prefix + "ba"))
        XCTAssertFalse(nearly(prefix + "abc", prefix + "xyz"))
    }

    @MainActor
    func testHistoryFillsSpareRowsAndUpdatesTheLettersAfterATitleChange() throws {
        let history = History(file: "fuzzy-\(UUID().uuidString).json", read: { _ in nil })
        defer { history.retire() }
        let exact = try XCTUnwrap(URL(string: "https://notes.example/exact"))
        let other = try XCTUnwrap(URL(string: "https://notes.example/other"))
        let now = Date()
        history.take(exact, title: "대한국민", count: 1, last: now)
        history.take(other, title: "대한민국", count: 1, last: now)
        XCTAssertEqual(history.suggestions(for: "대한국민 notes").map(\.url), [exact, other])
        XCTAssertEqual(history.suggestions(for: "대한국민", limit: 1).map(\.url), [exact])
        XCTAssertTrue(history.suggestions(for: "대한인").isEmpty)

        history.retitle(other, "e\u{301}cloe")
        XCTAssertEqual(history.suggestions(for: "école").map(\.url), [other])
        XCTAssertEqual(history.suggestions(for: "대한국민").map(\.url), [exact])
    }
}
