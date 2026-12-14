import JavaScriptCore
import XCTest
@testable import Eden

/// A worker WebKit put to sleep and started again runs its start-up code
/// again. A password manager's injects its 1.8 MB autofill script into every
/// frame of every tab each time, and every copy stayed in the page, counted
/// against Eden: 7.6 GB in a tab left open for a day. For its first half
/// minute, a worker started again skips a frame whose document already ran
/// the same files from this load of the extension. A click, another document,
/// another load or a later call still runs them.
@available(macOS 15.4, *)
final class ExtensionWakeInjectTests: XCTestCase {
    private let machine: JSVirtualMachine? = JSVirtualMachine()
    private var pages: JSContext?

    override func setUp() {
        super.setUp()
        // The open pages, which outlive every worker: a frame each, its
        // document, and the extension's own world in that document.
        pages = JSContext(virtualMachine: machine)
        pages?.evaluateScript(#"""
        var frames = { 0: { doc: 1, world: {} }, 7: { doc: 1, world: {} } };
        var sent = [];
        var state = { load: "load-1", fail: false, navigateAfterRun: null, throwsIn: [] };
        var callIn = (world, source, args) => new Function("globalThis", "return (" + source + ")")(world).apply(null, args);
        var navigate = (id) => { frames[id].doc++; frames[id].world = {}; };
        """#)
    }

    /// A worker as WebKit starts it, the whole shim in front of it.
    private func worker() throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext(virtualMachine: machine))
        pages?.setObject(ExtensionShims.guardSource, forKeyedSubscript: "guardSource" as NSString)
        for name in ["frames", "sent", "callIn", "state", "guardSource"] { js.setObject(pages?.objectForKeyedSubscript(name), forKeyedSubscript: name as NSString) }
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript(#"""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        const clicks = new Set();
        chrome.extension = { getBackgroundPage: () => globalThis };
        chrome.tabs = {};
        chrome.action = { onClicked: { addListener: (f) => clicks.add(f), removeListener: (f) => clicks.delete(f), hasListener: (f) => clicks.has(f) } };
        globalThis.click = () => [...clicks].forEach((f) => f({ id: 1 }));
        globalThis.used = false;
        chrome.runtime.sendNativeMessage = (app, message) => {
          if (message.api === "scripting.repeat") return Promise.resolve({ value: used ? null : state.load });
          return Promise.resolve({ value: false });
        };
        // WebKit's: a function runs in each frame's own world and answers;
        // files are sent, an answer for each file in each frame.
        chrome.scripting = {
          executeScript(details) {
            const ids = details.target.frameIds || (details.target.allFrames ? Object.keys(frames).map(Number) : [0]);
            if (details.func) return Promise.resolve(ids.map((id) => ({ frameId: id, documentId: "doc" + frames[id].doc,
              result: callIn(frames[id].world, details.func.toString(), details.args || []) })));
            sent.push({ frames: ids, files: details.files.join(",") });
            if (state.fail) { state.fail = false; return Promise.reject(new Error("the frame went away")); }
            // The guard file itself runs in the frame's world, as WebKit
            // would run it; the extension's files only answer.
            // A file that throws answers with an error in its frame's entry,
            // and the call still resolves.
            const results = ids.flatMap((id) => details.files.map((f) => f === "eden-guard.js"
              ? { frameId: id, result: new Function("globalThis", guardSource)(frames[id].world) || "__eden-guard__" }
              : state.throwsIn.includes(id) ? { frameId: id, error: "TypeError: no form yet" }
              // Start-up code gives nothing back; a file that reads the page does.
              : f.startsWith("content/read") ? { frameId: id, result: "page data " + frames[id].doc } : { frameId: id }));
            state.throwsIn = [];
            if (state.navigateAfterRun !== null) { navigate(state.navigateAfterRun); state.navigateAfterRun = null; }
            return Promise.resolve(results);
          }
        };
        globalThis.answer = null;
        globalThis.inject = (target, files = ["content/autofill.js"]) => chrome.scripting.executeScript({ target, files })
          .then((r) => { answer = JSON.stringify(r); }, (e) => { answer = "error " + e.message; });
        """#)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__EDEN_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func drain(_ js: JSContext) {
        for _ in 0..<40 { js.evaluateScript("void 0") }
        XCTAssertNil(js.exception?.toString())
    }

    private func sent() -> String { pages?.evaluateScript("JSON.stringify(sent)")?.toString() ?? "" }
    private func clearSent() { pages?.evaluateScript("sent.length = 0") }

    func testAWorkerStartedAgainDoesNotSendAFrameFilesItsDocumentRan() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] }); inject({ tabId: 1, frameIds: [7] });")
        drain(first)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"},{"frames":[7],"files":"eden-guard.js,content/autofill.js"}]"#,
                       "the first start sends them to every frame")
        XCTAssertEqual(first.evaluateScript("answer")?.toString(), #"[{"frameId":7}]"#,
                       "the guard's own answers are taken out, as before")
        clearSent()

        // WebKit puts the worker to sleep and starts it again.
        let again = try worker()
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(sent(), "[]", "nothing sent again to a document that ran it")
        XCTAssertEqual(again.evaluateScript("answer")?.toString(), #"[{"frameId":0,"documentId":"doc1"}]"#, "still an answer for the frame")

        // Started again once more, every frame at once: only the one whose
        // document is new gets them.
        pages?.evaluateScript("navigate(7)")
        let third = try worker()
        third.evaluateScript("inject({ tabId: 1, allFrames: true });")
        drain(third)
        XCTAssertEqual(sent(), #"[{"frames":[7],"files":"eden-guard.js,content/autofill.js"}]"#)
        XCTAssertEqual(third.evaluateScript("answer")?.toString(),
                       #"[{"frameId":7},{"frameId":0,"documentId":"doc1"}]"#)
    }

    /// An extension may run a file again to read what the page has become:
    /// a second call from the same worker always runs, whether its first
    /// ran the files or found them run by the worker before.
    func testTheSameWorkerCallingAgainRunsTheFiles() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(first)
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(first)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"},{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#)
        XCTAssertEqual(first.evaluateScript("answer")?.toString(), #"[{"frameId":0}]"#)
        clearSent()

        let again = try worker()
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(sent(), "[]", "the start-up copy is left out")
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#, "the next call runs")
        XCTAssertEqual(again.evaluateScript("answer")?.toString(), #"[{"frameId":0}]"#)
    }

    /// A file that answers with something is reading the page, and runs
    /// every time, whichever worker asks: a worker woken by an alarm reads
    /// a page that stayed open afresh.
    func testAFileThatReadsThePageAlwaysRuns() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] }, ['content/read-page.js']);")
        drain(first)
        XCTAssertEqual(first.evaluateScript("answer")?.toString(), #"[{"frameId":0,"result":"page data 1"}]"#)
        clearSent()

        let again = try worker()
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] }, ['content/read-page.js']);")
        drain(again)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/read-page.js"}]"#)
        XCTAssertEqual(again.evaluateScript("answer")?.toString(), #"[{"frameId":0,"result":"page data 1"}]"#)
    }

    /// Files that failed to run are not taken for run: asked again in the
    /// same half minute, they are sent again.
    func testAFailedInjectionIsSentAgain() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(first)
        clearSent()

        let again = try worker()
        pages?.evaluateScript("navigate(0); state.fail = true")
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(again.evaluateScript("answer")?.toString(), "error the frame went away")
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"},{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#,
                       "the retry after a failure is sent too")
        XCTAssertEqual(again.evaluateScript("answer")?.toString(), #"[{"frameId":0}]"#)
        clearSent()

        // Once it ran, the next wake leaves the frame out.
        let third = try worker()
        third.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(third)
        XCTAssertEqual(sent(), "[]")
    }

    /// A file that threw answers with an error rather than rejecting the
    /// call: that frame isn't taken for one that ran it, the others are.
    func testAFileThatThrewInOneFrameIsSentThereAgain() throws {
        let first = try worker()
        pages?.evaluateScript("state.throwsIn = [7]")
        first.evaluateScript("inject({ tabId: 1, allFrames: true });")
        drain(first)
        XCTAssertEqual(first.evaluateScript("answer")?.toString(),
                       #"[{"frameId":0},{"frameId":7,"error":"TypeError: no form yet"}]"#)
        clearSent()

        let again = try worker()
        again.evaluateScript("inject({ tabId: 1, allFrames: true });")
        drain(again)
        XCTAssertEqual(sent(), #"[{"frames":[7],"files":"eden-guard.js,content/autofill.js"}]"#, "only the frame where it threw")
        clearSent()

        // Thrown in every frame: none is noted, and the next wake sends all.
        let third = try worker()
        pages?.evaluateScript("navigate(0); navigate(7); state.throwsIn = [0, 7]")
        third.evaluateScript("inject({ tabId: 1, allFrames: true });")
        drain(third)
        clearSent()
        let fourth = try worker()
        fourth.evaluateScript("inject({ tabId: 1, allFrames: true });")
        drain(fourth)
        XCTAssertEqual(sent(), #"[{"frames":[0,7],"files":"eden-guard.js,content/autofill.js"}]"#)
    }

    /// A frame that goes to another page between the files running and
    /// their being noted isn't taken for one that ran them.
    func testANewPageInTheFrameIsNotNotedForTheOldOne() throws {
        let first = try worker()
        pages?.evaluateScript("state.navigateAfterRun = 0")
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(first)
        clearSent()

        let again = try worker()
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#,
                       "the new page never ran them, and gets them")
    }

    func testAnotherLoadAClickOrLaterStillSendsThem() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(first)
        clearSent()

        // The extension loaded again (an update): its pages get the files anew.
        pages?.evaluateScript("state.load = 'load-2'")
        let updated = try worker()
        updated.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(updated)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#)
        clearSent()

        // Its button pressed: a click may mean to run a file once more.
        let clicked = try worker()
        clicked.evaluateScript("chrome.action.onClicked.addListener(() => inject({ tabId: 1, frameIds: [0] })); click();")
        drain(clicked)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#)
        clearSent()

        // You just used it, as Eden says (its popup, its page).
        let used = try worker()
        used.evaluateScript("used = true; inject({ tabId: 1, frameIds: [0] });")
        drain(used)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#)
        clearSent()

        // Past the worker's first half minute, every call runs as asked.
        let late = try worker()
        late.evaluateScript("fixture.now += 31000; inject({ tabId: 1, frameIds: [0] });")
        drain(late)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#)
        clearSent()

        // A document asked for by id is WebKit's to judge.
        let byDocument = try worker()
        byDocument.evaluateScript("inject({ tabId: 1, documentIds: ['doc1'] });")
        drain(byDocument)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"eden-guard.js,content/autofill.js"}]"#)
    }
}
