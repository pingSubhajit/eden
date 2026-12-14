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
    private func launch() throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("""
        const fixture = recoveryFixture(false);
        const webkit = { dynamic: \(dynamic), session: [], compiles: 0, given: false, kept: false };
        const copy = (rules) => JSON.parse(JSON.stringify(rules));
        const update = (list) => async (options = {}) => {
          const gone = new Set(options.removeRuleIds || []);
          webkit[list] = webkit[list].filter((r) => !gone.has(r.id)).concat(copy(options.addRules || []));
          webkit.compiles++;
        };
        fixture.root.chrome.declarativeNetRequest = {
          getDynamicRules: async () => copy(webkit.dynamic), updateDynamicRules: update("dynamic"),
          getSessionRules: async () => copy(webkit.session), updateSessionRules: update("session"),
        };
        const answer = fixture.runtime.sendNativeMessage;
        fixture.runtime.sendNativeMessage = (application, message) => {
          if (message.api !== "dnr.session") return answer(application, message);
          const [say, any] = message.args;
          if (say === "state") return Promise.resolve({ value: { given: webkit.given, age: 0, spilled: false } });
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
        js.evaluateScript("globalThis.done = false; (async () => { \(source) })().then(() => { done = true; }, (e) => { globalThis.failed = String(e); done = true; });")
        for _ in 0..<200 where js.evaluateScript("done")?.toBool() != true { js.evaluateScript("void 0") }
        XCTAssertEqual(js.evaluateScript("done")?.toBool(), true)
        XCTAssertTrue(js.evaluateScript("globalThis.failed")?.isUndefined ?? false, js.evaluateScript("globalThis.failed")?.toString() ?? "")
        XCTAssertNil(js.exception?.toString())
    }

    private func quit(_ js: JSContext) {
        dynamic = js.evaluateScript("JSON.stringify(webkit.dynamic)")?.toString() ?? "[]"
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
