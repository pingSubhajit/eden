import AppKit
import WebKit
import XCTest
@testable import Eden

/// Pages out of sight load a few at a time; a page in sight never waits.
@MainActor
final class LoadTurnsTests: XCTestCase {
    private func view() -> PageView {
        PageView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: WKWebViewConfiguration())
    }

    func testOutOfSightOnlyAFewLoadAtOnceInTheOrderAsked() async throws {
        let turns = LoadTurns()
        turns.at = 2
        turns.unstarted = 0.05
        let views = (0..<5).map { _ in view() }
        var loaded: [Int] = []
        for (i, page) in views.enumerated() {
            turns.start(page) { loaded.append(i); return true }
        }
        XCTAssertEqual(loaded, [0, 1])
        XCTAssertEqual(turns.loadingCount, 2)
        XCTAssertEqual(turns.waitingCount, 3)
        // None of them starts loading for real: each turn ends as one that
        // never started, and the next in line takes it.
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(loaded, [0, 1, 2, 3, 4])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(turns.loadingCount, 0)
        XCTAssertEqual(turns.waitingCount, 0)
    }

    func testAPageComingIntoSightStartsAtOnce() {
        let turns = LoadTurns()
        turns.at = 1
        let first = view(), second = view()
        var loaded: [String] = []
        turns.start(first) { loaded.append("first"); return true }
        turns.start(second) { loaded.append("second"); return true }
        XCTAssertEqual(loaded, ["first"])
        turns.shown(second)
        XCTAssertEqual(loaded, ["first", "second"])
        XCTAssertEqual(turns.waitingCount, 0)
    }

    func testAPageInAWindowNeverWaits() {
        let turns = LoadTurns()
        turns.at = 1
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let behind = view(), shown = view()
        window.contentView = shown
        var loaded: [String] = []
        turns.start(behind) { loaded.append("behind"); return true }
        turns.start(shown) { loaded.append("shown"); return true }
        XCTAssertEqual(loaded, ["behind", "shown"])
        XCTAssertEqual(turns.loadingCount, 1, "the page in sight holds no turn")
    }

    func testALoadNoLongerWantedGivesItsTurnBack() {
        let turns = LoadTurns()
        turns.at = 1
        let first = view(), second = view()
        var loaded: [String] = []
        turns.start(first) { false }
        turns.start(second) { loaded.append("second"); return true }
        XCTAssertEqual(loaded, ["second"])
        // Asked again, the newer load takes the older one's place in line.
        let third = view()
        turns.start(third) { loaded.append("third, old"); return true }
        turns.start(third) { loaded.append("third"); return true }
        turns.shown(third)
        XCTAssertEqual(loaded, ["second", "third"])
    }
}
