import EdenCore
import XCTest
@testable import Eden

@MainActor
final class LayoutBackupTests: XCTestCase {
    /// The zone belongs to one Mac and one account. Reusing a slot
    /// changes the version, so an old selection must never erase its heir.
    @MainActor
    private final class Cloud: LayoutStorage {
        struct Record {
            let copy: LayoutCopy
            let data: Data
        }

        var user = "first"
        var offline = false
        var failPurge = false
        var failSave = false
        var records: [String: [Int: Record]] = [:]
        var uploads: [String] = []
        var purges: [String] = []
        var onCapture: (() -> Void)?
        var onSave: (() -> Void)?

        func account() async throws -> String {
            guard !offline else { throw URLError(.notConnectedToInternet) }
            return user
        }

        private func check(_ account: String) throws {
            guard !offline, account == user else { throw URLError(.userAuthenticationRequired) }
        }

        func list(account: String) async throws -> [LayoutCopy] {
            try check(account)
            return (records[account] ?? [:]).values.map(\.copy).sorted { $0.date > $1.date }
        }

        func save(_ data: Data, date: Date, account: String) async throws {
            try check(account)
            guard !failSave else { throw URLError(.networkConnectionLost) }
            uploads.append(account)
            onSave?()
            let copy = LayoutCopy(id: UUID().uuidString, device: "Mac", date: date, summary: "")
            records[account, default: [:]][LayoutCloud.slot(date)] = Record(copy: copy, data: data)
        }

        func read(_ copy: LayoutCopy, account: String) async throws -> Data {
            try check(account)
            guard let row = records[account]?[LayoutCloud.slot(copy.date)], row.copy == copy else {
                throw URLError(.resourceUnavailable)
            }
            return row.data
        }

        func delete(_ copy: LayoutCopy, account: String) async throws {
            _ = try await read(copy, account: account)
            records[account]?[LayoutCloud.slot(copy.date)] = nil
        }

        func purge(account: String) async throws {
            try check(account)
            guard !failPurge else { throw URLError(.networkConnectionLost) }
            purges.append(account)
            records[account] = nil
        }

        func model(_ store: UserDefaults) -> LayoutBackups {
            LayoutBackups(cloud: self, settings: store) {
                let page = Session.Entry(url: "https://example.org/saved", title: "Saved")
                let row = Session.Shape(tabs: [page], active: 0)
                let archive = try LayoutArchive.capture(files: [
                    "spaces.json": SpacesFile.encode([Space.first()]),
                    "session.json": JSONEncoder().encode(row)
                ])
                self.onCapture?()
                return try JSONEncoder().encode(archive)
            }
        }
    }

    private let day: TimeInterval = 86_400
    private let midnight = Date(timeIntervalSince1970: 1_735_689_600) // 1 January 2025 UTC

    private func settings() throws -> UserDefaults {
        let name = "LayoutBackupTests." + UUID().uuidString
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        store.set(true, forKey: Sync.onKey)
        return store
    }

    func testFourteenSlotsTurnOverAtUTCMidnight() {
        for start in [-28, -5, 0, 20_089] {
            let slots = (start..<(start + 14)).map { index in
                LayoutCloud.slot(Date(timeIntervalSince1970: Double(index) * day))
            }
            XCTAssertEqual(Set(slots), Set(0..<14))
        }
        XCTAssertNotEqual(LayoutCloud.slot(midnight.addingTimeInterval(-1)), LayoutCloud.slot(midnight))
        XCTAssertEqual(LayoutCloud.slot(midnight), LayoutCloud.slot(midnight.addingTimeInterval(day - 1)))
        XCTAssertEqual(LayoutCloud.slot(midnight), LayoutCloud.slot(midnight.addingTimeInterval(14 * day)))
    }

