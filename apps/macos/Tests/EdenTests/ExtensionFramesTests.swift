import JavaScriptCore
import XCTest
@testable import Eden

/// Pieces of the shim for an extension's own pages and frames, cut out and
/// run on their own: a relayed message's key and reply, a blob read in
/// chunks, and the page's world reading an extension's script address.
@available(macOS 15.4, *)
final class ExtensionFramesTests: XCTestCase {
    /// The shim between two markers, with `prelude` before it, in a fresh
    /// context.
    private func context(from start: String, to end: String, prelude: String = "") throws -> JSContext {
        let script = ExtensionShims.script
        let from = try XCTUnwrap(script.range(of: start))
        let to = try XCTUnwrap(script.range(of: end, range: from.upperBound..<script.endIndex))
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(prelude + "\n" + String(script[from.lowerBound..<to.lowerBound]))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    /// Runs `source` as an async function and turns the microtasks until it
    /// is done; its value as JSON.
    private func settle(_ js: JSContext, _ source: String) -> String? {
        js.evaluateScript("globalThis.out = undefined; (async () => { \(source) })().then((v) => { out = JSON.stringify(v === undefined ? null : v); }, (e) => { out = 'error ' + e; });")
        XCTAssertNil(js.exception?.toString())
        return js.evaluateScript("out")?.toString()
    }

    /// WebKit's copy of a message and the channel's can list an object's
    /// members in another order: both name the same message.
    func testAMessagesKeyIsTheSameInAnyOrder() throws {
        let js = try context(from: "const messageJSON = ", to: "const keyOf = ")
        XCTAssertEqual(js.evaluateScript("messageJSON({ b: 1, a: { d: [1, { y: 2, x: 1 }], c: 2 } })")?.toString(),
                       js.evaluateScript("messageJSON({ a: { c: 2, d: [1, { x: 1, y: 2 }] }, b: 1 })")?.toString())
        XCTAssertNotEqual(js.evaluateScript("messageJSON([1, 2])")?.toString(), js.evaluateScript("messageJSON([2, 1])")?.toString(),
                          "an array keeps its order")
    }

    /// The first answer that says something wins, from either way; nothing
    /// only once both have nothing.
    func testTheFirstRealAnswerWins() throws {
        let js = try context(from: "const firstReply = ", to: "if (channel) {", prelude: "const peers = new Set(['page']);")
        let relayed = { (answer: String) in "{ answer: \(answer), cancel() {} }" }
        XCTAssertEqual(settle(js, "return firstReply(Promise.resolve(undefined), \(relayed("Promise.resolve('relayed')")));"), #""relayed""#)
        XCTAssertEqual(settle(js, "return firstReply(Promise.resolve('webkit'), \(relayed("new Promise(() => {})")));"), #""webkit""#)
        XCTAssertEqual(settle(js, "return firstReply(Promise.resolve(undefined), \(relayed("Promise.resolve(undefined)")));"), "null")
        XCTAssertEqual(settle(js, "return firstReply(Promise.reject(new Error('gone')), \(relayed("Promise.resolve('relayed')")));"), #""relayed""#)
    }

    /// A blob is read in chunks, by a reader only its own extension's pages
    /// can name, and let go of at its end.
    func testABlobIsReadInChunksAndLetGo() throws {
        let prelude = """
        const root = globalThis, me = "me", inContent = true, put = () => {};
        const runtime = { getURL: (path) => "webkit-extension://x/" + path };
        const btoa = (text) => "b64:" + text, setTimeout = () => 0, clearTimeout = () => {};
        const bytes = new Uint8Array(200 * 1024).fill(65);
        const blob = { size: bytes.length, type: "text/plain",
                       slice: (a, b) => ({ arrayBuffer: async () => bytes.slice(a, b).buffer }) };
        """
        let js = try context(from: "const blobURLs = new Map()", to: "if (blobBase && typeof root.fetch", prelude: prelude)
        let read = settle(js, """
            blobURLs.set("blob:webkit-extension://x/1", blob);
            const opened = await readBlob({ open: "blob:webkit-extension://x/1" });
            const first = await readBlob({ key: opened.key, offset: 0 });
            const second = await readBlob({ key: opened.key, offset: 192 * 1024 });
            const after = await readBlob({ key: opened.key, offset: 0 });
            const unknown = await readBlob({ open: "blob:webkit-extension://x/2" });
            const foreign = await readBlob({ key: "someone-else:1", offset: 0 });
            return [opened.size, opened.type, first.end, first.chunk.length, second.end, after.error, unknown, foreign, blobReads.size];
            """)
        XCTAssertEqual(read, #"[204800,"text/plain",false,196612,true,"Blob reader expired",null,null,0]"#)
    }

    /// The page's world asks the element for its address, and takes the
    /// answer only when one comes; a masked address otherwise stays masked.
    func testThePagesWorldReadsTheAnswerGiven() throws {
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("""
        class EventTarget {
          addEventListener(type, f) { (this.heard ||= {})[type] = (this.heard[type] || []).concat(f); }
          removeEventListener(type, f) { if (this.heard && this.heard[type]) this.heard[type] = this.heard[type].filter((g) => g !== f); }
          dispatchEvent(event) { for (const f of ((this.heard || {})[event.type] || []).slice()) f(event); return true; }
        }
        class Event { constructor(type) { this.type = type; } }
        class HTMLScriptElement extends EventTarget {}
        Object.defineProperty(HTMLScriptElement.prototype, "src", { configurable: true, enumerable: true,
          get() { return this.masked ? "webkit-masked-url://hidden/" : "https://site.example/app.js"; }, set(v) {} });
        const window = { HTMLScriptElement };
        """)
        js.evaluateScript(ExtensionPageAddress.source)
        XCTAssertNil(js.exception?.toString())
        let read = js.evaluateScript("""
        const plain = new HTMLScriptElement(), unanswered = new HTMLScriptElement(), answered = new HTMLScriptElement();
        unanswered.masked = true; answered.masked = true;
        answered.addEventListener("eden-extension-address", () => {
          const said = new Event("eden-extension-address-is"); said.detail = "webkit-extension://x/bundle.js"; answered.dispatchEvent(said);
        });
        JSON.stringify([plain.src, unanswered.src, answered.src]);
        """)?.toString()
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(read, #"["https://site.example/app.js","webkit-masked-url://hidden/","webkit-extension://x/bundle.js"]"#)
    }

    /// A relayed copy's answer, from a page the sender doesn't know of (the
    /// worker knows none): taken when it comes, and nothing only once the
    /// pages have been quiet a moment.
    func testARelayedAnswerReachesASenderThatKnowsNoPage() throws {
        let prelude = """
        const me = "worker", inContent = false, peers = new Set(), location = { href: "" };
        const relayKey = (m) => JSON.stringify(m);
        const posted = [];
        const channel = { postMessage: (m) => posted.push(m) };
        let now = 0; const timers = [];
        const setTimeout = (f, ms) => { const t = { at: now + ms, f }; timers.push(t); return t; };
        const clearTimeout = (t) => { const i = timers.indexOf(t); if (i >= 0) timers.splice(i, 1); };
        const advance = async (ms) => {
          const end = now + ms;
          for (;;) {
            await null; await null;
            timers.sort((a, b) => a.at - b.at);
            const t = timers[0];
            if (!t || t.at > end) break;
            timers.shift(); now = t.at; t.f();
          }
          now = end; await null; await null;
        };
        """
        let js = try context(from: "const relayReplies = new Map()", to: "if (channel) {", prelude: prelude)
        XCTAssertEqual(settle(js, """
            const answer = firstReply(Promise.resolve(undefined), relay({ ask: 1 }));
            await advance(100);
            relayReplies.get(posted[0].replyTo).reply("from the page", "page");
            await advance(10);
            return answer;
            """), #""from the page""#)
        XCTAssertEqual(settle(js, """
            let told = "pending";
            firstReply(Promise.resolve(undefined), relay({ ask: 2 })).then((v) => { told = v === undefined ? "nothing" : v; });
            await advance(200);
            const early = told;
            await advance(200);
            return [early, told];
            """), #"["pending","nothing"]"#)
        // A page that held its answer and then had nothing: settled once
        // the pages are quiet, never left waiting.
        XCTAssertEqual(settle(js, """
            let told = "pending";
            firstReply(Promise.resolve(undefined), relay({ ask: 3 })).then((v) => { told = v === undefined ? "nothing" : v; });
            const id = posted[posted.length - 1].replyTo;
            await advance(50);
            relayReplies.get(id).held("page");
            await advance(2000);
            const holding = told;
            relayReplies.get(id).reply(undefined, "page");
            await advance(400);
            return [holding, told];
            """), #"["pending","nothing"]"#)
    }
}
