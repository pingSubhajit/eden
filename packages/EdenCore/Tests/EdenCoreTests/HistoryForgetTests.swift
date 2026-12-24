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

    /// Seconds since 1970 can't hold this cutoff exactly and round it down.
    /// That may neither hide a visit made right at it, whether its own date
    /// or only an older file's summary is known, nor take one just before it.
    func testRangeStartsExactlyAtTheCutoff() throws {
        let cutoff = Date(timeIntervalSinceReferenceDate: 819_784_506.127246)
        let before = Date(timeIntervalSince1970: cutoff.timeIntervalSince1970)
        XCTAssertLessThan(before, cutoff)
        let legacy: [[String: Any]] = [[
            "url": "https://legacy.example/", "key": "https://legacy.example/",
            "title": "Legacy", "count": 1, "last": cutoff.timeIntervalSinceReferenceDate,
        ]]
        let data = try JSONSerialization.data(withJSONObject: legacy)
        let history = History(file: "history-boundary-\(UUID()).json", read: { _ in data })
        defer { history.retire() }
        history.flush()
        let kept = try XCTUnwrap(URL(string: "https://kept.example/old"))
        let page = try XCTUnwrap(URL(string: "https://kept.example/new"))
        history.take(kept, title: "Old", count: 1, last: before)
        history.take(page, title: "New", count: 1, last: cutoff)
        XCTAssertEqual(history.everything().count, 3)
        history.forget(since: cutoff)
        XCTAssertEqual(history.timeline().map(\.id.date), [before])
        XCTAssertEqual(Array(history.syncItems().keys), [History.syncKey(kept.absoluteString)])
        XCTAssertTrue(history.understands(History.syncKey(page.absoluteString)), "sync must send the deletion")
    }

    func testRangeFindsALaterVisitAfterTheClockWasPutBack() throws {
        let history = History(file: "history-clock-\(UUID()).json", read: { _ in nil })
        defer { history.retire() }
        history.flush()
        let page = try XCTUnwrap(URL(string: "https://example.org/read"))
        let noon = Date(timeIntervalSince1970: 1_750_000_000)
        let morning = noon.addingTimeInterval(-7200)
        history.record(page, title: "Read", at: noon)
        history.record(page, title: "Read", at: morning)
        history.forget(since: noon.addingTimeInterval(-3600))
        XCTAssertEqual(history.timeline().map(\.id.date), [morning])
    }

    /// A visit to any page of a site counts for its home in suggestions, but
    /// never shows or syncs as a visit to the home, before a clear or after.
    func testAHomeShowsAndSyncsOnlyItsOwnVisits() throws {
        func history(_ rows: [[String: Any]] = []) throws -> History {
            let data = try JSONSerialization.data(withJSONObject: rows)
            let made = History(file: "history-credited-\(UUID()).json", read: { _ in data })
            made.flush()
            return made
        }
        let day = { Date(timeIntervalSince1970: 1_750_000_000 + $0 * 86_400) }
        let home = try XCTUnwrap(URL(string: "https://example.org/"))
        let page = home.appendingPathComponent("page")
        let key = History.syncKey(home.absoluteString)
        func check(_ history: History, _ dates: [Date], line: UInt = #line) throws {
            let shown = try XCTUnwrap(history.everything().first { $0.url == home }, line: line)
            XCTAssertEqual([shown.last], Array(dates.suffix(1)), line: line)
            XCTAssertEqual(shown.count, dates.count, line: line)
            let sent = try XCTUnwrap(SyncMerge.value(SyncedVisit.self, try XCTUnwrap(history.syncItems()[key])))
            XCTAssertEqual(sent.last, dates.last?.timeIntervalSince1970, line: line)
            XCTAssertEqual(sent.count, dates.count, line: line)
        }
        let here = try history()
        defer { here.retire() }
        here.record(page, title: "Page", at: day(0))
        here.record(home, title: "Home", at: day(1))
        here.record(page, title: "Page", at: day(3))
        XCTAssertEqual(here.topSites().map(\.url), [home], "its page's visits put it first")
        try check(here, [day(1)])
        here.forget(since: day(2))
        try check(here, [day(1)])
        XCTAssertEqual(here.topSites().map(\.url), [home], "the page that stays still counts")

        // Saved before the two were kept apart, with the page cleared since.
        let old: [String: Any] = ["url": home.absoluteString, "key": home.absoluteString, "title": "Home", "count": 4,
                                  "last": day(4).timeIntervalSinceReferenceDate, "homeCredit": false,
                                  "times": [day(1).timeIntervalSinceReferenceDate]]
        let reopened = try history([old])
        defer { reopened.retire() }
        try check(reopened, [day(1)])

        // Sent by a device that still adds them together.
        let mixed = SyncedVisit(url: home.absoluteString, title: "Home", count: 4, last: day(4).timeIntervalSince1970,
                                times: [day(1)])
        let sent = try XCTUnwrap(SyncMerge.text(mixed))
        here.applySynced([key: sent])
        try check(here, [day(1)])
        func merged(_ theirs: SyncedVisit) throws -> SyncedVisit {
            let entry = SyncedVisit.reconcile(local: SyncEntry(v: here.syncItems()[key], t: 2, d: "here"),
                                              remote: SyncEntry(v: SyncMerge.text(theirs), t: 3, d: "there"),
                                              base: SyncEntry(v: sent, t: 1, d: "there"))
            return try XCTUnwrap(SyncMerge.value(SyncedVisit.self, try XCTUnwrap(entry?.v)))
        }
        var theirs = mixed
        theirs.count = 5
        theirs.last = day(5).timeIntervalSince1970
        XCTAssertEqual(try merged(theirs).count, 1, "one more page visited there")
        theirs.add(day(5))
        XCTAssertEqual(try merged(theirs).count, 2, "the home visited there")

        // An imported count is the home's own, whatever is cleared around it.
        let imported = try history()
        defer { imported.retire() }
        imported.take(home, title: "Home", count: 100, last: day(1))
        imported.take(page, title: "Page", count: 20, last: day(3))
        imported.forget(since: day(2))
        XCTAssertEqual(imported.everything().map(\.count), [100])
        // Nor does clearing visits that gave no credit, on a page that did or
        // on another, take away the credit of one that stays.
        let both = try history()
        defer { both.retire() }
        both.record(home, title: "Home", at: day(0))
        both.record(page, title: "Page", at: day(1))
        both.take(page, title: "Page", count: 2, last: day(3))
        both.take(home.appendingPathComponent("imported"), title: "Imported", count: 20, last: day(3))
        both.forget(since: day(2))
        XCTAssertEqual(both.topSites().map(\.url), [home])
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

    func testRepeatVisitsSurviveDiskSyncAndPartialRemoval() async throws {
        let name = "history-repeat-\(UUID().uuidString).json"
        let here = History(file: name, read: { _ in nil })
        let there = History(file: "history-other-\(UUID().uuidString).json", read: { _ in nil })
        let url = try XCTUnwrap(URL(string: "https://example.org/read"))
        let early = Date(timeIntervalSince1970: 1_750_000_000)
        let later = early.addingTimeInterval(3600)
        here.record(url, title: "Read", at: early)
        here.record(url, title: "Read", at: later)
        here.flush()
        Disk.drain()
        let reopened = History(file: name)
        for _ in 0..<200 where !reopened.isLoaded || !there.isLoaded { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(reopened.timeline().map(\.id.date), [later, early])
        XCTAssertEqual(reopened.everything().map(\.count), [2])
        there.applySynced(reopened.syncItems())
        XCTAssertEqual(there.timeline(), reopened.timeline())
        let latest = try XCTUnwrap(there.timeline().first)
        there.forget(visits: [latest.id])
        reopened.applySynced(there.syncItems())
        XCTAssertEqual(reopened.timeline().map(\.id.date), [early])
        XCTAssertEqual(reopened.everything().first?.last, early)
        reopened.record(url, title: "Read", at: later)
        reopened.forget(since: later)
        XCTAssertEqual(reopened.timeline().map(\.id.date), [early])
        reopened.forget(visits: Set(reopened.timeline().map(\.id)))
        XCTAssertTrue(reopened.syncItems().isEmpty)
    }

    func testRemovingOneVisitKeepsOtherSpellingsAndDates() throws {
        let history = History(file: "history-spellings-\(UUID()).json", read: { _ in nil })
        history.flush()
        let plain = try XCTUnwrap(URL(string: "https://example.org/read"))
        let slash = plain.appendingPathComponent("", isDirectory: true)
        let first = Date(timeIntervalSince1970: 1_750_000_000)
        let last = first.addingTimeInterval(60)
        history.record(plain, title: "Read", at: first)
        history.record(slash, title: "Read", at: first)
        history.record(plain, title: "Read", at: last)
        XCTAssertEqual(history.everything().map(\.count), [3])
        let earlier = try XCTUnwrap(history.timeline().first { $0.url == plain && $0.id.date == first })
        history.forget(visits: [earlier.id])
        XCTAssertEqual(history.timeline().map(\.url), [plain, slash])
        XCTAssertEqual(history.syncItems().count, 2)
        history.forget(since: last)
        XCTAssertEqual(history.timeline().map(\.url), [slash])
        XCTAssertEqual(Array(history.syncItems().keys), [History.syncKey(slash.absoluteString)])
        history.forget(visits: Set(history.timeline().map(\.id)))
        XCTAssertTrue(history.suggestions(for: "example.org").isEmpty)
    }

    func testRemovingAnOlderVisitSignalsSyncWhenTheMenuStaysTheSame() async throws {
        let history = History(file: "history-signal-\(UUID().uuidString).json", read: { _ in nil })
        let url = try XCTUnwrap(URL(string: "https://example.org/read"))
        history.record(url, title: "Read", at: Date().addingTimeInterval(-60))
        history.record(url, title: "Read")
        history.flush()
        try await Task.sleep(for: .milliseconds(20))
        let menu = history.recent().map(\.key)
        let changed = expectation(description: "sync sees changed visit data")
        let notice = history.visitChanges.sink { changed.fulfill() }
        history.forget(visits: [try XCTUnwrap(history.timeline().last).id])
        await fulfillment(of: [changed], timeout: 2)
        XCTAssertEqual(menu, history.recent().map(\.key))
        notice.cancel()
    }

    func testLegacyCountsAndHomepageCreditsDoNotInventVisits() throws {
        let history = History(file: "history-legacy-\(UUID().uuidString).json", read: { _ in nil })
        let root = try XCTUnwrap(URL(string: "https://example.org/"))
        let article = root.appendingPathComponent("read")
        let first = Date(timeIntervalSince1970: 1_750_000_000)
        history.take(root, title: "Home", count: 17, last: first)
        history.record(article, title: "Read", at: first.addingTimeInterval(60))
        XCTAssertEqual(history.timeline().map(\.url), [article, root])
        XCTAssertEqual(history.timeline().last?.id.date, first)
        history.record(root, title: "Home", at: first.addingTimeInterval(90))
        XCTAssertEqual(history.timeline().map(\.url), [root, article, root])
    }
}
