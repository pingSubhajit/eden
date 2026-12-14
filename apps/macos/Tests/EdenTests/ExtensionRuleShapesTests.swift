import JavaScriptCore
import XCTest
@testable import Eden

/// The shapes of an extension's request rules the shim puts into the ones
/// WebKit takes: a redirect's groups kept through a split, a pattern pinned
/// to the host it names, `\d`, `\w` and counts written out, and a frame's
/// own request split off its initiator rule. Each piece is cut out of the
/// shim and run on its own.
@available(macOS 15.4, *)
final class ExtensionRuleShapesTests: XCTestCase {
    /// The shim between two markers, evaluated in a fresh context.
    private func context(from start: String, to end: String) throws -> JSContext {
        let script = ExtensionShims.script
        let from = try XCTUnwrap(script.range(of: start))
        let to = try XCTUnwrap(script.range(of: end, range: from.upperBound..<script.endIndex))
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(String(script[from.lowerBound..<to.lowerBound]))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func json(_ js: JSContext, _ expression: String) throws -> Any? {
        let out = try XCTUnwrap(js.evaluateScript("JSON.stringify(\(expression))")?.toString())
        XCTAssertNil(js.exception?.toString())
        guard out != "null", out != "undefined" else { return nil }
        return try JSONSerialization.jsonObject(with: Data(out.utf8), options: [.fragmentsAllowed])
    }

    private func text(_ value: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
    }

    // MARK: - redirect groups

    private func expand(_ pattern: String) throws -> (patterns: [String], renumbered: Bool)? {
        let js = try context(from: "const expandRegex = ", to: "// The rules made from one are kept out of sight")
        js.setObject(pattern, forKeyedSubscript: "pattern" as NSString)
        guard let value = try json(js, "(() => { const p = expandRegex(pattern); return p && { patterns: [...p], renumbered: !!p.groupsInChoices }; })()") as? [String: Any]
        else { return nil }
        return (value["patterns"] as? [String] ?? [], value["renumbered"] as? Bool ?? false)
    }

    /// The substitution `numbered` gives a redirect over `pattern`'s pieces,
    /// or nil when the rule would be left whole.
    private func numbered(_ pattern: String, _ substitution: String) throws -> String? {
        let js = try context(from: "const expandRegex = ", to: "// The rules made from one are kept out of sight")
        js.setObject(pattern, forKeyedSubscript: "pattern" as NSString)
        js.setObject(substitution, forKeyedSubscript: "substitution" as NSString)
        let out = js.evaluateScript("""
            (() => { const p = expandRegex(pattern); if (!p) return "none";
              const r = numbered({ action: { redirect: { regexSubstitution: substitution } } }, p);
              return r ? r.action.redirect.regexSubstitution : "none"; })()
            """)?.toString()
        XCTAssertNil(js.exception?.toString())
        return out == "none" ? nil : out
    }

    func testChoicesKeepTheirBrackets() throws {
        let out = try XCTUnwrap(try expand(#"^https?://example\.(com|org)/(.*)"#))
        XCTAssertEqual(out.patterns, [#"^https?://example\.(com)/(.*)"#, #"^https?://example\.(org)/(.*)"#])
        XCTAssertFalse(out.renumbered, "\\2 still names the path")
    }

    /// `(?:www\.)?` comes back as `(www\.)?`: a group more, remembered by
    /// number, so a redirect's `\1` and `\2` are moved past it.
    func testAnOptionalUncountedGroupIsNumbered() throws {
        let out = try XCTUnwrap(try expand(#"^https?://(?:www\.)?example\.(com|org)/(.*)"#))
        XCTAssertEqual(out.patterns.first, #"^https?://(www\.)?example\.(com)/(.*)"#)
        XCTAssertFalse(out.renumbered)
        XCTAssertEqual(try numbered(#"^https?://(?:www\.)?example\.(com|org)/(.*)"#, #"https://\1.example/\2"#), #"https://\2.example/\3"#)
    }

    /// A cover-swapping rule's \3 and \4 come after its optional part.
    func testGroupsAfterAnOptionalPartAreMovedPastIt() throws {
        let pattern = #"^https://i[19]?\.img\.example/(vi|vi_webp)/([^/]+)/(?:default|hqdefault|mqdefault)(?:_custom_[0-9]+)?\.(jpg|webp)(.*)"#
        XCTAssertEqual(try numbered(pattern, #"https://i.img.example/\1/\2/hq1.\3\4"#), #"https://i.img.example/\1/\2/hq1.\4\5"#)
    }

    /// `(?:(a))?`: the group added wraps the pattern's own first group, so
    /// it comes before it and `\1` moves too.
    func testAGroupAddedAroundAnotherComesBeforeIt() throws {
        let out = try XCTUnwrap(try expand(#"^x(?:(a)b)?/(c|d)"#))
        XCTAssertEqual(out.patterns.first, #"^x((a)b)?/(c)"#)
        XCTAssertEqual(try numbered(#"^x(?:(a)b)?/(c|d)"#, #"\1-\2"#), #"\2-\3"#)
    }

    /// An optional part in only one of the choices: the pieces count
    /// differently, so a redirect that counts is left whole.
    func testAnOptionalPartInsideAChoiceLeavesTheRuleWhole() throws {
        let out = try XCTUnwrap(try expand(#"^(?:p(?:q)?|r)/(z)"#))
        XCTAssertTrue(out.renumbered)
    }

    /// Past \9, or a backslash written out (`\\1`), as before.
    func testPastNineIsLeftWholeAndAWrittenBackslashIsText() throws {
        XCTAssertNil(try numbered(#"^(?:a)?(b)(c)(d)(e)(f)(g)(h)(i)(j)(k|l)"#, #"\9"#))
        XCTAssertEqual(try numbered(#"^(?:a)?(b|c)"#, #"\\1\1"#), #"\\1\2"#)
    }

    // MARK: - a pattern pinned to its site

    /// pinToSite on a rule → its condition as it comes back, or nil where
    /// the rule is left as it was.
    private func pin(_ pattern: String, _ sites: [String],
                     substitution: String? = #"https://scripts.example/install#url=\0"#) throws -> [String: Any]? {
        let js = try context(from: "const pinToSite = ", to: "const mendRule = ")
        let action: [String: Any] = substitution.map { ["type": "redirect", "redirect": ["regexSubstitution": $0]] } ?? ["type": "block"]
        let rule: [String: Any] = ["id": 4, "priority": 3, "action": action,
                                   "condition": ["regexFilter": pattern, "requestDomains": sites, "requestMethods": ["get"], "resourceTypes": ["main_frame"]]]
        js.setObject(try text(rule), forKeyedSubscript: "rule" as NSString)
        guard let value = try json(js, "pinToSite(JSON.parse(rule))") as? [String: Any] else { return nil }
        XCTAssertEqual((value["action"] as? [String: Any])?["redirect"] as? [String: String], substitution.map { ["regexSubstitution": $0] },
                       "the redirect is untouched")
        return value["condition"] as? [String: Any]
    }

    /// A userscript manager's rule for a script site's install links.
    func testARuleNamingAListedHostLetsGoOfItsList() throws {
        let condition = try XCTUnwrap(try pin(##"^https?://update.scripts\.example/(?:[^/]+/)?scripts/([^/-]+).*/.*\.user\.js(?:$|\?|\#)"##,
                                              ["scripts.example", "update.scripts.example"]))
        XCTAssertNil(condition["requestDomains"])
        XCTAssertEqual(condition["regexFilter"] as? String, ##"^https?://update\.scripts\.example/(?:[^/]+/)?scripts/([^/-]+).*/.*\.user\.js(?:$|\?|\#)"##,
                       "the bare dot no longer matches any character; nothing else changes")
        XCTAssertEqual(condition["resourceTypes"] as? [String], ["main_frame"])
        XCTAssertEqual(condition["requestMethods"] as? [String], ["get"])
    }

    func testAHostUnderAListedSiteCounts() throws {
        let condition = try XCTUnwrap(try pin(#"^https?://www\.pure\.example/.*\.user\.js"#, ["pure.example"]))
        XCTAssertEqual(condition["regexFilter"] as? String, #"^https?://www\.pure\.example/.*\.user\.js"#)
        let escaped = try XCTUnwrap(try pin(#"^(?:https?|ftp):\/\/code\.example\/.*\.user\.js"#, ["code.example"]))
        XCTAssertNil(escaped["requestDomains"])
        let port = try XCTUnwrap(try pin(#"^https?://scripts.example:8080/x"#, ["scripts.example"]))
        XCTAssertEqual(port["regexFilter"] as? String, #"^https?://scripts\.example:8080/x"#, "the port stays as written")
    }

    /// The list still matters: a host it doesn't name, one that only ends
    /// in a listed name, or one that isn't written out keeps the rule as it
    /// was, which is then left out.
    func testAHostTheListDoesntNameKeepsTheRule() throws {
        XCTAssertNil(try pin(#"^https?://example\.com/.*\.user\.js"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://notscripts\.example/.*\.user\.js"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://(([^\.]+).pages\.example)/(.*)\.user\.js"#, ["pages.example"]))
        XCTAssertNil(try pin(#"^https?://.*\.scripts\.example/x"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://scripts\.example:[0-9]+/x"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://scripts.?example/x"#, ["scripts.example"]))
        // Nothing past the named host: an alternative outside a group, a
        // slash made optional or repeated.
        XCTAssertNil(try pin(#"^https?://scripts.example/x|https?://bank\.com/"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://scripts.example/[]|https?://bank\.com/"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://scripts.example/?evil\.com/"#, ["scripts.example"]))
        XCTAssertNil(try pin(#"^https?://scripts.example/*evil\.com/"#, ["scripts.example"]))
        XCTAssertNotNil(try pin(##"^https?://scripts.example/(?:a|b)\.user\.js(?:$|\?|\#)"##, ["scripts.example"]), "inside a group is fine")
    }

    /// A long host that never ends in a slash is turned down at once.
    func testALongHostDoesntHang() throws {
        let start = Date()
        XCTAssertNil(try pin("^https://" + String(repeating: "a", count: 4000) + "!", ["scripts.example"]))
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    /// A pattern opening on a listed site is pinned to it as the host.
    func testAPatternOpeningOnASiteIsPinned() throws {
        let condition = try XCTUnwrap(try pin(#"\.site\.com\/ads\.js"#, ["site.com"], substitution: nil))
        XCTAssertEqual(condition["regexFilter"] as? String, #"^[^:\/?#]+:\/\/[^\/?#]*\.site\.com\/ads\.js"#)
        XCTAssertNil(try pin(#"\.site\.com\/ads\.js"#, ["site.com"]), "with a substitution, the group it adds would renumber \\1")
    }

    // MARK: - patterns written out

    private func widen(_ pattern: String, numbered: Bool = false) throws -> String? {
        let js = try context(from: "const widen = ", to: "const pinToSite = ")
        js.setObject(pattern, forKeyedSubscript: "pattern" as NSString)
        js.setObject(numbered, forKeyedSubscript: "numbered" as NSString)
        let out = js.evaluateScript("widen(pattern, numbered)")?.toString()
        XCTAssertNil(js.exception?.toString())
        return out
    }

    func testClassEscapesAndCountsAreWrittenOut() throws {
        XCTAssertEqual(try widen(#"^https://x\.example/\d+/\w*"#), #"^https://x\.example/[0-9]+/[A-Za-z0-9_]*"#)
        XCTAssertEqual(try widen(#"[\w-%]"#), #"[A-Za-z0-9_%-]"#, "the hyphen goes last, where it is a hyphen again")
        XCTAssertEqual(try widen("a{3,}"), "aaa+")
        XCTAssertEqual(try widen("a{2,4}"), "aaa?a?")
        XCTAssertEqual(try widen("(ab){2}", numbered: true), "(ab){2}", "a substitution reads its groups by number")
        XCTAssertEqual(try widen("(ab){2}"), "(ab)(ab)")
        XCTAssertEqual(try widen("a{1,40}"), "a{1,40}", "over 16 is left as it was")
        XCTAssertEqual(try widen(#"\x41{2}"#), #"\x41\x41"#, "an escape is one atom however long")
        XCTAssertEqual(try widen(#"\u0041{2}\cJ{2}"#), #"\u0041\u0041\cJ\cJ"#)
        XCTAssertEqual(try widen("(a{1,3}?)(.*)"), "(a{1,3}?)(.*)", "a lazy count is left as it was")
    }

    // MARK: - a frame's own request

    private func framePart(_ condition: [String: Any], frameId: Int? = nil) throws -> [String: Any]? {
        let js = try context(from: "const madeBase = ", to: "const rawGet = {}")
        js.setObject(try text(["id": 7, "action": ["type": "block"], "condition": condition]), forKeyedSubscript: "rule" as NSString)
        return try json(js, "framePart(JSON.parse(rule), \(frameId.map(String.init) ?? "null"))") as? [String: Any]
    }

    /// A rule's pieces with their frame parts split off, as the plain way
    /// gives them: [id, resource types, sites checked against the frame's
    /// page] for each.
    private func split(_ condition: [String: Any], pieces: [String]? = nil) throws -> [[Any]] {
        let js = try context(from: "const madeBase = ", to: "const rawGet = {}")
        js.setObject(try text(["id": 7, "action": ["type": "block"], "condition": condition]), forKeyedSubscript: "rule" as NSString)
        js.setObject(try text(pieces ?? []), forKeyedSubscript: "regexes" as NSString)
        let out = try json(js, """
            (() => { const r = JSON.parse(rule), list = JSON.parse(regexes);
              const pieces = list.length ? list.map((regexFilter, k) => ({ ...r, id: k ? madeBase + 7 * madeStride + k : 7, condition: { ...r.condition, regexFilter } })) : [r];
              return splitFrames(pieces, madeBaseOf(7), new Set()).map((p) => [p.id - (p.id > madeBase ? madeBase + 7 * madeStride : 0),
                p.condition.resourceTypes || null, p.condition.domains || p.condition.excludedDomains || null]); })()
            """)
        return try XCTUnwrap(out as? [[Any]])
    }

    /// The frame part checks the sites against the page that holds the
    /// frame (domains); the rest stays as written, without frames.
    func testAFramesInitiatorBecomesItsPage() throws {
        let part = try XCTUnwrap(try framePart(["urlFilter": "||sign.example", "excludedInitiatorDomains": ["sign.example"]], frameId: 55))
        let rest = try XCTUnwrap(part["rest"] as? [String: Any]), frame = try XCTUnwrap(part["frame"] as? [String: Any])
        XCTAssertEqual(rest["id"] as? Int, 7)
        XCTAssertEqual((rest["condition"] as? [String: Any])?["excludedResourceTypes"] as? [String], ["main_frame", "sub_frame"])
        XCTAssertEqual((rest["condition"] as? [String: Any])?["excludedInitiatorDomains"] as? [String], ["sign.example"])
        let condition = try XCTUnwrap(frame["condition"] as? [String: Any])
        XCTAssertEqual(condition["resourceTypes"] as? [String], ["sub_frame"])
        XCTAssertEqual(condition["excludedDomains"] as? [String], ["sign.example"])
        XCTAssertNil(condition["excludedInitiatorDomains"])
        XCTAssertEqual(frame["id"] as? Int, 55)
        XCTAssertNil(try framePart(["urlFilter": "x", "initiatorDomains": ["a.example"]]), "no id for the frame part: left whole")
    }

    /// Every piece of a split regex has its frame part split off, under ids
    /// counted down from the rule's last, never meeting the pieces' own.
    func testEveryPieceGetsItsFramePart() throws {
        let condition: [String: Any] = ["initiatorDomains": ["a.example"], "resourceTypes": ["script", "sub_frame"]]
        let pieces = try split(condition, pieces: ["^https://a\\.example/", "^https://b\\.example/"])
        XCTAssertEqual(try text(pieces), #"[[7,["script"],null],[31,["sub_frame"],["a.example"]],[1,["script"],null],[30,["sub_frame"],["a.example"]]]"#)
        XCTAssertEqual(try text(try split(condition)), #"[[7,["script"],null],[31,["sub_frame"],["a.example"]]]"#)
        // Seventeen pieces: the last two's frame ids would meet pieces' own.
        let many = try split(condition, pieces: (0..<17).map { "^https://\($0)\\.example/" })
        XCTAssertEqual(many.count, 32, "fifteen split, the last two left whole")
    }

    /// A rule for frames alone stays one rule; one that names no frames, or
    /// already checks the page, isn't touched.
    func testOnlyFrameRulesAreSplit() throws {
        let alone = try XCTUnwrap(try framePart(["initiatorDomains": ["a.example"], "resourceTypes": ["sub_frame"]]))
        XCTAssertTrue(alone["rest"] is NSNull || alone["rest"] == nil)
        XCTAssertEqual((alone["frame"] as? [String: Any])?["id"] as? Int, 7)
        XCTAssertNil(try framePart(["initiatorDomains": ["a.example"], "resourceTypes": ["script"]], frameId: 55))
        XCTAssertNil(try framePart(["initiatorDomains": ["a.example"], "domains": ["b.example"]], frameId: 55))
        XCTAssertNil(try framePart(["urlFilter": "x"], frameId: 55))
    }

    /// A rule left out for its response's headers, with sites and no
    /// pattern, is left out alone: the rest of its batch loads.
    func testARuleWithNoPatternIsntPinned() throws {
        let js = try context(from: "const pinToSite = ", to: "const mendRule = ")
        XCTAssertEqual(js.evaluateScript("""
            String(pinToSite({ id: 1, action: { type: "block" }, condition: { urlFilter: "||a.example", requestDomains: ["a.example"],
              responseHeaders: [{ header: "x-a" }] } }))
            """)?.toString(), "null")
        XCTAssertNil(js.exception?.toString())
    }

    // MARK: - a manifest's header rules

    /// A manifest's rulesets give their header rules, and apart, their
    /// allow rules, the highest first, from whichever ruleset holds them.
    func testStaticHeaderAndAllowRules() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-static-headers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let headers: [[String: Any]] = [
            ["id": 1, "priority": 1, "action": ["type": "modifyHeaders", "requestHeaders": [["header": "Origin", "operation": "set", "value": "https://www.example.com"]]], "condition": ["requestDomains": ["example.com"]]],
            ["id": 2, "priority": 2, "action": ["type": "allow"], "condition": ["urlFilter": "||example.com/open"]],
            ["id": 3, "priority": 1, "action": ["type": "block"], "condition": ["urlFilter": "||ads.example"]],
        ]
        let allows: [[String: Any]] = [
            ["id": 8, "priority": 3, "action": ["type": "allow"], "condition": ["urlFilter": "||example.com/x"]],
            ["id": 9, "priority": 1, "action": ["type": "block"], "condition": ["urlFilter": "||ads.example"]],
        ]
        try JSONSerialization.data(withJSONObject: headers).write(to: folder.appendingPathComponent("rules.json"))
        try JSONSerialization.data(withJSONObject: allows).write(to: folder.appendingPathComponent("blocks.json"))
        let manifest: [String: Any] = ["declarative_net_request": ["rule_resources": [
            ["id": "rules", "enabled": true, "path": "rules.json"],
            ["id": "blocks", "enabled": true, "path": "blocks.json"],
            ["id": "outside", "enabled": true, "path": "../rules.json"],
        ]]]
        let sets = ExtensionShims.staticHeaderRules(manifest, in: folder)
        XCTAssertEqual(Array(sets.keys), ["rules"])
        XCTAssertEqual(sets["rules"]?.compactMap { $0["id"] as? Int }, [1])
        let allowed = ExtensionShims.staticAllowRules(manifest, in: folder)
        XCTAssertEqual(allowed["rules"]?.compactMap { $0["id"] as? Int }, [2])
        XCTAssertEqual(allowed["blocks"]?.compactMap { $0["id"] as? Int }, [8], "an allow rule in another ruleset counts too")
    }

    /// A redirect whose pattern has a lazy count is left whole: written
    /// out, the count would take as much as it could and move its groups.
    func testALazyCountLeavesACountingRedirectWhole() throws {
        let out = try XCTUnwrap(try expand(#"^https://source\.example/(a{1,3}?)(.*)$"#))
        XCTAssertTrue(out.renumbered)
        XCTAssertFalse(try XCTUnwrap(try expand(#"^https://source\.example/(a{1,3})(.*)$"#)).renumbered)
    }
}
