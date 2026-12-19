import EdenCore
import AppKit
import XCTest
@testable import Eden

/// Profiles in one window (OneWindow.swift): what windows.json keeps of a
/// merged window, and the switch in Settings.
@MainActor
final class OneWindowTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "one-window-\(getpid())", 1)
        super.setUp()
    }

    func testRecordKeepsTheMergedWindow() throws {
        var record = WindowRecord(space: Space.firstID)
        record.merge = UUID()
        record.tucked = true
        let back = try JSONDecoder().decode(WindowRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(back.merge, record.merge)
        XCTAssertEqual(back.tucked, true)
    }

    func testOlderRecordIsAWindowOfItsOwn() throws {
        let old = #"{"id":"\#(UUID().uuidString)","space":"\#(Space.firstID.uuidString)"}"#
        let back = try JSONDecoder().decode(WindowRecord.self, from: Data(old.utf8))
        XCTAssertNil(back.merge)
        XCTAssertNil(back.tucked)
    }

    func testOffByDefaultAndFindable() {
        let saved = Store.settings.object(forKey: "profiles.oneWindow")
        defer { Store.settings.set(saved, forKey: "profiles.oneWindow") }
        Store.settings.removeObject(forKey: "profiles.oneWindow")
        XCTAssertFalse(Preferences().profilesInOneWindow)
        for words in ["profiles in one window", "one window", "single window"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "profiles.oneWindow" }, words)
        }
        XCTAssertEqual(SettingsIndex.item("profiles.oneWindow")?.parent, "profiles")
    }

    func testAlwaysOnTopTogglesNativeFloatingWindowLevel() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let browser = Browser(record: WindowRecord())
        let window = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 640, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        defer {
            browser.window = nil
            browser.closeAll()
            window.close()
        }

        // Setting alwaysOnTop before the window attaches applies once attached.
        XCTAssertFalse(browser.alwaysOnTop)
        browser.toggleAlwaysOnTop()
        XCTAssertTrue(browser.alwaysOnTop)
        browser.window = window
        XCTAssertEqual(window.level, .floating)

        // Full screen temporarily drops back to normal level and restores on exit.
        browser.fullScreen = true
        XCTAssertEqual(window.level, .normal)
        browser.toggleAlwaysOnTop()
        XCTAssertTrue(browser.alwaysOnTop, "A shortcut cannot change the suspended choice")
        browser.fullScreen = false
        XCTAssertEqual(window.level, .floating)

        // Shortcut command toggles it cleanly back off.
        let command = try XCTUnwrap(Command.all.first { $0.id == "view.alwaysOnTop" })
        XCTAssertNil(command.defaultKey)
        command.run(browser)
        XCTAssertFalse(browser.alwaysOnTop)
        XCTAssertEqual(window.level, .normal)
    }
}
