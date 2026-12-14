import JavaScriptCore
import XCTest
@testable import Eden

/// chrome.storage.session given back by a worker's shim after a restart Eden
/// made: what the worker sets, removes or clears is the worker's, never
/// written over by the old values, and its reads wait for what it had.
@available(macOS 15.4, *)
final class ExtensionSessionRestoreTests: XCTestCase {
    /// A stand-in storage area with the keeper over it; `answer(kept)` hands
    /// over what the browser kept, as the native call would.
    private func keeper(holding initial: String = "{}") throws -> JSContext {
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("""
        const timers = [];
        var setTimeout = (f) => { timers.push(f); };
        const data = \(initial);
        const area = {
          get: async (keys) => keys == null ? { ...data } : Object.fromEntries((Array.isArray(keys) ? keys : [keys]).filter((k) => k in data).map((k) => [k, data[k]])),
          set: async (items) => { for (const k of Object.keys(items)) Object.defineProperty(data, k, { value: items[k], enumerable: true, configurable: true, writable: true }); },
          remove: async (keys) => { for (const k of Array.isArray(keys) ? keys : [keys]) delete data[k]; },
          clear: async () => { for (const k of Object.keys(data)) delete data[k]; },
        };
        let answer;
        const asked = () => new Promise((done) => { answer = done; });
        const put = (target, key, value) => { target[key] = value; };
        const withLastError = (e, callback) => callback();
        (\(ExtensionShims.sessionKeeper))(area, asked, put, withLastError);
        """)
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func settle(_ js: JSContext) {
        for _ in 0..<20 { js.evaluateScript("void 0") }
    }

    func testWhatItHeldComesBackWithoutTouchingWhatIsThere() throws {
        let js = try keeper(holding: #"{ fresh: "here" }"#)
        js.evaluateScript(#"answer({ token: "old-token", fresh: "old" });"#)
        settle(js)
        XCTAssertEqual(js.evaluateScript("data.token")?.toString(), "old-token")
        XCTAssertEqual(js.evaluateScript("data.fresh")?.toString(), "here")
    }

    func testWhatTheWorkerSetsOrRemovesFirstIsTheWorkers() throws {
        let js = try keeper()
        js.evaluateScript(#"area.set({ token: "new-token" }); area.set({ other: 2 }); area.remove("other");"#)
        js.evaluateScript(#"answer({ token: "old-token", other: 1, kept: true });"#)
        settle(js)
        XCTAssertEqual(js.evaluateScript("data.token")?.toString(), "new-token")
        XCTAssertEqual(js.evaluateScript("'other' in data")?.toBool(), false, "removed by the worker, not brought back")
        XCTAssertEqual(js.evaluateScript("data.kept")?.toBool(), true)
    }

    func testKeysNamedLikeObjectsOwnComeBackToo() throws {
        let js = try keeper()
        js.evaluateScript(#"answer(JSON.parse('{"constructor": 1, "toString": 2, "__proto__": 3, "plain": 4}'));"#)
        settle(js)
        XCTAssertEqual(js.evaluateScript("Object.keys(data).sort().join(',')")?.toString(), "__proto__,constructor,plain,toString")
    }

    func testAClearStopsIt() throws {
        let js = try keeper()
        js.evaluateScript(#"area.clear(); answer({ token: "old-token" });"#)
        settle(js)
        XCTAssertEqual(js.evaluateScript("'token' in data")?.toBool(), false)
    }

    func testReadsWaitForIt() throws {
        let js = try keeper()
        js.evaluateScript("let read; area.get('token').then((r) => { read = r; });")
        settle(js)
        XCTAssertTrue(js.evaluateScript("read === undefined")?.toBool() ?? false, "not before it is given back")
        js.evaluateScript(#"answer({ token: "old-token" });"#)
        settle(js)
        XCTAssertEqual(js.evaluateScript("read && read.token")?.toString(), "old-token")
        // Callback form too.
        js.evaluateScript("let called; area.get(null, (r) => { called = r; });")
        settle(js)
        XCTAssertEqual(js.evaluateScript("called && called.token")?.toString(), "old-token")
    }

    func testNothingKeptLetsReadsGoAtOnce() throws {
        let js = try keeper(holding: #"{ token: "t" }"#)
        js.evaluateScript("answer(null); let read; area.get('token').then((r) => { read = r; });")
        settle(js)
        XCTAssertEqual(js.evaluateScript("read && read.token")?.toString(), "t")
    }
}
