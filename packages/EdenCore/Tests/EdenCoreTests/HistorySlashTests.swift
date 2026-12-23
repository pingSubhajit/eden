import Foundation
import XCTest
@testable import EdenCore

@MainActor
final class HistorySlashTests: XCTestCase {
    private let fileName = "history-slashes-\(UUID().uuidString).json"
    private let bare = "https://example.test/team/api"

    override class func setUp() {
        setenv("EDEN_PROBE", "history-slashes-\(getpid())", 1)
        super.setUp()
    }

    override func tearDown() async throws {
        Disk.drain()
        for file in [fileName, History.erasedName(fileName)] { try? FileManager.default.removeItem(at: Store.file(file)) }
        try await super.tearDown()
    }

    private func read() -> History {
        let history = History(file: fileName)
        history.flush()
        return history
    }

    func testOnlyLiteralSlashesAtTheEndOfThePathAreGrouped() throws {
        let history = read()
        let page = try XCTUnwrap(URL(string: bare + "?tab=/"))
        let last = try XCTUnwrap(URL(string: bare + "///?tab=/#here"))
        XCTAssertNotEqual(History.identity(for: page), History.identity(for: last))
        history.record(page, title: "First")
        history.record(last, title: "")
        let trace = try XCTUnwrap(history.everything().first)
        XCTAssertEqual(trace.url, last)
        XCTAssertEqual(trace.key, page.absoluteString)
        XCTAssertEqual(trace.title, "First")
        XCTAssertEqual(trace.count, 2)
        history.retitle(page, "API")
        XCTAssertEqual(history.recent().first?.title, "API")
        XCTAssertEqual(history.recent().first?.url, last)
        let others = [
            "team/api?tab=", "team/api/?tab=//", "team/api?tab=%2F", "team/api?Tab=/",
            "team/api%2F?tab=/", "team%2Fapi?tab=/", "team//api?tab=/", "team/Api?tab=/",
            "team/api", "team/api?", "team/%61pi?tab=/",
        ]
        for path in others {
            history.record(try XCTUnwrap(URL(string: "https://example.test/" + path)), title: path)
        }
        XCTAssertEqual(history.everything().count, others.count + 1)
        history.flush()
        let reopened = read()
        XCTAssertEqual(reopened.everything().count, others.count + 1)
        XCTAssertEqual(reopened.everything().first { $0.key == trace.key }?.url, last)
        reopened.forget(History.identity(for: last))
        XCTAssertEqual(reopened.everything().count, others.count)
        XCTAssertFalse(reopened.everything().contains { $0.key == trace.key })
    }

    func testImportKeepsTheNewestAddressAndDoesNotCountTheSameVisitsTwice() throws {
        let history = read()
        let newer = try XCTUnwrap(URL(string: bare + "/#section"))
        let older = try XCTUnwrap(URL(string: bare))
        let now = Date()
        for _ in 0..<2 {
            history.take(newer, title: "", count: 6, last: now)
            history.take(older, title: "Guide", count: 7, last: now.addingTimeInterval(-10))
        }
        XCTAssertEqual(history.everything().map(\.count), [13])
        XCTAssertEqual(history.recent().first?.url, newer)
        XCTAssertEqual(history.recent().first?.title, "Guide")
        XCTAssertEqual(history.suggestions(for: "guide").first?.url, newer)
        history.record(older, title: "Updated")
        XCTAssertEqual(history.everything().map(\.count), [14])
        XCTAssertEqual(history.recent().first?.url, older)
    }

