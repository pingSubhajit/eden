import AppKit
import WebKit
import XCTest
@testable import Eden

/// An extension's sites are granted in as few patterns as reach the same
/// addresses: WebKit builds a copy of an extension's content scripts for
/// every granted pattern, so a pattern covered by <all_urls>, a *:// one,
/// an http:// and https:// pair, a wildcard host or a wider path, granted
/// beside it, made gigabytes. Fewer patterns, never more sites.
@available(macOS 15.4, *)
@MainActor
final class ExtensionSitePatternsTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "site-patterns-\(getpid())", 1)
        super.setUp()
    }

    // MARK: addresses

    private static let hosts = [
        "example.com", "www.example.com", "news.example.com", "deep.news.example.com", "mail.example.com",
        "notexample.com", "example.com.evil.test", "other.test", "sub.other.test", "127.0.0.1", "localhost",
        "store.example.net", "shop1.example", "shop7.example",
    ]
    private static let paths = ["/", "/a", "/a/", "/a/b", "/app/123", "/app/?x", "/news/x", "/inbox/1", "/?q=1", "/sub/9/"]

    /// Every address tried: both web schemes, with and without a port.
    private static let urls: [URL] = {
        var texts: [String] = []
        for scheme in ["http", "https"] {
            for host in hosts {
                for port in ["", ":8080"] {
                    for path in paths { texts.append("\(scheme)://\(host)\(port)\(path)") }
                }
            }
        }
        return (texts + ["file:///tmp/example", "ftp://example.com/a"]).compactMap(URL.init(string:))
    }()

    private func reach(_ patterns: [WKWebExtension.MatchPattern]) -> [Bool] {
        Self.urls.map { url in patterns.contains { $0.matches(url) } }
    }

    private func assertSameReach(_ before: [WKWebExtension.MatchPattern], _ after: [WKWebExtension.MatchPattern],
                                 _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let was = reach(before), now = reach(after)
        for (index, url) in Self.urls.enumerated() where was[index] != now[index] {
            XCTFail("\(label): \(url) was \(was[index]) now \(now[index]) — before \(before.map(\.string)), after \(after.map(\.string))",
                    file: file, line: line)
        }
        XCTAssertLessThanOrEqual(after.count, Set(before.map(\.string)).count, label, file: file, line: line)
    }

    private func pattern(_ text: String) throws -> WKWebExtension.MatchPattern { try WKWebExtension.MatchPattern(string: text) }

    /// Random sets from a vocabulary that mixes schemes, wildcards, nested
    /// hosts and paths: never one address gained or lost.
    func testFewestNeverChangesWhatIsReached() {
        let vocabulary = [
            "<all_urls>", "*://*/*", "https://*/*", "http://*/*", "*://*.example.com/*", "https://*.example.com/*",
            "https://example.com/*", "http://example.com/*", "https://www.example.com/*", "https://example.com/a/*",
            "https://*.example.com/a/*", "https://*.news.example.com/*", "https://news.example.com/*", "https://news.example.com/news/*",
            "*://*.example.com/news/*", "https://example.com/a/b", "https://example.com/", "https://*.example.com/",
            "*://127.0.0.1/*", "*://localhost/*", "https://other.test/*", "*://*.other.test/a/*", "https://example.com/app/?*",
            "https://example.com/app/*", "https://*.com/*",
        ]
        var generator = SystemRandomNumberGenerator()
        for round in 0..<400 {
            let picked = vocabulary.filter { _ in Int.random(in: 0..<4, using: &generator) == 0 }
            let patterns = picked.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
            assertSameReach(patterns, Extensions.fewest(patterns), "round \(round): \(picked)")
        }
    }

    func testCoversComparesHostsWithTheirWildcard() throws {
        XCTAssertTrue(Extensions.covers(try pattern("https://*.example.com/*"), try pattern("https://news.example.com/a/*")))
        XCTAssertTrue(Extensions.covers(try pattern("https://*.example.com/*"), try pattern("https://*.news.example.com/*")))
        XCTAssertTrue(Extensions.covers(try pattern("https://example.com/*"), try pattern("https://example.com/a/*")))
        XCTAssertFalse(Extensions.covers(try pattern("https://example.com/*"), try pattern("https://*.example.com/news/*")),
                       "WebKit's own matches says yes, but it reaches news.example.com")
        XCTAssertFalse(Extensions.covers(try pattern("https://*.example.com/*"), try pattern("https://notexample.com/*")))
        XCTAssertTrue(Extensions.covers(try pattern("*://*.example.com/*"), try pattern("https://example.com/*")))
        XCTAssertTrue(Extensions.covers(try pattern("*://*.example.com/*"), try pattern("http://news.example.com/a/*")))
        XCTAssertTrue(Extensions.covers(try pattern("<all_urls>"), try pattern("https://example.com/a/*")))
        XCTAssertTrue(Extensions.covers(try pattern("<all_urls>"), try pattern("*://*/*")))
        XCTAssertFalse(Extensions.covers(try pattern("<all_urls>"), try pattern("file:///*")))
        XCTAssertFalse(Extensions.covers(try pattern("<all_urls>"), try pattern("ftp://example.com/*")))
        XCTAssertFalse(Extensions.covers(try pattern("*://*/*"), try pattern("file:///*")))
        XCTAssertFalse(Extensions.covers(try pattern("*://*/*"), try pattern("ftp://example.com/*")))
        XCTAssertFalse(Extensions.covers(try pattern("*://*/*"), try pattern("<all_urls>")))
        XCTAssertFalse(Extensions.covers(try pattern("https://example.com/a/*"), try pattern("https://example.com/*")))
        XCTAssertFalse(Extensions.covers(try pattern("https://*/*"), try pattern("<all_urls>")))
    }

    /// Every pair from an adversarial vocabulary (scheme wildcards, nested
    /// and look-alike hosts, case, addresses, globs with * in the middle,
    /// query-looking paths, files, other schemes): where `covers` says yes,
    /// no address the inner pattern reaches is out of the outer one's reach.
    func testCoversNeverClaimsAnAddressItDoesntReach() throws {
        let hosts = ["*", "*.a.com", "a.com", "b.a.com", "*.b.a.com", "*.com", "ab.com", "a.com.b.com", "127.0.0.1", "localhost", "A.com"]
        let paths = ["/*", "/", "/a", "/a*", "/*a", "/a/*", "/a?*", "/*a*", "/a*b", "/a?b"]
        var patterns = ["<all_urls>", "file:///*", "file:///a/*", "file://*/*", "ftp://*/*", "ftp://a.com/*", "ws://*/*", "wss://*/*",
                        "ws://a.com/*", "wss://*.a.com/*"].compactMap { try? WKWebExtension.MatchPattern(string: $0) }
        for scheme in ["*", "http", "https"] {
            for host in hosts {
                for path in paths {
                    if let pattern = try? WKWebExtension.MatchPattern(string: "\(scheme)://\(host)\(path)") { patterns.append(pattern) }
                }
            }
        }
        var texts: [String] = ["file:///a/b", "file://a.com/a/b"]
        for scheme in ["http", "https", "ftp", "ws", "wss"] {
            for host in ["a.com", "b.a.com", "c.b.a.com", "ab.com", "a.com.b.com", "com", "127.0.0.1", "localhost", "evil.test"] {
                for path in ["/", "/a", "/ab", "/a/b", "/ba", "/aab", "/a?b", "/xab", "/acb"] {
                    texts.append("\(scheme)://\(host)\(path)")
                }
            }
        }
        let urls = texts.compactMap(URL.init(string:))
        for outer in patterns {
            for inner in patterns where Extensions.covers(outer, inner) {
                for url in urls where inner.matches(url) && !outer.matches(url) {
                    XCTFail("\(outer.string) said to cover \(inner.string), but \(url) is only in the second")
                }
            }
        }
        // Never the other way: nothing narrower than <all_urls> covers it.
        let all = try pattern("<all_urls>")
        for outer in patterns where outer.string != "<all_urls>" {
            XCTAssertFalse(Extensions.covers(outer, all), outer.string)
        }
    }

    /// `fewest` only ever leaves patterns out: what it returns was given to
    /// it, word for word, so <all_urls> (or *://) comes out only when it
    /// went in, and no scheme it wasn't asked for appears.
    func testFewestOnlyLeavesOut() throws {
        let vocabulary = ["<all_urls>", "*://*/*", "http://*/*", "https://*/*", "*://a.com/*", "http://a.com/*", "https://a.com/*",
                          "https://a.com/x/*", "*://*.a.com/*", "ws://a.com/*", "wss://*/*", "ftp://a.com/*", "http://a.com/x/*"]
        for round in 0..<600 {
            // Only those WebKit takes as patterns at all.
            let picked = vocabulary.filter { _ in Int.random(in: 0..<3) == 0 }
                .filter { (try? WKWebExtension.MatchPattern(string: $0)) != nil }
            let patterns = picked.compactMap { try? WKWebExtension.MatchPattern(string: $0) }
            let out = Extensions.fewest(patterns).map(\.string)
            XCTAssertTrue(Set(out).isSubset(of: Set(picked)), "round \(round): \(picked) → \(out)")
            XCTAssertEqual(out.isEmpty, picked.isEmpty, "round \(round): \(picked) → \(out)")
            // ws/wss/ftp are never covered by web patterns: always kept.
            for kept in picked where ["ws", "wss", "ftp"].contains(where: { kept.hasPrefix($0 + "://") }) {
                XCTAssertTrue(out.contains(kept), "round \(round): \(kept) dropped from \(picked)")
            }
            assertSameReach(patterns, Extensions.fewest(patterns), "round \(round): \(picked)")
        }
        // Keeping `*://` when both its `http://` and `https://` halves are
        // there too must not cycle to nothing.
        let triple = try ["*://example.com/*", "http://example.com/*", "https://example.com/*"].map(pattern)
        XCTAssertEqual(Extensions.fewest(triple).map(\.string), ["*://example.com/*"])
    }

    // MARK: in WebKit

    private func fixture(hosts: [String], content: [[String]]) async throws -> (URL, WKWebExtension) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-patterns-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Site patterns", "version": "1",
            "host_permissions": hosts,
            "content_scripts": content.map { ["matches": $0, "js": ["content.js"]] },
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("document.documentElement.dataset.injected = String(Number(document.documentElement.dataset.injected || 0) + 1);".utf8)
            .write(to: folder.appendingPathComponent("content.js"))
        return (folder, try await WKWebExtension(resourceBaseURL: folder))
    }

    private func url(_ text: String) throws -> URL { try XCTUnwrap(URL(string: text)) }

    /// <all_urls> beside *://*/* and named sites: what WebKit ends up
    /// holding after `fence` reaches no file and no other extension's
    /// pages, and every website it did before.
    func testAllURLsStillFencesFilesAndExtensions() async throws {
        let asked = ["<all_urls>", "*://*/*", "https://a.com/*", "http://*/*", "file:///*"]
        let (folder, ext) = try await fixture(hosts: asked, content: [["<all_urls>"]])
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = WKWebExtensionContext(for: ext)
        Extensions.grantSites(context)
        Extensions.fence(context)
        let held = Set(context.grantedPermissionMatchPatterns.keys.map(\.string))
        XCTAssertTrue(held.isSubset(of: ["<all_urls>", "*://*/*"]), "\(held)")
        XCTAssertFalse(context.hasAccess(to: try url("file:///etc/hosts")), "\(held)")
        XCTAssertFalse(context.hasAccess(to: try url("\(Extensions.scheme)://abcdef/page.html")), "\(held)")
        XCTAssertTrue(context.hasAccess(to: try url("https://a.com/x")))
        XCTAssertTrue(context.hasAccess(to: try url("http://other.test/x")))
    }

    /// A bare host's /* never counts as covering a wildcard's narrower
    /// path: the wildcard's subdomains would lose it.
    func testAWildcardsNarrowerPathIsKept() async throws {
        let asked = ["https://example.com/*", "https://*.example.com/news/*"]
        let (folder, ext) = try await fixture(hosts: asked, content: [asked])
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = WKWebExtensionContext(for: ext)
        Extensions.grantSites(context)
        Extensions.fence(context)
        XCTAssertEqual(Set(context.grantedPermissionMatchPatterns.keys.map(\.string)), Set(asked))
        XCTAssertTrue(context.hasAccess(to: try url("https://news.example.com/news/1")))
    }

    /// `<all_urls>`, `*://*/*`, `*://host/*` and paired `http://` and
    /// `https://` grants leave out the narrower patterns beside them, so
    /// WebKit doesn't build a copy of the content scripts for each.
    func testWebPatternsCollapseUnderAllURLsAndWildcardSchemes() async throws {
        let shops = (1...30).map { "https://shop\($0).example/*" } + (1...10).map { "http://shop\($0).example/*" }
        let starShops = (1...30).map { "*://shop\($0).example/*" }
        let storePaths = (1...30).map { "https://store.example.net/app\($0)/*" }
        // `fence` adds *://*/* only where its refusals took <all_urls>, which
        // still held reaches every website (see AllURLsRemovalTests).
        let cases: [(String, [String], [[String]], Set<String>)] = [
            ("<all_urls> with 40 shop patterns", ["<all_urls>"], [shops], ["<all_urls>"]),
            ("*://*/* with 40 shop patterns", ["*://*/*"], [shops], ["*://*/*"]),
            ("http://*/* + https://*/* with 30 *:// shop patterns", ["http://*/*", "https://*/*"], [starShops], ["http://*/*", "https://*/*"]),
            ("*://*.example.net/* with 30 https:// store paths", ["*://*.example.net/*"], [storePaths], ["*://*.example.net/*"]),
        ]
        for (label, hosts, content, expected) in cases {
            let (folder, ext) = try await fixture(hosts: hosts, content: content)
            defer { try? FileManager.default.removeItem(at: folder) }
            let raw = WKWebExtensionContext(for: ext)
            for pattern in ext.allRequestedMatchPatterns where !Extensions.withheld(pattern) {
                raw.setPermissionStatus(.grantedExplicitly, for: pattern)
            }
            Extensions.fence(raw)
            let compact = WKWebExtensionContext(for: ext)
            Extensions.grantSites(compact)
            Extensions.fence(compact)
            XCTAssertEqual(Set(compact.grantedPermissionMatchPatterns.keys.map(\.string)), expected, label)
            for url in Self.urls {
                XCTAssertEqual(compact.hasAccess(to: url), raw.hasAccess(to: url), "\(label): \(url)")
            }
        }
    }

    /// A *:// host permission with https:// content scripts on its paths
    /// granted every path, and the script ran once for each; now one
    /// pattern, and it runs once.
    func testAMixedSchemeWildcardRunsTheScriptOnce() async throws {
        _ = NSApplication.shared
        let paths = (1...15).map { ["https://store.example.net/p\($0)/*"] } + [["https://store.example.net/*"]]
        let (folder, ext) = try await fixture(hosts: ["*://*.example.net/*"], content: paths)
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = WKWebExtensionController(configuration: .nonPersistent())
        let context = WKWebExtensionContext(for: ext)
        context.uniqueIdentifier = "sitepatterns-mixed-\(UUID().uuidString.prefix(8).lowercased())"
        Extensions.grantSites(context)
        Extensions.fence(context)
        context.hasAccessToPrivateData = true
        try controller.load(context)
        defer { try? controller.unload(context) }
        XCTAssertEqual(context.grantedPermissionMatchPatterns.keys.map(\.string), ["*://*.example.net/*"])
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.webExtensionController = controller
        let web = WKWebView(frame: .zero, configuration: config)
        web.loadHTMLString("<html><body>fixture</body></html>", baseURL: try url("https://store.example.net/app/10/"))
        for _ in 0..<100 {
            if !web.isLoading, (try? await web.evaluateJavaScript("document.readyState")) as? String == "complete" { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(300))
        let runs = try await web.evaluateJavaScript("document.documentElement.dataset.injected || '0'") as? String
        XCTAssertEqual(runs, "1")
    }

    /// permissions.request after a click: a grant through *:// answers yes
    /// without asking only where WebKit itself already lets it in; a
    /// refused site, another scheme, another host or a wider path is still
    /// asked.
    func testARequestCoveredByAWildcardSchemeAsksOnlyWhenNotReached() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("site-request-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Site request", "version": "1",
            // Eden takes only origins the manifest names as they are.
            "optional_host_permissions": ["*://*/*", "https://a.com/*", "http://b.a.com/*", "https://b.a.com/*"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        defer { Browsers.discard(browser) }
        let owner = Extensions.shared
        let was = owner.answerForTests
        owner.answerForTests = false
        defer { owner.answerForTests = was }

        func ask(_ grants: [String], denied: [String] = [], _ origin: String) async throws -> (answer: Bool?, asked: Bool, elsewhere: Bool) {
            let context = WKWebExtensionContext(for: ext)
            context.uniqueIdentifier = "siterequest\(UUID().uuidString.prefix(8).lowercased())"
            for grant in grants { context.setPermissionStatus(.grantedExplicitly, for: try pattern(grant)) }
            for deny in denied { context.setPermissionStatus(.deniedExplicitly, for: try pattern(deny)) }
            Extensions.clicked[context.uniqueIdentifier] = Date()
            defer { Extensions.clicked[context.uniqueIdentifier] = nil }
            let before = owner.asked.count
            let reply = try await ExtensionShims.answer(["api": "permissions.afterClick", "args": [[String](), [origin]]],
                                                        from: context, owner: owner) as? [String: Any]
            // Whatever the answer, nothing is granted without a yes.
            let elsewhere = context.hasAccess(to: try url("https://evil.test/"))
            return (reply?["value"] as? Bool, owner.asked.count > before, elsewhere)
        }

        // Reached through *://: yes, nothing asked.
        var r = try await ask(["*://a.com/*"], "https://a.com/*")
        XCTAssertEqual(r.answer, true); XCTAssertFalse(r.asked)
        r = try await ask(["*://*.a.com/*"], "http://b.a.com/*")
        XCTAssertEqual(r.answer, true); XCTAssertFalse(r.asked)
        // Refused outright, though *:// is held: asked (and the test says no).
        r = try await ask(["*://a.com/*"], denied: ["https://a.com/*"], "https://a.com/*")
        XCTAssertTrue(r.asked); XCTAssertEqual(r.answer, false)
        // Another scheme, host or a wider path: asked.
        r = try await ask(["http://a.com/*"], "https://a.com/*")
        XCTAssertTrue(r.asked); XCTAssertEqual(r.answer, false)
        r = try await ask(["*://a.com/*"], "https://b.a.com/*")
        XCTAssertTrue(r.asked); XCTAssertEqual(r.answer, false)
        r = try await ask(["*://a.com/x/*"], "https://a.com/*")
        XCTAssertTrue(r.asked); XCTAssertEqual(r.answer, false)
        // Every website, holding one: still no other site.
        r = try await ask(["*://a.com/*"], "*://*/*")
        XCTAssertFalse(r.elsewhere)
    }
}
