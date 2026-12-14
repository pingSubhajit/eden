import AppKit
import WebKit
import XCTest
@testable import Eden

/// An icon a page changes to after loading, such as a mailbox drawing its
/// unread count, stays on its own tab: another tab of the site, in another
/// profile, space or window, neither puts it on nor takes it off.
@MainActor
final class LiveIconTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "live-icon-\(getpid())", 1)
        super.setUp()
    }

    private func image(_ colour: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            colour.setFill()
            rect.fill()
            return true
        }
    }

    private func tab(at address: String) throws -> Tab {
        _ = NSApplication.shared
        let tab = Tab(bench: true)
        tab.restore(url: try XCTUnwrap(URL(string: address)), title: "Inbox")
        return tab
    }

    /// A PNG of one colour, as a page's icon would arrive.
    private func png(_ colour: NSColor) throws -> URL {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        // Drawn into, not set pixel by pixel: a named colour set straight
        // on the bitmap has no colour space it can say.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 32, height: 32).fill()
        colour.setFill()
        NSRect(x: 0, y: 0, width: 16, height: 32).fill()
        NSGraphicsContext.restoreGraphicsState()
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        return try XCTUnwrap(URL(string: "data:image/png;base64," + data.base64EncodedString()))
    }

    func testATabKeepsTheIconItsOwnPageDrewWhenTheSiteChangesIcon() throws {
        let mine = try tab(at: "https://mail.example/mail/u/0/#inbox")
        let count = image(.red)
        mine.liveIcon = Tab.LiveIcon(site: "mail.example", page: "/mail/u/0/", image: count)

        // Another tab of the site, in another profile, drew its own count:
        // every tab of the site is asked to put on the page's icon again.
        mine.adoptIcon()
        XCTAssertTrue(mine.icon === count, "the tab keeps the count its own page drew")
        XCTAssertNotNil(mine.liveIcon)

        // So when the look changes.
        Favicons().relook([mine])
        XCTAssertTrue(mine.icon === count)
    }

    func testALiveIconGoesWithItsPage() throws {
        let mine = try tab(at: "https://mail.example/mail/u/0/")
        mine.liveIcon = Tab.LiveIcon(site: "mail.example", page: "/mail/u/0/", image: image(.red))

        mine.restore(url: try XCTUnwrap(URL(string: "https://mail.example/settings/")), title: "Settings")
        XCTAssertFalse(mine.keepsLiveIcon(), "another page of the site draws its own")
        XCTAssertNil(mine.liveIcon)

        let other = try tab(at: "https://other.example/mail/u/0/")
        other.liveIcon = Tab.LiveIcon(site: "mail.example", page: "/mail/u/0/", image: image(.blue))
        XCTAssertFalse(other.keepsLiveIcon(), "the same path on another site is another page")
    }

    func testANewDocumentAtTheSameAddressLetsTheLiveIconGo() async throws {
        let icons = Favicons()
        let mine = try tab(at: "https://mail.example/mail/u/0/")
        mine.liveIcon = Tab.LiveIcon(site: "mail.example", page: "/mail/u/0/", image: image(.red))
        let before = ask(mine)

        // Reloaded: the new document draws its own icon, if any, and an
        // answer still on its way for the old one is not its.
        mine.didCommit()
        XCTAssertNil(mine.liveIcon)
        await icons.download([try png(.blue)], site: "mail.example", page: "/mail/u/0/", dark: false, shy: true,
                             live: before)
        XCTAssertNil(mine.liveIcon, "the old document's answer isn't worn by the new one")
    }

    func testAPageDrawingItsOwnIconKeepsItWhileItsAnswerIsOnItsWay() throws {
        let mine = try tab(at: "https://mail.example/mail/u/0/")
        let count = image(.red)
        mine.icon = count
        // Its page has asked for its changed icon, not yet come: a look
        // change takes nothing from the site for it, and a new document
        // draws its own again only if it changes it.
        mine.drawsOwnIcon = true
        Favicons().relook([mine])
        XCTAssertTrue(mine.icon === count)
        mine.didCommit()
        XCTAssertFalse(mine.drawsOwnIcon)
    }

    func testATabWithoutALiveIconTakesTheSitesAsBefore() throws {
        let plain = try tab(at: "https://mail.example/mail/u/0/")
        XCTAssertNil(plain.liveIcon)
        XCTAssertFalse(plain.keepsLiveIcon())
        plain.adoptIcon()
        XCTAssertNil(plain.liveIcon)
    }

    /// Asks the tab's page made, as Favicons.fetch numbers them.
    private func ask(_ tab: Tab) -> Favicons.LiveAsk {
        tab.iconAsks += 1
        return Favicons.LiveAsk(tab: tab, number: tab.iconAsks)
    }

    func testAnIconAPageChangedToGoesOnItsOwnTabAlone() async throws {
        let icons = Favicons()
        var told: [String] = []
        icons.arrived = { told.append($0) }
        let mine = try tab(at: "https://mail.example/mail/u/0/")
        let theirs = try tab(at: "https://mail.example/mail/u/0/")
        let site = "mail.example", page = "/mail/u/0/"

        // Its own page changed its icon: worn by its tab, no other told,
        // and kept nowhere another tab of the page could find it. Private,
        // so nothing is written to disk either way.
        await icons.download([try png(.red)], site: site, page: page, dark: false, shy: true, live: ask(mine))
        XCTAssertEqual(told, [], "no other tab of the site is told to put it on")
        let live = try XCTUnwrap(mine.liveIcon)
        XCTAssertEqual(live.site, site)
        XCTAssertEqual(live.page, page)
        XCTAssertTrue(mine.icon === live.image)
        XCTAssertNil(icons.cached(for: theirs.address, shy: true), "another profile's tab of the page doesn't find it")

        // The icon a page declares as it loads is still the site's, for
        // every tab of it.
        await icons.download([try png(.blue)], site: site, page: page, dark: false, shy: true)
        XCTAssertEqual(told, [site])
        XCTAssertNotNil(icons.cached(for: theirs.address, shy: true))
        XCTAssertTrue(mine.icon === live.image, "the tab keeps what its own page drew")
    }

    func testOnlyTheLatestAskForThePageTheTabIsOnIsWorn() async throws {
        let icons = Favicons()
        let mine = try tab(at: "https://mail.example/mail/u/0/")
        let site = "mail.example", page = "/mail/u/0/"

        // An older count, answered after a newer one was asked for.
        let older = ask(mine)
        let newer = ask(mine)
        await icons.download([try png(.green)], site: site, page: page, dark: false, shy: true, live: newer)
        let worn = try XCTUnwrap(mine.liveIcon).image
        await icons.download([try png(.red)], site: site, page: page, dark: false, shy: true, live: older)
        XCTAssertTrue(mine.liveIcon?.image === worn, "an older answer doesn't take the newer one's place")
        XCTAssertTrue(mine.icon === worn)

        // Gone on to another page: an answer for the page it left is not
        // its icon, and doesn't take away what that page's own ask brings.
        let left = ask(mine)
        mine.restore(url: try XCTUnwrap(URL(string: "https://mail.example/mail/u/1/")), title: "Inbox")
        let here = ask(mine)
        await icons.download([try png(.blue)], site: site, page: "/mail/u/1/", dark: false, shy: true, live: here)
        let now = try XCTUnwrap(mine.liveIcon)
        XCTAssertEqual(now.page, "/mail/u/1/")
        await icons.download([try png(.yellow)], site: site, page: page, dark: false, shy: true, live: left)
        XCTAssertTrue(mine.liveIcon?.image === now.image)
        XCTAssertEqual(mine.liveIcon?.page, "/mail/u/1/")
    }

    /// A tab with `head` for its page's head, loaded, on a local site.
    private func loaded(_ head: String, on server: inout LocalPageServer?) async throws -> Tab {
        _ = NSApplication.shared
        let made = try LocalPageServer([
            "/inbox": .init(type: "text/html; charset=utf-8", body: "<!doctype html><head><title>Inbox</title>\(head)</head><p>mail"),
        ])
        server = made
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.go(to: made.url("/inbox"))
        try await waitUntil("the page loads") {
            guard tab.web.url?.path == "/inbox", !tab.web.isLoading else { return false }
            return (try? await tab.web.evaluateJavaScript("document.readyState")) as? String == "complete"
        }
        return tab
    }

    /// Asks for the tab's icon as it is asked when its page finishes
    /// loading, before the page's watch has told of any change, and says
    /// which sites the asking told every tab of.
    private func ordinaryAsk(_ tab: Tab, _ icons: Favicons) async throws -> [String] {
        var told: [String] = []
        icons.arrived = { told.append($0) }
        icons.fetch(for: tab)
        try await waitUntil("an icon comes") { tab.liveIcon != nil || !told.isEmpty }
        // Long enough for an ordinary answer to have been kept and told.
        try await Task.sleep(for: .milliseconds(300))
        return told
    }

    func testAnIconChangedOnceThePageHasLoadedIsItsTabsBeforeTheChangeIsTold() async throws {
        var server: LocalPageServer?
        defer { server?.stop() }
        let tab = try await loaded("<link rel=icon href=\"\(try png(.red).absoluteString)\">", on: &server)
        // The page draws its count, and is asked for its icon at once:
        // what it drew is still its tab's alone.
        let drawn = try? await tab.web.evaluateJavaScript(
            "document.querySelector('link[rel=icon]').href = '\(try png(.blue).absoluteString)'; 1")
        XCTAssertEqual(drawn as? Int, 1)
        let icons = Favicons()
        let told = try await ordinaryAsk(tab, icons)
        XCTAssertTrue(tab.drawsOwnIcon)
        XCTAssertNotNil(tab.liveIcon)
        XCTAssertEqual(told, [], "no other tab of the site is told to put it on")
        XCTAssertNil(icons.cached(for: tab.address), "nor finds it kept for the page")
    }

    func testAnIconChangedWhileThePageIsReadIsItsTabsToo() async throws {
        var server: LocalPageServer?
        defer { server?.stop() }
        // Declared, then changed by the page's own script as it is read.
        let tab = try await loaded("""
            <link rel=icon href="\(try png(.red).absoluteString)">
            <script>document.querySelector('link[rel=icon]').href = '\(try png(.blue).absoluteString)'</script>
            """, on: &server)
        let icons = Favicons()
        let told = try await ordinaryAsk(tab, icons)
        XCTAssertTrue(tab.drawsOwnIcon)
        XCTAssertEqual(told, [])
        XCTAssertNil(icons.cached(for: tab.address))
    }

    func testIconsAPageDeclaresAreTheSitesAsBefore() async throws {
        var server: LocalPageServer?
        defer { server?.stop() }
        let tab = try await loaded("""
            <link rel=icon href="\(try png(.red).absoluteString)">
            <link rel=icon sizes=64x64 href="\(try png(.blue).absoluteString)">
            """, on: &server)
        let icons = Favicons()
        let told = try await ordinaryAsk(tab, icons)
        XCTAssertFalse(tab.drawsOwnIcon, "the page's own markup is no change")
        XCTAssertNil(tab.liveIcon)
        XCTAssertEqual(told.count, 1, "every tab of the site is told, as before")
        XCTAssertNotNil(icons.cached(for: tab.address))
    }

    private func waitUntil(_ description: String, _ condition: () async throws -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while try await condition() == false {
            guard Date() < deadline else {
                XCTFail("Timed out: \(description)")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