    func testOptInIsSeparateFromSyncAndDisablingLeavesCopiesAlone() async throws {
        let store = try settings()
        let cloud = Cloud()
        let model = cloud.model(store)
        XCTAssertFalse(model.enabled)
        await model.run(.automatic, now: midnight)
        await model.run(.save, now: midnight)
        XCTAssertTrue(cloud.uploads.isEmpty)

        await model.run(.enable, now: midnight)
        XCTAssertTrue(model.enabled)
        XCTAssertEqual(cloud.uploads, ["first"])
        await model.run(.refresh, now: midnight)
        let copy = try XCTUnwrap(model.copies.first)
        let data = try await cloud.read(copy, account: cloud.user)
        let archive = try JSONDecoder().decode(LayoutArchive.self, from: data)
        XCTAssertEqual(archive.summary, "1 profile, 1 space, 0 pins, 1 tab")

        await model.run(.disable, now: midnight)
        XCTAssertFalse(model.enabled)
        let again = cloud.model(store)
        await again.run(.automatic, now: midnight.addingTimeInterval(day))
        await again.run(.save, now: midnight.addingTimeInterval(day))
        XCTAssertFalse(again.enabled)
        XCTAssertEqual(cloud.uploads, ["first"])
        let retained = try await cloud.list(account: cloud.user)
        XCTAssertEqual(retained, [copy])
    }

    func testDailySaveSurvivesRestartAndUsesTheWholeUTCDay() async throws {
        let store = try settings()
        let cloud = Cloud()
        await cloud.model(store).run(.enable, now: midnight.addingTimeInterval(-2))
        let model = cloud.model(store)
        await model.run(.automatic, now: midnight.addingTimeInterval(-1))
        XCTAssertEqual(cloud.uploads.count, 1)
        await model.run(.automatic, now: midnight)
        await model.run(.automatic, now: midnight.addingTimeInterval(day - 1))
        XCTAssertEqual(cloud.uploads.count, 2)
        // The same date in another year, then the same slot two weeks later.
        let nextYear = midnight.addingTimeInterval(365 * day)
        await model.run(.automatic, now: nextYear)
        XCTAssertEqual(cloud.uploads.count, 3)
        await model.run(.automatic, now: nextYear.addingTimeInterval(14 * day))
        XCTAssertEqual(cloud.uploads.count, 4)
    }

    func testManualSaveReplacesTodaysCopyAndRemovalChecksItsVersion() async throws {
        let cloud = Cloud()
        let model = cloud.model(try settings())
        await model.run(.enable, now: midnight)
        await model.run(.refresh, now: midnight)
        let old = try XCTUnwrap(model.copies.first)
        await model.run(.save, now: midnight.addingTimeInterval(30))
        await model.run(.refresh, now: midnight.addingTimeInterval(31))
        XCTAssertEqual(model.copies.count, 1)
        let replacement = try XCTUnwrap(model.copies.first)
        XCTAssertNotEqual(old.id, replacement.id)
        await model.run(.remove(old), now: midnight.addingTimeInterval(32))
        let kept = try await cloud.list(account: cloud.user)
        XCTAssertEqual(kept, [replacement])
        await model.run(.refresh, now: midnight.addingTimeInterval(33))
        await model.run(.remove(replacement), now: midnight.addingTimeInterval(34))
        let left = try await cloud.list(account: cloud.user)
        XCTAssertTrue(left.isEmpty)
        XCTAssertFalse(model.busy)
    }

    func testFailedUploadDoesNotCountAsTodaysBackup() async throws {
        let cloud = Cloud()
        let model = cloud.model(try settings())
        await model.run(.enable, now: midnight.addingTimeInterval(-1))
        cloud.failSave = true
        await model.run(.save, now: midnight)
        XCTAssertNotNil(model.problem)
        XCTAssertFalse(model.busy)
        cloud.failSave = false
        await model.run(.automatic, now: midnight.addingTimeInterval(10))
        XCTAssertEqual(cloud.uploads.count, 2)
        XCTAssertEqual(cloud.records[cloud.user]?.count, 2)
    }

    func testAccountChangeChecksConsentEvenAfterTodaysUpload() async throws {
        let cloud = Cloud()
        let model = cloud.model(try settings())
        await model.run(.enable, now: midnight)
        model.accountChanged()
        XCTAssertFalse(model.enabled)
        XCTAssertTrue(model.copies.isEmpty)
        await model.run(.automatic, now: midnight)
        XCTAssertTrue(model.enabled, "the same account came back")
        cloud.user = "second"
        model.accountChanged()
        await model.run(.automatic, now: midnight)
        XCTAssertFalse(model.enabled)
        XCTAssertEqual(cloud.uploads, ["first"])
    }

