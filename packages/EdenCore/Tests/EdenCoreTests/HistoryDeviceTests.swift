import Foundation
import XCTest
@testable import EdenCore

@MainActor
final class HistoryDeviceTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "history-devices-\(getpid())", 1)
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

    private let mac = History.Origin(id: "desktop", kind: .mac)
    private let pad = History.Origin(id: "tablet", kind: .ipad)

    func testOriginsStayWithVisitsAcrossDiskAndSync() throws {
        let name = "history-devices-\(UUID()).json"
        let url = try XCTUnwrap(URL(string: "https://example.org/article"))
        let here = History(file: name)
        here.flush()
        let today = Calendar.current.startOfDay(for: Date())
        let yesterday = today.addingTimeInterval(-60)
        here.take(url, title: "An article", count: 5, last: yesterday)
        here.record(url, title: "Read", at: today, origin: pad)
        here.record(url, title: "Read", at: today, origin: mac)
        here.flush()
        Disk.drain()
        let reopened = History(file: name)
        reopened.flush()
        let there = History(file: "history-received-\(UUID()).json")
        there.flush()
        there.applySynced(reopened.syncItems())
        let rows = there.timeline()
        XCTAssertEqual(rows.map(\.id.origin), [mac, pad, nil])
        XCTAssertEqual(rows, here.timeline())
        XCTAssertEqual(Set(rows.map(\.id)).count, 3)
        let filter = HistoryFilter(query: "art", site: "example.org", device: pad.id, range: today...today)
        let remote = try XCTUnwrap(filter.matches(in: rows).first)
        XCTAssertEqual(remote.remote(from: mac.id), pad)
        XCTAssertNil(remote.remote(from: pad.id))
        XCTAssertNil(rows.last?.remote(from: mac.id))
        there.forget(visits: [remote.id])
        reopened.applySynced(there.syncItems())
        XCTAssertEqual(reopened.timeline().map(\.id.origin), [mac, nil])
        reopened.forget(since: today)
        XCTAssertEqual(reopened.timeline().map(\.id.date), [yesterday])
        for history in [here, reopened, there] { history.retire() }
    }

    func testTwoOfflineDevicesAndAnOlderClient() throws {
        func edit(_ origins: [History.Origin?]?, _ times: [Double], _ revision: Double) throws -> SyncEntry {
            let value = SyncedVisit(url: "https://example.org/", title: "Example", count: times.count,
                                    last: try XCTUnwrap(times.last), times: times.map(Date.init(timeIntervalSince1970:)),
                                    origins: origins)
            return SyncEntry(v: try XCTUnwrap(SyncMerge.text(value)), t: revision, d: "writer")
        }
        let base = try edit([pad], [10], 1)
        let local = try edit([pad, mac], [10, 20], 2)
        let remote = try edit([pad, pad], [10, 20], 3)
        let merged = SyncedVisit.reconcile(local: local, remote: remote, base: base)
        let together = try XCTUnwrap(SyncMerge.value(SyncedVisit.self, try XCTUnwrap(merged?.v)))
        XCTAssertEqual(together.origins, [pad, mac, pad])
        let legacy = try edit(nil, [10, 30], 4)
        let mixed = SyncedVisit.reconcile(local: local, remote: legacy, base: base)
        let visits = try XCTUnwrap(SyncMerge.value(SyncedVisit.self, try XCTUnwrap(mixed?.v)))
        XCTAssertEqual(visits.origins, [pad, mac, nil])

        let upgraded = try edit([nil, pad], [10, 30], 5)
        let conflict = SyncedVisit.reconcile(local: local, remote: upgraded, base: base)
        let resolved = try XCTUnwrap(SyncMerge.value(SyncedVisit.self, try XCTUnwrap(conflict?.v)))
        XCTAssertEqual(resolved.origins, [pad, mac, pad])

        let history = History(file: "upgrade-\(UUID()).json", read: { _ in nil })
        defer { history.retire() }
        history.flush()
        let key = History.syncKey(History.identity(for: try XCTUnwrap(URL(string: "https://example.org/"))))
        history.applySynced([key: try XCTUnwrap(base.v)])
        history.applySynced([key: try XCTUnwrap(upgraded.v)])
        XCTAssertEqual(history.timeline().map(\.id.origin), [pad, pad])
    }

    func testKeepingAnUnknownVisitDoesNotBringBackADeletedDeviceAtTheSameTime() throws {
        let history = History(file: "same-time-\(UUID()).json", read: { _ in nil })
        defer { history.retire() }
        history.flush()
        let url = try XCTUnwrap(URL(string: "https://example.org/article"))
        let date = Date()
        history.record(url, title: "Read", at: date)
        let unknownOnly = history.syncItems()
        history.record(url, title: "Read", at: date, origin: mac)
        XCTAssertEqual(history.timeline().count, 2)
        history.applySynced(unknownOnly)
        XCTAssertEqual(history.timeline().map(\.id.origin), [nil])
    }

    func testDeviceListIncludesAnEmptyDeviceAndExcludesThisDevice() {
        let devices = [DeviceTabs(device: mac.id, name: "Desk", kind: .mac, tabs: [], at: 0),
                       DeviceTabs(device: pad.id, name: "Tablet", kind: .ipad, tabs: [], at: 0)]
        let live = devices.reduce(into: [String: String]()) { $0.merge(SyncItems.tabs($1)) { _, new in new } }
        XCTAssertEqual(HistoryDevice.registered(in: live, except: mac.id).map(\.id), [pad.id])
        let second = DeviceTabs(device: "tablet2", name: "Tablet", kind: .ipad, tabs: [], at: 1)
        let updated = live.merging(SyncItems.tabs(second)) { _, new in new }
        let roster = HistoryDevice.registered(in: updated, except: mac.id)
        XCTAssertEqual(roster.map(\.name), ["Tablet 1", "Tablet 2"])
        XCTAssertEqual(roster.map(\.id), [pad.id, second.device])
    }
}
