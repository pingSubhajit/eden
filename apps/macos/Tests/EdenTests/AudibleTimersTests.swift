import AppKit
import WebKit
import XCTest
@testable import Eden

/// A tab playing sound out of sight keeps its timers at full pace through
/// WebKit's own switch for a hidden page's timers (Tab.fullPace).
@MainActor
final class AudibleTimersTests: XCTestCase {
    private func throttled(_ preferences: WKPreferences) -> Bool? {
        let get = NSSelectorFromString("_hiddenPageDOMTimerThrottlingEnabled")
        guard preferences.responds(to: get) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(preferences.method(for: get), to: Getter.self)(preferences, get)
    }

    /// The switch is there, and set through the view's configuration it
    /// reaches the preferences the page was made with: a view's
    /// configuration is a copy, its preferences are not.
    func testTheSwitchReachesThePagesOwnPreferences() throws {
        let configuration = WKWebViewConfiguration()
        let web = WKWebView(frame: .zero, configuration: configuration)
        let set = NSSelectorFromString("_setHiddenPageDOMTimerThrottlingEnabled:")
        let preferences = web.configuration.preferences
        XCTAssertTrue(preferences.responds(to: set))
        XCTAssertTrue(preferences === configuration.preferences)
        XCTAssertEqual(throttled(preferences), true)
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(preferences.method(for: set), to: Setter.self)(preferences, set, false)
        XCTAssertEqual(throttled(configuration.preferences), false)
    }
}
