import JavaScriptCore
import XCTest
@testable import Eden

/// A worker putting a CryptoKey into IndexedDB waits on WebKit's main
/// thread for ever, so the shim refuses such a value at once. However deep
/// or long the value, a key anywhere in it is found: a scan that stopped
/// after so many values let one at the end of a long array through.
@available(macOS 15.4, *)
final class ExtensionWorkerKeyTests: XCTestCase {
    private func worker() throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript(#"""
        // A worker's global, as the shim tells one: JavaScriptCore's own
        // global can't be given another prototype.
        globalThis.ServiceWorkerGlobalScope = class { static [Symbol.hasInstance](x) { return x === globalThis; } };
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        globalThis.CryptoKey = class CryptoKey {};
        globalThis.DOMException = class DOMException extends Error { constructor(message, name) { super(message); this.name = name; } };
        globalThis.stored = 0;
        globalThis.IDBObjectStore = class IDBObjectStore { put() { stored++; return {}; } add() { stored++; return {}; } };
        globalThis.IDBCursor = class IDBCursor { update() { stored++; return {}; } };
        """#)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__EDEN_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func refused(_ js: JSContext, _ value: String, via call: String = "new IDBObjectStore().put") -> Bool? {
        js.evaluateScript("(() => { try { \(call)(\(value)); return false; } catch (e) { return e.name === 'DataCloneError'; } })()")?.toBool()
    }

    func testAKeyAnywhereInTheValueIsRefused() throws {
        let js = try worker()
        XCTAssertEqual(refused(js, "new CryptoKey()"), true)
        XCTAssertEqual(refused(js, "{ a: { b: [1, { key: new CryptoKey() }] } }"), true)
        XCTAssertEqual(refused(js, "[new CryptoKey(), ...Array(50000).fill(0)]"), true, "first in a long array")
        XCTAssertEqual(refused(js, "[...Array(50000).fill(0), new CryptoKey()]"), true, "last in a long array")
        XCTAssertEqual(refused(js, "new Map([[1, new Set([new CryptoKey()])]])"), true)
        XCTAssertEqual(refused(js, "{ k: new CryptoKey() }", via: "new IDBObjectStore().add"), true)
        XCTAssertEqual(refused(js, "{ k: new CryptoKey() }", via: "new IDBCursor().update"), true)
        XCTAssertEqual(js.evaluateScript("stored")?.toInt32(), 0)
    }

    /// A getter could show the scan one thing and the clone another, so a
    /// value with one is refused, and the getter isn't run by the scan.
    func testAGetterIsNeitherRunNorTrusted() throws {
        let js = try worker()
        js.evaluateScript(#"""
        globalThis.reads = 0;
        globalThis.tricky = { get k() { return ++reads > 1 ? new CryptoKey() : 1; } };
        """#)
        XCTAssertEqual(refused(js, "tricky"), true)
        XCTAssertEqual(refused(js, "{ deep: [tricky] }"), true)
        XCTAssertEqual(js.evaluateScript("reads")?.toInt32(), 0)
        // A getter on the prototype is never cloned, and isn't asked about.
        XCTAssertEqual(refused(js, "new (class { get k() { return new CryptoKey(); } })()"), false)
        // Nor are a map's or a set's own iterators, which a subclass may change.
        XCTAssertEqual(refused(js, "new (class extends Map { *[Symbol.iterator]() {} entries() { return [][Symbol.iterator](); } })([[1, new CryptoKey()]])"), true)
        XCTAssertEqual(js.evaluateScript("stored")?.toInt32(), 1)
    }

    func testValuesWithoutAKeyAreStored() throws {
        let js = try worker()
        XCTAssertEqual(refused(js, "{ a: [1, 2, { b: 'c' }], m: new Map([[1, 2]]) }"), false)
        XCTAssertEqual(refused(js, "Array(50000).fill({ x: 1 })"), false)
        XCTAssertEqual(refused(js, "(() => { const o = {}; o.self = o; return o; })()"), false, "a cycle ends")
        XCTAssertEqual(js.evaluateScript("stored")?.toInt32(), 3)
    }
}
