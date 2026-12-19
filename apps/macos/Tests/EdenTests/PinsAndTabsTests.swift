import AppKit
import EdenCore
import WebKit
import XCTest
@testable import Eden

/// What a page, an extension or a drop may do to your pins and tabs, and
/// what a tab keeps through a rename, ⇧⌘T, Duplicate and Clear History
/// (#76). Windows far off every screen, never activated.
@MainActor
final class PinsAndTabsTests: XCTestCase {
    private var browsers: [Browser] = []
    private var folders: [URL] = []
    private var place: NewTabPlace?

    override class func setUp() {
        setenv("EDEN_PROBE", "pins-and-tabs-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() async throws {
        try await super.setUp()
        CleanWorld.reset()
    }

    override func tearDown() async throws {
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            Browsers.discard(browser)
            browser.closeAll()
            CleanWorld.reset(space: browser.spaceID)
        }
        browsers.removeAll()
        if let place { Shared.prefs.newTabPlace = place }
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders.removeAll()
        try await super.tearDown()
    }

    // MARK: - what a page may close

    /// A page's close() closes only a tab a page opened. A tab you opened
    /// yourself, whose history a sign-in left one page long, stays, and so
    /// does a pin, still a pin.
    func testAPageClosesOnlyATabAPageOpenedAndNeverAPin() throws {
        let browser = try makeBrowser(count: 3)
        let yours = browser.tabs[0], pinned = browser.tabs[1], opened = browser.tabs[2]
        browser.pin(pinned)
        // Even a pin a page had once opened is yours now.
        pinned.opener = yours.id
        opened.opener = yours.id

        browser.webViewDidClose(yours.web)
        XCTAssertTrue(browser.tabs.contains { $0 === yours }, "a tab you opened is not the page's to close")

        browser.webViewDidClose(pinned.web)
        XCTAssertTrue(browser.tabs.contains { $0 === pinned })
        XCTAssertNotNil(pinned.pin, "a page never unpins a pin")
        XCTAssertTrue(Pins.defs(browser.spaceID).contains { $0.id == pinned.pinID }, "still among the space's pins")

        browser.select(opened)
        browser.webViewDidClose(opened.web)
        XCTAssertFalse(browser.tabs.contains { $0 === opened }, "a tab a page opened closes itself")
        XCTAssertEqual(browser.activeID, yours.id, "back on the page that opened it")
    }

    // MARK: - what an extension may pin

    /// A tab an extension pins reads pinned to extensions, and is never one
    /// of your pins: not among the space's pins, nor moved among them.
    @available(macOS 15.4, *)
    func testAnExtensionsPinIsNeverOneOfYours() async throws {
        let context = try await extensionContext()
        let browser = try makeBrowser(count: 3)
        let yours = browser.tabs[0], theirs = browser.tabs[2]
        browser.pin(yours)
        let adapter = Extensions.shared.adapter(for: theirs)
        XCTAssertFalse(adapter.isPinned(for: context))

        try await adapter.setPinned(true, for: context)
        XCTAssertNil(theirs.pin, "not a pin of yours")
        XCTAssertTrue(theirs.extensionPinned)
        XCTAssertTrue(adapter.isPinned(for: context), "pinned to the extension that asked")
        XCTAssertEqual(browser.pinnedCount, 1)
        let saved = Pins.defs(browser.spaceID) + Pins.shared(browser.profileID)
        XCTAssertFalse(saved.contains { $0.home.contains("tab-3") }, "never saved: \(saved.map(\.home))")
        XCTAssertTrue(saved.contains { $0.home.contains("tab-1") }, "yours still is")

        // Unpinned by the extension: an ordinary tab, and your pin stays.
        try await adapter.setPinned(false, for: context)
        XCTAssertFalse(theirs.extensionPinned)
        XCTAssertFalse(adapter.isPinned(for: context))
        XCTAssertNotNil(yours.pin)

        // Swapped for another view where it stands, as an extension's page
        // sent to a website is: still pinned for the extension.
        try await adapter.setPinned(true, for: context)
        let index = try XCTUnwrap(browser.tabs.firstIndex { $0 === theirs })
        browser.replace(theirs, going: try XCTUnwrap(URL(string: "https://tab-3.example/next")))
        let swapped = browser.tabs[index]
        XCTAssertFalse(swapped === theirs)
        XCTAssertTrue(swapped.extensionPinned, "the swap keeps the extension's pin")
        XCTAssertNil(swapped.pin)

        // Pinned by you after an extension did: a real pin, no longer marked.
        browser.pin(swapped)
        XCTAssertNotNil(swapped.pin)
        XCTAssertFalse(swapped.extensionPinned)
        XCTAssertTrue(Extensions.shared.adapter(for: swapped).isPinned(for: context))
    }

