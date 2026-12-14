import AppKit
import WebKit
import XCTest
@testable import Eden

/// A page lets a frame of another site sign in with a passkey only through
/// the frame's allow="publickey-credentials-get". The page's own
/// markup is read, in Eden's world; nothing is loaded from the network
/// (each frame has a srcdoc, which wins over its src).
@MainActor
final class PasskeyDelegationTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func page(_ frames: String) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        web.loadHTMLString("<html><body>\(frames)</body></html>", baseURL: URL(string: "https://business.example/"))
        let deadline = Date().addingTimeInterval(10)
        while web.isLoading || web.url == nil, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        return web
    }

    private func allowed(_ frames: String, for origin: String, index: Int = 0) async throws -> Bool {
        let web = try await page(frames)
        let value = try await web.callAsyncJavaScript(Passkeys.delegationScript, arguments: ["origin": origin, "index": index],
                                                      contentWorld: Web.world)
        return value as? Bool == true
    }

    /// Which of two frames from one origin asked can't be told for sure
    /// from the page's side, as the page can move them about meanwhile:
    /// both must be allowed, or neither is.
    func testEveryFrameFromTheOriginMustBeAllowed() async throws {
        let accounts = "https://accounts.example"
        let mixed = #"<iframe srcdoc="x" src="https://accounts.example/a"></iframe>"#
            + #"<iframe srcdoc="x" src="https://accounts.example/b" allow="publickey-credentials-get"></iframe>"#
        var result = try await allowed(mixed, for: accounts)
        XCTAssertFalse(result, "one of them wasn't allowed")
        let both = #"<iframe srcdoc="x" src="https://accounts.example/a" allow="publickey-credentials-get"></iframe>"#
            + #"<iframe srcdoc="x" src="https://accounts.example/b" allow="publickey-credentials-get"></iframe>"#
            + #"<iframe srcdoc="x" src="https://ads.example/"></iframe>"#
        result = try await allowed(both, for: accounts)
        XCTAssertTrue(result, "both allowed; another site's frame beside them is no matter")
        result = try await allowed(both, for: accounts, index: 1)
        XCTAssertTrue(result)
        result = try await allowed(both, for: accounts, index: 2)
        XCTAssertFalse(result, "the frame that asked came from elsewhere, whoever it says it is now")
        result = try await allowed(both, for: accounts, index: 5)
        XCTAssertFalse(result, "no such frame")
        result = try await allowed(both, for: "https://nobody.example")
        XCTAssertFalse(result, "no frame from that origin")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get https://ACCOUNTS.example/"></iframe>"#, for: accounts)
        XCTAssertTrue(result, "an origin in the list is read as an address")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get 'SRC'"></iframe>"#, for: accounts)
        XCTAssertTrue(result, "'src' in any case")
    }

    /// The frame's own place: the page's frames only, never the page itself
    /// nor a frame inside a frame.
    func testOnlyTheFramesOfThePageItself() async throws {
        let web = try await page(#"<iframe srcdoc="a"></iframe><iframe srcdoc="<iframe srcdoc='c'></iframe>"></iframe>"#)
        let deadline = Date().addingTimeInterval(10)
        func place(_ path: String) async throws -> Int? {
            let value = try await web.callAsyncJavaScript(
                "const w = \(path); if (!w || !w.document || !w.document.body) return null; return w.Function(body)();",
                arguments: ["body": Passkeys.frameIndexScript], contentWorld: Web.world)
            return (value as? NSNumber)?.intValue
        }
        var nested: Int?
        while nested == nil, Date() < deadline {
            nested = try await place("window.frames[1] && window.frames[1].frames[0]")
            if nested == nil { try await Task.sleep(for: .milliseconds(50)) }
        }
        XCTAssertEqual(nested, -1, "a frame inside a frame")
        let page = try await place("window")
        XCTAssertEqual(page, -1, "the page itself")
        let first = try await place("window.frames[0]")
        XCTAssertEqual(first, 0)
        let second = try await place("window.frames[1]")
        XCTAssertEqual(second, 1)
    }

    /// The page's own policy headers bound what its iframe's attribute can
    /// hand on: a header denying passkeys to frames wins over allow="…".
    func testThePagesOwnPolicyHasTheLastSay() {
        let accounts = "https://accounts.example"
        func lets(_ permissions: String?, _ feature: String? = nil) -> Bool {
            Passkeys.policyLets(accounts, permissions: permissions, feature: feature)
        }
        XCTAssertTrue(lets(nil), "no header: the attribute decides")
        XCTAssertTrue(lets("camera=(), geolocation=(self)"), "a header that says nothing of passkeys")
        XCTAssertFalse(lets("publickey-credentials-get=()"), "denied to every frame")
        XCTAssertFalse(lets("publickey-credentials-get=(self)"), "the page's own origin alone")
        XCTAssertTrue(Passkeys.policyLets("https://app.example", page: "https://app.example",
                                          permissions: "publickey-credentials-get=(self)", feature: nil),
                      "self is the page's own origin")
        XCTAssertFalse(Passkeys.policyLets(accounts, page: "https://app.example", permissions: "publickey-credentials-create=()",
                                           feature: nil, directive: "publickey-credentials-create"),
                       "making a passkey has a policy of its own")
        XCTAssertTrue(Passkeys.policyLets(accounts, page: "https://app.example", permissions: "publickey-credentials-create=()",
                                          feature: nil), "which says nothing of signing in")
        XCTAssertTrue(lets("publickey-credentials-get=*"))
        XCTAssertTrue(lets(#"publickey-credentials-get=(self "https://accounts.example")"#))
        XCTAssertTrue(lets(#"publickey-credentials-get=("https://ACCOUNTS.example:443")"#), "the same origin, written otherwise")
        XCTAssertFalse(lets(#"publickey-credentials-get=("https://accounts.example:8443")"#), "another port")
        XCTAssertFalse(lets(#"publickey-credentials-get=("https://other.example")"#))
        XCTAssertFalse(lets(#"publickey-credentials-get=*, publickey-credentials-get=()"#), "the last say counts")
        XCTAssertFalse(lets("publickey-credentials-get=nonsense"), "not read as a list: no")
        XCTAssertFalse(lets(nil, "publickey-credentials-get 'none'"))
        XCTAssertFalse(lets(nil, "camera *; publickey-credentials-get 'self'"))
        XCTAssertTrue(lets(nil, "publickey-credentials-get 'self' https://accounts.example"))
        XCTAssertTrue(lets(nil, "publickey-credentials-get *"))
        XCTAssertFalse(lets("publickey-credentials-get=*", "publickey-credentials-get 'none'"), "both headers must allow it")
    }

    func testOnlyAFrameThePageAllowed() async throws {
        let accounts = "https://accounts.example"
        let allowedFrame = #"<iframe srcdoc="x" src="https://accounts.example/login" allow="publickey-credentials-get"></iframe>"#
        var result = try await allowed(allowedFrame, for: accounts)
        XCTAssertTrue(result)
        result = try await allowed(allowedFrame, for: "https://other.example")
        XCTAssertFalse(result, "another site's frame isn't the one allowed")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/login"></iframe>"#, for: accounts)
        XCTAssertFalse(result, "no allow attribute")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get 'none'"></iframe>"#, for: accounts)
        XCTAssertFalse(result, "'none'")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-get https://else.example"></iframe>"#, for: accounts)
        XCTAssertFalse(result, "a list that doesn't name it")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="camera; publickey-credentials-get *"></iframe>"#, for: accounts)
        XCTAssertTrue(result, "a list that allows everyone")
        result = try await allowed(#"<iframe srcdoc="x" src="https://accounts.example/" allow="publickey-credentials-create"></iframe>"#, for: accounts)
        XCTAssertFalse(result, "making a passkey isn't signing in")
    }
}
