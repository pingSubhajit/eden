import CryptoKit
import EdenCore
import ImageIO
import Observation
import SwiftUI
import UIKit
import WebKit

// Site icons on iPhone and iPad, for the pins, as the Mac's wear theirs.
//
// WebKit doesn't hand these over, so a page is asked what it declares
// (EdenCore's IconPick), and the best of those is fetched once, drawn if it
// is an SVG (SVGIcons), and kept as a small PNG by its site. A pin whose site has never been seen tries where sites keep their icons by
// custom, so it has one before its page is first opened. Never for a private
// tab, and Clear History takes them all.

@MainActor
@Observable
final class SiteIcons {
    static let shared = SiteIcons()

    /// The app has the one set (`shared`). A test's browser has its own, so
    /// one that clears history can't take an icon another waits for.
    init(folder: URL = Store.folder.appendingPathComponent("icons", isDirectory: true)) {
        self.folder = folder
    }

    /// Where they are kept.
    private let folder: URL
    /// What has been found, by site (IconPick.site), watched: a pin puts on
    /// its icon the moment it arrives.
    private var found: [String: UIImage] = [:]
    /// Sites whose kept icon has been looked for since launch.
    @ObservationIgnored private var checkedDisk: Set<String> = []
    @ObservationIgnored private var looked: Set<String> = []
    /// Sites a finished page has declared an icon for since launch: not
    /// asked again.
    @ObservationIgnored private var learned: Set<String> = []
    /// Where a site's icon came from, when a page has declared it since
    /// launch, so the page's last word on it doesn't fetch the same again.
    @ObservationIgnored private var sources: [String: URL] = [:]
    /// Each site's last fetch of a declared icon. The next page to declare
    /// one waits for it, and has its own fetched if that came to nothing.
    @ObservationIgnored private var fetches: [String: Task<Void, Never>] = [:]
    /// How many times Clear History has emptied this.
    @ObservationIgnored private var clears = 0
    /// Icons are written and cleared away in turn, off the main thread.
    private static let disk = DispatchQueue(label: "Eden.siteIcons", qos: .utility)
    @ObservationIgnored private let accents = NSCache<UIImage, UIColor>()
    /// Kept for an icon found to have no colour, so it isn't measured again.
    @ObservationIgnored private let colourless = UIColor.clear
    /// Each icon's ink (IconPick.ink), measured once; `NSNull` for none.
    @ObservationIgnored private let inks = NSCache<UIImage, AnyObject>()

    /// Drawn no larger than this, in pixels: a pin's icon at 28 points, 3x.
    private nonisolated static let largest = 96
    /// The most an icon's file may hold. Some sites declare a photograph the
    /// size of a poster as their icon (subhajit.lol's is a 3 MB JPEG, 4096
    /// pixels square), which Safari shows; it is drawn here small, straight
    /// from the file, never opened at full size, so it costs no more than a
    /// small one to draw. The Mac's Favicons.largest, the same.
    private nonisolated static let heaviest = 8_000_000
    /// An icon kept longer than this is asked for again when its site is.
    private static let keeps: TimeInterval = 7 * 24 * 3600

