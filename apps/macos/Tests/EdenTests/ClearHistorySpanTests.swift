import AppKit
import Combine
import EdenCore
import Foundation
import XCTest
@testable import Eden

/// History clearing removes visits and archived tabs at or after the
/// cutoff while keeping older visits intact.
@MainActor
final class ClearHistorySpanTests: XCTestCase {
    private var browsers: [Browser] = []

    override class func setUp() {
        setenv("EDEN_PROBE", "clear-history-span-\(getpid())", 1)
        super.setUp()
    }

    func testRangeDeletionPublishesOnceAndKeepsOlderPagesOnTheSameHost() throws {
        let history = History(file: "history-range-\(UUID()).json")
        defer { history.retire() }
        history.flush()
        // Rounded down by a trip through seconds since 1970, as some dates are.
        let cutoff = Date(timeIntervalSinceReferenceDate: 819_784_506.127246)
        let old = try XCTUnwrap(URL(string: "https://kept.example/old"))
        history.take(old, title: "Old", count: 1, last: cutoff.addingTimeInterval(-1))
        for host in ["kept", "other", "third"] {
            let url = try XCTUnwrap(URL(string: "https://\(host).example/new"))
            history.take(url, title: "New", count: 1, last: cutoff)
        }
        _ = history.recent()
        var updates = 0
        let subscription = history.objectWillChange.sink { updates += 1 }
        defer { subscription.cancel() }
        history.forget(since: cutoff)
        XCTAssertEqual(updates, 1)
        let removed = History.syncKey("https://kept.example/new")
        XCTAssertNil(history.syncItems()[removed])
        XCTAssertTrue(history.understands(removed), "sync must send the deletion")
        XCTAssertEqual(history.everything().map(\.url), [old])
        XCTAssertEqual(history.recent().map(\.url), [old])
        history.forget(since: cutoff)
        XCTAssertEqual(updates, 1)
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.clearHistory()
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testPartialClearForgetsRecentSiteSearchesAndRejectsPendingLookups() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()
        let now = Date()
        let cutoff = now.addingTimeInterval(-3600)
        let old = SiteSearch.visit(at: cutoff.addingTimeInterval(-1))
        let recent = SiteSearch.visit(at: cutoff)
        SiteSearch.adopt(host: "old.test", template: "https://old.test/find?q=%s", visit: old)
        SiteSearch.adopt(host: "new.test", template: "https://new.test/find?q=%s", visit: recent)
        XCTAssertEqual(SiteSearch.learned.map(\.host), ["old.test", "new.test"])

        browser.clearHistory(span: .lastHour, now: now)
        SiteSearch.adopt(host: "late.test", template: "https://late.test/find?q=%s", visit: recent)
        XCTAssertEqual(SiteSearch.learned.map(\.host), ["old.test"])
        Disk.drain()
        let data = try Data(contentsOf: Store.file("search-sites.json"))
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(rows.compactMap { $0["host"] as? String }, ["old.test"])
        browser.clearHistory(span: .lastDay, now: now)
        XCTAssertTrue(SiteSearch.learned.isEmpty)
        Disk.drain()
        XCTAssertFalse(FileManager.default.fileExists(atPath: Store.file("search-sites.json").path))
    }

    func testClearHistoryRangesRemoveOnlyMatchingVisitsAndArchivedTabs() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        // Archive.add trims against the real clock. Keep the fixture within 30 days.
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(15 * 3600)

        let thirtyMinAgo = now.addingTimeInterval(-1800)          // 14:30 today (inside last hour)
        let earlierToday = now.addingTimeInterval(-3 * 3600)      // 12:00 today (outside last hour, inside today)
        let yesterday = now.addingTimeInterval(-21 * 3600)
        let threeDaysAgo = now.addingTimeInterval(-3 * 86_400)

        let recentURL = try XCTUnwrap(URL(string: "https://recent.example/"))
        let todayURL = try XCTUnwrap(URL(string: "https://today.example/"))
        let yesterdayURL = try XCTUnwrap(URL(string: "https://yesterday.example/"))
        let olderURL = try XCTUnwrap(URL(string: "https://older.example/"))

