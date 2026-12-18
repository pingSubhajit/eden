import CloudKit
import Foundation
import ImageIO

/// Only the closing device writes these assets. Keep a receipt before
/// sending each one so a quit during upload can't orphan it in iCloud.
@MainActor
final class ClosedAssets {
    private struct Capture {
        let page: DeviceTabs.Closed
        let store: UUID?
        let image: CGImage?
        let ticket: PagePictures.Ticket

        func encoded() async -> Data? {
            var source = image
            if source == nil, let url = URL(string: page.url),
               let data = await PagePictures.shared.kept(for: url, store: store),
               let decoder = CGImageSourceCreateWithData(data as CFData, nil) {
                source = CGImageSourceCreateImageAtIndex(decoder, 0, nil)
            }
            guard let source else { return nil }
            return await Task.detached(priority: .utility) {
                ContinuePicture.Thumbnail(source)?.encoded()
            }.value
        }
    }

    private var pending: [String: Capture] = [:]
    private var wanted: [String: Double] = [:]
    private var receipts = Set<String>()
    private var ledger: String?
    private(set) var worker: Task<Void, Never>?
    private let upload: (Data, ContinuePicture, String) async throws -> Void
    private let delete: (Set<String>, String) async throws -> Void

    init(upload: @escaping (Data, ContinuePicture, String) async throws -> Void = ClosedAssets.save,
         delete: @escaping (Set<String>, String) async throws -> Void = ClosedAssets.remove) {
        self.upload = upload
        self.delete = delete
    }

    private var wake: Task<Void, Never>?

    func reset() {
        wake?.cancel()
        worker?.cancel()
        wake = nil
        worker = nil
        ledger = nil
        pending.removeAll()
        wanted.removeAll()
        receipts.removeAll()
    }

    private func prepare(device: String, account: String) {
        let key = "closedPictures." + Replica.recordName(account + "/" + device)
        guard ledger != key else { return }
        reset()
        ledger = key
        receipts = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    func keep(_ page: DeviceTabs.Closed, device: String, account: String, store: UUID?, image: CGImage?) {
        guard let picture = ContinuePicture(device: device, closed: page) else { return }
        prepare(device: device, account: account)
        let id = picture.recordID.recordName
        pending[id] = Capture(page: page, store: store, image: image, ticket: PagePictures.shared.ticket())
        if pending.count > 12, let oldest = pending.min(by: { $0.value.page.at < $1.value.page.at }) {
            pending[oldest.key] = nil
        }
        // A snapshot may have published the close before WebKit replied.
        if wanted[id] != nil { drain(device: device, account: account) }
    }

    func publish(_ pages: [DeviceTabs.Closed], device: String, account: String) {
        prepare(device: device, account: account)
        let now = Date().timeIntervalSince1970
        let previous = wanted
        wanted.removeAll(keepingCapacity: true)
        for page in DeviceTabs.recent(pages, now: now) {
            guard let picture = ContinuePicture(device: device, closed: page) else { continue }
            wanted[picture.recordID.recordName] = page.at + DeviceTabs.closedLife
        }
        pending = pending.filter { wanted[$0.key] != nil }
        if previous == wanted, wake != nil { return }
        drain(device: device, account: account)
    }

    // One writer bounds the number of encoders and always retires older
    // assets before spending space on a new one.
    private func drain(device: String, account: String) {
        guard worker == nil, let ledger else { return }
        guard !receipts.isEmpty || !pending.isEmpty else { return }
        wake?.cancel()
        worker = Task { [self] in
            var retry = false
            do {
                while !Task.isCancelled {
                    let now = Date().timeIntervalSince1970
                    wanted = wanted.filter { $0.value > now }
                    let obsolete = receipts.subtracting(wanted.keys)
                    if !obsolete.isEmpty {
                        try await delete(obsolete, account)
                        guard !Task.isCancelled else { return }
                        receipts.subtract(obsolete)
                        UserDefaults.standard.set(Array(receipts), forKey: ledger)
                        continue
                    }
                    guard let id = wanted.keys.filter({ pending[$0] != nil }).max(by: {
                        (wanted[$0] ?? 0) < (wanted[$1] ?? 0)
                    }), let capture = pending[id],
                          let picture = ContinuePicture(device: device, closed: capture.page) else { break }
                    let bytes = await capture.encoded()
                    guard !Task.isCancelled else { return }
                    guard let bytes, capture.ticket == PagePictures.shared.ticket(),
                          (wanted[id] ?? 0) > Date().timeIntervalSince1970 else {
                        pending[id] = nil
                        continue
                    }
                    receipts.insert(id)
                    UserDefaults.standard.set(Array(receipts), forKey: ledger)
                    try await upload(bytes, picture, account)
                    guard !Task.isCancelled else { return }
                    pending[id] = nil
                }
            } catch {
                retry = true
            }
            guard !Task.isCancelled else { return }
            worker = nil
            let deadline = wanted.values.min().map { $0 - Date().timeIntervalSince1970 }
            guard retry || deadline != nil else { return }
            let delay = retry ? 60 : max(0, deadline ?? 0)
            wake = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.drain(device: device, account: account)
            }
        }
    }

    nonisolated private static func remove(_ names: Set<String>, account: String) async throws {
        let container = CKContainer(identifier: CloudKitTransport.container)
        guard try await container.userRecordID().recordName == account, !Task.isCancelled else { throw CancellationError() }
        let ids = names.map { CKRecord.ID(recordName: $0) }
        let result = try await container.privateCloudDatabase.modifyRecords(saving: [], deleting: ids, atomically: false)
        for value in result.deleteResults.values {
            do { try value.get() } catch let error as CKError where error.code == .unknownItem { continue }
        }
    }

    nonisolated static func save(_ bytes: Data, picture: ContinuePicture, account: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try bytes.write(to: file, options: .atomic)
        let record = CKRecord(recordType: "ContinuePicture", recordID: picture.recordID)
        record["page"] = picture.page
        record["picture"] = CKAsset(fileURL: file)
        let container = CKContainer(identifier: CloudKitTransport.container)
        guard try await container.userRecordID().recordName == account, !Task.isCancelled else { throw CancellationError() }
        let result = try await container.privateCloudDatabase.modifyRecords(saving: [record], deleting: [],
                                                                            savePolicy: .allKeys, atomically: false)
        _ = try result.saveResults[picture.recordID]?.get()
    }
}
