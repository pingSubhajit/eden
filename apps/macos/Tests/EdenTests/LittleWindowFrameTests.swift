import EdenCore
import AppKit
import XCTest
@testable import Eden

@MainActor
final class LittleWindowFrameTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "little-window-frame-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func preview(for browser: Browser) throws -> (LittleWindow, NSWindow) {
        LittleWindow.show(try XCTUnwrap(URL(string: "about:blank")), for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        return (little, window)
    }

    /// Over whatever is on screen, another app in full screen included, and
    /// moved to the desktop on screen whenever it is made active, so Eden
    /// coming in front a moment after it is ordered in never switches desktops.
    func testItComesToTheDesktopOnScreenOverAnAppInFullScreen() throws {
        let browser = Browser(record: WindowRecord())
        let (little, window) = try preview(for: browser)
        defer { little.close() }
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenDisallowsTiling))
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenPrimary))
        XCTAssertFalse(window.collectionBehavior.contains(.canJoinAllSpaces))
        // What OneWindow.onActiveSpace would put on it, it has already.
        XCTAssertEqual(OneWindow.joiningActiveSpace(LittleWindow.behavior), LittleWindow.behavior)
    }

    /// Closed, a small window opened over another app for a link hands the
    /// front back to that app, rather than leave the Mac to bring the
    /// browser's window over it — unless the browser was used meanwhile,
    /// another small window is still on screen, or it isn't the window in use.
    func testClosingHandsTheFrontBackToTheAppItCameOver() throws {
        let own = ProcessInfo.processInfo.processIdentifier
        XCTAssertEqual(LittleWindow.handBack(cameOver: 4242, own: own, inUse: true, othersShown: false), 4242)
        XCTAssertNil(LittleWindow.handBack(cameOver: nil, own: own, inUse: true, othersShown: false))
        XCTAssertNil(LittleWindow.handBack(cameOver: 4242, own: own, inUse: false, othersShown: false))
        XCTAssertNil(LittleWindow.handBack(cameOver: 4242, own: own, inUse: true, othersShown: true))
        XCTAssertNil(LittleWindow.handBack(cameOver: own, own: own, inUse: true, othersShown: false))

        // Its button closes it: the app it came over is handed the front.
        let browser = Browser(record: WindowRecord())
        let (little, _) = try preview(for: browser)
        little.came(over: 4242)
        little.close()
        XCTAssertEqual(LittleWindow.handedBack, 4242)
        XCTAssertFalse(LittleWindow.all.contains { $0 === little })
    }

    func testClosingAfterTheBrowserWasUsedLeavesEdenInFront() throws {
        let browser = Browser(record: WindowRecord())
        let (little, _) = try preview(for: browser)
        defer { little.close() }
        let now = ProcessInfo.processInfo.systemUptime
        little.came(over: 4343, at: now)
        // The browser's window made key by macOS as the small window comes
        // in: kept.
        LittleWindow.browserWindowBecameKey(byHand: false, now: now + 0.2)
        XCTAssertEqual(little.cameOver, 4343)
        // Made key later, by going to it: closing leaves Eden be.
        LittleWindow.browserWindowBecameKey(byHand: false, now: now + StayBehind.window + 1)
        XCTAssertNil(little.cameOver)
    }

    /// A browser window clicked at once, before the small window's moment
    /// is past, counts as going to the browser too.
    func testABrowserWindowChosenByHandAtOnceLeavesEdenInFront() throws {
        let browser = Browser(record: WindowRecord())
        let (little, _) = try preview(for: browser)
        defer { little.close() }
        let now = ProcessInfo.processInfo.systemUptime
        little.came(over: 4444, at: now)
        LittleWindow.browserWindowBecameKey(byHand: true, now: now + 0.2)
        XCTAssertNil(little.cameOver)
        XCTAssertTrue(LittleWindow.byHand(.leftMouseDown))
        XCTAssertTrue(LittleWindow.byHand(.keyDown))
        XCTAssertFalse(LittleWindow.byHand(.appKitDefined))
        XCTAssertFalse(LittleWindow.byHand(nil))
    }

    /// The browser's windows go back under the front window of the app the
    /// link came from: its plain window, not a menu bar item or a panel of
    /// it above, nor another app's.
    func testTheWindowToStayBehindIsTheAppsFrontPlainWindow() {
        let key = (pid: kCGWindowOwnerPID as String, layer: kCGWindowLayer as String, number: kCGWindowNumber as String)
        let list: [[String: Any]] = [
            [key.pid: NSNumber(value: 50), key.layer: NSNumber(value: 25), key.number: NSNumber(value: 1)],
            [key.pid: NSNumber(value: 77), key.layer: NSNumber(value: 0), key.number: NSNumber(value: 2)],
            [key.pid: NSNumber(value: 50), key.layer: NSNumber(value: 0), key.number: NSNumber(value: 3)],
            [key.pid: NSNumber(value: 50), key.layer: NSNumber(value: 0), key.number: NSNumber(value: 4)],
        ]
        XCTAssertEqual(StayBehind.frontWindow(of: 50, in: list), 3)
        XCTAssertEqual(StayBehind.frontWindow(of: 77, in: list), 2)
        XCTAssertNil(StayBehind.frontWindow(of: 99, in: list))
    }

    func testPreviewRemembersItsSizeAndPositionAfterClosing() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        Store.settings.removeObject(forKey: "little.frame")
        let browser = Browser(record: WindowRecord())
        let (first, window) = try preview(for: browser)
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let wanted = NSRect(x: screen.minX + 40, y: screen.minY + 50, width: 620, height: 460)
        window.setFrame(wanted, display: false)
        first.close()

        let (second, reopened) = try preview(for: browser)
        defer { second.close() }
        XCTAssertEqual(reopened.frame, wanted)
    }

    func testPreviewRestoresSavedFrameAndRejectsAnUnavailableScreen() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        let browser = Browser(record: WindowRecord())
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let wanted = NSRect(x: screen.minX + 60, y: screen.minY + 70, width: 650, height: 480)
        Store.settings.set(NSStringFromRect(wanted), forKey: "little.frame")
        let (first, restored) = try preview(for: browser)
        XCTAssertEqual(restored.frame, wanted)
        first.close()

        for frame in [NSRect(x: -30000, y: -30000, width: 650, height: 480),
                      NSRect(x: 60, y: 70, width: 10, height: 10)] {
            Store.settings.set(NSStringFromRect(frame), forKey: "little.frame")
            let (little, window) = try preview(for: browser)
            XCTAssertEqual(window.frame.size, NSSize(width: 900, height: 640))
            XCTAssertTrue(screen.intersects(window.frame))
            little.close()
        }
    }

    func testPreviewSavesResizeBeforeItCloses() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        let browser = Browser(record: WindowRecord())
        let (little, window) = try preview(for: browser)
        defer { little.close() }
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let wanted = NSRect(x: screen.minX + 80, y: screen.minY + 90, width: 700, height: 500)
        window.setFrame(wanted, display: false)
        little.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))
        XCTAssertEqual(Store.settings.string(forKey: "little.frame"), NSStringFromRect(wanted))
        let (second, reopened) = try preview(for: browser)
        defer { second.close() }
        XCTAssertEqual(reopened.frame, wanted)
    }
}
