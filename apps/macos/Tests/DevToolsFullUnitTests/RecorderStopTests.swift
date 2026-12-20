import AppKit
import WebKit
import XCTest
@testable import DevToolsFull

@MainActor
final class RecorderStopTests: XCTestCase {
    private func withPage(_ test: (DevToolsSession) async throws -> Void) async throws {
        _ = NSApplication.shared
        let web = WKWebView(frame: .zero)
        web.loadHTMLString("<body></body>", baseURL: nil)
        for _ in 0..<200 where web.isLoading { try await Task.sleep(for: .milliseconds(10)) }
        let plugin = FullPlugin()
        let session = DevToolsSession(web: web, plugin: plugin)
        defer {
            session.end(quietly: true)
            withExtendedLifetime((web, plugin)) {}
        }
        // Stop after the first lookup, even on a slow test host.
        let ready = await session.call("""
            window.lookups = [];
            window.clicks = [];
            const query = document.querySelector.bind(document);
            document.querySelector = selector => { window.lookups.push(selector); return query(selector); };
            document.addEventListener("click", event => window.clicks.push(event.target.id));
            return true;
            """)
        XCTAssertEqual(ready as? Bool, true)
        try await test(session)
    }

    private func play(_ step: RecordedStep, in session: DevToolsSession) async throws {
        let selector = try XCTUnwrap(step.selectors.first?.first)
        session.recorder.recording = Recording(title: "Replay", steps: [step])
        session.recorder.play()
        for _ in 0..<200 {
            let seen = await session.call("return window.lookups.includes(selector)", ["selector": selector])
            if seen as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Replay did not look for \(selector)")
    }

    func testStopCancelsLateClickAndLeavesNextReplayRunning() async throws {
        try await withPage { session in
            var click = RecordedStep(kind: .click)
            click.selectors = [["#old"]]
            try await play(click, in: session)
            session.recorder.stop()
            click.selectors = [["#next"]]
            try await play(click, in: session)
            _ = await session.call("document.body.innerHTML = '<button id=old>Old</button>';")
            try await Task.sleep(for: .milliseconds(350))
            let before = await session.call("return window.clicks")
            XCTAssertEqual(before as? [String], [])
            XCTAssertEqual(session.recorder.state, .playing(0))

            _ = await session.call("document.body.innerHTML = '<button id=next>Next</button>';")
            for _ in 0..<200 where session.recorder.busy { try await Task.sleep(for: .milliseconds(10)) }
            let after = await session.call("return window.clicks")
            XCTAssertEqual(after as? [String], ["next"])
            XCTAssertEqual(session.recorder.state, .played)
        }
    }

    func testShutdownCancelsPendingFieldChange() async throws {
        try await withPage { session in
            var change = RecordedStep(kind: .change)
            change.selectors = [["#field"]]
            change.value = "replacement"
            try await play(change, in: session)
            session.end(quietly: true)
            _ = await session.call("document.body.innerHTML = '<input id=field value=original>';")
            try await Task.sleep(for: .milliseconds(350))
            let value = await session.call("return document.getElementById('field').value")
            XCTAssertEqual(value as? String, "original")
            XCTAssertEqual(session.recorder.state, .idle)
        }
    }

    func testStopDuringFinalNavigationWaitCannotFinishANewReplay() async throws {
        try await withPage { session in
            _ = await session.call("document.body.innerHTML = '<button id=first>First</button>';")
            var click = RecordedStep(kind: .click)
            click.selectors = [["#first"]]
            click.navigates = true
            try await play(click, in: session)
            session.recorder.stop()
            click.selectors = [["#second"]]
            try await play(click, in: session)
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(session.recorder.state, .playing(0))
        }
    }

    func testStoppedObserverReleasesBothErrorListeners() async throws {
        try await withPage { session in
            let counts = await session.call(PageObserver.source + """

                const api = window.__edenDeveloperLoad;
                const report = () => {
                    window.dispatchEvent(new Event("error"));
                    window.dispatchEvent(new Event("unhandledrejection"));
                    return api.errors.length;
                };
                const before = report();
                api.stop();
                return [before, report()];
                """)
            XCTAssertEqual(counts as? [Int], [2, 2])
        }
    }
}
