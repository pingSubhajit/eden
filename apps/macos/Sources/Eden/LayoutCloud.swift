import CloudKit
import EdenCore
import Foundation

struct LayoutCopy: Identifiable, Equatable {
    let id: String
    let device: String
    let date: Date
    let summary: String
}

@MainActor
protocol LayoutStorage {
    func account() async throws -> String
    func list(account: String) async throws -> [LayoutCopy]
    func save(_ data: Data, date: Date, account: String) async throws
    func read(_ copy: LayoutCopy, account: String) async throws -> Data
    func delete(_ copy: LayoutCopy, account: String) async throws
    func purge(account: String) async throws
}

/// Each Mac owns one zone outside the sync engine's Eden zone. Reusing
/// fourteen record IDs bounds storage even if a later upload is interrupted.
@MainActor
struct LayoutCloud: LayoutStorage {
    private let device: String
    nonisolated private static let days = 14
    private static let metadata = ["key", "d", "t"]

    init(device: String) {
        self.device = device
    }

    nonisolated static func slot(_ date: Date) -> Int {
        let day = floor(date.timeIntervalSince1970 / 86_400)
        guard day.isFinite else { return 0 }
        return (Int(day.truncatingRemainder(dividingBy: Double(days))) + days) % days
    }

    private enum Failure: LocalizedError {
        case unavailable, accountChanged, changed, invalid

        var errorDescription: String? {
            switch self {
            case .unavailable: "Eden couldn’t reach your iCloud layouts. Try again later."
            case .accountChanged: "The iCloud account changed. Check your layout settings."
            case .changed: "This copy changed or was removed. Refresh the list and try again."
            case .invalid: "Eden couldn’t read this layout."
            }
        }
    }