    func testSwitchingAccountsRequiresFreshConsent() async throws {
        let store = try settings()
        let cloud = Cloud()
        let model = cloud.model(store)
        await model.run(.enable, now: midnight)
        let previous = try XCTUnwrap(model.copies.first)
        cloud.user = "second"
        let tomorrow = midnight.addingTimeInterval(day)
        await model.run(.automatic, now: tomorrow)
        XCTAssertTrue(model.copies.isEmpty)
        XCTAssertFalse(model.enabled)
        await model.run(.remove(previous), now: tomorrow)
        XCTAssertNotNil(cloud.records["first"])
        let again = cloud.model(store)
        await again.run(.save, now: tomorrow)
        XCTAssertEqual(cloud.uploads, ["first"])
        await again.run(.refresh, now: tomorrow)
        XCTAssertTrue(again.copies.isEmpty)
        await again.run(.enable, now: tomorrow)
        XCTAssertEqual(cloud.uploads, ["first", "second"])
    }

    func testOfflineClearRetriesForEachAccountEvenWhenDisabled() async throws {
        let store = try settings()
        let cloud = Cloud()
        let model = cloud.model(store)
        await model.run(.enable, now: midnight)
        cloud.user = "second"
        await model.run(.refresh, now: midnight)
        await model.run(.enable, now: midnight)
        await model.run(.disable, now: midnight)
        XCTAssertEqual(cloud.uploads, ["first", "second"])

        // Leave the previous instance offline, including any immediate
        // purge it scheduled. The next launch has only its saved settings.
        cloud.offline = true
        model.cleared()
        await model.run(.automatic, now: midnight)
        let online = Cloud()
        online.records = cloud.records
        online.failPurge = true
        await online.model(store).run(.automatic, now: midnight)
        XCTAssertNotNil(online.records["first"])
        online.failPurge = false
        let again = online.model(store)
        await again.run(.automatic, now: midnight)
        XCTAssertNil(online.records["first"])
        XCTAssertNotNil(online.records["second"])
        online.user = "second"
        await again.run(.automatic, now: midnight)
        XCTAssertTrue(online.records.isEmpty)
        XCTAssertEqual(online.purges, ["first", "second"])
        XCTAssertTrue(online.uploads.isEmpty)
    }

    func testClearCatchesAFirstUploadThatLandsAfterwards() async throws {
        let cloud = Cloud()
        let model = cloud.model(try settings())
        // The request has left the Mac. The server can still finish it
        // after the user clears their history, even on the first upload.
        cloud.onSave = { [weak model] in model?.cleared() }
        await model.run(.enable)
        cloud.onSave = nil
        XCTAssertTrue(model.copies.isEmpty)
        await model.run(.automatic)
        XCTAssertEqual(cloud.uploads, ["first"])
        XCTAssertEqual(cloud.purges, ["first"])
        XCTAssertTrue(cloud.records.isEmpty)
    }

    func testClearingDuringCaptureDiscardsItAndSkipsTheRestOfToday() async throws {
        let store = try settings()
        let cloud = Cloud()
        let model = cloud.model(store)
        let now = Date()
        await model.run(.enable, now: now.addingTimeInterval(-day))
        cloud.onCapture = { [weak model] in model?.cleared() }
        await model.run(.save, now: now)
        cloud.onCapture = nil
        // A clear can schedule its own purge or leave it to the next pass.
        await Task.yield()
        await model.run(.automatic, now: now)
        XCTAssertTrue(cloud.records.isEmpty)
        XCTAssertEqual(cloud.uploads.count, 1, "the pre-clear capture never left this Mac")
        let again = cloud.model(store)
        await again.run(.automatic, now: now)
        XCTAssertEqual(cloud.uploads.count, 1)
        await again.run(.automatic, now: now.addingTimeInterval(day))
        XCTAssertEqual(cloud.uploads.count, 2)
    }
}
