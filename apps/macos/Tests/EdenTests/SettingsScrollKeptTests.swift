import AppKit
import SwiftUI
import XCTest
@testable import Eden

/// A Settings tab gone back to opens as far down as it was read: only the
/// tab on screen is drawn, and it came back at the top of its section.
/// Headless: windows off screen, never shown.
@MainActor
final class SettingsScrollKeptTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "settings-scroll-kept-\(getpid())", 1)
        super.setUp()
    }

    /// The scroll view SwiftUI draws Settings' section in: the tallest one.
    private func sectionScroll(in view: NSView) -> NSScrollView? {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView { found.append(scroll) }
            view.subviews.forEach(walk)
        }
        walk(view)
        return found.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
    }

    func testTheKeeperSaysWhereItWasAndGoesBackThere() async throws {
        _ = NSApplication.shared
        var said: CGFloat?
        func host(_ offset: CGFloat?) -> NSWindow {
            let content = ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<80) { Text("row \($0)").frame(height: 30) }
                }
                .frame(maxWidth: .infinity)
                .scrollKept(offset) { said = $0 }
            }
            .frame(width: 300, height: 400)
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 400),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: content)
            window.contentView?.layoutSubtreeIfNeeded()
            return window
        }

        let first = host(nil)
        try await Task.sleep(for: .milliseconds(700))
        let scroll = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(first.contentView)))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 500))
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertEqual(said ?? -1, 500, accuracy: 1)
        first.contentView = nil
        first.close()

        let second = host(500)
        defer { second.contentView = nil; second.close() }
        try await Task.sleep(for: .milliseconds(300))
        let again = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(second.contentView)))
        XCTAssertEqual(again.contentView.bounds.origin.y, 500, accuracy: 1)
    }

    /// A narrow page makes some rows taller and others not.
    func testANewWidthKeepsTheRowBeingRead() async throws {
        _ = NSApplication.shared
        let rows = GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<80) { row in
                        let grows = space.size.width < 400 && (row < 20 || row >= 60)
                        Color.clear.frame(height: grows ? 60 : 30).keptRow()
                    }
                }
                .scrollKept(nil) { _ in }
            }
        }
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: rows)
        defer { window.contentView = nil; window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(700))
        let scroll = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(window.contentView)))
        func down(at width: CGFloat) async throws -> CGFloat {
            window.setContentSize(NSSize(width: width, height: 400))
            try await Task.sleep(for: .milliseconds(100))
            return scroll.contentView.bounds.origin.y
        }
        func read(to down: CGFloat) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: down))
            scroll.reflectScrolledClipView(scroll.contentView)
        }

        read(to: 2110)
        var place = try await down(at: 500)
        XCTAssertEqual(place, 1510, accuracy: 1, "Row 50 should still be at the top")
        place = try await down(at: 300)
        XCTAssertEqual(place, 2110, accuracy: 1)

        // Near the end: wide, the content is too short to bring row 72 up.
        read(to: 3170)
        place = try await down(at: 500)
        XCTAssertEqual(place, 2000, accuracy: 1)
        place = try await down(at: 300)
        XCTAssertEqual(place, 3170, accuracy: 1, "The row was forgotten at the end of the content")
    }

    func testASettingsTabKeepsItsPlaceAcrossATabSwitch() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(policy) }

        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        defer { browser.closeAll() }
        browser.newTab()
        let page = try XCTUnwrap(browser.active)
        page.go(to: try XCTUnwrap(URL(string: "about:blank")))

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }

        let settings = browser.show(InternalPage(.settings, SettingsPanel.Page.privacy.rawValue))
        try await settle()
        let scroll = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(window.contentView)))
        let reach = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
        XCTAssertGreaterThan(reach, 200, "Privacy should be taller than the window")
        let down = min(reach, 600) - 20
        scroll.contentView.scroll(to: NSPoint(x: 0, y: down))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(100))
        let key = SettingsPanel.scrollKey(tab: settings.id, page: .privacy)
        XCTAssertEqual(browser.settingsScrolls[key] ?? -1, down, accuracy: 1)

        browser.select(page)
        try await settle()
        browser.select(settings)
        try await settle()

        let back = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(window.contentView)))
        XCTAssertEqual(back.contentView.bounds.origin.y, down, accuracy: 1, "Settings came back at its top")
    }
}
