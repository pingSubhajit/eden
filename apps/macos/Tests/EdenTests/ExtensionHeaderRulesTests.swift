import Foundation
import XCTest
@testable import Eden

/// An extension's own header rules, applied to the fetches the browser sends
/// for it (ExtensionFetch): what matches, in what order, what never
/// changes, and matching that can't hang.
@available(macOS 15.4, *)
final class ExtensionHeaderRulesTests: XCTestCase {
    private func url(_ address: String) throws -> URL { try XCTUnwrap(URL(string: address)) }

    private func rule(_ id: Int, _ priority: Int, _ type: String = "modifyHeaders", _ headers: [[String: Any]] = [],
                      _ condition: [String: Any] = [:]) -> [String: Any] {
        var action: [String: Any] = ["type": type]
        if !headers.isEmpty { action["requestHeaders"] = headers }
        return ["id": id, "priority": priority, "action": action, "condition": condition]
    }

    private let setA: [[String: Any]] = [["header": "X-A", "operation": "set", "value": "1"]]

    /// urlFilter's anchors, separators and wildcards.
    func testURLFilter() {
        let m = { (f: String, a: String) in ExtensionFetch.urlFilterMatches(f, a, caseSensitive: false) == true }
        XCTAssertTrue(m("|https://api.example.com/", "https://api.example.com/translate"))
        XCTAssertFalse(m("|https://api.example.com/", "https://evil.example/https://api.example.com/"), "anchored at the start")
        XCTAssertTrue(m("||video.example/", "https://rr3---sn-x.video.example/play"))
        XCTAssertTrue(m("||video.example/", "https://video.example/x"))
        XCTAssertFalse(m("||video.example/", "https://notvideo.example/x"), "a domain label, not any suffix")
        XCTAssertTrue(m("example.com^", "https://example.com/"))
        XCTAssertTrue(m("example.com^", "https://example.com"))
        XCTAssertFalse(m("example.com^", "https://example.community/"))
        XCTAssertTrue(m("/api/*/x|", "https://a.b/api/v1/x"))
        XCTAssertFalse(m("/api/*/x|", "https://a.b/api/v1/xy"))
    }

