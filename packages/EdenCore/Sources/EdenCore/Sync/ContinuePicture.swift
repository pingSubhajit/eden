import CloudKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The page list stays authoritative. A picture may arrive before or after
/// it, never for a different tab, address, account or space.
public struct ContinuePicture: Equatable, Sendable {
    public let device: String
    public let page: String

    public init?(device: String, page: DeviceTabs.Page) {
        guard !device.isEmpty, let tab = page.tabID, let space = page.space,
              Continuity.page(URL(string: page.url)) != nil else { return nil }
        self.device = device
        self.page = Replica.recordName("\(space)/\(tab)/\(page.url)")
    }

    private var closure = false

    public init?(offer: Elsewhere.Offer) {
        if let at = offer.closedAt {
            self.init(device: offer.device, closed: DeviceTabs.Closed(url: offer.page.url, title: "",
                                                                    space: offer.page.space, at: at))
        } else {
            self.init(device: offer.device, page: offer.page)
        }
    }

    init?(device: String, closed: DeviceTabs.Closed) {
        guard !device.isEmpty, let space = closed.space, closed.at.isFinite,
              Continuity.page(URL(string: closed.url)) != nil else { return nil }
        self.device = device
        page = Replica.recordName("\(space)/\(closed.at.bitPattern)/\(closed.url)")
        closure = true
    }

    // The front page changes in place. A closed page keeps its own picture
    // even when another copy of that address closes later.
    var recordID: CKRecord.ID {
        let name = closure ? "closed/\(device)/\(page)" : "continue/" + device
        return CKRecord.ID(recordName: Replica.recordName(name))
    }

    /// Compare the visible pixels before encoding. HEIC containers may differ
    /// even when two captures look identical.
    struct Thumbnail: Sendable {
        let image: CGImage
        let fingerprint: Data
        static let budget = 100_000

        init?(_ source: CGImage) {
            let width = min(800, source.width)
            guard width > 0 else { return nil }
            let height = max(1, source.height * width / source.width)
            let output = min(height, 640)
            guard let canvas = CGContext(data: nil, width: width, height: output, bitsPerComponent: 8,
                                         bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            canvas.interpolationQuality = .high
            canvas.setFillColor(gray: 1, alpha: 1)
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: output))
            canvas.draw(source, in: CGRect(x: 0, y: output - height, width: width, height: height))
            guard let pixels = canvas.data, let small = canvas.makeImage() else { return nil }
            var hash = SHA256()
            hash.update(data: Data("\(width)x\(output):".utf8))
            hash.update(bufferPointer: UnsafeRawBufferPointer(start: pixels, count: output * width * 4))
            fingerprint = Data(hash.finalize())
            image = small
        }

        /// Keep text at full resolution when possible. A very busy page can
        /// still exceed the budget, so only then reduce the dimensions.
        func encoded(preferred: UTType = .heic) -> Data? {
            var format = preferred
            for (width, quality) in [(800, 0.70), (800, 0.54), (800, 0.38), (600, 0.42), (400, 0.34)] {
                guard let preview = resized(to: width) else { return nil }
                if let data = encode(preview, as: format, quality: quality) {
                    if data.count <= Self.budget { return data }
                } else if format != .jpeg {
                    format = .jpeg
                    if let data = encode(preview, as: format, quality: quality), data.count <= Self.budget { return data }
                }
            }
            return nil
        }

        private func resized(to width: Int) -> CGImage? {
            guard image.width > width else { return image }
            let height = max(1, image.height * width / image.width)
            guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            canvas.interpolationQuality = .high
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return canvas.makeImage()
        }

        private func encode(_ image: CGImage, as type: UTType, quality: Double) -> Data? {
            let data = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(writer) else { return nil }
            return data as Data
        }
    }

    struct Upload: Equatable {
        let account: String
        let picture: ContinuePicture
        let fingerprint: Data
    }
}

@MainActor
final class ContinueAssets {
    private var task: Task<Void, Never>?
    private var uploaded: ContinuePicture.Upload?
    private var requested: ContinuePicture?
    private var refreshed = Date.distantPast
    private var cached: (ContinuePicture, Data, Date)?
    private var generation = 0

    func reset() {
        generation += 1
        task?.cancel()
        task = nil
        uploaded = nil
        requested = nil
        cached = nil
        refreshed = .distantPast
    }

    /// Wait for selection to settle. Serial writes keep a slow upload from
    /// replacing a newer page when a user swipes through several tabs.
    func schedule(_ picture: ContinuePicture?, device: String, account: String, force: Bool,
                  snapshot: @escaping @MainActor () async -> CGImage?) {
        guard force || requested != picture || Date().timeIntervalSince(refreshed) > 90 else { return }
        let ticket = generation
        let previous = task
        previous?.cancel()
        requested = picture
        refreshed = Date()
        task = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            if !force { try? await Task.sleep(for: .milliseconds(650)) }
            guard !Task.isCancelled else { return }
            do {
                let container = CKContainer(identifier: CloudKitTransport.container)
                let database = container.privateCloudDatabase
                if let picture {
                    guard let image = await snapshot(), !Task.isCancelled,
                          let thumbnail = await Task.detached(priority: .utility, operation: {
                              ContinuePicture.Thumbnail(image)
                          }).value, !Task.isCancelled else {
                        if !Task.isCancelled { self?.refreshed = .distantPast }
                        return
                    }
                    let upload = ContinuePicture.Upload(account: account, picture: picture, fingerprint: thumbnail.fingerprint)
                    guard upload != self?.uploaded else { return }
                    guard let bytes = await Task.detached(priority: .utility, operation: {
                        thumbnail.encoded()
                    }).value, !Task.isCancelled else {
                        if !Task.isCancelled { self?.refreshed = .distantPast }
                        return
                    }
                    guard !Task.isCancelled else { return }
                    self?.uploaded = nil
                    try await ClosedAssets.save(bytes, picture: picture, account: account)
                    if self?.generation == ticket {
                        self?.uploaded = upload
                    }
                } else {
                    guard try await container.userRecordID().recordName == account, !Task.isCancelled else { return }
                    let id = CKRecord.ID(recordName: Replica.recordName("continue/" + device))
                    self?.uploaded = nil
                    _ = try await database.deleteRecord(withID: id)
                }
            } catch {
                if !Task.isCancelled, (error as? CKError)?.code != .unknownItem {
                    self?.refreshed = .distantPast
                }
            }
        }
    }

    func read(_ picture: ContinuePicture, account: String) async -> Data? {
        let ticket = generation
        if let cached, cached.0 == picture, Date().timeIntervalSince(cached.2) < 30 { return cached.1 }
        let container = CKContainer(identifier: CloudKitTransport.container)
        guard let record = try? await container.privateCloudDatabase.record(for: picture.recordID),
              record["page"] as? String == picture.page,
              let file = (record["picture"] as? CKAsset)?.fileURL,
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 512_000,
              let data = try? Data(contentsOf: file),
              (try? await container.userRecordID().recordName) == account,
              ticket == generation, !Task.isCancelled else { return nil }
        cached = (picture, data, Date())
        return data
    }
}
