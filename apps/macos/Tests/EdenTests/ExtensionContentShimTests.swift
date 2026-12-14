import JavaScriptCore
import XCTest
@testable import Eden

/// Content scripts carry only the part of the shim they run.
@available(macOS 15.4, *)
final class ExtensionContentShimTests: XCTestCase {
    private var full: String { ExtensionShims.script.replacingOccurrences(of: "__EDEN_WORKER_GENERATION__", with: "0") }

    private func content() throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("const fixture = recoveryFixture(true); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
        return js
    }

    func testTheContentPartEndsAtTheContentScriptsReturn() {
        let part = ExtensionShims.contentShim(full)
        XCTAssertNotEqual(part, full, "the mark is in the shim")
        XCTAssertTrue(part.hasPrefix("if (!globalThis.__edenShim) (() => {"))
        XCTAssertTrue(part.hasSuffix("})();\n"))
        XCTAssertFalse(part.contains(ExtensionShims.contentEnd))
        // Most of the shim is for the worker and the extension's pages.
        XCTAssertLessThan(part.utf8.count * 2, full.utf8.count)
        // Without the mark, the whole shim, as before.
        XCTAssertEqual(ExtensionShims.contentShim("(() => {})();"), "(() => {})();")
    }

    func testAContentScriptRunsThePartAsItRanTheWhole() throws {
        let js = try content()
        js.evaluateScript(ExtensionShims.contentShim(full))
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(js.evaluateScript("globalThis.__edenShim === true")?.toBool(), true)
        XCTAssertEqual(js.evaluateScript("chrome.runtime.OnInstalledReason.INSTALL")?.toString(), "install")
        XCTAssertEqual(js.evaluateScript("chrome.runtime.PlatformOs.MAC")?.toString(), "mac")
        // A port that the browser ends goes as it did with the whole shim.
        js.evaluateScript("const port = chrome.runtime.connect(); let count = 0; port.onDisconnect.addListener(() => count++); port.postMessage({ question: 'hello' });")
        drain(js)
        XCTAssertEqual(js.evaluateScript("fixture.subscriptions.length")?.toInt32(), 1)
        js.evaluateScript("fixture.subscriptions[0].resolve(1);")
        drain(js)
        XCTAssertEqual(js.evaluateScript("count")?.toInt32(), 1)
        XCTAssertNil(js.exception?.toString())
    }

    func testASecondCopyInTheSameFrameIsNeverRun() throws {
        let js = try content()
        js.evaluateScript(ExtensionShims.contentShim(full))
        js.evaluateScript("globalThis.connectBefore = chrome.runtime.connect;")
        js.evaluateScript(ExtensionShims.contentShim(full))
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(js.evaluateScript("chrome.runtime.connect === connectBefore")?.toBool(), true)
    }

    func testIsolatedEntriesCarryThePartAndThePagesWorldOnlyThePasskeyPatch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("content-shim-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // As an earlier Eden prepared it: the whole shim in every entry.
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Blocker", "version": "1",
            "content_scripts": [
                ["matches": ["<all_urls>"], "js": [ExtensionShims.file, "a.js"], "run_at": "document_start"],
                ["matches": ["<all_urls>"], "js": [ExtensionShims.file, "b.js"], "run_at": "document_start"],
                ["matches": ["<all_urls>"], "js": [ExtensionShims.passkeys, ExtensionShims.file, "main.js"], "world": "MAIN"],
                ["matches": ["https://example.com/*"], "js": ["c.js"], "run_at": "document_end"],
            ],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        for name in ["a.js", "b.js", "c.js", "main.js"] {
            try Data("void 0;".utf8).write(to: folder.appendingPathComponent(name))
        }
        try ExtensionShims.prepare(folder, fresh: true)

        let written = try String(contentsOf: folder.appendingPathComponent(ExtensionShims.contentFile), encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("if (!globalThis.__edenShim) "))
        let data = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
        let prepared = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(prepared["content_scripts"] as? [[String: Any]])
        let scripts = entries.map { $0["js"] as? [String] ?? [] }
        XCTAssertEqual(scripts, [
            [ExtensionShims.contentFile],
            ["a.js"],
            ["b.js"],
            [ExtensionShims.passkeys, "main.js"],
            [ExtensionShims.contentFile, "c.js"],
        ])
        XCTAssertFalse(scripts.joined().contains(ExtensionShims.file))
    }

    /// How long a frame takes to take in each, in a fresh context as a new
    /// frame has: told, not checked, since a machine's speed varies.
    func testThePartCostsAFrameLessThanTheWhole() throws {
        func median(_ source: String) throws -> Double {
            var times: [Double] = []
            for _ in 0..<15 {
                let js = try content()
                let start = DispatchTime.now().uptimeNanoseconds
                js.evaluateScript(source)
                times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                XCTAssertNil(js.exception?.toString())
            }
            return times.sorted()[times.count / 2]
        }
        let whole = try median(full), part = try median(ExtensionShims.contentShim(full))
        print(String(format: "content shim: whole %.0f KB %.2f ms, part %.0f KB %.2f ms",
                     Double(full.utf8.count) / 1024, whole, Double(ExtensionShims.contentShim(full).utf8.count) / 1024, part))
    }

    private func drain(_ js: JSContext) {
        for _ in 0..<40 { js.evaluateScript("void 0") }
        XCTAssertNil(js.exception?.toString())
    }
}