    // MARK: - a slept tab's place

    /// Every window's sleeping tabs keep their place: a tab put to sleep in
    /// one window leaves another window's alone.
    func testAPlaceKeptInOneWindowOutlivesASleepInAnother() throws {
        let first = try makeBrowser(count: 1), second = try makeBrowser(count: 1)
        let mine = try XCTUnwrap(first.tabs.first), theirs = try XCTUnwrap(second.tabs.first)
        KeptPlace.remember(##"["https://tab-1.example/","#main","",400,0]"##, for: mine, in: first)
        KeptPlace.remember(nil, for: theirs, in: second)
        XCTAssertNotNil(KeptPlace.script(for: mine))
        XCTAssertNil(KeptPlace.script(for: theirs))
    }

    // MARK: - a tab's name

    func testARenamedTabComesBackNamed() throws {
        let browser = try makeBrowser(count: 3)
        let named = browser.tabs[1], plain = browser.tabs[2]
        let namedAddress = try XCTUnwrap(named.address), plainAddress = try XCTUnwrap(plain.address)
        named.name = "Work"
        browser.close(named)
        XCTAssertEqual(browser.recentlyClosed.first?.label, "Work", "Recently Closed calls it by its name")
        browser.reopen()
        XCTAssertEqual(browser.tabs.first { $0.address == namedAddress }?.name, "Work")

        browser.close(plain)
        browser.reopen()
        XCTAssertNil(browser.tabs.first { $0.address == plainAddress }?.name, "never named, it comes back without one")
    }

    func testABatchReopensEachTabNamed() throws {
        let browser = try makeBrowser(count: 4)
        browser.tabs[1].name = "Work"
        browser.tabs[3].name = "Reading"
        let addresses = browser.tabs.compactMap(\.address)
        browser.closeTabsBelow(browser.tabs[0])
        browser.reopen()
        let names = addresses.map { address in browser.tabs.first { $0.address == address }?.name }
        XCTAssertEqual(names, [nil, "Work", nil, "Reading"])
    }

    /// A rename left as it was gives the tab no name of its own: it goes on
    /// following its page.
    func testARenameLeftAsItWasGivesNoName() throws {
        let browser = try makeBrowser(count: 1)
        let tab = try XCTUnwrap(browser.tabs.first)
        browser.beginTabRename(tab)
        XCTAssertEqual(browser.tabDraft, tab.title)
        browser.commitTabEdit()
        XCTAssertNil(tab.name)

        browser.beginTabRename(tab)
        browser.tabDraft = "  Mine "
        browser.commitTabEdit()
        XCTAssertEqual(tab.name, "Mine")

        // Named, left as it was: still that name.
        browser.beginTabRename(tab)
        browser.commitTabEdit()
        XCTAssertEqual(tab.name, "Mine")

        // Emptied: the page's title back.
        browser.beginTabRename(tab)
        browser.tabDraft = ""
        browser.commitTabEdit()
        XCTAssertNil(tab.name)
    }

    // MARK: - Clear History

    func testClearingARangeKeepsWhatWasClosedBefore() throws {
        let browser = try makeBrowser(count: 4)
        let kept = try XCTUnwrap(browser.tabs[1].address)
        browser.close(browser.tabs[1])
        browser.closeTabsBelow(browser.tabs[0])
        XCTAssertEqual(browser.recentlyClosed.count, 2)
        let cutoff = try XCTUnwrap(browser.ghosts.last?.at)
        browser.clearHistory(span: .custom, since: cutoff)
        XCTAssertEqual(browser.ghosts.map(\.url), [kept], "the bulk close goes whole")
        browser.reopen()
        XCTAssertTrue(browser.tabs.contains { $0.address == kept })
    }

    func testClearHistoryEmptiesRecentlyClosed() throws {
        let browser = try makeBrowser(count: 4)
        browser.close(browser.tabs[3])
        browser.closeTabsBelow(browser.tabs[0])
        XCTAssertFalse(browser.recentlyClosed.isEmpty)

        browser.clearHistory()
        XCTAssertTrue(browser.ghosts.isEmpty)
        XCTAssertTrue(browser.recentlyClosed.isEmpty)
        let count = browser.tabs.count
        browser.reopen()
        XCTAssertEqual(browser.tabs.count, count, "⇧⌘T brings back nothing cleared")
    }

    // MARK: - words dropped on the column

    func testWordsDroppedAreSearchedForAndAnAddressOpens() throws {
        let browser = try makeBrowser(count: 1)
        let word = try XCTUnwrap(browser.dropped("serendipity"))
        XCTAssertEqual(word, browser.searchURL(for: "serendipity"))
        // A selection over several lines is one search, its spaces single.
        XCTAssertEqual(browser.dropped("  hello\n\n  world\t"), browser.searchURL(for: "hello world"))
        XCTAssertEqual(browser.dropped("apple.com")?.absoluteString, "https://apple.com")
        XCTAssertEqual(browser.dropped(" https://example.org/a?b=1 ")?.absoluteString, "https://example.org/a?b=1")
    }

    func testNoScriptNoBlanksNoIds() throws {
        let browser = try makeBrowser(count: 1)
        // Script and an extension's page never open: searched for as words at most.
        for text in ["javascript:alert(1)", "chrome-extension://abc/page.html"] {
            XCTAssertEqual(browser.dropped(text), browser.searchURL(for: text), text)
        }
        XCTAssertNil(browser.dropped("   \n "))
        let id = UUID().uuidString
        for own in [id, "tab:\(id)", "group:\(id)", "eden-group:\(id)"] {
            XCTAssertNil(browser.dropped(own), own)
        }
        // A sentence that only mentions an id is still words.
        XCTAssertNotNil(browser.dropped("what is \(id)"))
    }

    // MARK: - Duplicate

    func testDuplicateKeepsBackAndForward() async throws {
        try await checkDuplicate(sleeping: false)
    }

    func testDuplicateOfASleepingTabKeepsBackAndForward() async throws {
        try await checkDuplicate(sleeping: true)
    }

    private func checkDuplicate(sleeping: Bool) async throws {
        let server = try LocalPageServer([
            "/a": .init(type: "text/html", body: "<!doctype html><title>A</title>First page"),
            "/b": .init(type: "text/html", body: "<!doctype html><title>B</title>Middle page"),
            "/c": .init(type: "text/html", body: "<!doctype html><title>C</title>Last page"),
        ])
        defer { server.stop() }
        let browser = try makeBrowser(count: 0)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.contentView = nil
            window.close()
        }
        let a = server.url("/a"), b = server.url("/b"), c = server.url("/c")
        let source = browser.open(a, foreground: true)
        window.contentView = source.web
        try await arrive(at: a, in: source)
        source.go(to: b)
        try await arrive(at: b, in: source)
        source.go(to: c)
        try await arrive(at: c, in: source)
        source.back()
        try await arrive(at: b, in: source)

        if sleeping {
            browser.newTab()
            source.sleep(picture: nil)
            XCTAssertNil(source.built)
        }
        browser.duplicate([source])
        let duplicate = try XCTUnwrap(browser.active)
        XCTAssertFalse(duplicate === source)
        window.contentView = duplicate.web
        try await arrive(at: b, in: duplicate)
        XCTAssertEqual(duplicate.pages(back: true).map(\.url), [a])
        XCTAssertEqual(duplicate.pages(back: false).map(\.url), [c])
        XCTAssertEqual(source.address, b, "the tab duplicated stays where it was")
    }

