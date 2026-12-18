import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import EdenCore

struct ContinuePictureTests {
    @Test func picturesFollowTheExactTabAndSpace() throws {
        let space = UUID(), tab = UUID()
        func key(_ address: String, _ owner: UUID?, _ id: UUID?) -> ContinuePicture? {
            ContinuePicture(device: "mac", page: .init(url: address, title: "", space: owner, tabID: id))
        }
        let url = "https://example.org/"
        let original = try #require(key(url, space, tab))
        let next = try #require(key(url + "next", space, tab))
        #expect(original.recordID == next.recordID)
        #expect(original.page != next.page)
        #expect(key(url, UUID(), tab) != original)
        #expect(key(url, space, UUID()) != original)
        #expect(key(url, nil, tab) == nil)
        #expect(key(url, space, nil) == nil)
        #expect(key("about:blank", space, tab) == nil)
    }

    @Test func uploadUsesABoundedThumbnail() throws {
        let context = try #require(CGContext(data: nil, width: 1000, height: 2000, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        let bytes = try #require(ContinuePicture.Thumbnail(image)?.encoded())
        #expect(bytes.count <= 100_000)
        let source = try #require(CGImageSourceCreateWithData(bytes as CFData, nil))
        let thumbnail = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(thumbnail.width == 800)
        #expect(thumbnail.height == 640)
    }

    @Test func aRepeatRequiresTheSameVisiblePixelsPageAndAccount() throws {
        let context = try #require(CGContext(data: nil, width: 800, height: 900, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        func snapshot() throws -> Data {
            let image = try #require(context.makeImage())
            return try #require(ContinuePicture.Thumbnail(image)).fingerprint
        }
        let digest = try snapshot()
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        #expect(try snapshot() == digest)
        context.fill(CGRect(x: 0, y: 850, width: 20, height: 20))
        #expect(try snapshot() != digest)

        var page = DeviceTabs.Page(url: "https://example.org/", title: "", space: UUID(), tabID: UUID())
        let picture = try #require(ContinuePicture(device: "phone", page: page))
        let sent = ContinuePicture.Upload(account: "a", picture: picture, fingerprint: digest)
        #expect(sent == ContinuePicture.Upload(account: "a", picture: picture, fingerprint: digest))
        #expect(sent != ContinuePicture.Upload(account: "b", picture: picture, fingerprint: digest))
        page.tabID = UUID()
        let other = try #require(ContinuePicture(device: "phone", page: page))
        #expect(sent != ContinuePicture.Upload(account: "a", picture: other, fingerprint: digest))
    }

    @Test func busyPagesFitTheBudgetWithEitherEncoder() throws {
        let context = try #require(CGContext(data: nil, width: 800, height: 640, bitsPerComponent: 8,
                                             bytesPerRow: 3200, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt32.self)
        var state: UInt32 = 712
        for index in 0..<(800 * 640) {
            state = state &* 1664525 &+ 1013904223
            pixels[index] = state
        }
        let image = try #require(context.makeImage())
        let thumbnail = try #require(ContinuePicture.Thumbnail(image))
        for format in [UTType.heic, .jpeg] {
            let data = try #require(thumbnail.encoded(preferred: format))
            #expect(data.count <= 100_000)
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(decoded.width >= 400 && decoded.width <= 800)
            let type = CGImageSourceGetType(source) as String?
            #expect(type == format.identifier || type == UTType.jpeg.identifier)
        }
    }
}