    func testOldFileGroupsOnceAndKeepsItsSyncKeysAcrossRelaunch() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let rows: [[String: Any]] = [
            ["url": bare, "key": "stale", "title": "API", "count": 7, "last": now.timeIntervalSinceReferenceDate],
            ["url": bare + "/#latest", "key": bare + "/", "title": "", "count": 6, "last": now.timeIntervalSinceReferenceDate + 1],
        ]
        let file = Store.file(fileName)
        try FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: rows).write(to: file)
        let history = read()
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?["key"] as? String, bare)
        XCTAssertEqual(saved.first?["count"] as? Int, 13)
        XCTAssertEqual(saved.first?["url"] as? String, bare + "/#latest")
        let reopened = read()
        XCTAssertEqual(reopened.everything(), history.everything())
        XCTAssertEqual(reopened.everything().map(\.title), ["API"])
        XCTAssertEqual(reopened.syncItems(), try oldItems())
    }

    private func oldItems() throws -> [String: String] {
        let first = SyncedVisit(url: bare, title: "API", count: 7, last: 1_700_000_000)
        let last = SyncedVisit(url: bare + "/#latest", title: "", count: 6, last: first.last + 1)
        return [History.syncKey(bare): try XCTUnwrap(SyncMerge.text(first)),
                History.syncKey(bare + "/"): try XCTUnwrap(SyncMerge.text(last))]
    }

    func testMixedVersionsCanUpdateAndDeleteEitherSpellingWithoutAnEcho() throws {
        let history = read()
        var live = try oldItems()
        let slash = History.syncKey(bare + "/")
        let plain = History.syncKey(bare)
        for _ in 0..<3 { history.applySynced(live) }
        XCTAssertEqual(history.everything().map(\.count), [13])
        XCTAssertEqual(history.syncItems(), live)
        let newer = SyncedVisit(url: bare + "#new", title: "Guide", count: 8, last: 1_700_000_002)
        live[plain] = try XCTUnwrap(SyncMerge.text(newer))
        history.applySynced(live)
        XCTAssertEqual(history.everything().map(\.count), [14])
        XCTAssertEqual(history.recent().first?.url.absoluteString, newer.url)
        XCTAssertEqual(history.syncItems(), live)
        live[plain] = nil
        history.applySynced(live)
        XCTAssertEqual(history.everything().map(\.count), [6])
        XCTAssertEqual(history.syncItems(), live)
        XCTAssertFalse(history.understands(plain))
        XCTAssertTrue(history.understands(slash))
        history.flush()
        let reopened = read()
        XCTAssertEqual(reopened.syncItems(), live)
        reopened.applySynced([:])
        XCTAssertTrue(reopened.everything().isEmpty)
        XCTAssertTrue(reopened.syncItems().isEmpty)
    }

    func testLateTitleAndIconRemovalFollowTheAddressThatChanged() throws {
        let history = read()
        let old = try XCTUnwrap(URL(string: bare))
        let latest = try XCTUnwrap(URL(string: bare + "/#latest"))
        var forgotten: [URL] = []
        History.forgotten = { forgotten.append($0) }
        defer { History.forgotten = nil }
        history.applySynced(try oldItems())
        history.retitle(latest, "Latest")
        history.retitle(old, "Earlier")
        XCTAssertEqual(history.recent().first?.title, "Latest")
        history.applySynced(history.syncItems().filter { $0.key == History.syncKey(bare) })
        XCTAssertEqual(history.recent().first?.title, "Earlier")
        XCTAssertEqual(forgotten, [latest])
        history.retitle(latest, "Deleted tab")
        XCTAssertEqual(history.recent().first?.title, "Earlier")

        history.applySynced(try oldItems())
        forgotten = []
        history.forget(since: Date(timeIntervalSince1970: 1_700_000_001))
        XCTAssertEqual(forgotten, [latest])
        XCTAssertEqual(history.everything().map(\.url), [old])
        XCTAssertEqual(history.recent().map(\.count), [7])
        XCTAssertEqual(history.syncItems(), try oldItems().filter { $0.key == History.syncKey(bare) })
        XCTAssertTrue(history.understands(History.syncKey(bare)))
        XCTAssertTrue(history.understands(History.syncKey(bare + "/")))
    }

    func testRangeKeepsTheOlderSpellingAndHomeAcrossReloadAndSync() throws {
        let history = read()
        let home = try XCTUnwrap(URL(string: "https://example.test/"))
        let old = try XCTUnwrap(URL(string: bare))
        let recent = try XCTUnwrap(URL(string: bare + "/"))
        let cutoff = Date().addingTimeInterval(-3600)
        history.take(old, title: "Earlier", count: 3, last: cutoff.addingTimeInterval(-3600))
        let before = history.syncItems()
        history.record(recent, title: "Recent")
        let base = history.syncItems().mapValues { SyncEntry(v: $0, t: 1, d: "old") }
        XCTAssertEqual(base.count, 2)
        history.flush()

        let clearing = History(file: fileName)
        clearing.forget(since: cutoff)
        clearing.flush()
        Disk.drain()
        let reopened = read()
        XCTAssertEqual(reopened.syncItems(), before)
        XCTAssertEqual(reopened.everything().map(\.url), [old])
        XCTAssertEqual(reopened.recent().map(\.title), ["Earlier"])
        XCTAssertEqual(Set(reopened.suggestions(for: "example.test").map(\.url)), [old, home])
        let stamped = SyncMerge.stamp(current: reopened.syncItems(), base: base, device: "new", now: 2,
                                      understood: { key, _ in reopened.understands(key) })
        XCTAssertEqual(SyncMerge.tombstoned(stamped), [History.syncKey(bare + "/")])
        history.applySynced(reopened.syncItems())
        XCTAssertEqual(history.syncItems(), before)
        XCTAssertEqual(Set(history.suggestions(for: "example.test").map(\.url)), [old, home])
        history.forget(try XCTUnwrap(history.everything().first?.key))
        XCTAssertTrue(history.suggestions(for: "example.test").isEmpty)
    }

    func testWinningSyncTitleDoesNotDependOnVisitTime() throws {
        let history = read()
        let address = try XCTUnwrap(URL(string: bare + "/#recent"))
        history.take(address, title: "Before", count: 4, last: Date(timeIntervalSince1970: 200))
        let edit = SyncedVisit(url: bare + "/", title: "After", count: 2, last: 100)
        history.applySynced([History.syncKey(bare + "/"): try XCTUnwrap(SyncMerge.text(edit))])
        let trace = try XCTUnwrap(history.recent().first)
        XCTAssertEqual(trace.title, "After")
        XCTAssertEqual(trace.url, address)
        XCTAssertEqual(trace.count, 4)
        XCTAssertEqual(trace.last, Date(timeIntervalSince1970: 200))
    }

    func testDeletingOneHistoryRowDeletesBothOldItemsEvenAfterQuit() throws {
        let history = read()
        let old = try oldItems()
        history.applySynced(old)
        let base = old.mapValues { SyncEntry(v: $0, t: 1, d: "old") }
        func stamp(_ history: History) -> [String: SyncEntry] {
            SyncMerge.stamp(current: history.syncItems(), base: base, device: "new", now: 2,
                            understood: { key, _ in history.understands(key) })
        }
        XCTAssertEqual(stamp(history), base)
        history.forget(try XCTUnwrap(history.everything().first?.key))
        history.flush()
        Disk.drain()
        let reopened = read()
        XCTAssertEqual(SyncMerge.tombstoned(stamp(reopened)), Set(old.keys))
        reopened.record(try XCTUnwrap(URL(string: bare + "/")), title: "Back")
        XCTAssertEqual(reopened.everything().map(\.count), [1])
        XCTAssertEqual(SyncMerge.tombstoned(stamp(reopened)), [History.syncKey(bare)])
    }
}
