import EdenCore
import AppKit
import SwiftUI
import XCTest
@testable import Eden

/// Carry tabs between groups, pins and other devices in a borderless
/// window kept off screen.
@MainActor
final class RowCarryTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?
    /// How far down the run starts: at the column's top, with nothing kept
    /// above the line, so no line (#6); a group is among the tabs, under it.
    private var runTop: CGFloat = 0

    override class func setUp() {
        setenv("EDEN_PROBE", "row-carry-\(getpid())", 1)
        super.setUp()
    }

    /// From a space as a new install has it, whatever the suites before
    /// left in this process's world (CleanWorld).
    override func setUp() async throws {
        try await super.setUp()
        CleanWorld.reset()
    }

    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("row-carry-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.subhajit.eden.beta.test.\(world)")
        }
        super.tearDown()
    }

    override func tearDown() async throws {
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    // MARK: - with tab groups: the rows part where it would land

    /// "one", "two" and "three" in a group at the top, "four" and "five"
    /// in none below it. The group: its heading 3–25, its tabs 27–55,
    /// 57–85 and 87–115, its foot at 118; the loose tabs from 120, 30 apart.
    private func makeGrouped() -> (Browser, UUID, [Eden.Tab]) {
        let browser = makeBrowser()
        browser.prefs.usesTabGroups = true
        let t = browser.tabs
        let group = browser.addTabGroup(containing: t[0])
        for tab in t[1...2] { browser.move(tab, toGroup: group) }
        // Named: a new group's heading is its name being typed.
        browser.editingGroupID = nil
        browser.select(t[4])
        return (browser, group, t)
    }

    private func carry(from start: CGFloat, to end: CGFloat, in window: NSWindow,
                       letGo: Bool = true) async throws {
        try await send(.leftMouseDown, at: point(y: start, in: window), in: window)
        let step: CGFloat = end < start ? -2 : 2
        for y in stride(from: start + step, through: end, by: step) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        if letGo { try await send(.leftMouseUp, at: point(y: end, in: window), in: window) }
    }

    /// A column far longer than its window builds only the rows round
    /// what it shows and round the tab in front (InSight); a group carried
    /// by its heading is built whole wherever the column is scrolled to
    /// under it, so the carry goes on, and is let go where the hand is.
    func testAGroupInHandStaysBuiltAsTheColumnScrollsAwayFromIt() async throws {
        let browser = makeBrowser(count: 200)
        browser.prefs.usesTabGroups = true
        let t = browser.tabs
        let group = browser.addTabGroup(containing: t[0])
        for tab in t[1...2] { browser.move(tab, toGroup: group) }
        browser.editingGroupID = nil
        // In front in the middle, so the rows round it, built too, are
        // neither those carried nor those they are carried to.
        browser.select(t[100])
        let window = makeWindow(browser)
        try await ready(browser)
        let scroll = try XCTUnwrap(scrollView(in: window), "the column's scroll view")
        let clip = scroll.contentView
        clip.scroll(to: .zero)
        scroll.reflectScrolledClipView(clip)
        try await settle()
        XCTAssertNotNil(Bench.hoverRows[t[2].id], "the top's rows built")
        XCTAssertNil(Bench.hoverRows[t[195].id], "the foot's not")

        // The group's heading (3–25) picked up and carried a little.
        try await carry(from: 14, to: 24, in: window, letGo: false)
        XCTAssertEqual(CarryGuard.count, 1, "in hand")
        let foot = (scroll.documentView?.frame.height ?? 0) - clip.bounds.height
        clip.scroll(to: NSPoint(x: 0, y: foot))
        scroll.reflectScrolledClipView(clip)
        try await settle()
        XCTAssertNotNil(Bench.hoverRows[t[195].id], "the rows scrolled to built")
        XCTAssertNil(Bench.hoverRows[t[10].id], "the top's let go")
        XCTAssertTrue(t[0...2].allSatisfy { Bench.hoverRows[$0.id] != nil }, "but not the group in hand, nor its rows")
        XCTAssertEqual(CarryGuard.count, 1, "still in hand")
        try await send(.leftMouseDragged, at: point(y: 26, in: window), in: window)
        try await settle()
        XCTAssertEqual(CarryGuard.count, 1, "and carried on, down there")

        try await send(.leftMouseUp, at: point(y: 26, in: window), in: window)
        try await settle()
        XCTAssertEqual(CarryGuard.count, 0, "let go")
        XCTAssertEqual(Set(browser.tabs.map(\.id)), Set(t.map(\.id)), "every tab still there")
        XCTAssertEqual(browser.tabs(in: group).map(\.id), t[0...2].map(\.id), "its tabs with it")
        XCTAssertGreaterThan(browser.sideItems.firstIndex { $0.id == .group(group) } ?? 0, 150,
                             "let go where the hand was, down the column")
    }

    /// The scroll view holding the rows: the tallest document in the window.
    private func scrollView(in window: NSWindow) -> NSScrollView? {
        func scrolls(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
        }
        return window.contentView.map(scrolls)?.max {
            ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0)
        }
    }

    func testATabCarriedAlongItsGroupMovesAsItGoes() async throws {
        let (browser, group, t) = makeGrouped()
        let window = makeWindow(browser)
        try await ready(browser)
        try await carry(from: 41, to: 101, in: window, letGo: false)
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [t[1], t[2], t[0]].map(\.id),
                       "the others made way before it was let go")
        try await send(.leftMouseUp, at: point(y: 101, in: window), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [t[1], t[2], t[0]].map(\.id), "and it stays where it was shown")
    }

    /// A tab in no group carried up over a group: its own run (the tabs in
    /// none) doesn't move, the group's rows part where it would land, and
    /// the gap follows the hand from tab to tab until it is let go there.
    func testTheGroupsRowsPartLiveForATabCarriedIntoIt() async throws {
        let (browser, group, t) = makeGrouped()
        let window = makeWindow(browser)
        try await ready(browser)
        SideBar.shownGap = nil
        // "five" up past "four": along its own run, it moves as it goes.
        try await carry(from: 164, to: 128, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(browser.tabs(in: nil).map(\.id), [t[4], t[3]].map(\.id), "four made way, while held")
        XCTAssertNil(SideBar.shownGap, "no gap along its own run")
        // On up over "three", then "two": the group parts before each.
        for y in stride(from: CGFloat(126), through: 100, by: -2) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.place, ColumnPlace(area: .open, group: group, index: 2), "over three's upper half: before three")
        XCTAssertEqual(SideBar.shownGap?.carried, .tab(t[4].id))
        XCTAssertEqual(SideBar.shownGap?.whole, true)
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [t[0], t[1], t[2]].map(\.id), "nothing moved into it yet")
        for y in stride(from: CGFloat(98), through: 66, by: -2) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.place, ColumnPlace(area: .open, group: group, index: 1), "on up: before two")
        try await send(.leftMouseUp, at: point(y: 66, in: window), in: window)
        try await settle()
        XCTAssertNil(SideBar.shownGap, "closed once let go")
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [t[0], t[4], t[1], t[2]].map(\.id), "where the gap was")
        XCTAssertEqual(browser.tabs(in: nil).map(\.id), [t[3].id])
    }

    /// A tab of a group carried down out of it: the tabs in no group part
    /// for it before the one it is over, and it lands there; carried back
    /// over its own group before it is let go, the gap closes and it stays.
    func testTheLooseTabsPartLiveForATabCarriedOutOfItsGroup() async throws {
        let (browser, group, t) = makeGrouped()
        let window = makeWindow(browser)
        try await ready(browser)
        SideBar.shownGap = nil
        // "one" down past "two" and "three": along its own group it moves as
        // it goes, no gap.
        try await carry(from: 41, to: 101, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [t[1], t[2], t[0]].map(\.id))
        XCTAssertNil(SideBar.shownGap)
        // On down, out of the group, over "four": the tabs in none part.
        for y in stride(from: CGFloat(103), through: 150, by: 2) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.place, ColumnPlace(area: .open, index: 2), "a gap among the tabs in no group, before five")
        XCTAssertEqual(browser.group(of: t[0]), group, "still in its group while held")
        // Back up over its group: the gap there closes, and it moves along
        // its own group again.
        for y in stride(from: CGFloat(148), through: 70, by: -2) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await settle()
        XCTAssertNil(SideBar.shownGap, "back over its own group: no gap")
        try await send(.leftMouseUp, at: point(y: 70, in: window), in: window)
        try await settle()
        XCTAssertEqual(browser.group(of: t[0]), group, "stays in its group")
        XCTAssertEqual(browser.tabs(in: nil).map(\.id), [t[3], t[4]].map(\.id))
    }

    func testATabCarriedOutOfItsGroupLandsAmongTheLooseTabs() async throws {
        let (browser, group, t) = makeGrouped()
        let window = makeWindow(browser)
        try await ready(browser)
        // "two" down past "three", out of the group, below everything.
        try await carry(from: 71, to: 260, in: window)
        try await settle()
        XCTAssertEqual(browser.tabs(in: group).map(\.id), [t[0], t[2]].map(\.id))
        XCTAssertEqual(browser.tabs(in: nil).map(\.id), [t[3], t[4], t[1]].map(\.id))
    }

    func testAFoldedGroupSpringsOpenUnderARestingTabAndFoldsAgainWhenLeft() async throws {
        let (browser, group, _) = makeGrouped()
        browser.toggleTabGroup(group)
        let window = makeWindow(browser)
        try await ready(browser)
        // Folded: its heading 3–25, its foot at 28; "four" 30–58, "five" 60–88.
        try await carry(from: 74, to: 14, in: window, letGo: false)
        XCTAssertEqual(browser.tabGroups.first?.collapsed, true, "not at once")
        try await Task.sleep(for: .milliseconds(Int(ColumnCarry.spring * 1000) + 300))
        XCTAssertEqual(browser.tabGroups.first?.collapsed, false, "open after resting on it")
        for y in stride(from: CGFloat(16), through: 300, by: 4) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await settle()
        XCTAssertEqual(browser.tabGroups.first?.collapsed, true, "folded again once the tab went elsewhere")
        try await send(.leftMouseUp, at: point(y: 300, in: window), in: window)
        try await settle()
        XCTAssertEqual(browser.tabs(in: group).count, 3)
    }

    // MARK: - one carry for the whole column (#6)
    //
    // Above the line the rows part as they do under it: a tab carried up
    // over the kept area, into a kept group, a group carried across the
    // line and back, a square carried into the rows and a row onto the
    // squares, and what won't go there holding still with nothing parted.

    /// Pins and kept groups are the space's, in every window: put away
    /// after the test, or the next one's column starts lower.
    private func keepsClean(_ browser: Browser) {
        addTeardownBlock { @MainActor in
            Pins.setGroups(browser.spaceID, [], from: nil)
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
        }
    }

    /// A square every space shows carried down into the rows: they part at
    /// the head of the kept area for it, and it is a row every space shows
    /// there; carried back onto the grid, a square every space shows again.
    func testASharedSquareCarriedIntoTheRowsAndBackStaysShared() async throws {
        let browser = makeBrowser()
        keepsClean(browser)
        let prefs = browser.prefs
        let shared = (prefs.usesSpaces, prefs.sharesPins)
        defer { (prefs.usesSpaces, prefs.sharesPins) = shared }
        prefs.usesSpaces = true
        prefs.sharesPins = true
        let t = browser.tabs
        browser.pin(t[0])
        browser.shareEverywhere(t[0])
        browser.pin(t[1], listed: true)
        browser.select(t[4])
        let window = makeWindow(browser)
        try await ready(browser)
        SideBar.shownGap = nil
        // The grid, 34 and 10 under it; then two 0–28, the line 30–48.
        let room = browser.prefs.sideWidth - 20
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: window.frame.height - Metrics.columnTop - y) }
        try await send(.leftMouseDown, at: at(10 + room / 6, 17), in: window)
        for y in stride(from: CGFloat(19), through: 44 + 20, by: 2) {
            try await send(.leftMouseDragged, at: at(10 + room / 6 + (y - 17) / 2, y), in: window)
        }
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.place, ColumnPlace(area: .kept, index: 0), "at the head, over two")
        try await send(.leftMouseUp, at: at(10 + room / 6 + 23, 44 + 20), in: window)
        try await settle()
        XCTAssertTrue(t[0].listed, "a row")
        XCTAssertTrue(t[0].everywhere, "still every space's")
        XCTAssertEqual(browser.listedPins.map(\.id), [t[0], t[1]].map(\.id))

        // No grid now: one 0–28, two 30–58. One carried up onto the grid
        // that opens for it: in front first, its page made, so the press
        // that picks it up doesn't start it loading under the hand.
        browser.select(t[0])
        try await ready(browser)
        try await send(.leftMouseDown, at: at(70, 14), in: window)
        for y in stride(from: CGFloat(12), through: -12, by: -2) { try await send(.leftMouseDragged, at: at(70, y), in: window) }
        for y in stride(from: CGFloat(-10), through: 10, by: 2) { try await send(.leftMouseDragged, at: at(70, y), in: window) }
        try await send(.leftMouseUp, at: at(70, 10), in: window)
        try await settle()
        XCTAssertFalse(t[0].listed, "a square again")
        XCTAssertTrue(t[0].everywhere)
        XCTAssertEqual(browser.squarePins.map(\.id), [t[0].id])
        browser.keepHere(t[0])
    }

    /// A tab carried onto another device's folded group: the group shows
    /// its pages and the gap at their end, the line and the tabs under it
    /// drawn where the layout has them, and let go anywhere over the pages
    /// drawn it is opened on that device, kept here where it was.
    func testATabCarriedOntoAFoldedDevicesGroupGoesToTheDevice() async throws {
        let browser = makeBrowser()
        let wasOn = Sync.shared.on
        // Its page is a real address, which the session keeps, unlike the
        // blank ones the other tests use: none left for the next to start
        // with, nor the pretended phone.
        addTeardownBlock { @MainActor in
            browser.closeAll()
            Sync.shared.pretend([], on: wasOn)
            CleanWorld.reset()
        }
        let pages = ["https://a.phone.invalid/", "https://b.phone.invalid/", "https://c.phone.invalid/"]
        var phone = DeviceTabs(device: "phone", name: "Phone", kind: .iphone,
                               tabs: pages.map { DeviceTabs.Page(url: $0, title: "") }, at: Date().timeIntervalSince1970)
        Sync.shared.pretend([phone], on: true)
        let drop = PhoneDrop()
        let t = browser.tabs
        t[4].restore(url: try XCTUnwrap(URL(string: "https://five.invalid/")), title: "five")
        browser.select(t[4])
        let window = makeWindow(browser)
        try await ready(browser)
        SideBar.shownGap = nil
        // The phone's group, folded, 0–28; the line 30–48; one 50–78 … five
        // 170–198. Five carried up onto the phone's heading.
        try await carry(from: 184, to: 14, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.device, "phone")
        // Its three pages and the gap shown: the line and the tabs under it
        // where they are laid out, 120 further down.
        XCTAssertEqual(SideBar.lineLaid, 150)
        XCTAssertEqual(SideBar.lineDrawn, 150, "drawn where it is laid out")
        // Down over its pages, as drawn: still the device's.
        for y in stride(from: CGFloat(16), through: 120, by: 2) {
            try await send(.leftMouseDragged, at: point(y: y, in: window), in: window)
        }
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.device, "phone", "over its pages")
        try await send(.leftMouseUp, at: point(y: 120, in: window), in: window)
        try await settle()
        XCTAssertNil(t[4].pin, "not pinned here")
        XCTAssertEqual(browser.tabs(in: nil).map(\.id), t.map(\.id), "kept here where it was")
        try drop.check(t[4], in: browser, url: "https://five.invalid/", title: "five")
        XCTAssertEqual(SideBar.lineDrawn, SideBar.lineLaid, "and the line where it is laid out once let go")

        // First the request reaches sync. Only the phone's reply can add
        // the page, with the tab ID and position it chose.
        let scope = AppScope(sync: Sync.shared)
        scope.settled(PhoneDrop.requests.merging(SyncItems.tabs(phone)) { mine, _ in mine })
        XCTAssertEqual(Sync.shared.elsewhere, [phone])
        XCTAssertEqual(Sync.shared.pendingOpens["phone"], ["https://five.invalid/"])
        let opened = DeviceTabs.Page(url: "https://five.invalid/", title: "five", space: browser.spaceID, tabID: UUID())
        phone.tabs.append(opened)
        phone.at = Date().timeIntervalSince1970
        scope.settled(SyncItems.tabs(phone))
        XCTAssertEqual(Sync.shared.elsewhere, [phone])
        XCTAssertTrue(Sync.shared.pendingOpens.isEmpty)
    }

    /// One of your tabs carried onto a device's group that already has its
    /// page open: the device won't take it, so nothing parts and it holds
    /// still; let go, a toast says why, and it stays where it was,
    /// unpinned. It used to fall through to the kept area under the
    /// devices and be pinned.
    func testATabADeviceHasOpenAlreadyHoldsStillOverIt() async throws {
        let browser = makeBrowser()
        keepsClean(browser)
        let wasOn = Sync.shared.on
        addTeardownBlock { @MainActor in
            browser.closeAll()
            Sync.shared.pretend([], on: wasOn)
            CleanWorld.reset()
        }
        Sync.shared.pretend([DeviceTabs(device: "phone", name: "iPhone", kind: .iphone,
                                        tabs: [DeviceTabs.Page(url: "https://five.invalid/", title: "five", space: nil),
                                               DeviceTabs.Page(url: "https://other.invalid/", title: "other", space: nil)], at: 0)],
                            on: true)
        let t = browser.tabs
        t[4].restore(url: try XCTUnwrap(URL(string: "https://five.invalid/")), title: "five")
        browser.select(t[4])
        let window = makeWindow(browser)
        try await ready(browser)
        SideBar.shownGap = nil
        // The phone's group, folded, 0–28; the line 30–48; one 50–78 … five
        // 170–198. Five carried up onto the phone's heading.
        try await carry(from: 184, to: 14, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(CarryGuard.count, 1, "carried")
        XCTAssertNil(SideBar.shownGap, "nothing parts: not the phone, not the kept area")
        try await send(.leftMouseUp, at: point(y: 14, in: window), in: window)
        try await settle()
        XCTAssertEqual(browser.announcement, "Already open on iPhone")
        XCTAssertTrue(PhoneDrop.requests.isEmpty)
        XCTAssertNil(t[4].pin, "not pinned")
        XCTAssertTrue(browser.listedPins.isEmpty)
    }

    /// Carried up past the other pin, which makes way, and let go on the
    /// phone's group with no move over it first: turned down there all the
    /// same, the pin it passed given back its place.
    func testLetGoStraightOntoADeviceThatTurnsItDownGivesThePlacesBack() async throws {
        let (browser, window, t) = try await twoPinsUnderThePhone()
        try await carry(from: 74, to: 40, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(browser.listedPins.map(\.id), [t[1].id, t[0].id], "made way")
        try await send(.leftMouseUp, at: point(y: 14, in: window), in: window)
        try await settle()
        XCTAssertEqual(browser.announcement, "iPhone has this pin already")
        XCTAssertTrue(PhoneDrop.requests.isEmpty)
        XCTAssertEqual(browser.listedPins.map(\.id), [t[0].id, t[1].id], "where they were")
    }

    /// A pair's second half carried onto a device that has the first
    /// half's page open already but not its own: the device takes the half
    /// picked up, and it is that page it is sent, asked where it was let go
    /// as much as on the way.
    func testAPairsHalfGoesToADeviceThatHasTheOtherHalfOpen() async throws {
        let browser = makeBrowser()
        keepsClean(browser)
        let server = try homeAndAway()
        let wasOn = Sync.shared.on
        addTeardownBlock { @MainActor in
            browser.closeAll()
            Sync.shared.pretend([], on: wasOn)
            server.stop()
            CleanWorld.reset()
        }
        let home = server.url("/home"), away = server.url("/away")
        Sync.shared.pretend([DeviceTabs(device: "phone", name: "iPhone", kind: .iphone,
                                        tabs: [DeviceTabs.Page(url: home.absoluteString, title: "Home", space: nil)], at: 0)],
                            on: true)
        let t = browser.tabs
        t[1].restore(url: home, title: "")
        t[2].restore(url: away, title: "")
        browser.pair(t[2], with: t[1], onLeft: false)
        let window = makeWindow(browser)
        browser.window = window
        browser.select(t[1])
        try await until { t[1].committed == home && t[2].committed == away && !t[1].loading && !t[2].loading }
        browser.select(t[4])
        let drop = PhoneDrop()
        try await ready(browser)
        SideBar.shownGap = nil
        // The phone's group, folded, 0–28; the line 30–48; one 50–78; the
        // pair 80–136, its second half from 108. That half carried up onto
        // the phone's heading.
        let y: CGFloat = 122
        TabDrag.testPointer = NSPoint(x: window.frame.minX + 70, y: window.frame.minY + point(y: y, in: window).y)
        defer { TabDrag.testPointer = nil }
        try await carry(from: y, to: 14, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.device, "phone", "taken on the way")
        try await send(.leftMouseUp, at: point(y: 14, in: window), in: window)
        try await settle()
        try drop.check(t[2], in: browser, url: away.absoluteString, title: "Away")
        XCTAssertNil(browser.announcement, "nothing turned down")
    }

    /// The phone's group, folded, 0–28, with a page of its own; two pinned
    /// rows under it, one 30–58 and two 60–88, the second at its home on a
    /// page that loads.
    private func twoPinsUnderThePhone() async throws -> (Browser, NSWindow, [Eden.Tab]) {
        let browser = makeBrowser()
        keepsClean(browser)
        let server = try homeAndAway()
        let wasOn = Sync.shared.on
        addTeardownBlock { @MainActor in
            browser.closeAll()
            Sync.shared.pretend([], on: wasOn)
            server.stop()
            CleanWorld.reset()
        }
        Sync.shared.pretend([DeviceTabs(device: "phone", name: "iPhone", kind: .iphone,
                                        tabs: [DeviceTabs.Page(url: "https://a.phone.invalid/", title: "", space: nil)], at: 0)],
                            on: true)
        let t = browser.tabs
        browser.pin(t[0], listed: true)
        let window = makeWindow(browser)
        let home = server.url("/home")
        t[1].restore(url: home, title: "")
        browser.select(t[1])
        try await until { t[1].committed == home && !t[1].loading }
        browser.pin(t[1], listed: true)
        browser.select(t[4])
        try await ready(browser)
        SideBar.shownGap = nil
        return (browser, window, t)
    }

    /// The same with another square picked with it: the two move as one
    /// across the grid, and onto the device both go back where they were,
    /// and the squares they passed.
    func testSquaresPickedTogetherAndSentGoBackToTheirCells() async throws {
        let browser = makeBrowser()
        keepsClean(browser)
        let server = try homeAndAway()
        let wasOn = Sync.shared.on
        let wasCommandOpens = browser.prefs.pinCommandOpensTab
        addTeardownBlock { @MainActor in
            browser.closeAll()
            browser.prefs.pinCommandOpensTab = wasCommandOpens
            Sync.shared.pretend([], on: wasOn)
            server.stop()
            CleanWorld.reset()
        }
        Sync.shared.pretend([DeviceTabs(device: "phone", name: "Phone", kind: .iphone,
                                        tabs: [DeviceTabs.Page(url: "https://a.phone.invalid/", title: "", space: nil)], at: 0)],
                            on: true)
        let t = browser.tabs
        let window = makeWindow(browser)
        for tab in t[0...1] { browser.pin(tab) }
        try await goneOn(t[2], listed: false, from: server, in: browser)
        for tab in t[3...4] { browser.pin(tab) }
        let squares = browser.squarePins.map(\.id)
        XCTAssertEqual(squares, t.map(\.id))
        browser.select(t[0])
        browser.prefs.pinCommandOpensTab = false
        browser.extendTabSelection(to: t[2], modifiers: [.command])
        XCTAssertEqual(browser.selectedTabIDs, [t[0].id, t[2].id])
        let drop = PhoneDrop()
        try await ready(browser)
        SideBar.shownGap = nil
        // As above: the first row's three squares 0–34, the second's two
        // 38–72, the phone's group 82–110. The third square, the one gone
        // on, carried down into the second row and on onto the phone.
        let room = browser.prefs.sideWidth - 20
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: window.frame.height - Metrics.columnTop - y) }
        let x = 10 + room * 5 / 6
        try await send(.leftMouseDown, at: at(x, 17), in: window)
        for y in stride(from: CGFloat(19), through: 55, by: 2) {
            try await send(.leftMouseDragged, at: at(x, y), in: window)
        }
        try await settle()
        XCTAssertNotEqual(browser.squarePins.map(\.id), squares, "the squares made way")
        XCTAssertNotEqual(browser.squarePins.firstIndex { $0.id == t[0].id }, 0, "the one picked with it moved too")
        for y in stride(from: CGFloat(57), through: 96, by: 2) {
            try await send(.leftMouseDragged, at: at(x, y), in: window)
        }
        try await settle()
        XCTAssertEqual(SideBar.shownGap?.device, "phone")
        XCTAssertEqual(browser.squarePins.map(\.id), squares, "all back where they were")
        try await send(.leftMouseUp, at: at(x, 96), in: window)
        try await settle()
        try drop.check(t[2], in: browser, url: server.url("/away").absoluteString, title: "Away")
        XCTAssertEqual(browser.squarePins.map(\.id), squares, "kept where they were")
    }

    /// The pins put back as they stood when a square was picked up, after
    /// the squares made way for it: a pin unpinned
    /// meanwhile is passed over, while one pinned meanwhile, which the
    /// order can't place, leaves the pins as they are.
    func testPinsPutBackAsTheyStoodUnlessOneWasPinnedSince() {
        let browser = makeBrowser()
        keepsClean(browser)
        let t = browser.tabs
        browser.pin(t[0])
        browser.pin(t[1])
        browser.pin(t[2])
        browser.pin(t[3], listed: true)
        let order = browser.pinOrder
        browser.move(t[1], to: 0)
        XCTAssertEqual(browser.pinOrder, [t[1], t[0], t[2], t[3]].map(\.id), "the squares made way")
        // One unpinned meanwhile.
        browser.unpin(t[2])
        browser.putBack(order)
        XCTAssertEqual(browser.pinOrder, order.filter { $0 != t[2].id }, "the rest as they stood")

        browser.move(t[1], to: 0)
        browser.pin(t[4])
        let carried = browser.pinOrder
        browser.putBack(order)
        XCTAssertEqual(browser.pinOrder, carried, "as the carry left them")
    }

    /// What the other devices are shown of a tab you named: your name for
    /// it, as ever. Of a pin you named, gone on from its home: the page's
    /// own title, since the pin's name is its home's.
    func testTheOtherDevicesSeeANamedTabByItsNameAndAPinGoneOnByItsPage() throws {
        let browser = makeBrowser()
        keepsClean(browser)
        let t = browser.tabs
        t[3].restore(url: try XCTUnwrap(URL(string: "https://loose.invalid/")), title: "Loose page")
        t[3].name = "Mine"
        XCTAssertEqual(Sync.page(of: t[3], in: browser.spaceID)?.title, "Mine")
        t[1].restore(url: try XCTUnwrap(URL(string: "https://home.invalid/")), title: "Home")
        browser.pin(t[1], listed: true)
        t[1].restore(url: try XCTUnwrap(URL(string: "https://away.invalid/")), title: "Away")
        t[1].name = "Named home"
        XCTAssertTrue(t[1].wandered)
        XCTAssertEqual(Sync.page(of: t[1], in: browser.spaceID)?.title, "Away")
    }

    /// Two pages on a loopback origin that load, as a pin's must for it to
    /// have gone anywhere: one that never loads has no page to send.
    private func homeAndAway() throws -> LocalPageServer {
        try LocalPageServer([
            "/home": .init(type: "text/html", body: "<title>Home</title><h1>Home</h1>"),
            "/away": .init(type: "text/html", body: "<title>Away</title><h1>Away</h1>"),
        ])
    }

    /// `tab` pinned at the server's home once it is there, then sent on to
    /// its other page from the browser, as a link the hand followed would:
    /// gone on from its home (PinLanding).
    private func goneOn(_ tab: Eden.Tab, listed: Bool, from server: LocalPageServer, in browser: Browser) async throws {
        let home = server.url("/home"), away = server.url("/away")
        tab.restore(url: home, title: "")
        browser.select(tab)
        try await until { tab.committed == home && !tab.loading }
        browser.pin(tab, listed: listed)
        tab.go(to: away)
        try await until { tab.committed == away && !tab.loading && tab.title == "Away" }
        XCTAssertTrue(tab.wandered, "gone on")
    }

    private func until(within seconds: Double = 10, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), "in time")
    }

    /// What can't go above the line holds still with nothing parted: a
    /// private tab, which can't be pinned.
    func testAPrivateTabCarriedAboveTheLineOpensNothing() async throws {
        let browser = makeBrowser()
        keepsClean(browser)
        let t = browser.tabs
        browser.pin(t[0], listed: true)
        browser.select(t[4])
        browser.newShyTab()
        let shy = try XCTUnwrap(browser.tabs.first(where: \.shy))
        shy.restore(url: URL(string: "about:blank#shy")!, title: "shy")
        browser.select(t[4])
        let window = makeWindow(browser)
        try await ready(browser)
        SideBar.shownGap = nil
        // one 0–28; the line 30–48; two 50–78 … five 140–168, the private
        // tab 170–198.
        try await carry(from: 184, to: 10, in: window, letGo: false)
        try await settle()
        XCTAssertEqual(CarryGuard.count, 1, "carried")
        XCTAssertEqual(browser.sideItems.first?.id, .tab(shy.id), "along its own run it moved as it went")
        XCTAssertNil(SideBar.shownGap, "nothing parts above the line for it")
        try await send(.leftMouseUp, at: point(y: 10, in: window), in: window)
        try await settle()
        XCTAssertNil(shy.pin, "not pinned")
        XCTAssertEqual(browser.listedPins.map(\.id), [t[0].id])
    }


    /// The row carried off can go while the button is down, and its drag
    /// never ends. Told only through that row, the floating tab stayed over
    /// every window after the button came up. (Checked after the release: a
    /// row leaves by its transition, and a hidden window draws no frames.)
    func testTheFloatingTabGoesWhenItsTabCloses() async throws {
        let browser = makeBrowser()
        let window = try await liftOffTheColumn(browser)
        defer { TabDrag.testPointer = nil }
        let held = try XCTUnwrap(browser.tabs.first { $0.id == TabLift.shared.shown })
        browser.closeTab(held)
        try await settle()
        try await send(.leftMouseUp, at: NSPoint(x: browser.prefs.columnWidth + 30, y: point(y: 44, in: window).y), in: window)
        try await settle()
        XCTAssertFalse(floating, "gone with its tab")
    }

    /// Two, 30–58, picked up and carried off the column's side, the hand
    /// held there: the floating tab shows it.
    private func liftOffTheColumn(_ browser: Browser) async throws -> NSWindow {
        browser.select(browser.tabs[4])
        let window = makeWindow(browser)
        browser.window = window
        try await settle()
        let y: CGFloat = 44
        TabDrag.testPointer = NSPoint(x: window.frame.minX + 70, y: window.frame.minY + point(y: y, in: window).y)
        try await send(.leftMouseDown, at: point(y: y, in: window), in: window)
        for x in stride(from: CGFloat(73), through: browser.prefs.columnWidth + 30, by: 3) {
            try await send(.leftMouseDragged, at: NSPoint(x: x, y: point(y: y, in: window).y), in: window)
        }
        XCTAssertEqual(TabLift.shared.shown, browser.tabs[1].id, "lifted")
        return window
    }

    private var floating: Bool { TabLift.shared.content?.window?.isVisible == true }

    // MARK: - helpers

    /// `count` tabs, the first five named one to five, the rest by number.
    private func makeBrowser(count: Int = 5) -> Browser {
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
        browser.prefs.splitView = true
        browser.prefs.roomyTabs = false
        // Each new tab after the last, so they stand in the order made.
        browser.prefs.newTabPlace = .next
        let words = ["one", "two", "three", "four", "five"]
        for index in 0..<count {
            let word = words.indices.contains(index) ? words[index] : "tab\(index + 1)"
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        return browser
    }

    private func makeWindow(_ browser: Browser) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: browser.prefs.sideWidth, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: browser.prefs))
        window.orderFrontRegardless()
        XCTAssertFalse(NSScreen.screens.contains { $0.frame.intersects(window.frame) }, "never on a screen")
        windows.append(window)
        return window
    }

    /// A point down the rows, from their top, in the window's terms.
    private func point(y: CGFloat, in window: NSWindow) -> NSPoint {
        NSPoint(x: 70, y: window.frame.height - Metrics.columnTop - runTop - y)
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    /// Settled, and no page loading: the tab in front starts loading its
    /// page once its window is up, and its row changing under the hand as
    /// the load starts or ends (the ring) calls SwiftUI's drag off (see
    /// CarryGuard). How soon that comes depends on how warm WebKit is, so
    /// a carry started too early was put down mid-way in some runs: the
    /// folded group's spring failed only after another suite had warmed it.
    private func ready(_ browser: Browser) async throws {
        try await settle()
        let deadline = Date().addingTimeInterval(5)
        while browser.tabs.contains(where: \.loading), Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        try await settle()
    }

    /// Through the app, as a real event comes (as IconColumnTests sends
    /// them): taken off its queue, so NSApp.currentEvent is this event while
    /// it is delivered. Sent straight to the window, the current event was
    /// whatever last came through the app: after PinStuckTests in one run,
    /// a release of a window gone, and the folded group's spring carry was
    /// put down mid-way, or its group never sprang open.
    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        NSApp.postEvent(event, atStart: true)
        let queued = try XCTUnwrap(NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true))
        NSApp.sendEvent(queued)
        try await Task.sleep(for: .milliseconds(30))
    }
}