    private func file(_ site: String) -> URL {
        let name = SHA256.hash(data: Data(site.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".png")
    }

    /// Only the tab knows whether its address is private. Looking up a
    /// missing icon can send a request and leave a file behind.
    func icon(for tab: Tab) -> UIImage? {
        guard !tab.isPrivate else { return nil }
        return icon(for: tab.url)
    }

    /// A pin wears its home's icon, wherever its tab has gone since.
    func icon(for pin: ShownPin) -> UIImage? {
        guard !pin.tab.isPrivate else { return nil }
        return icon(for: pin.def.homeURL ?? pin.tab.url)
    }

    /// Building a deck must not start a fetch for every tab on every device.
    func knownIcon(for page: DeviceTabs.Page) -> UIImage? {
        guard let url = page.address else { return nil }
        return knownIcon(for: url)
    }

    func knownIcon(for url: URL) -> UIImage? {
        guard let site = IconPick.site(url) else { return nil }
        if let image = found[site] { return image }
        if checkedDisk.insert(site).inserted {
            let time = clears
            Task { await readIcon(site, since: time) }
        }
        return nil
    }

    /// `time`: `clears` as it was asked for. After another Clear History
    /// nothing is read, fetched or kept for it.
    private func readIcon(_ site: String, since time: Int) async {
        guard time == clears else { return }
        let file = file(site)
        let data = await Task.detached(priority: .utility) { try? Data(contentsOf: file) }.value
        if let data, time == clears, found[site] == nil {
            found[site] = UIImage(data: data)
        }
    }

    /// The icon of `url`'s site, if one has been found; looked for, kept or
    /// fetched, otherwise, to arrive in a moment.
    private func icon(for url: URL?) -> UIImage? {
        guard let url, let site = IconPick.site(url) else { return nil }
        if let image = found[site] { return image }
        if !looked.contains(site) {
            looked.insert(site)
            let time = clears
            Task { await recall(site, at: url, since: time) }
        }
        return nil
    }

    /// The colour an icon wears (IconPick.accent), nil for one with too
    /// little colour in it.
    func accent(of image: UIImage) -> Color? {
        if let known = accents.object(forKey: image) { return known == colourless ? nil : Color(uiColor: known) }
        let measured = image.cgImage.flatMap(IconPick.accent(of:)).map {
            UIColor(red: $0.red, green: $0.green, blue: $0.blue, alpha: 1)
        }
        accents.setObject(measured ?? colourless, forKey: image)
        return measured.map(Color.init(uiColor:))
    }

    /// Whether `image` is one grey drawn on nothing (IconPick.ink) that a
    /// tile of the same tone would all but hide, and is to be turned over
    /// to the other: GitHub's black cat on a dark tile.
    func needsTurning(_ image: UIImage, dark: Bool) -> Bool {
        let ink: IconPick.Ink?
        if let known = inks.object(forKey: image) {
            ink = (known as? NSNumber).map { $0.boolValue ? .dark : .light }
        } else {
            ink = image.cgImage.flatMap(IconPick.ink(of:))
            inks.setObject(ink.map { NSNumber(value: $0 == .dark) } ?? NSNull(), forKey: image)
        }
        return ink == (dark ? .dark : .light)
    }

    /// What a page declares asked for and fetched, once a launch for its
    /// site, unless the icon kept for it is recent. Asked as soon as its
    /// markup is in (IconRelay), since a page can go on loading for a long
    /// while or never finish, and again when it has, since its scripts may
    /// have declared another by then, or it declares none.
    func learn(from tab: Tab, at url: URL) {
        guard !tab.isPrivate, let site = IconPick.site(url), !learned.contains(site) else { return }
        if let age = Self.age(of: file(site)), age < Self.keeps {
            learned.insert(site)
            return
        }
        let dark = tab.webView.traitCollection.userInterfaceStyle == .dark
        let time = clears
        Task {
            // The tab may have gone on to another site before it was asked:
            // what that one declares is not this one's.
            guard let answer = IconPick.Answer(await tab.ask(IconPick.probe)), IconPick.site(answer.page) == site,
                  answer.finished || !answer.icons.isEmpty else { return }
            // The file at the site's root only once the page can't name a
            // better one.
            let candidates = IconPick.rank(answer.icons, page: answer.page, dark: dark, root: answer.finished)
            let before = fetches[site]
            fetches[site] = Task {
                await before?.value
                for candidate in candidates {
                    guard time == clears, !learned.contains(site) else { return }
                    if sources[site] == candidate {
                        if answer.finished { settle(site) }
                        return
                    }
                    if let png = await Self.download(candidate, dark: dark), time == clears, wear(png, for: site) {
                        sources[site] = candidate
                        if answer.finished { settle(site) }
                        return
                    }
                }
            }
        }
    }

    /// Clear History: every icon kept goes, and none still on its way comes
    /// back after it.
    func forgetAll() {
        clears += 1
        Self.disk.sync { try? FileManager.default.removeItem(at: folder) }
        found = [:]
        checkedDisk = []
        looked = []
        learned = []
        sources = [:]
    }

    /// The icon kept for `site`, or, with none, the ones sites keep by
    /// custom at their root, worn until its page has been asked for its own.
    private func recall(_ site: String, at url: URL, since time: Int) async {
        await readIcon(site, since: time)
        for guess in IconPick.guesses(for: url) where time == clears && found[site] == nil {
            if let png = await Self.download(guess), time == clears, found[site] == nil, wear(png, for: site) { return }
        }
    }

    /// Puts `png` on `site` and keeps it, if it is a picture: as one long out
    /// of date, so the site's page is still asked for its own until one has
    /// finished and had the last word (`settle`).
    private func wear(_ png: Data, for site: String) -> Bool {
        guard let image = UIImage(data: png) else { return false }
        found[site] = image
        let file = file(site)
        Self.disk.async {
            let files = FileManager.default
            try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Dated before it is in place: seen first with today's date, it
            // would pass for the page's own, and that never be asked for.
            let fresh = file.appendingPathExtension("new")
            guard (try? png.write(to: fresh)) != nil else { return }
            Self.date(fresh, Date(timeIntervalSince1970: 0))
            rename(fresh.path, file.path)
        }
        return true
    }

    /// The icon `site` wears is the one its page declares, all of it in.
    private func settle(_ site: String) {
        learned.insert(site)
        let file = file(site)
        Self.disk.async { Self.date(file, Date()) }
    }

    private nonisolated static func date(_ file: URL, _ date: Date) {
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    /// The icon at `url`, drawn as a PNG no larger than `largest`: an SVG
    /// in the look asked for, and nothing that runs past `heaviest`.
    private nonisolated static func download(_ url: URL, dark: Bool = false) async -> Data? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        // An icon written into its page, a data: address, has no status.
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse).map({ $0.statusCode == 200 }) ?? true, data.count <= heaviest
        else { return nil }
        if let picture = small(data) { return picture }
        guard SVGIcons.looksLikeSVG(data, response: response) else { return nil }
        return await SVGIcons.drawer(dark: dark).png(from: data).flatMap(small)
    }

    /// `data` drawn as a PNG no larger than `largest`: the biggest of the
    /// sizes a .ico holds. Nil for what isn't an image, or is too small to
    /// be an icon.
    private nonisolated static func small(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let frames = 0..<CGImageSourceGetCount(source)
        let width = { (index: Int) -> Int in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        }
        guard let best = frames.max(by: { width($0) < width($1) }), width(best) >= 16 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: largest,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let drawn = CGImageSourceCreateThumbnailAtIndex(source, best, options as CFDictionary) else { return nil }
        return UIImage(cgImage: drawn).pngData()
    }

    private static func age(of file: URL) -> TimeInterval? {
        let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        return written.map { Date().timeIntervalSince($0) }
    }
}

/// A page says its markup is in, and with it the icons it declares.
final class IconRelay: NSObject, WKScriptMessageHandler {
    static let name = "edenIcons"
    static let script = "window.webkit.messageHandlers.\(name).postMessage(null)"

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let view = message.webView,
              let tab = view.navigationDelegate as? Tab, tab.shows(view), let url = view.url else { return }
        tab.learnIcon(at: url)
    }
}