        browser.history.take(olderURL, title: "Older", count: 1, last: threeDaysAgo)
        browser.history.take(yesterdayURL, title: "Yesterday", count: 1, last: yesterday)
        browser.history.take(todayURL, title: "Today", count: 1, last: earlierToday)
        browser.history.take(recentURL, title: "Recent", count: 1, last: thirtyMinAgo)

        browser.archive.add(olderURL, title: "Older", at: threeDaysAgo)
        browser.archive.add(yesterdayURL, title: "Yesterday", at: yesterday)
        browser.archive.add(todayURL, title: "Today", at: earlierToday)
        browser.archive.add(recentURL, title: "Recent", at: thirtyMinAgo)

        XCTAssertEqual(browser.history.everything().count, 4)

        // 1. Clear "The last hour" — only 14:30 goes.
        browser.clearHistory(span: .lastHour, now: now, calendar: calendar)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [todayURL, yesterdayURL, olderURL])
        XCTAssertEqual(Set(browser.archive.listed(now: now).map(\.url)), [todayURL, yesterdayURL, olderURL])

        // 2. Clear "Today" — 12:00 today goes, yesterday and 3 days ago stay.
        browser.clearHistory(span: .today, now: now, calendar: calendar)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [yesterdayURL, olderURL])
        XCTAssertEqual(Set(browser.archive.listed(now: now).map(\.url)), [yesterdayURL, olderURL])

        // 3. Clear "Today and yesterday" — yesterday goes, 3 days ago stays.
        browser.clearHistory(span: .todayAndYesterday, now: now, calendar: calendar)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [olderURL])
        XCTAssertEqual(Set(browser.archive.listed(now: now).map(\.url)), [olderURL])

        // 4. Clear "All history" — everything goes.
        browser.clearHistory(span: .all, now: now, calendar: calendar)
        XCTAssertTrue(browser.history.everything().isEmpty)
        XCTAssertTrue(browser.archive.listed(now: now).isEmpty)
    }

    func testCutoffsUseLocalMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 15, minute: 30)))

        XCTAssertEqual(History.Span.lastHour.cutoff(now: now, calendar: calendar), now.addingTimeInterval(-3600))
        XCTAssertEqual(History.Span.today.cutoff(now: now, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 0, minute: 0)))
        XCTAssertEqual(History.Span.todayAndYesterday.cutoff(now: now, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 0, minute: 0)))
        XCTAssertNil(History.Span.all.cutoff(now: now, calendar: calendar))
    }

    func testSpanTitlesMatchMenuOrder() {
        XCTAssertEqual(History.Span.allCases.map(\.title), [
            "The last hour", "Today", "Today and yesterday", "Last 24 hours",
            "Last 7 days", "Last 30 days", "All history", "Custom…",
        ])
    }

    func testDayWeekAndMonthCutoffsAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        // The clock advanced on March 8, between both calendar cutoffs and now.
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 15)))
        let weekAgo = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 15)))
        let monthAgo = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 7, hour: 15)))

        XCTAssertEqual(History.Span.lastDay.cutoff(now: now, calendar: calendar), now.addingTimeInterval(-86_400))
        XCTAssertEqual(History.Span.lastWeek.cutoff(now: now, calendar: calendar), weekAgo)
        XCTAssertEqual(History.Span.lastMonth.cutoff(now: now, calendar: calendar), monthAgo)
    }

    func testClearHistoryCommandAsksForARangeBeforeClearing() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let url = try XCTUnwrap(URL(string: "https://still-here.example/"))
        browser.history.record(url, title: "Still here")
        let command = try XCTUnwrap(Command.named("history.clear"))
        XCTAssertEqual(command.title, "Clear History…")
        command.run(browser)
        XCTAssertTrue(browser.recalling)
        XCTAssertEqual(browser.recallMode, .clearing)
        XCTAssertTrue(browser.history.everything().contains { $0.url == url })
    }

    func testCustomRangeClearsFromTheChosenStart() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()
        let now = Date(timeIntervalSince1970: 1_796_049_000)
        let start = now.addingTimeInterval(-3600)
        let older = try XCTUnwrap(URL(string: "https://older.example/"))
        let atStart = try XCTUnwrap(URL(string: "https://at-start.example/"))
        let recent = try XCTUnwrap(URL(string: "https://recent.example/"))
        browser.history.take(older, title: "Older", count: 1, last: start.addingTimeInterval(-1))
        browser.history.take(atStart, title: "At start", count: 1, last: start)
        browser.history.take(recent, title: "Recent", count: 1, last: now)

        browser.clearHistory(span: .custom, since: start, now: now)

        XCTAssertEqual(browser.history.everything().map(\.url), [older])
    }

    func testFutureOrMissingCustomStartClearsNothing() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()
        let now = Date(timeIntervalSince1970: 1_796_049_000)
        let future = now.addingTimeInterval(60)
        let recent = try XCTUnwrap(URL(string: "https://recent.example/"))
        let clockAhead = try XCTUnwrap(URL(string: "https://clock-ahead.example/"))
        browser.history.take(recent, title: "Recent", count: 1, last: now)
        browser.history.take(clockAhead, title: "Clock ahead", count: 1, last: future)

        browser.clearHistory(span: .custom, since: future, now: now)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [recent, clockAhead])

        browser.clearHistory(span: .custom, now: now)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [recent, clockAhead])
    }

    /// Clearing through the browser takes the current day's backup and latest.
    func testClearingTheLastHourTakesTodaysBackups() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let files = FileManager.default
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 15)))
        let day = "2026-11-30"
        let today = Backups.folder.appendingPathComponent(day, isDirectory: true)
        let old = Backups.folder.appendingPathComponent("2001-01-01", isDirectory: true)
        let latest = Backups.folder.appendingPathComponent("latest", isDirectory: true)
        for dir in [today, old, latest] { try files.createDirectory(at: dir, withIntermediateDirectories: true) }
        browser.clearHistory(span: .lastHour, now: now, calendar: calendar)
        XCTAssertFalse(files.fileExists(atPath: today.path))
        XCTAssertFalse(files.fileExists(atPath: latest.path))
        XCTAssertTrue(files.fileExists(atPath: old.path))
        browser.clearHistory()
        XCTAssertFalse(files.fileExists(atPath: old.path))
    }

    /// A partial clear forgets where the files fetched since the cutoff came
    /// from; older downloads keep their address. All history forgets every one.
    func testPartialClearForgetsOnlyRecentDownloadAddresses() throws {
        let loot = Shared.loot
        loot.forgetAll()
        defer { loot.forgetAll() }
        let now = Date()
        loot.add(Keep(name: "old.zip", from: "old.example", path: "/tmp/span-old.zip",
                      date: now.addingTimeInterval(-3 * 3600), address: "https://old.example/old.zip"))
        loot.add(Keep(name: "new.zip", from: "new.example", path: "/tmp/span-new.zip",
                      date: now.addingTimeInterval(-600), address: "https://new.example/new.zip"))
        loot.add(Keep(name: "other.zip", from: "other.example", path: "/tmp/span-other.zip",
                      date: now, address: "https://other.example/other.zip", profile: UUID()))
        loot.forgetAddresses(of: Profile.personalID, since: now.addingTimeInterval(-3600))
        let by = Dictionary(uniqueKeysWithValues: loot.kept.map { ($0.name, $0.address) })
        XCTAssertEqual(by["old.zip"] ?? nil, "https://old.example/old.zip")
        XCTAssertNil(by["new.zip"] ?? nil)
        XCTAssertEqual(by["other.zip"] ?? nil, "https://other.example/other.zip")
        loot.forgetAddresses()
        XCTAssertTrue(loot.kept.allSatisfy { $0.address == nil })
    }
}