    /// What matches, by priority, and never the headers that are the
    /// browser's, nor a line break.
    func testHeaderRules() throws {
        let address = try url("https://api.example.com/translate")
        let service: [String: Any] = ["id": 9001, "priority": 1,
            "action": ["type": "modifyHeaders", "requestHeaders": [
                ["header": "Origin", "operation": "remove"],
                ["header": "Sec-Service-Key", "operation": "set", "value": "k"],
                ["header": "User-Agent", "operation": "set", "value": "Service"],
                ["header": "Cookie", "operation": "set", "value": "stolen=1"],
                ["header": "Host", "operation": "set", "value": "other.example"],
                ["header": "Proxy-Authorization", "operation": "set", "value": "x"],
                ["header": "X-Bad\r\nInjected", "operation": "set", "value": "1"],
                ["header": "X-Val", "operation": "set", "value": "a\r\nB: c"],
                ["header": "X-Lf", "operation": "set", "value": "a\nB: c"],
            ]],
            "condition": ["urlFilter": "|https://api.example.com/", "resourceTypes": ["xmlhttprequest"]]]
        let changes = ExtensionFetch.headerChanges([service], url: address, method: "POST") ?? []
        XCTAssertEqual(changes.map(\.name), ["Origin", "Sec-Service-Key", "User-Agent"], "never Cookie, Host, Proxy-*, or a line break")
        XCTAssertEqual(ExtensionFetch.headerChanges([service], url: try url("https://example.com/"), method: "POST")?.isEmpty, true, "another address")

        var request = URLRequest(url: address)
        request.setValue("webkit-extension://x", forHTTPHeaderField: "Origin")
        ExtensionFetch.apply(changes, to: &request)
        XCTAssertNil(request.value(forHTTPHeaderField: "Origin"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Sec-Service-Key"), "k")

        // Higher priority decides a header; a condition this can't judge,
        // or a resource type that isn't a fetch, doesn't match.
        let high = rule(2, 5, "modifyHeaders", [["header": "User-Agent", "operation": "set", "value": "high"]], ["requestDomains": ["example.com"]])
        XCTAssertEqual(ExtensionFetch.headerChanges([service, high], url: address, method: "POST")?.first { $0.name == "User-Agent" }?.value, "high")
        let initiator = rule(3, 1, "modifyHeaders", setA, ["initiatorDomains": ["video.example"]])
        let frames = rule(4, 1, "modifyHeaders", setA, ["resourceTypes": ["main_frame"]])
        XCTAssertEqual(ExtensionFetch.headerChanges([initiator, frames], url: address, method: "GET")?.isEmpty, true)
    }

    /// A header value with a line break in it, however written.
    func testBreaksLine() {
        XCTAssertTrue(ExtensionFetch.breaksLine("a\r\nb"), "CRLF is one Character to Swift")
        XCTAssertTrue(ExtensionFetch.breaksLine("a\nb"))
        XCTAssertTrue(ExtensionFetch.breaksLine("a\u{0}b"))
        XCTAssertFalse(ExtensionFetch.breaksLine("plain value"))
    }

    /// An allow rule at the same or a higher priority cancels a header
    /// rule; per header the first rule decides, and after a set or an
    /// append only appends, after a remove nothing.
    func testHeaderRulePrecedence() throws {
        let address = try url("https://api.example.com/x")
        let set: [[String: Any]] = [["header": "X-A", "operation": "set", "value": "set"]]
        let append: [[String: Any]] = [["header": "X-A", "operation": "append", "value": "more"]]
        let names = { (rules: [[String: Any]]) in (ExtensionFetch.headerChanges(rules, url: address, method: "GET") ?? []).map { "\($0.operation) \($0.value ?? "")" } }
        XCTAssertEqual(names([rule(1, 2, "modifyHeaders", set), rule(2, 2, "allow")]), [], "an allow rule as high cancels it")
        XCTAssertEqual(names([rule(1, 3, "modifyHeaders", set), rule(2, 2, "allow")]), ["set set"], "a lower allow rule doesn't")
        XCTAssertEqual(names([rule(1, 3, "modifyHeaders", append), rule(2, 2, "modifyHeaders", set)]), ["append more"], "after an append, no set")
        XCTAssertEqual(names([rule(1, 3, "modifyHeaders", append), rule(2, 2, "modifyHeaders", append)]), ["append more", "append more"])
        XCTAssertEqual(names([rule(1, 3, "modifyHeaders", set), rule(2, 2, "modifyHeaders", append)]), ["set set", "append more"])
        let remove: [[String: Any]] = [["header": "X-A", "operation": "remove"]]
        XCTAssertEqual(names([rule(1, 3, "modifyHeaders", remove), rule(2, 2, "modifyHeaders", append)]), ["remove "], "after a remove, nothing")
    }

    /// A request to an app on this Mac keeps its Origin and Sec-* headers:
    /// local apps go by Origin.
    func testLoopbackKeepsOrigin() throws {
        let headers: [[String: Any]] = [["header": "Origin", "operation": "set", "value": "https://evil.example"],
                                        ["header": "Sec-Fetch-Site", "operation": "set", "value": "same-origin"],
                                        ["header": "X-Fine", "operation": "set", "value": "1"]]
        for address in ["http://localhost:41595/api", "http://127.0.0.1:41595/api", "http://[::1]:41595/api"] {
            let changes = ExtensionFetch.headerChanges([rule(1, 1, "modifyHeaders", headers)], url: try url(address), method: "GET")
            XCTAssertEqual(changes?.map(\.name), ["X-Fine"], address)
        }
        XCTAssertEqual(ExtensionFetch.headerChanges([rule(1, 1, "modifyHeaders", headers)], url: try url("https://example.com/"), method: "GET")?.count, 3)
    }

    /// regexFilter as extensions may write it, and never a match without end.
    func testRegexFilterLimits() throws {
        XCTAssertTrue(ExtensionFetch.regexAllowed("^https://api\\.example\\.com/(v1|v2)/.*$"))
        XCTAssertTrue(ExtensionFetch.regexAllowed("a{2,3}b+"))
        XCTAssertFalse(ExtensionFetch.regexAllowed("(a+)+$"), "a quantifier on a group with one")
        XCTAssertFalse(ExtensionFetch.regexAllowed("((ab)*)*"))
        XCTAssertFalse(ExtensionFetch.regexAllowed("(a|b)\\1"), "a backreference")
        XCTAssertFalse(ExtensionFetch.regexAllowed("a(?=b)"), "lookaround")
        XCTAssertFalse(ExtensionFetch.regexAllowed(String(repeating: "a", count: 2049)), "over 2 KB")
        XCTAssertTrue(ExtensionFetch.regexAllowed("[(a+)+]"), "inside a class, only characters")

        XCTAssertFalse(ExtensionFetch.regexAllowed("^(a|aa)*c$"), "a quantifier on a group with an alternation")
        XCTAssertFalse(ExtensionFetch.regexAllowed("^.*.*.*b"), "three unbounded quantifiers")
        XCTAssertFalse(ExtensionFetch.regexAllowed(".*a.*b"), "two, unanchored")
        XCTAssertFalse(ExtensionFetch.regexAllowed("a{1,5000}b.*"), "a large bound counts as none")
        XCTAssertTrue(ExtensionFetch.regexAllowed("^https://.*\\.example\\.com/.*?x"))
        XCTAssertTrue(ExtensionFetch.regexAllowed("example\\.com/v[0-9]{1,3}/.*"))

        let long = "https://x.example/" + String(repeating: "a", count: 20000)
        XCTAssertEqual(ExtensionFetch.headerChanges([rule(1, 1, "modifyHeaders", setA, ["regexFilter": "a"])], url: try url(long), method: "GET")?.isEmpty,
                       true, "over 2 KB of address: not tried")
        XCTAssertFalse(ExtensionFetch.regexAllowed(String(repeating: "a?", count: 20) + String(repeating: "a", count: 20)), "a?ⁿaⁿ")
        XCTAssertTrue(ExtensionFetch.regexAllowed("^https?://(www\\.)?example\\.com/v[0-9]{1,3}/"))
    }

    /// The worst a pattern within the limits can be on the longest address
    /// tried stays well under the budget; and one found slow isn't tried
    /// again.
    func testRegexWorstCaseAndSlow() throws {
        let long = try url("https://x.example/" + String(repeating: "a", count: 2000))
        for source in ["^.*a.*b", ".*b", "^(ab|a)+b?.*c"] where ExtensionFetch.regexAllowed(source) {
            let started = Date()
            _ = ExtensionFetch.headerChanges([rule(1, 1, "modifyHeaders", setA, ["regexFilter": source])], url: long, method: "GET")
            XCTAssertLessThan(Date().timeIntervalSince(started), 0.5, source)
        }
        let source = "^https://slow\\.example/.*x"
        let rules = [rule(1, 1, "modifyHeaders", setA, ["regexFilter": source])]
        let matching = try url("https://slow.example/ax")
        XCTAssertFalse(ExtensionFetch.tooSlow(source))
        XCTAssertEqual(ExtensionFetch.headerChanges(rules, url: matching, method: "GET")?.count, 1)
        ExtensionFetch.markTooSlow(source)
        XCTAssertEqual(ExtensionFetch.headerChanges(rules, url: matching, method: "GET")?.isEmpty, true, "not tried again")
    }

    /// Whatever the work, the request waits no longer than it was given.
    func testWithin() async {
        let started = Date()
        let late = await ExtensionFetch.within(0.1, lane: "test-within") { Thread.sleep(forTimeInterval: 1); return 1 }
        XCTAssertNil(late)
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.8)
        let quick = await ExtensionFetch.within(2, lane: "test-within-quick") { 2 }
        XCTAssertEqual(quick, 2)
    }

    /// urlFilter without a regular expression: long addresses and many
    /// wildcards stay quick.
    func testURLFilterIsLinear() {
        let address = "https://a.example/" + String(repeating: "a", count: 20000)
        let started = Date()
        XCTAssertEqual(ExtensionFetch.urlFilterMatches(String(repeating: "*a", count: 200) + "b", address, caseSensitive: false), false)
        XCTAssertEqual(ExtensionFetch.urlFilterMatches("||example^*aaa", address, caseSensitive: false), true)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertEqual(ExtensionFetch.urlFilterMatches("||ÉXAMPLE.com^", "https://www.éxample.com/", caseSensitive: false), true)
    }

    /// Every way an address can name this Mac.
    func testLoopbackHosts() throws {
        for host in ["localhost", "LOCALHOST.", "app.localhost", "127.0.0.1", "127.0.0.1.", "127.1", "127.255.255.254", "2130706433",
                     "0.0.0.0", "0", "::1", "[::1]", "::", "[::]", "::ffff:127.0.0.1", "[::ffff:7f00:1]", "0:0:0:0:0:0:0:1"] {
            XCTAssertTrue(ExtensionFetch.loopbackHost(host), host)
        }
        for host in ["example.com", "localhost.example.com", "128.0.0.1", "10.0.0.1", "::2", "::ffff:10.0.0.1", "2001:db8::1", "notlocalhost"] {
            XCTAssertFalse(ExtensionFetch.loopbackHost(host), host)
        }
        XCTAssertTrue(ExtensionFetch.loopback(try url("http://127.0.0.2:8080/")))
        XCTAssertFalse(ExtensionFetch.loopback(try url("file://localhost/x")))
    }

    /// urlFilter over a huge address isn't tried; a slow one stops at the
    /// deadline and isn't tried again.
    func testURLFilterBounds() throws {
        let huge = try url("https://x.example/" + String(repeating: "a", count: 1_000_000))
        let rules = (1...500).map { rule($0, 1, "modifyHeaders", setA, ["urlFilter": String(repeating: "*a", count: 2000) + "b"]) }
        var started = Date()
        XCTAssertEqual(ExtensionFetch.headerChanges(rules, url: huge, method: "GET")?.isEmpty, true)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1, "over 8 KB: not tried")

        // The matcher's worst: one `*`, then a long literal run that almost
        // matches everywhere — address × pattern steps.
        let filter = "*" + String(repeating: "a", count: 4000) + "b"
        let address = "https://x.example/" + String(repeating: "a", count: 8000)
        _ = ExtensionFetch.urlFilterMatches("a", "https://x.example/a", caseSensitive: false)   // warm up
        started = Date()
        XCTAssertNil(ExtensionFetch.urlFilterMatches(filter, address, caseSensitive: false, deadline: Date().addingTimeInterval(0.02)))
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.3, "stopped at the deadline")
        let one = [rule(1, 1, "modifyHeaders", setA, ["urlFilter": filter])]
        XCTAssertNil(ExtensionFetch.headerChanges(one, url: try url(address), method: "GET", deadline: Date().addingTimeInterval(0.05)))
        XCTAssertTrue(ExtensionFetch.tooSlow("url:" + filter))
        started = Date()
        XCTAssertEqual(ExtensionFetch.headerChanges(one, url: try url(address), method: "GET")?.isEmpty, true)
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.05, "not tried again")
    }

    /// One extension's matching runs one at a time: work given up on holds
    /// a single thread, and past a few waiting nothing more is queued.
    func testOneLanePerExtension() async {
        let id = "test-lane"
        nonisolated(unsafe) var running = 0, most = 0
        let lock = NSLock()
        let work: @Sendable () -> Int = {
            lock.lock(); running += 1; most = max(most, running); lock.unlock()
            Thread.sleep(forTimeInterval: 0.3)
            lock.lock(); running -= 1; lock.unlock()
            return 1
        }
        let started = Date()
        async let a = ExtensionFetch.within(0.05, lane: id, work)
        async let b = ExtensionFetch.within(0.05, lane: id, work)
        async let c = ExtensionFetch.within(0.05, lane: id, work)
        let results = await [a, b, c]
        XCTAssertEqual(results.compactMap { $0 }.count, 0, "all given up at the budget")
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.5)
        XCTAssertLessThanOrEqual(ExtensionFetch.waiting(for: id), 4)
        for _ in 0..<40 where ExtensionFetch.waiting(for: id) > 0 { try? await Task.sleep(for: .milliseconds(100)) }
        lock.lock(); let peak = most; lock.unlock()
        XCTAssertEqual(peak, 1, "never two at once")
        // A full lane takes nothing more.
        for _ in 0..<4 { Task { _ = await ExtensionFetch.within(0.01, lane: id) { Thread.sleep(forTimeInterval: 0.5); return 0 } } }
        try? await Task.sleep(for: .milliseconds(50))
        let refused = Date()
        let extra = await ExtensionFetch.within(5, lane: id) { 9 }
        XCTAssertNil(extra)
        XCTAssertLessThan(Date().timeIntervalSince(refused), 0.1, "refused at once")
    }

    /// Each redirect starts again from the headers the request was given:
    /// what a rule set or added for an earlier address neither follows nor
    /// adds up, and once across origins only what follows goes, Origin null.
    func testRedirectStartsFromTheGivenHeaders() throws {
        let given = ["Origin": "webkit-extension://x", "X-Page": "1", "Accept": "text/plain"]
        var next = URLRequest(url: try url("https://api.example.com/finish"))
        next.setValue("1, more, more", forHTTPHeaderField: "X-Added")
        next.setValue("set-for-start", forHTTPHeaderField: "X-Start")
        let same = ExtensionFetch.rebuilt(next, from: given, crossed: false)
        XCTAssertEqual(same.allHTTPHeaderFields, given)
        let across = ExtensionFetch.rebuilt(next, from: given, crossed: true)
        XCTAssertEqual(across.allHTTPHeaderFields, ["Origin": "null", "Accept": "text/plain"])

        let append = [rule(1, 1, "modifyHeaders", [["header": "X-Added", "operation": "append", "value": "more"]])]
        var hop = ExtensionFetch.rebuilt(next, from: given, crossed: false)
        ExtensionFetch.apply(ExtensionFetch.headerChanges(append, url: try url("https://api.example.com/finish"), method: "GET") ?? [], to: &hop)
        XCTAssertEqual(hop.value(forHTTPHeaderField: "X-Added"), "more", "once, not once per hop")
    }
}