    private func arrive(at url: URL, in tab: Tab, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 {
            if tab.committed == url, tab.built?.isLoading == false { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("never arrived at \(url)", file: file, line: line)
    }

    // MARK: - a window a middle-click opens

    /// The middle button grants one window as any press does, and says it
    /// goes behind; a press of another kind after it says otherwise.
    func testAMiddlePressGrantsOneWindowBehind() {
        var gesture = PopupGesture()
        gesture.record(origin: "https://a.example:443", kind: "middle", now: 1)
        XCTAssertTrue(gesture.middle)
        XCTAssertTrue(gesture.take(origin: "https://a.example:443", mainFrame: true, now: 1.2))
        XCTAssertFalse(gesture.take(origin: "https://a.example:443", mainFrame: true, now: 1.3))
        gesture.record(origin: "https://a.example:443", kind: "input", now: 2)
        XCTAssertFalse(gesture.middle)
        // The click that follows the press is the same interaction.
        gesture.record(origin: "https://a.example:443", kind: "middle", now: 3)
        gesture.record(origin: "https://a.example:443", kind: "click", now: 3.1)
        XCTAssertTrue(gesture.middle)
    }

    // MARK: - profiles in one window

    /// A profile's window swapped in takes the desktop you are on: ordered
    /// in with .moveToActiveSpace, put back afterwards. Only the flags are
    /// checked: nothing is ordered in here.
    func testASwappedWindowJoinsTheDesktopYouAreOn() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        var during: NSWindow.CollectionBehavior = []
        OneWindow.onActiveSpace(window, after: nil) { during = window.collectionBehavior }
        XCTAssertTrue(during.contains(.moveToActiveSpace))
        XCTAssertTrue(during.contains(.fullScreenPrimary), "full screen still allowed")
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(window.collectionBehavior, [.fullScreenPrimary], "only for the order-in")

        XCTAssertEqual(OneWindow.joiningActiveSpace([.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]),
                       [.moveToActiveSpace, .fullScreenAuxiliary])

        // The window it replaces isn't on the desktop you are on (never
        // shown): nothing is moved.
        let elsewhere = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                                 styleMask: [.titled], backing: .buffered, defer: true)
        elsewhere.isReleasedWhenClosed = false
        XCTAssertFalse(elsewhere.isOnActiveSpace)
        OneWindow.onActiveSpace(window, after: elsewhere) { during = window.collectionBehavior }
        XCTAssertEqual(during, [.fullScreenPrimary])
    }

