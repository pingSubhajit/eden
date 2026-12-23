import Foundation
import XCTest
@testable import EdenCore

/// A place forgotten from History tells the app (History.forgotten), so
/// what the app keeps for it beside the history — the Mac's icons — goes
/// too.
@MainActor
final class HistoryForgetTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "history-forget-\(getpid())", 1)
        super.setUp()
    }

    /// The world the history suites share (Store.world is fixed for the
    /// process, named by whichever ran first): gone with its settings once a
    /// suite is done, so the last to run leaves nothing.
    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("history-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.subhajit.eden.beta.test.\(world)")
        }
        super.tearDown()
    }

    override func tearDown() {
        History.forgotten = nil
        super.tearDown()
    }

    func testLastPageTakesItsHomepageOutOfSuggestionsAndTheFile() throws {
        let name = "history-home-\(UUID()).json"
        let history = History(file: name)
        defer { history.retire() }
        history.flush()
        let page = try XCTUnwrap(URL(string: "https://glacier-notes.example/walk?day=1#map"))
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        let typed = "glacier-not"
        history.record(page, title: "Walking notes")
        let matches = history.suggestions(for: typed)
        XCTAssertEqual(matches.first?.url, home)
        XCTAssertNotNil(history.completion(for: typed, among: matches))
        XCTAssertEqual(history.everything().map(\.url), [page])
        XCTAssertFalse(history.topSites().isEmpty)

        var forgotten: [URL] = []
        History.forgotten = { forgotten.append($0) }
        history.forget(History.identity(for: page))
        XCTAssertEqual(forgotten, [page])
        XCTAssertTrue(history.everything().isEmpty)
        XCTAssertTrue(history.topSites().isEmpty)
        XCTAssertTrue(history.suggestions(for: typed).isEmpty)
        XCTAssertNil(history.completion(for: typed, among: history.suggestions(for: typed)))
        XCTAssertTrue(history.understands(History.syncKey(History.identity(for: page))))
        XCTAssertFalse(history.understands(History.syncKey(History.identity(for: home))))
        history.flush()
        let restored = History(file: name)
        defer { restored.retire() }
        restored.flush()
        XCTAssertTrue(restored.suggestions(for: typed).isEmpty)
    }

    func testSyncedDeletionsKeepTheHomeUntilTheLastSpellingOfAPageGoes() throws {
        let history = History(file: "history-sync-\(UUID()).json")
        defer { history.retire() }
        history.flush()
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        let slash = home.appendingPathComponent("trip", isDirectory: true)
        let page = home.appendingPathComponent("trip", isDirectory: false)
        history.record(slash, title: "Trip")
        history.record(page, title: "Trip")
        var live = history.syncItems()
        XCTAssertEqual(live.count, 2)
        XCTAssertNotNil(live.removeValue(forKey: History.syncKey(slash.absoluteString)))
        history.applySynced(live)
        XCTAssertEqual(Set(history.suggestions(for: "glacier-not").map(\.url)), [home, page])
        history.applySynced([:])
        XCTAssertTrue(history.suggestions(for: "glacier-not").isEmpty)
        XCTAssertFalse(history.understands(History.syncKey(page.absoluteString)))
    }

    func testARealHomeCanArriveBySyncAsItsArticlesGo() throws {
        let history = History(file: "history-sync-home-\(UUID()).json")
        defer { history.retire() }
        history.flush()
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        let key = History.syncKey(History.identity(for: home))
        history.record(home.appendingPathComponent("one"), title: "One")
        history.record(home.appendingPathComponent("two"), title: "Two")
        XCTAssertFalse(history.understands(key))
        let visit = SyncedVisit(url: home.absoluteString, title: "", count: 1, last: 1000)
        history.applySynced([key: try XCTUnwrap(SyncMerge.text(visit))])
        XCTAssertEqual(history.suggestions(for: "glacier-not").map(\.url), [home])
        XCTAssertEqual(history.everything().map(\.url), [home])
        XCTAssertNotNil(history.syncItems()[key])
    }

    func testSyncCanReplaceAnArticleWithoutLosingTheHome() throws {
        let history = History(file: "history-replaced-\(UUID()).json")
        defer { history.retire() }
        history.flush()
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        history.record(home.appendingPathComponent("one"), title: "One")
        let page = home.appendingPathComponent("two")
        let visit = SyncedVisit(url: page.absoluteString, title: "Two", count: 1, last: 1000)
        history.applySynced([History.syncKey(page.absoluteString): try XCTUnwrap(SyncMerge.text(visit))])
        XCTAssertEqual(Set(history.suggestions(for: "glacier-not").map(\.url)), [home, page])
        history.applySynced([:])
        XCTAssertTrue(history.suggestions(for: "glacier-not").isEmpty)
    }

    func testForgettingWhileLoadingKeepsARealHomeFromDisk() throws {
        let name = "history-loading-\(UUID()).json"
        let writer = History(file: name)
        defer { writer.retire() }
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        writer.record(home, title: "Glacier Notes")
        writer.flush()

        let reader = History(file: name)
        defer { reader.retire() }
        let early = home.appendingPathComponent("early")
        reader.record(early, title: "Early")
        reader.forget(History.identity(for: early))
        reader.flush()
        XCTAssertEqual(reader.everything().map(\.url), [home])
        XCTAssertEqual(reader.suggestions(for: "glacier-not").map(\.url), [home])
    }

    func testEarlyDeletionOfAnOldFileEntryOnlyRemovesItsOwnOriginsCredit() throws {
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        let other = try XCTUnwrap(URL(string: "http://www.glacier-notes.example:8080/"))
        let page = home.appendingPathComponent("one")
        let kept = other.appendingPathComponent("two")
        // History files written before a credit was marked as such.
        let rows: [[String: Any]] = [home, other, page, kept].map { url in
            ["url": url.absoluteString, "key": url.absoluteString, "title": url.path() == "/" ? "" : "Walk",
             "count": 1, "last": Date().timeIntervalSinceReferenceDate]
        }
        let data = try JSONSerialization.data(withJSONObject: rows)
        let history = History(file: "history-legacy-\(UUID()).json", read: { _ in data })
        defer { history.retire() }
        history.forget(History.identity(for: page))
        history.flush()
        XCTAssertEqual(Set(history.suggestions(for: "glacier-not").map(\.url)), [other, kept])
    }

    func testDirectVisitToAnUntitledHomeSurvivesDeletingItsArticleAfterReload() throws {
        let name = "history-untitled-\(UUID()).json"
        let writer = History(file: name)
        defer { writer.retire() }
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        let page = home.appendingPathComponent("trip")
        writer.record(page, title: "Trip")
        writer.record(home, title: "")
        writer.flush()
        let reader = History(file: name)
        defer { reader.retire() }
        reader.flush()
        reader.forget(History.identity(for: page))
        XCTAssertEqual(reader.suggestions(for: "glacier-not").map(\.url), [home])
    }

    func testRangeKeepsTheHomeForAnOlderPageAndLeavesItsIconAlone() throws {
        let history = History(file: "history-range-home-\(UUID()).json")
        defer { history.retire() }
        history.flush()
        let home = try XCTUnwrap(URL(string: "https://glacier-notes.example/"))
        let old = home.appendingPathComponent("old")
        let new = home.appendingPathComponent("new")
        let cutoff = Date().addingTimeInterval(-3600)
        history.take(old, title: "Old", count: 1, last: cutoff.addingTimeInterval(-1))
        history.record(new, title: "New")
        var forgotten: [URL] = []
        History.forgotten = { forgotten.append($0) }
        history.forget(since: cutoff)
        XCTAssertEqual(Set(history.suggestions(for: "glacier-not").map(\.url)), [home, old])
        history.forget(History.identity(for: old))
        XCTAssertTrue(history.suggestions(for: "glacier-not").isEmpty)
        XCTAssertEqual(forgotten, [new, old])
    }

    func testBuiltInSuggestionReturnsWhenTheLastVisitGoes() throws {
        let history = History(file: "history-known-\(UUID()).json")
        defer { history.retire() }
        history.flush()
        let page = try XCTUnwrap(URL(string: "https://swift.org/article"))
        history.record(page, title: "Article")
        XCTAssertEqual(history.suggestions(for: "swift.org").first?.kind, .visited)
        history.forget(History.identity(for: page))
        XCTAssertEqual(history.suggestions(for: "swift.org").map(\.kind), [.known])
    }

    func testRangeIncludesHomepageCreditsAndKeepsOlderPages() async throws {
        let name = "history-range-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(at: Store.file(name)) }
        let history = History(file: name, read: { _ in nil })
        let earlier = try XCTUnwrap(URL(string: "https://old.example/page"))
        let page = try XCTUnwrap(URL(string: "https://today.example/article"))
        let cutoff = Date().addingTimeInterval(-3600)
        history.take(earlier, title: "Yesterday", count: 1, last: cutoff.addingTimeInterval(-1))
        history.record(page, title: "Today")
        history.forget(since: cutoff)
        history.flush()
        XCTAssertEqual(history.everything().map(\.url), [earlier])
        XCTAssertFalse(history.suggestions(for: "today").contains { $0.url.host() == "today.example" })
    }

    func testForgettingAPlaceTellsTheApp() async throws {
        let name = "history-forget-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(at: Store.file(name)) }
        var told: [URL] = []
        History.forgotten = { told.append($0) }
        let history = History(file: name, read: { _ in nil })
        let page = try XCTUnwrap(URL(string: "https://example.com/article"))
        history.record(page, title: "Article")
        // Forgetting waits for a load still running; the empty file loads at once.
        history.forget(History.identity(for: page))
        for _ in 0..<400 where told.isEmpty { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(told, [page])
        XCTAssertTrue(history.everything(matching: "example.com").isEmpty)
        history.flush()
    }
}
