import AppKit
import SwiftUI
import XCTest
@testable import Eden

@MainActor
final class SidebarPressTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        // Pins are kept for the space in every window (Pins.swift): put
        // down, or the next test's window would hold them too, its rows
        // under their grid.
        for browser in browsers {
            browser.cancelTabEdit()
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
        }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await settle()
        try await super.tearDown()
    }

    override class func setUp() {
        setenv("EDEN_PROBE", "sidebar-press-\(getpid())", 1)
        super.setUp()
    }

    /// From a space as a new install has it, whatever the suites before
    /// left in this process's world (CleanWorld).
    override func setUp() async throws {
        try await super.setUp()
        CleanWorld.reset()
    }

    func testSelectsOnPressWithoutEditingOnRelease() async throws {
        let browser = makeBrowser()
        let first = browser.tabs[0]
        let window = makeWindow(browser)
        try await settle()
        let point = rowPoint(0, in: window)
        try await post(.leftMouseDown, at: point, in: window)
        XCTAssertEqual(browser.activeID, first.id, "The page must change while the button is held")
        XCTAssertNil(browser.editingTab)
        try await post(.leftMouseUp, at: point, in: window)
        XCTAssertNil(browser.editingTab, "Releasing the selecting press must not name the tab")
        try await post(.leftMouseDown, at: point, in: window)
        try await post(.leftMouseUp, at: point, in: window)
        XCTAssertNil(browser.editingTab, "A single click on the tab you're on does nothing: the address is the bar's")
        XCTAssertFalse(browser.editing)
    }

    func testPressThenDragStillReordersWithoutEditing() async throws {
        let browser = makeBrowser()
        let first = browser.tabs[0]
        let window = makeWindow(browser)
        try await settle()
        let start = rowPoint(0, in: window)
        try await post(.leftMouseDown, at: start, in: window)
        XCTAssertEqual(browser.activeID, first.id)
        for distance in [8.0, 20, 40, 60] {
            try await post(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - distance), in: window)
        }
        try await post(.leftMouseUp, at: NSPoint(x: start.x, y: start.y - 60), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs.last?.id, first.id)
        XCTAssertNil(browser.editingTab)
    }

    func testSplitPaddingClickAfterEarlierSelectionIsNotSuppressed() async throws {
        let browser = makeBrowser()
        let tabs = browser.tabs
        browser.prefs.splitView = true
        browser.pair(tabs[1], with: tabs[0], onLeft: false)
        browser.select(tabs[2])
        let window = makeWindow(browser)
        try await settle()
        let title = rowPoint(0, in: window)
        try await post(.leftMouseDown, at: title, in: window)
        try await post(.leftMouseUp, at: title, in: window)
        browser.select(tabs[2])
        try await settle()
        let padding = NSPoint(x: 14, y: title.y)
        try await post(.leftMouseDown, at: padding, in: window)
        XCTAssertEqual(browser.activeID, tabs[0].id, "The leading padding must also select on press")
        try await post(.leftMouseUp, at: padding, in: window)
        XCTAssertEqual(browser.activeID, tabs[0].id)
    }

    // What else a press in the column does, checked when it landed (#625).

    func testPressOnTheCrossLeavesTheRowAlone() async throws {
        // The cross is there only under the pointer (onHover), which a
        // hidden test gives the row through the bench (Bench.hoverRows), as
        // IconColumnTests does. Under it, its place at the end of the row
        // takes the press, so the row isn't selected under a click meant for
        // the cross, and the click closes the tab. (Before, the cross's reach
        // took a press with no pointer on the row too, and the test pressed
        // there unhovered; since the cross became one that wears its square
        // under the pointer, its reach comes and goes with it.) The press
        // goes through the app, as a real one does: the cross takes it as
        // a split's half's does (CloseClick), by the event AppKit is
        // delivering, which one sent straight to the window isn't (#41).
        let browser = makeBrowser()
        let first = browser.tabs[0], second = browser.tabs[1], before = browser.activeID
        XCTAssertNotEqual(before, first.id)
        XCTAssertNotEqual(before, second.id)
        let window = makeWindow(browser)
        try await settle()
        Bench.hoverRows[first.id]?(true)
        try await settle()
        let cross = NSPoint(x: browser.prefs.sideWidth - 24, y: rowPoint(0, in: window).y)
        try await post(.leftMouseDown, at: cross, in: window)
        XCTAssertEqual(browser.activeID, before, "A press on the cross must not select its row")
        try await post(.leftMouseUp, at: cross, in: window)
        try await settle()
        XCTAssertEqual(browser.activeID, before)
        XCTAssertFalse(browser.tabs.contains { $0 === first }, "its click closes the tab")
        // The next row, now the first, still selects on press.
        let title = rowPoint(0, in: window)
        try await post(.leftMouseDown, at: title, in: window)
        XCTAssertEqual(browser.activeID, second.id, "The rest of the row still selects on press")
        try await post(.leftMouseUp, at: title, in: window)
    }

    func testRenameFieldKeepsItsClicks() async throws {
        let browser = makeBrowser()
        let first = browser.tabs[0]
        browser.select(first)
        let window = makeWindow(browser)
        try await settle()
        browser.beginTabRename(first)
        try await settle()
        // The field's own press waits in a loop for its release from the
        // queue: the release is queued first, in this process only.
        let point = rowPoint(0, in: window)
        NSApp.postEvent(try event(.leftMouseUp, at: point, in: window), atStart: false)
        window.sendEvent(try event(.leftMouseDown, at: point, in: window))
        try await settle()
        XCTAssertEqual(browser.editingTab, first.id, "A click in the name field keeps the rename open")
        XCTAssertEqual(browser.activeID, first.id)
        browser.tabDraft = "Renamed"
        browser.commitTabEdit()
        XCTAssertEqual(first.name, "Renamed")
    }

    func testMusicBadgeWinsOnlyWhereItOverlapsTheResizeHandle() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let sidebar = (prefs.sidePosition, prefs.sideWidth, prefs.usesSpaces)
        let music = (prefs.showsPlayer, prefs.showsSpotifyPlayer, prefs.spotifyRowStyle)
        defer {
            (prefs.sidePosition, prefs.sideWidth, prefs.usesSpaces) = sidebar
            (prefs.showsPlayer, prefs.showsSpotifyPlayer, prefs.spotifyRowStyle) = music
        }
        prefs.sidePosition = .left
        prefs.sideWidth = 239
        prefs.usesSpaces = false
        prefs.roomyTabs = true
        prefs.showsPlayer = true
        prefs.showsSpotifyPlayer = true
        prefs.spotifyRowStyle = .artwork
        let source = SpotifyTests.FakeSpotify()
        source.reply = .playing(SpotifyTrack(title: "Song", artist: "Artist"))
        let player = source.player()
        await player.refresh()
        player.pauseFromRow()
        let window = makeWindow(root: SideBar(browser: browser, prefs: prefs, spotify: player),
                                width: prefs.sideWidth, height: 500)
        try await settle()
        XCTAssertTrue(player.showsRow)
        let badge = NSPoint(x: 233, y: 62)
        try await post(.leftMouseDown, at: badge, in: window)
        try await post(.leftMouseUp, at: badge, in: window)
        XCTAssertFalse(player.showsRow)
        XCTAssertEqual(source.activated, 0)
        XCTAssertEqual(source.sent, [.pause])
        XCTAssertEqual(prefs.sideWidth, 239)

        try await settle()
        try await post(.leftMouseDown, at: NSPoint(x: 233, y: 100), in: window)
        for x in [229, 225, 221, 217, 213] {
            try await post(.leftMouseDragged, at: NSPoint(x: x, y: 100), in: window)
        }
        try await post(.leftMouseUp, at: NSPoint(x: 213, y: 100), in: window)
        try await settle()
        XCTAssertLessThan(prefs.sideWidth, 239)
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.usesTabGroups, prefs.splitView, prefs.roomyTabs, prefs.newTabPlace)
        restorePreferences = {
            (prefs.usesTabGroups, prefs.splitView, prefs.roomyTabs, prefs.newTabPlace) = previous
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.usesTabGroups = false
        browser.prefs.splitView = false
        browser.prefs.roomyTabs = false
        // Each new tab after the last, so they stand in the order made and
        // the rows start at the column's top, the New Tab row under them:
        // new tabs go to the top unless told otherwise, and a second blank
        // one there would be the first one reused.
        browser.prefs.newTabPlace = .next
        for word in ["one", "two", "three"] {
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        return browser
    }

    private func makeWindow(_ browser: Browser) -> NSWindow {
        makeWindow(root: SideBar(browser: browser, prefs: browser.prefs), width: browser.prefs.sideWidth, height: 500)
    }

    private func makeWindow<V: View>(root: V, width: CGFloat = 250, height: CGFloat = 40) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.orderFrontRegardless()
        windows.append(window)
        return window
    }

    private func rowPoint(_ index: Int, in window: NSWindow) -> NSPoint {
        NSPoint(x: 70, y: window.frame.height - Metrics.columnTop - 14 - CGFloat(index) * 30)
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    /// A folder's or a group's name ends the same way, in its heading.
    func testAGroupsNameIsKeptOnAClickElsewhere() async throws {
        let browser = makeBrowser()
        browser.prefs.usesTabGroups = true
        let window = makeWindow(browser)
        let id = browser.addTabGroup(containing: browser.tabs[0])
        try await settle()
        XCTAssertEqual(browser.editingGroupID, id)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView, "The heading's field must have the keys")
        XCTAssertEqual(editor.string, "Group 1")
        XCTAssertEqual(editor.selectedRange().length, (editor.string as NSString).length, "Its name selected, so typing replaces it")
        editor.insertText("Reading", replacementRange: editor.selectedRange())
        try await clickBelowTheRows(in: window)
        XCTAssertNil(browser.editingGroupID)
        XCTAssertEqual(browser.tabGroups.first { $0.id == id }?.name, "Reading")
    }

    /// Escape leaves the name as it was, though the field, going, ends its
    /// edit after it.
    func testEscapeLeavesAGroupsNameAsItWas() async throws {
        let browser = makeBrowser()
        browser.prefs.usesTabGroups = true
        let window = makeWindow(browser)
        let id = browser.addTabGroup(containing: browser.tabs[0])
        try await settle()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Reading", replacementRange: editor.selectedRange())
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await settle()
        XCTAssertNil(browser.editingGroupID)
        XCTAssertEqual(browser.tabGroups.first { $0.id == id }?.name, "Group 1")
    }

    /// A menu still closing can refuse the first request for the keys.
    /// Refuse it here without putting up a menu on the user's screen.
    private final class MenuWindow: NSWindow {
        var refuseOnce: (() -> Void)?

        override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
            if responder is NameField.Field, let refuseOnce {
                self.refuseOnce = nil
                refuseOnce()
                return false
            }
            return super.makeFirstResponder(responder)
        }
    }

    func testFolderNameRetriesAfterMenuDismissalButNotAfterCancellation() async throws {
        let browser = makeBrowser()
        let window = MenuWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: browser.prefs.sideWidth, height: 500),
                                styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        window.orderFrontRegardless()
        windows.append(window)
        window.refuseOnce = {}
        let id = try XCTUnwrap(browser.newKeptGroup())
        defer { browser.ungroupKept(id) }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(window.refuseOnce)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertEqual(editor.string, "New Folder")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 10))
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await settle()

        window.refuseOnce = { browser.editingGroupID = nil }
        browser.editingGroupID = id
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(window.refuseOnce)
        XCTAssertNil(browser.editingGroupID)
        XCTAssertFalse(window.firstResponder is NSTextView)
        XCTAssertEqual(browser.columnGroup(id)?.name, "New Folder")
    }

    /// Well below the rows and the New Tab row, above the column's foot.
    private func clickBelowTheRows(in window: NSWindow) async throws {
        let point = NSPoint(x: 70, y: 150)
        try await post(.leftMouseDown, at: point, in: window)
        try await post(.leftMouseUp, at: point, in: window)
        try await settle()
    }

    /// The presses, releases and drags here come through the app, as real
    /// ones do; only the name field's own press, which takes its release
    /// off the queue itself, is handed to the window. A press reads the
    /// keys held with it from the event the app was handed (TabClick); one
    /// handed straight to the window was never heard there, so the press
    /// read the keys held on this Mac's keyboard instead. ⌘ held in another
    /// app while the suite ran made it a ⌘-click, which picks the tab rather
    /// than selecting it, and a split's half, a row or a pin wasn't selected
    /// on press now and then (#55).
    private func post(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, clicks: Int = 1) async throws {
        let event = try event(type, at: point, in: window, clicks: clicks)
        XCTAssertTrue(AppQueue.deliver(event, in: window), "The app never took the \(type) off its queue")
        try await Task.sleep(for: .milliseconds(30))
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, clicks: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
    }
}