    // A CloudKit error can contain a complete record, including its links.
    // Keep both that error and the container behind the entitlement check.
    private func inCloud<T>(_ work: (CKContainer) async throws -> T) async throws -> T {
        guard Sync.possible else { throw Failure.unavailable }
        do {
            try Task.checkCancellation()
            return try await work(CKContainer(identifier: CloudKitTransport.container))
        } catch let error as Failure {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as CKError where error.code == .serverRecordChanged || Self.missing(error) {
            throw Failure.changed
        } catch {
            throw Failure.unavailable
        }
    }

    private static func missing(_ error: CKError) -> Bool {
        error.code == .unknownItem || error.code == .zoneNotFound || error.code == .userDeletedZone
    }

    func account() async throws -> String {
        try await inCloud { cloud in
            guard try await cloud.accountStatus() == .available else { throw Failure.unavailable }
            return try await cloud.userRecordID().recordName
        }
    }

    private func check(_ cloud: CKContainer, _ account: String) async throws {
        guard !account.isEmpty, try await cloud.userRecordID().recordName == account else {
            throw Failure.accountChanged
        }
        try Task.checkCancellation()
    }

    private func prefix(_ account: String) -> String {
        "EdenLayouts-" + Replica.recordName(account) + "-"
    }

    private func zone(_ account: String) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: prefix(account) + Replica.recordName(device), ownerName: CKCurrentUserDefaultName)
    }

    private func belongs(_ name: String, to prefix: String) -> Bool {
        let suffix = name.dropFirst(prefix.count)
        return name.hasPrefix(prefix) && suffix.count == 64 && suffix.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private func id(_ slot: Int, in zone: CKRecordZone.ID) -> CKRecord.ID {
        CKRecord.ID(recordName: "day-\(slot)", zoneID: zone)
    }

    private func copy(of record: CKRecord) -> LayoutCopy? {
        guard record.recordType == "Item", record["key"] as? String == "layout",
              let stamp = record["t"] as? Double, stamp.isFinite,
              let name = record["d"] as? String, let version = record.recordChangeTag else { return nil }
        let date = Date(timeIntervalSince1970: stamp)
        let zone = record.recordID.zoneID
        guard record.recordID == id(Self.slot(date), in: zone) else { return nil }
        return LayoutCopy(id: zone.zoneName + "/" + version, device: name, date: date, summary: "")
    }

    func list(account: String) async throws -> [LayoutCopy] {
        try await inCloud { cloud in
            let db = cloud.privateCloudDatabase
            let prefix = prefix(account)
            try await check(cloud, account)
            let zones = try await db.allRecordZones()
            var copies: [LayoutCopy] = []
            for zone in zones where belongs(zone.zoneID.zoneName, to: prefix) {
                let ids = (0..<Self.days).map { id($0, in: zone.zoneID) }
                try await check(cloud, account)
                do {
                    // Fixed slots need no query index. The full layout is
                    // downloaded only when someone picks a copy.
                    let records = try await db.records(for: ids, desiredKeys: Self.metadata)
                    for result in records.values {
                        do {
                            if let copy = copy(of: try result.get()) { copies.append(copy) }
                        } catch let error as CKError where Self.missing(error) { continue }
                    }
                } catch let error as CKError where Self.missing(error) { continue }
            }
            try await check(cloud, account)
            return copies.sorted { $0.date > $1.date }
        }
    }

    func save(_ data: Data, date: Date, account: String) async throws {
        guard data.count <= 850_000, let text = String(data: data, encoding: .utf8),
              date.timeIntervalSince1970.isFinite else { throw Failure.invalid }
        try await inCloud { cloud in
            let db = cloud.privateCloudDatabase
            let zone = zone(account)
            let slot = id(Self.slot(date), in: zone)
            try await check(cloud, account)
            _ = try await db.save(CKRecordZone(zoneID: zone))
            try await check(cloud, account)
            let found = try await db.records(for: [slot], desiredKeys: Self.metadata)
            guard let result = found[slot] else { throw Failure.unavailable }
            let record: CKRecord
            switch result {
            case .success(let existing):
                guard existing.recordType == "Item" else { throw Failure.invalid }
                if existing["key"] as? String != "empty" {
                    guard let previous = copy(of: existing), previous.date <= date else { throw Failure.changed }
                }
                record = existing
            case .failure(let error):
                guard (error as? CKError)?.code == .unknownItem else { throw error }
                record = CKRecord(recordType: "Item", recordID: slot)
            }
            record["key"] = "layout" as NSString
            record["v"] = text as NSString
            record["d"] = Sync.macName as NSString
            record["t"] = date.timeIntervalSince1970 as NSNumber
            try await write(record, cloud: cloud, account: account)
        }
    }

    private func write(_ record: CKRecord, cloud: CKContainer, account: String) async throws {
        try await check(cloud, account)
        let result = try await cloud.privateCloudDatabase.modifyRecords(saving: [record], deleting: [],
                                                                         savePolicy: .ifServerRecordUnchanged)
        guard let saved = result.saveResults[record.recordID] else { throw Failure.unavailable }
        _ = try saved.get()
        try await check(cloud, account)
    }

    private func selected(_ copy: LayoutCopy, cloud: CKContainer, account: String) async throws -> CKRecord {
        let name = String(copy.id.prefix { $0 != "/" })
        guard belongs(name, to: prefix(account)) else { throw Failure.invalid }
        let zone = CKRecordZone.ID(zoneName: name, ownerName: CKCurrentUserDefaultName)
        let slot = id(Self.slot(copy.date), in: zone)
        try await check(cloud, account)
        let record = try await cloud.privateCloudDatabase.record(for: slot)
        try await check(cloud, account)
        guard self.copy(of: record) == copy else { throw Failure.changed }
        return record
    }

    func read(_ copy: LayoutCopy, account: String) async throws -> Data {
        try await inCloud { cloud in
            let record = try await selected(copy, cloud: cloud, account: account)
            guard let text = record["v"] as? String, text.utf8.count <= 850_000 else { throw Failure.invalid }
            return Data(text.utf8)
        }
    }

    func delete(_ copy: LayoutCopy, account: String) async throws {
        try await inCloud { cloud in
            let record = try await selected(copy, cloud: cloud, account: account)
            // A delete by ID ignores the change tag and could erase a newer
            // copy in this slot. Clear the contents with a conditional save.
            record["key"] = "empty" as NSString
            record["v"] = nil as NSString?
            record["d"] = nil as NSString?
            record["t"] = nil as NSNumber?
            try await write(record, cloud: cloud, account: account)
        }
    }

    func purge(account: String) async throws {
        try await inCloud { cloud in
            let id = zone(account)
            try await check(cloud, account)
            do {
                _ = try await cloud.privateCloudDatabase.deleteRecordZone(withID: id)
            } catch let error as CKError where Self.missing(error) {}
            try await check(cloud, account)
        }
    }
}