    // MARK: - making things

    /// A browser with `count` tabs on addresses of their own, each after
    /// the last, registered so extensions find it.
    private func makeBrowser(count: Int) throws -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        if place == nil { place = browser.prefs.newTabPlace }
        browser.prefs.newTabPlace = .end
        browser.prefs.usesTabGroups = false
        Browsers.register(browser)
        browsers.append(browser)
        for number in 0..<count {
            browser.newTab()
            let url = try XCTUnwrap(URL(string: "https://tab-\(number + 1).example/"))
            browser.tabs.last?.restore(url: url, title: "Tab \(number + 1)")
        }
        return browser
    }

    /// The manifest of an extension that asks for tabs only.
    private struct Manifest: Encodable {
        let manifest_version = 3
        let name = "Pins a tab"
        let version = "1"
        let permissions = ["tabs"]
    }

    @available(macOS 15.4, *)
    private func extensionContext() async throws -> WKWebExtensionContext {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pins-and-tabs-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        folders.append(folder)
        try JSONEncoder().encode(Manifest()).write(to: folder.appendingPathComponent("manifest.json"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        context.uniqueIdentifier = "pins-and-tabs-\(UUID().uuidString)"
        context.setPermissionStatus(.grantedExplicitly, for: .tabs)
        return context
    }
}
