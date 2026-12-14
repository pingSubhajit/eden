import JavaScriptCore
import XCTest
@testable import Eden

/// The page listens to the wheel only while a gesture may be a swipe: a
/// wheel listener, passive or not, costs every scroll of every page.
@MainActor
final class SwipeWatchTests: XCTestCase {
    private func page() throws -> JSContext {
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("""
        var timers = [], told = [], wheel = new Set();
        function setTimeout(f, wait) { timers.push({ f: f, wait: wait }); return timers.length; }
        function clearTimeout(id) { if (timers[id - 1]) timers[id - 1].f = null; }
        function later() { var due = timers; timers = []; due.forEach(function (t) { if (t.f) t.f(); }); }
        var window = {
          addEventListener: function (kind, f) { if (kind === 'wheel') wheel.add(f); },
          removeEventListener: function (kind, f) { if (kind === 'wheel') wheel.delete(f); },
          webkit: { messageHandlers: { officeScroll: { postMessage: function (m) { told.push(m.side); } } } }
        };
        var document = { documentElement: {}, body: null };
        function getComputedStyle() { return { overflowX: 'visible' }; }
        """)
        js.evaluateScript(Swipe.watch)
        XCTAssertNil(js.exception?.toString())
        return js
    }

    func testNoWheelListenerUntilAGestureLeansSideways() throws {
        let js = try page()
        XCTAssertEqual(js.evaluateScript("wheel.size")?.toInt32(), 0, "a page at rest has no wheel listener")
        js.evaluateScript("window.__officeSwipeArm(2000); window.__officeSwipeArm(2000);")
        XCTAssertEqual(js.evaluateScript("wheel.size")?.toInt32(), 1, "armed once, however often asked")
        // A sideways move over nothing that scrolls: the page says it's free.
        js.evaluateScript("wheel.forEach(function (f) { f({ deltaX: 30, deltaY: 2, target: null, defaultPrevented: false }); }); later();")
        XCTAssertEqual(js.evaluateScript("told.join()")?.toString(), "free")
        // Two seconds on, it lets go by itself.
        js.evaluateScript("later();")
        XCTAssertEqual(js.evaluateScript("wheel.size")?.toInt32(), 0)
        js.evaluateScript("window.__officeSwipeArm(2000); window.__officeSwipeArm(0);")
        XCTAssertEqual(js.evaluateScript("wheel.size")?.toInt32(), 0, "told to stop, it stops at once")
        XCTAssertNil(js.exception?.toString())
    }
}
