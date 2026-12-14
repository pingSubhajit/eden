import Foundation
import JavaScriptCore
import WebKit
import XCTest
@testable import EdenCore

/// Shield's rules for particular sites: an audio site's ads, a video site's
/// sponsored tiles, the two ad hosts added to the list, and the sites whose
/// ad-blocker test is answered. Matched as WebKit would match their filters,
/// and compiled. No page, no network.
@MainActor
final class ShieldSiteRulesTests: XCTestCase {
    private func blocks(_ rule: [String: Any]) -> Bool {
        (rule["action"] as? [String: Any])?["type"] as? String == "block"
    }

    private func trigger(_ rule: [String: Any]) -> [String: Any] {
        rule["trigger"] as? [String: Any] ?? [:]
    }

    private func matches(_ filter: String, _ url: String) throws -> Bool {
        try NSRegularExpression(pattern: filter).firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }

    func testAudioAdsAreBlockedAndNothingElseOfTheAPI() throws {
        let rule = try XCTUnwrap(SoundCloudRules.rules.first { blocks($0) && trigger($0)["if-domain"] == nil })
        let filter = try XCTUnwrap(trigger(rule)["url-filter"] as? String)
        for url in ["https://api-v2.soundcloud.com/audio-ads?client_id=x&track_urn=soundcloud%3Atracks%3A1",
                    "https://api-v2.soundcloud.com/audio-ads"] {
            XCTAssertTrue(try matches(filter, url), url)
        }
        for url in ["https://api-v2.soundcloud.com/tracks/123/streams?client_id=x",
                    "https://cf-hls-media.sndcdn.com/media/0/30000/abc.m4s",
                    "https://api-v2.soundcloud.com/search?q=audio-ads",
                    "https://example.com/audio-ads", "https://api-v2.soundcloud.com.evil.test/audio-ads",
                    "https://api.soundcloud.com/audio-ads"] {
            XCTAssertFalse(try matches(filter, url), url)
        }
    }

    func testTheAudioSitesAdScriptsAndBoxesOnlyOnItsOwnPages() throws {
        let scoped = SoundCloudRules.rules.filter { trigger($0)["if-domain"] != nil }
        XCTAssertEqual(scoped.count, 3)
        for rule in scoped {
            XCTAssertEqual(trigger(rule)["if-domain"] as? [String], ["*soundcloud.com"])
        }
        let filters = scoped.filter(blocks).compactMap { trigger($0)["url-filter"] as? String }
        func blocked(_ url: String) throws -> Bool { try filters.contains { try matches($0, url) } }
        for url in ["https://synchrobox.adswizz.com/register2.php", "https://htlbid.com/v3/soundcloud.com/htlbid.js"] {
            XCTAssertTrue(try blocked(url), url)
        }
        for url in ["https://notadswizz.com/x", "https://a-v2.sndcdn.com/assets/0-f09975a1.js"] {
            XCTAssertFalse(try blocked(url), url)
        }
        let hiding = try XCTUnwrap(scoped.first { !blocks($0) })
        XCTAssertEqual((hiding["action"] as? [String: Any])?["selector"] as? String, ".bannerAd")
    }

