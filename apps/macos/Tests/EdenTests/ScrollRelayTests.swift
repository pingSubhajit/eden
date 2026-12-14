import JavaScriptCore
import XCTest
@testable import Eden

/// How often a scrolling page tells the browser where it is: on a clock
/// the test turns, with a frame every 1/60 s.
@MainActor
final class ScrollRelayTests: XCTestCase {
    private func page() throws -> JSContext {
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("""
        var now = 0, timers = [], frames = [], told = [], scroll = 0;
        var Date = { now: function () { return now; } };
        function setTimeout(f, wait) { timers.push({ at: now + (wait || 0), f: f }); }
        function requestAnimationFrame(f) { frames.push(f); }
        var listeners = {};
        var window = {
          scrollY: 0, innerHeight: 800,
          addEventListener: function (kind, f) { listeners[kind] = f; },
          webkit: { messageHandlers: { \(ScrollRelay.name): { postMessage: function (m) { told.push(m); } } } }
        };
        var document = { documentElement: { scrollTop: 0, scrollHeight: 10000 } };
        // One frame of a scroll: the place moves, the page says so, and
        // timers due and the frame's callbacks run.
        function frame(moving) {
          now += 1000 / 60;
          if (moving) { scroll += 40; window.scrollY = scroll; listeners.scroll(); }
          var due = timers.filter(function (t) { return t.at <= now; });
          timers = timers.filter(function (t) { return t.at > now; });
          due.forEach(function (t) { t.f(); });
          var run = frames; frames = [];
          run.forEach(function (f) { f(); });
        }
        """)
        js.evaluateScript(ScrollRelay.script)
        XCTAssertNil(js.exception?.toString())
        return js
    }

    func testAScrollIsToldTenTimesASecondAndItsEndAlways() throws {
        let js = try page()
        js.evaluateScript("told = [];")
        // A second of scrolling, then a moment still.
        js.evaluateScript("for (var i = 0; i < 60; i++) frame(true); for (var j = 0; j < 20; j++) frame(false);")
        let count = Int(js.evaluateScript("told.length")?.toInt32() ?? 0)
        print("scroll relay: \(count) messages for a second of scrolling at 60 frames a second")
        XCTAssertLessThanOrEqual(count, 11)
        XCTAssertGreaterThanOrEqual(count, 9)
        XCTAssertEqual(js.evaluateScript("told[told.length - 1].y")?.toInt32(), 2400, "the last place is told")
        XCTAssertNil(js.exception?.toString())
    }
}
