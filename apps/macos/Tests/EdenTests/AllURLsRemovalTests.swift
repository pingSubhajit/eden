import AppKit
import WebKit
import XCTest
@testable import Eden

/// <all_urls>, once given, may be held as *://*/* (Extensions.fence),
/// so giving it back must take both: permissions.remove reaches
/// "permissions.removeWebsites" for that (#675).
@available(macOS 15.4, *)
@MainActor
final class AllURLsRemovalTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "all-urls-removal-\(getpid())", 1)
        super.setUp()
    }

    private func fixture() async throws -> (URL, WKWebExtension) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("all-urls-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "All URLs", "version": "1",
            "host_permissions": ["https://www.figma.com/*"],
            "optional_host_permissions": ["<all_urls>"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        return (folder, try await WKWebExtension(resourceBaseURL: folder))
    }

    func testGivingBackEveryWebsiteTakesBothPatternsAndKeepsNamedHosts() async throws {
        let (folder, ext) = try await fixture()
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = WKWebExtensionContext(for: ext)
        Extensions.grantSites(context)
        context.setPermissionStatus(.grantedExplicitly, for: try WKWebExtension.MatchPattern(string: "<all_urls>"))
        Extensions.fence(context)
        let site = URL(string: "https://example.com/")!
        XCTAssertTrue(context.hasAccess(to: site), "given: every website")
        // Held as <all_urls>, or as *://*/* where the refusals took that.
        XCTAssertTrue(context.grantedPermissionMatchPatterns.keys.contains { ["<all_urls>", "*://*/*"].contains($0.string) })

        // The shim answers only with a browser window to answer for.
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        // Closed and out of Browsers.all again: left there, every later
        // suite's window would be a second window of the profile (#28).
        defer { Browsers.discard(browser) }
        let reply = try await ExtensionShims.answer(["api": "permissions.removeWebsites", "args": []],
                                                    from: context, owner: Extensions.shared) as? [String: Any]
        XCTAssertEqual(reply?["value"] as? Bool, true, "\(String(describing: reply))")
        // fence() runs again after any grant: it must not bring it back.
        Extensions.fence(context)
        let left = Set(context.grantedPermissionMatchPatterns.keys.map(\.string))
        XCTAssertFalse(left.contains("*://*/*"), "\(left)")
        XCTAssertFalse(left.contains("<all_urls>"), "\(left)")
        XCTAssertFalse(context.hasAccess(to: site), "given back: no website but those named")
        XCTAssertTrue(context.hasAccess(to: URL(string: "https://www.figma.com/file/x")!), "a named host stays: \(left)")
    }
}

/// Permission changes leave the pages an extension's content scripts are
/// already in alone: WebKit puts them back into every open page they may
/// run in on a refusal, and on a grant made again, where they run once more.
@available(macOS 15.4, *)
@MainActor
final class ExtensionRerunTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "extension-rerun-\(getpid())", 1)
        super.setUp()
    }

    func testPermissionChangesDontRunScriptsAgain() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rerun-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sites = ["*://*.a.test/*", "*://*.b.test/*"]
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Rerun", "version": "1",
            "host_permissions": sites, "optional_permissions": ["tabs"],
            "content_scripts": [["matches": sites, "js": ["content.js"]]],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        // Wrapped, as bundled scripts are: a top-level const would make a
        // second run a SyntaxError, hiding it.
        try Data("(() => { const d = document.documentElement.dataset; d.ran = String(Number(d.ran || 0) + 1); })();".utf8)
            .write(to: folder.appendingPathComponent("content.js"))
        let ext = try await WKWebExtension(resourceBaseURL: folder)
        let controller = WKWebExtensionController(configuration: .nonPersistent())
        let context = WKWebExtensionContext(for: ext)
        context.uniqueIdentifier = "rerun"
        Extensions.grantSites(context)
        Extensions.fence(context)
        context.hasAccessToPrivateData = true
        try controller.load(context)
        defer { try? controller.unload(context) }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.webExtensionController = controller
        func open(_ host: String) async throws -> WKWebView {
            let web = WKWebView(frame: .zero, configuration: config)
            web.loadHTMLString("<html><body>fixture</body></html>", baseURL: URL(string: "https://\(host)/"))
            for _ in 0..<100 {
                if !web.isLoading, (try? await web.evaluateJavaScript("document.readyState")) as? String == "complete" { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            return web
        }
        func ran(_ web: WKWebView) async throws -> Int {
            try await Task.sleep(for: .milliseconds(400))
            return Int(try await web.evaluateJavaScript("document.documentElement.dataset.ran || '0'") as? String ?? "0") ?? 0
        }
        let a = try await open("a.test"), b = try await open("b.test")
        let startA = try await ran(a), startB = try await ran(b)
        XCTAssertEqual([startA, startB], [1, 1])

        // Fenced again after a permission is given: nothing to refuse anew.
        context.setPermissionStatus(.grantedExplicitly, for: .tabs)
        Extensions.fence(context)
        let fencedA = try await ran(a)
        XCTAssertEqual(fencedA, 1, "fence made again runs nothing again")
        // A site held already, granted again: no second copy.
        Extensions.grant(try .init(string: "*://*.a.test/*"), in: context)
        let regrantA = try await ran(a)
        let freshA = try await ran(try await open("a.test"))
        XCTAssertEqual([regrantA, freshA], [1, 1], "a held site granted again isn't injected twice")
    }
}
