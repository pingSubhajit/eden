import JavaScriptCore
import XCTest
@testable import Eden

/// Session rules kept from one launch to the next as hidden dynamic ones,
/// so a blocker that gives the same set again at each start has WebKit
/// compile nothing.
@available(macOS 15.4, *)
final class ExtensionSessionRulesTests: XCTestCase {
    /// What WebKit keeps between launches: the dynamic rules alone.
    private var dynamic = "[]"

    /// The extension's background in a fresh launch: WebKit's rule APIs
    /// counted, its dynamic rules carried over, its session rules empty,
    /// and Eden's side of dnr.session as Extensions keeps it.
    /// `sharing`: another context of the same extension in this launch,
    /// whose rules and whose word from Eden this one shares.
    private func launch(limit: Int = 30000, sharing: JSContext? = nil) throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext(virtualMachine: sharing?.virtualMachine ?? JSVirtualMachine()))
        if let sharing { js.setObject(sharing.objectForKeyedSubscript("rulesState"), forKeyedSubscript: "shared" as NSString) }
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("""
        const fixture = recoveryFixture(false);
        const webkit = globalThis.shared || { dynamic: \(dynamic), session: [], compiles: 0, given: false, kept: \(keeps),
          spilled: false, holder: null, limit: \(limit) };
        // Under a name of its own: the harness's global `webkit` is another.
        globalThis.rulesState = webkit;
        const copy = (rules) => JSON.parse(JSON.stringify(rules));
        // WebKit answers a moment later, as it does, so two contexts' calls
        // can cross.
        const later = () => new Promise((go) => fixture.timers.push({ callback: go, delay: 0 }));
        const update = (list) => async (options = {}) => {
          await later();
          const gone = new Set(options.removeRuleIds || []);
          const next = webkit[list].filter((r) => !gone.has(r.id)).concat(copy(options.addRules || []));
          if (list === "dynamic" && next.length > webkit.limit) throw new Error("Too many rules");
          webkit[list] = next;
          webkit.compiles++;
        };
        fixture.root.chrome.declarativeNetRequest = {
          getDynamicRules: async () => { await later(); return copy(webkit.dynamic); }, updateDynamicRules: update("dynamic"),
          getSessionRules: async () => { await later(); return copy(webkit.session); }, updateSessionRules: update("session"),
        };
        const answer = fixture.runtime.sendNativeMessage;
        fixture.runtime.sendNativeMessage = (application, message) => {
          if (message.api !== "dnr.session") return answer(application, message);
          const [say, any] = message.args;
          if (say === "state") return Promise.resolve({ value: { given: webkit.given, age: 0, spilled: webkit.spilled, kept: webkit.kept } });
          if (say === "lock") {
            const free = webkit.holder === null || webkit.holder === any;
            if (free) webkit.holder = any;
            return Promise.resolve({ value: free });
          }
          if (say === "unlock") { if (webkit.holder === any) webkit.holder = null; return Promise.resolve({ value: true }); }
          if (say === "spilled") webkit.spilled = true;
          if (say === "given") webkit.given = true;
          if (say === "given" || say === "kept") webkit.kept = any;
          return Promise.resolve({ value: null });
        };
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__EDEN_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private let rules = """
    [{ id: 1, priority: 1, action: { type: "block" }, condition: { urlFilter: "||ads.example^", resourceTypes: ["script"] } },
     { id: 2, priority: 1, action: { type: "block" }, condition: { regexFilter: "^https://(a|b)\\\\.example/", resourceTypes: ["image"] } }]
    """

    private func run(_ js: JSContext, _ source: String) {
        run([(js, source)])
    }

    /// Each source started in its context at once, then every context's
    /// timers run until all are done.
    private func run(_ calls: [(JSContext, String)]) {
        for (js, source) in calls {
            js.evaluateScript("globalThis.done = false; (async () => { \(source) })().then(() => { done = true; }, (e) => { globalThis.failed = String(e); done = true; });")
        }
        for _ in 0..<2000 where calls.contains(where: { $0.0.evaluateScript("done")?.toBool() != true }) {
            for (js, _) in calls { js.evaluateScript("fixture.timers.splice(0).forEach((t) => t.callback());") }
        }
        for (js, _) in calls {
            XCTAssertEqual(js.evaluateScript("done")?.toBool(), true)
            XCTAssertTrue(js.evaluateScript("globalThis.failed")?.isUndefined ?? false, js.evaluateScript("globalThis.failed")?.toString() ?? "")
            XCTAssertNil(js.exception?.toString())
        }
    }

    /// What WebKit and Eden carry to the next launch: the dynamic rules,
    /// and whether Eden keeps any.
    private var keeps = false

    private func quit(_ js: JSContext) {
        dynamic = js.evaluateScript("JSON.stringify(webkit.dynamic)")?.toString() ?? "[]"
        keeps = js.evaluateScript("webkit.kept")?.toBool() ?? false
    }

    func testTheSameSetGivenAtTheNextLaunchCompilesNothing() throws {
        let first = try launch()
        run(first, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });")
        XCTAssertEqual(first.evaluateScript("webkit.compiles")?.toInt32(), 1)
        XCTAssertEqual(first.evaluateScript("webkit.session.length")?.toInt32(), 0, "kept, not plain")
        XCTAssertEqual(first.evaluateScript("webkit.kept")?.toBool(), true)
        // The extension sees its session rules, and none of them as dynamic.
        run(first, "globalThis.session = await chrome.declarativeNetRequest.getSessionRules(); globalThis.dyn = await chrome.declarativeNetRequest.getDynamicRules();")
        XCTAssertEqual(first.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[1,2]")
        XCTAssertEqual(first.evaluateScript("dyn.length")?.toInt32(), 0)
        quit(first)

        let second = try launch()
        // At launch its session reads as empty, as Chrome's does.
        run(second, "globalThis.session = await chrome.declarativeNetRequest.getSessionRules();")
        XCTAssertEqual(second.evaluateScript("session.length")?.toInt32(), 0)
        run(second, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });")
        XCTAssertEqual(second.evaluateScript("webkit.compiles")?.toInt32(), 0)
        run(second, "globalThis.session = await chrome.declarativeNetRequest.getSessionRules();")
        XCTAssertEqual(second.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[1,2]")
    }

    /// A kept rule for frames that names their initiator: its frame part is
    /// split off as it is kept, checked against the page, and the same set
    /// given at the next launch still compiles nothing.
    func testAKeptFrameRuleIsSplitOnceAndStaysKept() throws {
        let frames = """
        [{ id: 3, priority: 1, action: { type: "block" },
           condition: { urlFilter: "||sign.example^", excludedInitiatorDomains: ["sign.example"], resourceTypes: ["script", "sub_frame"] } },
         { id: 4, priority: 1, action: { type: "block" },
           condition: { urlFilter: "||frames.example^", initiatorDomains: ["a.example"], resourceTypes: ["sub_frame"] } }]
        """
        let first = try launch()
        run(first, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(frames) });")
        XCTAssertEqual(first.evaluateScript("webkit.compiles")?.toInt32(), 1)
        XCTAssertEqual(first.evaluateScript("""
            JSON.stringify(webkit.dynamic.map((r) => [r.id - 2000000000, r.condition.resourceTypes, r.condition.excludedDomains || r.condition.domains || null,
              r.condition.excludedInitiatorDomains || r.condition.initiatorDomains || null]))
            """)?.toString(),
            #"[[96,["script"],null,["sign.example"]],[127,["sub_frame"],["sign.example"],null],[128,["sub_frame"],["a.example"],null]]"#)
        run(first, "globalThis.session = await chrome.declarativeNetRequest.getSessionRules();")
        XCTAssertEqual(first.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[3,4]", "the frame part stays out of sight")
        // Read back as written, so a rule read and given again keeps its frames.
        XCTAssertEqual(first.evaluateScript("""
            JSON.stringify(session.sort((a, b) => a.id - b.id).map((r) => [r.condition.resourceTypes, r.condition.excludedInitiatorDomains || r.condition.initiatorDomains]))
            """)?.toString(), #"[[["script","sub_frame"],["sign.example"]],[["sub_frame"],["a.example"]]]"#)
        quit(first)

        let second = try launch()
        run(second, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(frames) });")
        XCTAssertEqual(second.evaluateScript("webkit.compiles")?.toInt32(), 0)
    }

    /// A dynamic rule for frames read back and given again keeps its frame
    /// part: nothing of it is lost on the way round.
    func testADynamicFrameRuleReadAndGivenAgainKeepsItsFrames() throws {
        let js = try launch()
        run(js, """
        await chrome.declarativeNetRequest.updateDynamicRules({ addRules: [{ id: 5, priority: 1, action: { type: "block" },
          condition: { urlFilter: "||x.example^", initiatorDomains: ["a.example"], resourceTypes: ["script", "sub_frame"] } }] });
        const [rule] = await chrome.declarativeNetRequest.getDynamicRules();
        globalThis.read = rule;
        await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds: [5], addRules: [rule] });
        """)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(read.condition.resourceTypes)")?.toString(), #"["script","sub_frame"]"#)
        XCTAssertEqual(js.evaluateScript("""
            JSON.stringify(webkit.dynamic.map((r) => [r.id > 1000000000 ? r.id - 1000000000 - 5 * 32 : r.id, r.condition.resourceTypes, r.condition.domains || null]))
            """)?.toString(), #"[[5,["script"],null],[31,["sub_frame"],["a.example"]]]"#)
    }

    func testClearingRulesOneByOneBeforeTheSetCompilesNothing() throws {
        let first = try launch()
        run(first, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });")
        quit(first)

        let second = try launch()
        run(second, """
        await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [1] });
        await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [2] });
        await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });
        """)
        XCTAssertEqual(second.evaluateScript("webkit.compiles")?.toInt32(), 0)
    }

    func testAChangedSetCompilesOnceAndARuleTakenAwayGoes() throws {
        let first = try launch()
        run(first, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });")
        quit(first)

        let second = try launch()
        run(second, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules).slice(0, 1) });")
        XCTAssertEqual(second.evaluateScript("webkit.compiles")?.toInt32(), 1)
        run(second, "globalThis.session = await chrome.declarativeNetRequest.getSessionRules();")
        XCTAssertEqual(second.evaluateScript("JSON.stringify(session.map((r) => r.id))")?.toString(), "[1]")
        run(second, "await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [1] });")
        XCTAssertEqual(second.evaluateScript("webkit.dynamic.length")?.toInt32(), 0)
        XCTAssertEqual(second.evaluateScript("webkit.kept")?.toBool(), false)
    }

    /// The worker giving the set again while one of the extension's pages
    /// adds a rule: each sees what the other did, and both rules stay.
    func testTwoContextsChangingRulesAtOnceKeepBoth() throws {
        let first = try launch()
        run(first, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules).slice(0, 1) });")
        quit(first)

        let worker = try launch()
        let page = try launch(sharing: worker)
        run([
            (worker, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules).slice(0, 1) });"),
            (page, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules).slice(1) });"),
        ])
        run(worker, "globalThis.session = await chrome.declarativeNetRequest.getSessionRules();")
        XCTAssertEqual(worker.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[1,2]")
        XCTAssertEqual(worker.evaluateScript("webkit.holder")?.isNull, true, "the turn is given back")
    }

    /// No room for this launch's set as dynamic rules: it goes in as plain
    /// session rules, and last launch's kept ones go rather than stay in
    /// force, hidden, beside it.
    func testASetWithNoRoomLeavesNothingOfLastLaunchBehind() throws {
        let first = try launch()
        run(first, "await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules).slice(0, 1) });")
        quit(first)

        let second = try launch(limit: 2)
        run(second, """
        await chrome.declarativeNetRequest.updateSessionRules({ addRules: [
          { id: 5, priority: 1, action: { type: "block" }, condition: { urlFilter: "a" } },
          { id: 6, priority: 1, action: { type: "block" }, condition: { urlFilter: "b" } },
          { id: 7, priority: 1, action: { type: "block" }, condition: { urlFilter: "c" } }] });
        globalThis.session = await chrome.declarativeNetRequest.getSessionRules();
        """)
        XCTAssertEqual(second.evaluateScript("webkit.dynamic.length")?.toInt32(), 0, "last launch's rule is gone")
        XCTAssertEqual(second.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[5,6,7]")
        XCTAssertEqual(second.evaluateScript("webkit.kept")?.toBool(), false)
    }

    /// An extension free to use any id: its own dynamic rule in the range
    /// kept rules use is never hidden or taken away, at this launch or the
    /// next, and what was kept gives way to it.
    func testTheExtensionsOwnRuleInTheKeptRangeStaysItsOwn() throws {
        let own = "{ id: 2000000032, priority: 1, action: { type: \"block\" }, condition: { urlFilter: \"mine\" } }"
        let first = try launch()
        run(first, """
        await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });
        await chrome.declarativeNetRequest.updateDynamicRules({ addRules: [\(own)] });
        await chrome.declarativeNetRequest.updateSessionRules({ removeRuleIds: [2] });
        globalThis.dyn = await chrome.declarativeNetRequest.getDynamicRules();
        globalThis.session = await chrome.declarativeNetRequest.getSessionRules();
        """)
        XCTAssertEqual(first.evaluateScript("JSON.stringify(dyn.map((r) => r.id))")?.toString(), "[2000000032]")
        XCTAssertEqual(first.evaluateScript("JSON.stringify(session.map((r) => r.id))")?.toString(), "[1]",
                       "what was kept went back to being session rules")
        XCTAssertEqual(first.evaluateScript("webkit.kept")?.toBool(), false)
        quit(first)

        let second = try launch()
        run(second, """
        globalThis.dyn = await chrome.declarativeNetRequest.getDynamicRules();
        await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });
        globalThis.after = await chrome.declarativeNetRequest.getDynamicRules();
        globalThis.session = await chrome.declarativeNetRequest.getSessionRules();
        """)
        XCTAssertEqual(second.evaluateScript("JSON.stringify(dyn.map((r) => r.id))")?.toString(), "[2000000032]")
        XCTAssertEqual(second.evaluateScript("JSON.stringify(after.map((r) => r.id))")?.toString(), "[2000000032]")
        XCTAssertEqual(second.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[1,2]")
    }

    /// Removing a dynamic rule by an id in the range removes no session rule.
    func testRemovingADynamicRuleNeverTakesASessionRule() throws {
        let js = try launch()
        run(js, """
        await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });
        await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds: [2000000032, 2000000064] });
        globalThis.session = await chrome.declarativeNetRequest.getSessionRules();
        """)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(session.map((r) => r.id).sort())")?.toString(), "[1,2]")
    }

    func testTheExtensionsOwnDynamicRulesStayItsOwn() throws {
        let js = try launch()
        run(js, """
        await chrome.declarativeNetRequest.updateSessionRules({ addRules: \(rules) });
        await chrome.declarativeNetRequest.updateDynamicRules({ addRules: [{ id: 7, action: { type: "block" }, condition: { urlFilter: "track" } }] });
        globalThis.dyn = await chrome.declarativeNetRequest.getDynamicRules();
        """)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(dyn.map((r) => r.id))")?.toString(), "[7]")
    }
}