    /// The video site's sponsored tiles, hidden on its own sites only, and
    /// never an ordinary video's tile.
    func testSponsoredTilesAreHiddenOnTheVideoSiteOnly() throws {
        let rule = try XCTUnwrap(YouTubeRules.rules.first {
            ($0["action"] as? [String: Any])?["type"] as? String == "css-display-none"
        })
        XCTAssertEqual(trigger(rule)["if-domain"] as? [String], ["*youtube.com"])
        let selector = try XCTUnwrap((rule["action"] as? [String: Any])?["selector"] as? String)
        XCTAssertTrue(selector.contains("ytd-rich-item-renderer:has(ytd-ad-slot-renderer)"))
        XCTAssertFalse(selector.split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == "ytd-rich-item-renderer" })
    }

    func testTheNewAdHostsAreBlockedAsThirdParties() throws {
        for (domain, url) in [("smartclip.net", "https://ad.sxp.smartclip.net/select?x"),
                              ("imrworldwide.com", "https://cdn-gl.imrworldwide.com/conf/x.js")] {
            XCTAssertTrue(try matches(Shield.networkFilter(for: domain), url), url)
        }
    }

    func testTheRulesCompileInWebKit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-rules-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try XCTUnwrap(WKContentRuleListStore(url: folder))
        let data = try JSONSerialization.data(withJSONObject: YouTubeRules.rules + SoundCloudRules.rules)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        let list = try await store.compileContentRuleList(forIdentifier: "fixture", encodedContentRuleList: json)
        XCTAssertNotNil(list)
    }

    /// The ad-blocker walls: answered on the listed sites and their
    /// subdomains, never a look-alike, and only while Shield is on there.
    func testWallsAreAnsweredOnTheirSitesOnly() {
        XCTAssertEqual(AdWalls.site(for: "www.youmath.it")?.hosts, ["youmath.it"])
        XCTAssertEqual(AdWalls.site(for: "Chimica-Online.it")?.hosts, ["chimica-online.it"])
        XCTAssertNil(AdWalls.site(for: "notyoumath.it"))
        XCTAssertNil(AdWalls.site(for: "youmath.it.example.com"))
        XCTAssertNil(AdWalls.site(for: nil))

        // Off, nothing; on, only for a listed site (a site paused is the
        // same check as YouTube's scripts', kept in Settings).
        let shield = Shield.shared
        let was = shield.enabled
        defer { shield.enabled = was }
        shield.enabled = true
        XCTAssertNotNil(AdWalls.script(for: "youmath.it"))
        XCTAssertNil(AdWalls.script(for: "example.com"))
        shield.enabled = false
        XCTAssertNil(AdWalls.script(for: "youmath.it"))
    }

    // MARK: - the walls' page script, in JavaScriptCore

    private func context(host: String) throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { _, error in XCTFail("JS: \(error?.toString() ?? "?")") }
        context.evaluateScript("var window = this; var location = { hostname: '\(host)', href: 'https://\(host)/' };")
        return context
    }

    private func run(_ context: JSContext, _ js: String) -> Bool? {
        context.evaluateScript(js)?.toBool()
    }

    /// The test an ad engine runs once its two ad tags are in: true is the
    /// wall.
    private let wallTest = """
    (function () { var r = true, o = true;
      return r && "function" != typeof googletag.getVersion || o && ("undefined" == typeof adsbygoogle || null == adsbygoogle); })()
    """

    func testTheStandInsPassTheWallsTestWhoeverSetsGoogletag() throws {
        let site = try XCTUnwrap(AdWalls.site(for: "www.chimica-online.it"))
        let bare = try context(host: "www.chimica-online.it")
        bare.evaluateScript("var googletag = googletag || { cmd: [] };")
        XCTAssertEqual(run(bare, wallTest), true, "without the script, the wall")
        for write in ["var googletag = googletag || { cmd: [] };", "window.googletag = window.googletag || { cmd: [] };",
                      "googletag = { cmd: [], apiReady: false };"] {
            let c = try context(host: "www.chimica-online.it")
            c.evaluateScript(AdWalls.page(site))
            c.evaluateScript(write)
            XCTAssertEqual(run(c, wallTest), false, write)
            XCTAssertEqual(run(c, "Array.isArray(googletag.cmd)"), true, "the page's own object, kept: " + write)
        }
        // A real ad tag's own getVersion is never replaced.
        let real = try context(host: "chimica-online.it")
        real.evaluateScript(AdWalls.page(site))
        real.evaluateScript("googletag = { getVersion: function () { return 'real'; } };")
        XCTAssertEqual(real.evaluateScript("googletag.getVersion()")?.toString(), "real")
    }

    func testTheScriptDoesNothingElsewhereAndLeavesOnlyItsTwoNames() throws {
        guard let first = AdWalls.sites.first else { return XCTFail("a site") }
        let other = try context(host: "youmath.it.example.com")
        other.evaluateScript(AdWalls.page(first))
        XCTAssertEqual(other.evaluateScript("typeof Object.getOwnPropertyDescriptor(window, 'googletag')")?.toString(),
                       "undefined")
        for site in AdWalls.sites {
            let host = try XCTUnwrap(site.hosts.first)
            let c = try context(host: host)
            let names = "Object.getOwnPropertyNames(this)"
            let before = Set(c.evaluateScript(names)?.toArray().compactMap { $0 as? String } ?? [])
            c.evaluateScript(AdWalls.page(site))
            let after = Set(c.evaluateScript(names)?.toArray().compactMap { $0 as? String } ?? [])
            XCTAssertEqual(after.subtracting(before), ["googletag", "adsbygoogle"], host)
            for word in ["eval", "Function(", "webkit", "postMessage"] {
                XCTAssertFalse(AdWalls.page(site).contains(word), word)
            }
        }
    }

    /// Only a test is answered, and only one to an ad server Shield blocks.
    func testAnsweredRequestsAreOnlyTestsOfBlockedAdServers() throws {
        let filters = try ["casalemedia.com", "rubiconproject.com"].map {
            try NSRegularExpression(pattern: Shield.networkFilter(for: $0))
        }
        for site in AdWalls.sites {
            for url in site.answered {
                XCTAssertTrue(url.hasPrefix("https://"), url)
                XCTAssertTrue(filters.contains { $0.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil }, url)
            }
        }
    }
}
