import AppKit
import EdenCore
import SwiftUI
import XCTest
@testable import Eden

@MainActor
final class WelcomeTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "welcome-\(getpid())", 1)
        super.setUp()
    }

    func testSetupFitsTheUsablePartOfTheCurrentDisplay() {
        XCTAssertEqual(WelcomeWindow.frame(in: NSRect(x: -1600, y: 38, width: 1600, height: 940)),
                       NSRect(x: -1260, y: 168, width: 920, height: 680))
        let small = NSRect(x: 31, y: -720, width: 800, height: 580)
        XCTAssertEqual(WelcomeWindow.frame(in: small), small)
    }

    func testLightsRecoverAfterTheTitleBarFinishesLayout() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let buttons = try [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].map {
            try XCTUnwrap(window.standardWindowButton($0))
        }
        Lights.keep(window, centreX: { _ in Lights.centre.x }, moved: {})
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let original = buttons.map { $0.frame.origin }

        // When window capture ends, the last button can move after the
        // last frame notification from AppKit.
        buttons[2].postsFrameChangedNotifications = false
        defer { buttons[2].postsFrameChangedNotifications = true }
        for button in buttons {
            button.setFrameOrigin(NSPoint(x: button.frame.minX - 10, y: button.frame.minY + 10))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(buttons.map { $0.frame.origin }, original)
    }

    func testReplayRestoresTheBrowsingFrameAndAutosave() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let window = NSWindow(contentRect: screen.visibleFrame.insetBy(dx: 85, dy: 95),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let name = UUID().uuidString
        defer {
            window.close()
            NSWindow.removeFrame(usingName: name)
        }
        XCTAssertTrue(window.setFrameAutosaveName(name))
        let saved = window.frame
        let behavior = window.collectionBehavior
        let setup = WelcomeWindow()
        setup.begin(window)
        setup.begin(window)
        XCTAssertEqual(setup.browsingFrame, saved)
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenNone))
        XCTAssertTrue(window.frameAutosaveName.isEmpty)
        XCTAssertEqual(window.frame, WelcomeWindow.frame(in: screen.visibleFrame))
        setup.end(window)
        XCTAssertEqual(window.frame, saved)
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertEqual(window.collectionBehavior, behavior)
        XCTAssertEqual(window.frameAutosaveName, name)
        XCTAssertNil(setup.browsingFrame)
    }

    func testImportOffersOnlyWhatTheSelectedProfileCanSupply() throws {
        let tab = SessionImport.Tab(url: try XCTUnwrap(URL(string: "https://example.org/")), title: "Page",
                                    pinned: false, group: nil)
        let preview = ImportSource.Preview(bookmarks: 1, places: 2284, passwords: 3, session: .init(windows: [[tab]]))
        XCTAssertEqual(WelcomeImport.options(preview, passwords: true).map(\.count), [1, 1, 2284, 3])
        XCTAssertEqual(WelcomeImport.options(preview, passwords: false).map(\.id), [.tabs, .bookmarks, .history])
        XCTAssertEqual(WelcomeImport.options(.init(bookmarks: 4), passwords: true).map(\.id), [.bookmarks])
        XCTAssertTrue(WelcomeImport.options(.init(), passwords: true).isEmpty)
        XCTAssertTrue(WelcomeImport.options(nil, passwords: true).isEmpty)
    }

    func testOnlyTheCurrentPageCanOpenOrDismissItsPicker() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let engine = browser.choosing(in: .intro)
        let source = browser.choosing(in: .bring)
        browser.welcomeStep = .intro
        engine.wrappedValue = true
        XCTAssertTrue(engine.wrappedValue)
        XCTAssertFalse(source.wrappedValue)
        browser.welcomeStep = .bring
        XCTAssertNil(browser.welcomePicker)
        source.wrappedValue = true
        engine.wrappedValue = false
        XCTAssertTrue(source.wrappedValue)
        browser.welcoming = false
        XCTAssertNil(browser.welcomePicker)
    }

    func testStarterSquaresStayAsleepAndReplayRespectsRemoval() throws {
        _ = NSApplication.shared
        CleanWorld.reset()
        let browser = Browser(record: WindowRecord())
        let welcomed = browser.prefs.welcomed
        defer {
            browser.prefs.welcomed = welcomed
            browser.closeAll()
            CleanWorld.reset()
        }
        browser.prefs.welcomed = false
        browser.newTab()
        let active = try XCTUnwrap(browser.active)
        browser.addStarterPins()
        browser.addStarterPins()
        XCTAssertEqual(browser.squarePins.map { $0.home?.host }, ["mail.google.com", "calendar.google.com", "chatgpt.com"])
        XCTAssertTrue(browser.squarePins.allSatisfy { $0.built == nil })
        XCTAssertTrue(browser.active === active)
        let mail = try XCTUnwrap(browser.squarePins.first)
        browser.prefs.welcomed = true
        browser.deletePin(mail)
        browser.addStarterPins()
        XCTAssertEqual(browser.squarePins.map { $0.home?.host }, ["calendar.google.com", "chatgpt.com"])
        XCTAssertEqual(Pins.defs(browser.spaceID).count, 2)
    }

    func testStarterSquaresKeepAnImportedAccountAndListedBookmark() {
        _ = NSApplication.shared
        CleanWorld.reset()
        let browser = Browser(record: WindowRecord())
        let welcomed = browser.prefs.welcomed
        defer {
            browser.prefs.welcomed = welcomed
            browser.closeAll()
            CleanWorld.reset()
        }
        browser.prefs.welcomed = false
        let inbox = PinDef(id: UUID(), letter: "I", home: "https://mail.google.com/mail/u/1/", title: "Inbox")
        let row = PinDef(id: UUID(), letter: "C", home: "https://chatgpt.com/c/example", title: "Saved", listed: true)
        Pins.set(browser.spaceID, [inbox, row], from: browser)
        browser.pinsChanged(in: browser.spaceID)
        browser.addStarterPins()
        XCTAssertEqual(browser.squarePins.count, 3)
        XCTAssertTrue(browser.squarePins.contains { $0.pinID == inbox.id && $0.home?.absoluteString == inbox.home })
        XCTAssertEqual(browser.listedPins.map(\.pinID), [row.id])
    }

    /// A page without Back and Skip used to shrink its entire scroll column
    /// to the card's width, stranding it at the leading edge of the window.
    func testWelcomeCentersInTheAvailablePageWithOrWithoutNavigation() {
        _ = NSApplication.shared
        for size in [CGSize(width: 1800, height: 1130), CGSize(width: 980, height: 740),
                     CGSize(width: 640, height: 420), CGSize(width: 410, height: 520)] {
            for navigation in [false, true] {
                var rect = CGRect.zero
                let root = WelcomeLayout(.dawn, back: navigation ? {} : nil) { _ in
                    Color.white.frame(width: 300, height: 48)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("page")) } action: { rect = $0 }
                }
                .coordinateSpace(name: "page")
                .frame(width: size.width, height: size.height)
                let host = NSHostingView(rootView: root)
                host.frame = CGRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(rect.midX, size.width / 2, accuracy: 1, "\(size), navigation \(navigation)")
                XCTAssertTrue(rect.minY > size.height / 2 && rect.maxY <= size.height)
            }
        }
    }

    func testWelcomeActionsUseDesktopSizing() {
        _ = NSApplication.shared
        let button = NSHostingView(rootView: WelcomeButton("Continue") {})
        XCTAssertEqual(button.fittingSize.height, 34, accuracy: 1)
        XCTAssertLessThanOrEqual(button.fittingSize.width, 224)
        let paper = NSHostingView(rootView: Color.clear.frame(height: 10).welcomePaper())
        paper.frame = CGRect(x: 0, y: 0, width: 900, height: 50)
        XCTAssertLessThanOrEqual(paper.fittingSize.width, 404)
    }

    func testReplayIsInGeneralAndSearchable() {
        for term in ["welcome", "replay", "onboarding"] {
            XCTAssertTrue(SettingsIndex.find(term).contains { $0.id == "general.welcome" && $0.page == .general })
        }
    }

    func testGuideReusesBlankTabAndOpensBothLocalPages() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            CleanWorld.reset()
        }
        browser.leaveFiles()
        browser.welcoming = false
        browser.newsShowing = false
        browser.newTab()
        let blank = try XCTUnwrap(browser.active)
        let count = browser.tabs.count
        browser.openFieldGuide()
        XCTAssertTrue(browser.active === blank)
        XCTAssertEqual(browser.tabs.count, count + 1)
        let first = try XCTUnwrap(browser.active)
        let second = try XCTUnwrap(browser.tabs.first { $0.address == FieldGuide.field.url })
        XCTAssertEqual(first.address, FieldGuide.column.url)
        XCTAssertNil(Sync.page(of: first, in: browser.spaceID))
        XCTAssertNil(Sync.page(of: second, in: browser.spaceID))
        for _ in 0..<100 {
            if first.title == FieldGuide.column.title && second.title == FieldGuide.field.title { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(first.title, FieldGuide.column.title)
        XCTAssertEqual(second.title, FieldGuide.field.title)
        browser.select(second)
        XCTAssertTrue(browser.openPages(matching: "column").contains { $0.tab == first.id })
        browser.record.rows = browser.allRows()
        let restored = browser.loadRow(browser.spaceID)
        let guides = restored.tabs.compactMap { $0.address.flatMap(FieldGuide.init(url:)) }
        XCTAssertEqual(Set(guides), [.column, .field])
        XCTAssertEqual(restored.tabs.first { $0.id == restored.active }?.address, FieldGuide.field.url)
    }

    func testAnIncomingPageKeepsTheForeground() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            CleanWorld.reset()
        }
        browser.newTab()
        let link = try XCTUnwrap(browser.active)
        link.restore(url: try XCTUnwrap(URL(string: "https://example.org/article")), title: "Article")
        browser.openFieldGuide(inFront: false)
        XCTAssertTrue(browser.active === link)
        XCTAssertEqual(browser.tabs.suffix(2).map(\.address), [FieldGuide.column.url, FieldGuide.field.url])
    }
}