extension ContinuePictureTests {
    @Test func closedKeySurvivesTheTripAndSeparatesCopies() throws {
        let now = Date().timeIntervalSince1970
        var close = DeviceTabs.Closed(url: "https://example.org/", title: "Example", space: UUID(), at: now)
        let device = DeviceTabs(device: "mac", name: "Mac", kind: .mac, tabs: [], at: now, closed: [close])
        let wire = try JSONEncoder().encode(device)
        let received = try JSONDecoder().decode(DeviceTabs.self, from: wire)
        let offer = try #require(Elsewhere.closed(on: [received], now: now, openHere: []).first)
        let key = try #require(ContinuePicture(offer: offer))
        #expect(key == ContinuePicture(device: "mac", closed: close))
        #expect(key.recordID != ContinuePicture(device: "phone", closed: close)?.recordID)
        #expect(ContinuePicture(device: "", closed: close) == nil)
        close.at += 1
        #expect(key.recordID != ContinuePicture(device: "mac", closed: close)?.recordID)
        close.at = now
        close.space = UUID()
        #expect(key.recordID != ContinuePicture(device: "mac", closed: close)?.recordID)
        close.space = nil
        #expect(ContinuePicture(device: "mac", closed: close) == nil)
    }

    @MainActor @Test func closedUploadsFollowTheListAndRetireAfterRestart() async throws {
        let account = UUID().uuidString
        let now = Date().timeIntervalSince1970
        let space = UUID()
        let pages = (0...12).map { index in
            DeviceTabs.Closed(url: "https://example.org/\(index)", title: "", space: space, at: now - Double(13 - index))
        }
        let context = try #require(CGContext(data: nil, width: 80, height: 90, bitsPerComponent: 8,
                                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        var saved = [String: Data]()
        func store() -> ClosedAssets {
            ClosedAssets(upload: { bytes, picture, owner in
                #expect(owner == account)
                saved[picture.recordID.recordName] = bytes
                #expect(saved.count <= 12)
            }, delete: { ids, owner in
                #expect(owner == account)
                for id in ids { saved[id] = nil }
            })
        }
        let assets = store()
        for page in pages.prefix(12) {
            assets.keep(page, device: "mac", account: account, store: nil, image: image)
        }
        assets.publish(Array(pages.prefix(12)), device: "mac", account: account)
        await assets.worker?.value
        #expect(saved.count == 12)
        assets.publish(pages, device: "mac", account: account)
        assets.keep(pages[12], device: "mac", account: account, store: nil, image: image)
        await assets.worker?.value
        let expected = Set(pages.suffix(12).compactMap { ContinuePicture(device: "mac", closed: $0)?.recordID.recordName })
        #expect(Set(saved.keys) == expected)
        #expect(saved.values.allSatisfy { !$0.isEmpty && $0.count <= 100_000 })
        assets.reset()
        let restored = store()
        restored.publish([], device: "mac", account: account)
        await restored.worker?.value
        #expect(saved.isEmpty)
        restored.reset()
    }
}

extension ContinuePictureTests {
    @MainActor @Test func aBackgroundCloseOnlyUsesItsOwnStoresPicture() async throws {
        let url = try #require(URL(string: "https://example.org/\(UUID().uuidString)"))
        let store = UUID()
        let account = UUID().uuidString
        let context = try #require(CGContext(data: nil, width: 80, height: 90, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        let jpg = try #require(ContinuePicture.Thumbnail(image)?.encoded(preferred: .jpeg))
        let pictures = PagePictures.shared
        defer { try? FileManager.default.removeItem(at: pictures.file(for: url, store: store)) }
        pictures.keep(jpg, for: url, store: store, ticket: pictures.ticket())
        let now = Date().timeIntervalSince1970
        let page = DeviceTabs.Closed(url: url.absoluteString, title: "", space: UUID(), at: now)
        let other = DeviceTabs.Closed(url: page.url, title: "", space: UUID(), at: now - 1)
        var sent = [ContinuePicture]()
        let assets = ClosedAssets(upload: { _, key, _ in sent.append(key) }, delete: { _, _ in })
        assets.keep(page, device: "mac", account: account, store: store, image: nil)
        assets.keep(other, device: "mac", account: account, store: UUID(), image: nil)
        assets.publish([other, page], device: "mac", account: account)
        await assets.worker?.value
        let expected = try #require(ContinuePicture(device: "mac", closed: page))
        #expect(sent == [expected])
        assets.publish([], device: "mac", account: account)
        await assets.worker?.value
        assets.reset()
    }
}
