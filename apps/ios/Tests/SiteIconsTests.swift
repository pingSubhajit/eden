import EdenCore
import Network
import Testing
import UIKit
import WebKit
@testable import Eden

// SwiftUI has a Tab of its own.
private typealias Tab = Eden.Tab

/// A site's icon from the page that declares it, fetched and drawn as it is
/// in the app.
@MainActor
final class SiteIconsTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// A set with nothing in it, that no other test clears.
    private func empty() -> SiteIcons { SiteIcons(folder: folder.appendingPathComponent(UUID().uuidString)) }

    private let red = square("f00"), blue = square("00f")

    private static func square(_ colour: String) -> String {
        "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 8 8'><rect width='8' height='8' fill='%23\(colour)'/></svg>"
    }

    /// The colour in the middle of `image`, each part 0 to 255.
    private func middle(of image: UIImage) throws -> [UInt8] {
        let drawn = try #require(image.cgImage), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let side = CGSize(width: drawn.width, height: drawn.height)
        context.draw(drawn, in: CGRect(origin: CGPoint(x: -side.width / 2, y: -side.height / 2), size: side))
        return pixel
    }

    /// A site that takes every connection and never answers, so the guess
    /// at its icon, and any picture on its page, is on its way for good.
    private final class Silent {
        private let listener: NWListener
        private(set) var held: [NWConnection] = []
        private var stopped = false

        init() throws {
            listener = try NWListener(using: .tcp)
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .main)
                // One accepted before the site stopped can be handed over
                // after it. Left open, its page would load for good.
                MainActor.assumeIsolated {
                    guard let self, !self.stopped else { return connection.cancel() }
                    self.held.append(connection)
                }
            }
            listener.start(queue: .main)
        }

        func address() async throws -> URL {
            for _ in 0..<200 where (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
            let port = try #require(listener.port?.rawValue)
            return try #require(URL(string: "https://127.0.0.1:\(port)/"))
        }

        func stop() {
            stopped = true
            listener.cancel()
            held.forEach { $0.cancel() }
        }
    }

    private func icon(for tab: Tab, in icons: SiteIcons) async throws -> UIImage {
        try await arrival(of: "the icon") { icons.icon(for: tab) != nil }
        return try #require(icons.icon(for: tab))
    }

    /// `tab` with `page` in it, all of it in.
    private func open(_ page: String, at site: URL, in tab: Tab) async throws {
        tab.webView.loadHTMLString("<title>In</title>" + page, baseURL: site)
        try await load(of: tab)
    }

    private func link(_ svg: String) -> String { "<link rel=icon href=\"data:image/svg+xml,\(svg)\">" }

    /// Waits for `tab`'s markup, or for all of its page.
    private func load(of tab: Tab, finished: Bool = true) async throws {
        try await arrival(of: "the page") { tab.title == "In" && !(finished && tab.isLoading) }
        try #require(tab.isLoading == !finished)
    }

    /// The page used not to be asked then, and its tab kept a letter.
    @Test func aPageIsAskedWhileItsIconIsStillGuessedAt() async throws {
        let silent = try Silent()
        defer { silent.stop() }
        let site = try await silent.address(), icons = empty()
        let tab = Tab(owner: .space(Space.firstID))
        tab.restore(url: site, title: "")
        #expect(icons.icon(for: tab) == nil)
        for _ in 0..<300 where silent.held.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!silent.held.isEmpty, "its icon is being guessed at")

        try await open(link(red), at: site, in: tab)
        icons.learn(from: tab, at: site)
        let icon = try await self.icon(for: tab, in: icons)
        #expect(try middle(of: icon) == [255, 0, 0, 255])
    }

    @Test func aPageThatNeverFinishesIsAskedOnceItsMarkupIsIn() async throws {
        let silent = try Silent()
        defer { silent.stop() }
        let site = try await silent.address(), icons = empty()
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let browser = Browser(history: History(file: "history-\(suite).json", read: { _ in nil }),
                              bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                              settings: Settings(store: defaults), curtain: Curtain(file: folder.appendingPathComponent("hidden.json")),
                              library: SpaceLibrary(file: nil, store: defaults), pins: PinStore(file: nil, store: defaults),
                              stores: WebsiteStores(settings: defaults),
                              pictures: CardPictures(fronts: .own(in: folder)), icons: icons, sessionFile: nil)
        let tab = browser.newTab()
        tab.webView.loadHTMLString(link(red) + "<img src=/never.png>", baseURL: site)
        let icon = try await self.icon(for: tab, in: icons)
        #expect(try middle(of: icon) == [255, 0, 0, 255])
        #expect(tab.isLoading)
    }

    /// The first icon it names never comes, and its script names another as
    /// it finishes: that one waits its turn.
    @Test func anIconNamedLateIsFetchedOnceTheFirstHasFailed() async throws {
        let silent = try Silent(), pictures = try Silent()
        defer {
            silent.stop()
            pictures.stop()
        }
        let site = try await silent.address(), icons = empty()
        let tab = Tab(owner: .space(Space.firstID))
        tab.webView.loadHTMLString("<title>In</title><link rel=icon href=/never.png><img src=\(try await pictures.address())>", baseURL: site)
        try await load(of: tab, finished: false)
        icons.learn(from: tab, at: site)
        for _ in 0..<300 where silent.held.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!silent.held.isEmpty, "the first is on its way")

        _ = await tab.ask("document.querySelector('link').href = \"data:image/svg+xml,\(red)\"; true")
        pictures.stop()
        try await load(of: tab)
        icons.learn(from: tab, at: site)
        silent.stop()
        let icon = try await self.icon(for: tab, in: icons)
        #expect(try middle(of: icon) == [255, 0, 0, 255])
    }

    /// The first icon it names is worn at once, and only until then.
    @Test func anIconNamedLateTakesTheFirstOnesPlace() async throws {
        let pictures = try Silent()
        defer { pictures.stop() }
        let site = try #require(URL(string: "https://\(UUID().uuidString.lowercased()).invalid/")), icons = empty()
        let tab = Tab(owner: .space(Space.firstID))
        tab.webView.loadHTMLString("<title>In</title>\(link(red))<img src=\(try await pictures.address())>", baseURL: site)
        try await load(of: tab, finished: false)
        icons.learn(from: tab, at: site)
        let first = try await icon(for: tab, in: icons)
        #expect(try middle(of: first) == [255, 0, 0, 255])

        _ = await tab.ask("document.querySelector('link').href = \"data:image/svg+xml,\(blue)\"; true")
        pictures.stop()
        try await load(of: tab)
        icons.learn(from: tab, at: site)
        try await arrival(of: "the later icon") { icons.icon(for: tab) !== first }
        let last = try await icon(for: tab, in: icons)
        #expect(try middle(of: last) == [0, 0, 255, 255])
    }

    /// Its tab has gone on to another site by the time the page is asked:
    /// the icon is that one's alone.
    @Test func anotherSitesIconIsNotKeptForThePageLeft() async throws {
        let left = try Silent()
        defer { left.stop() }
        let site = try #require(URL(string: "https://\(UUID().uuidString.lowercased()).invalid/")), icons = empty()
        let tab = Tab(owner: .space(Space.firstID)), behind = Tab(owner: .space(Space.firstID))
        behind.restore(url: try await left.address(), title: "")
        try await open(link(red), at: site, in: tab)
        icons.learn(from: tab, at: try await left.address())
        icons.learn(from: tab, at: site)
        _ = try await icon(for: tab, in: icons)
        #expect(icons.icon(for: behind) == nil)
    }

    /// Clear History takes the icons on their way too. Another set, asked
    /// after it for the same icon, tells when it would have come.
    @Test func anIconOnItsWayDoesNotOutliveClearHistory() async throws {
        let site = try #require(URL(string: "https://\(UUID().uuidString.lowercased()).invalid/"))
        let tab = Tab(owner: .space(Space.firstID))
        try await open(link(red), at: site, in: tab)

        let cleared = empty(), kept = empty()
        cleared.learn(from: tab, at: site)
        cleared.forgetAll()
        kept.learn(from: tab, at: site)
        _ = try await icon(for: tab, in: kept)
        #expect(cleared.icon(for: tab) == nil)
    }

    /// Asked for, and history cleared before the asking has so much as
    /// begun: its site hears nothing. Another set, asked after it for
    /// another site's, tells when it would have.
    @Test func anIconAskedForJustBeforeClearHistoryIsNeverFetched() async throws {
        let forgotten = try Silent(), asked = try Silent()
        defer {
            forgotten.stop()
            asked.stop()
        }
        let one = Tab(owner: .space(Space.firstID)), other = Tab(owner: .space(Space.firstID))
        one.restore(url: try await forgotten.address(), title: "")
        other.restore(url: try await asked.address(), title: "")
        let cleared = empty(), kept = empty()
        _ = cleared.icon(for: one)
        cleared.forgetAll()
        _ = kept.icon(for: other)
        for _ in 0..<300 where asked.held.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!asked.held.isEmpty)
        try await Task.sleep(for: .milliseconds(200))
        #expect(forgotten.held.isEmpty)
    }

    /// Drawn in a view in no window, which the system may leave asleep.
    @Test(arguments: [false, true]) func anSVGIsDrawnInTheLookAskedFor(dark: Bool) async throws {
        let icon = Data("""
        <svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 8 8'>
        <style>rect { fill: #f00 } @media (prefers-color-scheme: dark) { rect { fill: #00f } }</style>
        <rect width='8' height='8'/></svg>
        """.utf8)
        let png = try #require(await SVGIcons.drawer(dark: dark).png(from: icon))
        let image = try #require(UIImage(data: png))
        #expect(try middle(of: image) == (dark ? [0, 0, 255, 255] : [255, 0, 0, 255]))
    }
}
