import AppKit
import EdenCore
import XCTest
@testable import Eden

/// Split View: pages stacked one above the
/// other as well as side by side, in any mix up to four — one on the left
/// and two stacked on its right, four in a square — from a tab let go on a
/// page's top, bottom, left or right. Kept in the file and in a pinned
/// split's pins, and a row of pages side by side written as it always was.
@MainActor
final class SplitLayoutTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "split-layout-\(getpid())", 1)
        super.setUp()
    }

    // MARK: - in a window

    func testATabLetGoUnderAPageStacksItThere() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            let split = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(split.tabs, [t[1], t[2], t[3]].map(\.id))
            XCTAssertEqual(split.lanes, [1, 2])
            XCTAssertTrue(Browser.holds(split, in: browser.tabs), "together in the row, in the split's order")
            XCTAssertEqual(browser.activeID, t[3].id, "the page let go has the keys")
            // Above the left page: the row follows the split's order.
            browser.pair(t[4], with: t[1], on: .top)
            let four = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(four.tabs, [t[4], t[1], t[2], t[3]].map(\.id))
            XCTAssertEqual(four.lanes, [2, 2])
            XCTAssertTrue(Browser.holds(four, in: browser.tabs))
        }
    }

    func testLeavingAStackedPageAndEvenOut() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            let id = try XCTUnwrap(browser.split(for: t[1])?.id)
            browser.setSplitSizes(id, [0.7, 0.3], across: [1, 0.75, 0.25])
            XCTAssertEqual(browser.split(for: t[1])?.across, [1, 0.75, 0.25])
            browser.evenSplit()
            XCTAssertEqual(browser.split(for: t[1])?.sizes, [0.5, 0.5])
            XCTAssertEqual(browser.split(for: t[1])?.across, [1, 0.5, 0.5])
            browser.leaveSplit(t[1])
            let left = try XCTUnwrap(browser.split(for: t[2]))
            XCTAssertEqual(left.axis, .vertical, "the two that were stacked stay stacked")
            XCTAssertEqual(left.tabs, [t[2], t[3]].map(\.id))
        }
    }

    // MARK: - kept

    func testAStackedSplitIsWrittenWithItsLanes() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            let shape = try XCTUnwrap(browser.allRows()[browser.spaceID.uuidString])
            let saved = try XCTUnwrap(shape.splits.first)
            XCTAssertEqual(saved.lanes, [1, 2])
            XCTAssertEqual(saved.across, [1, 0.5, 0.5])
            let read = try JSONDecoder().decode(Session.Split.self, from: JSONEncoder().encode(saved))
            XCTAssertEqual(read.lanes, [1, 2])
            XCTAssertEqual(read.across, [1, 0.5, 0.5])
            let back = TabSplit(tabs: [t[1], t[2], t[3]].map(\.id), axis: read.axis, sizes: read.sizes,
                                lanes: read.lanes, across: read.across)
            XCTAssertEqual(back.lanes, [1, 2])
        }
    }

    func testARowOfPagesIsWrittenAsItAlwaysWas() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            let shape = try XCTUnwrap(browser.allRows()[browser.spaceID.uuidString])
            let json = String(decoding: try JSONEncoder().encode(try XCTUnwrap(shape.splits.first)), as: UTF8.self)
            XCTAssertFalse(json.contains("lanes"), json)
            XCTAssertFalse(json.contains("across"), json)
        }
    }

    func testAPinnedStackedSplitKeepsItsLayoutInThePins() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            browser.pin(t[1])
            XCTAssertNotNil(t[1].pin)
            XCTAssertNotNil(t[3].pin, "the whole split")
            let pair = try XCTUnwrap(browser.pinnedPair(of: t[1]))
            XCTAssertEqual(pair.lanes, [1, 2])
            browser.writeSession(now: true)
            let defs = Pins.defs(browser.spaceID).filter { $0.pair == pair.id }
            XCTAssertEqual(defs.count, 3)
            XCTAssertEqual(defs.compactMap(\.shape).count, 1, "on its first pin only")
            XCTAssertEqual(defs.first?.shape?.lanes, [1, 2])
            // As another window makes it from the pins.
            let made = browser.pinnedPairs(in: browser.tabs, space: browser.spaceID, besides: [])
            XCTAssertEqual(made.first?.lanes, [1, 2])
            XCTAssertEqual(made.first?.tabs, [t[1], t[2], t[3]].map(\.id))
        }
    }

    // MARK: - onto the whole split

    func testATabLetGoOnAPageOfASplitGoesOnTheWholeSplitsEdge() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            XCTAssertTrue(browser.dropsOnWholeSplit(t[3], onto: t[2]))
            XCTAssertFalse(browser.dropsOnWholeSplit(t[1], onto: t[2]), "within its own split, beside the page")
            // Let go on the bottom of the right page: across the bottom of both.
            browser.pair(t[3], with: t[2], on: .bottom, whole: true)
            let split = try XCTUnwrap(browser.split(for: t[1]))
            XCTAssertEqual(split.tabs, [t[1], t[2], t[3]].map(\.id))
            XCTAssertEqual(split.axis, .vertical)
            XCTAssertEqual(split.lanes, [2, 1])
        }
    }

    // MARK: - a whole split carried

    func testASplitCarriedOntoAPageBringsAllItsPages() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[1], on: .right)
            XCTAssertEqual(browser.groupDropSides(t[2], onto: t[3]), Set(TabSplit.Edge.allCases))
            browser.dropGroup(t[2], onto: t[3], on: .left)
            let split = try XCTUnwrap(browser.split(for: t[3]))
            XCTAssertEqual(split.tabs, [t[1], t[2], t[3]].map(\.id), "both carried, on the page's left, none left behind")
            XCTAssertTrue(split.isRow)
            XCTAssertEqual(browser.splits.count, 1, "one split, not two")
            XCTAssertTrue(browser.visibleTabIDs.isSuperset(of: [t[1], t[2], t[3]].map(\.id)), "all three on screen")
        }
    }

    func testInternalAndPrivatePagesDoNotBecomePins() throws {
        try withBrowser { browser, t in
            let settings = browser.freshBlankTab()
            settings.show(InternalPage(.settings))
            browser.pair(settings, with: t[1], on: .left)
            XCTAssertNil(browser.pinnableSplit(t[1]))
            XCTAssertFalse(browser.square(t[1], at: 0))
            browser.newShyTab()
            let first = try XCTUnwrap(browser.active)
            first.restore(url: try XCTUnwrap(URL(string: "https://private.example/")), title: "Private")
            browser.startSplit()
            let blank = try XCTUnwrap(browser.active)
            XCTAssertTrue(blank.store === first.store)
            XCTAssertFalse(browser.canJoin(blank, beside: t[2]))
            XCTAssertNil(browser.pinnableSplit(first))
            browser.pin(first)
            XCTAssertTrue(Pins.defs(browser.spaceID).isEmpty)
            let row = try XCTUnwrap(browser.allRows()[browser.spaceID.uuidString])
            XCTAssertFalse(row.tabs.contains { $0.url.contains("private.example") })
        }
    }

    func testUndoEmptyPaneAndNewSplit() throws {
        try withBrowser { browser, t in
            browser.select(t[1])
            browser.startSplit()
            let first = try XCTUnwrap(browser.activeSplit)
            XCTAssertEqual(first.tabs.count, 2)
            browser.undoMove()
            XCTAssertEqual(browser.tabs.map(\.id), t.map(\.id))
            XCTAssertTrue(browser.splits.isEmpty)
            XCTAssertTrue(browser.active === t[1])
            browser.pair(t[2], with: t[1], on: .bottom)
            let before = browser.splits
            browser.addPaneToSplit()
            XCTAssertEqual(browser.activeSplit?.tabs.count, 3)
            browser.undoMove()
            XCTAssertEqual(browser.splits, before)
            XCTAssertEqual(browser.tabs.count, t.count)
            XCTAssertTrue(browser.active === t[2])
        }
    }

    func testUndoIsLocalAndCannotReplaceANewerRow() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .bottom)
            XCTAssertTrue(browser.canUndoMove)
            browser.forgetSplitUndo()
            XCTAssertFalse(browser.canUndoMove)
            browser.pair(t[2], with: t[1], on: .left)
            browser.close(t[3])
            XCTAssertFalse(browser.canUndoMove)
            browser.undoMove()
            XCTAssertFalse(browser.tabs.contains { $0 === t[3] })
        }
    }

    func testMoveThenDetachAMiddlePageKeepsTheOtherPagesContiguous() throws {
        try withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            browser.pair(t[2], with: t[1], on: .bottom)
            browser.moveInSplit(t[2], by: -1)
            let moved = try XCTUnwrap(browser.activeSplit)
            XCTAssertEqual(moved.tabs, [t[0], t[2], t[1]].map(\.id))
            XCTAssertEqual(moved.lanes, [1, 2])
            browser.leaveSplit(t[2])
            let rest = try XCTUnwrap(browser.split(for: t[0]))
            XCTAssertTrue(Browser.holds(rest, in: browser.tabs))
            XCTAssertEqual(rest.tabs, [t[0].id, t[1].id])
        }
    }

    func testPinnedVerticalPairKeepsItsRatioAcrossWindowsAndPutDown() throws {
        try withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .bottom)
            let id = try XCTUnwrap(browser.activeSplit?.id)
            browser.setSplitSizes(id, [0.3, 0.7])
            browser.pin(t[1])
            let other = Browser(record: WindowRecord())
            browsers.append(other)
            let pair = try XCTUnwrap(other.splits.first { $0.id == id })
            XCTAssertEqual(pair.axis, .vertical)
            XCTAssertEqual(pair.sizes, [0.3, 0.7])
            browser.select(t[2])
            browser.select(t[1])
            browser.closeTab(t[0])
            XCTAssertTrue(t[0].asleep && t[1].asleep)
            XCTAssertTrue(browser.active === t[2])
            browser.select(browser.entry(t[0]))
            XCTAssertEqual(browser.activeSplit?.id, id)
            XCTAssertFalse(t[0].asleep || t[1].asleep)
            browser.setListed(t[1], true)
            XCTAssertEqual(browser.keptItems().count, 1)
            XCTAssertTrue(t[0].listed && t[1].listed)
            browser.unpin(t[0])
            XCTAssertEqual(browser.activeSplit?.id, id)
            XCTAssertTrue(Pins.defs(browser.spaceID).isEmpty)
        }
    }

    func testTwoPinsPairedTogetherMergeIntoAPinnedSplit() {
        withBrowser { browser, tabs in
            let before = browser.tabs.count
            browser.pin(tabs[0])
            browser.pin(tabs[1])
            XCTAssertNil(browser.pinnedPair(of: tabs[0]), "two pins, not a pair yet")

            // "Open 2 Tabs in Split View" with the two pins picked: the pair
            // merges rather than copying the pins into new tabs beside the pair.
            // One of them has the keys first, so ⌘-click on the other doesn't
            // also pick the tab in front (see extendTabSelection).
            browser.select(tabs[0])
            browser.clearTabSelection()
            browser.extendTabSelection(to: tabs[1], modifiers: .command)
            XCTAssertEqual(browser.selectedTabIDs, Set([tabs[0].id, tabs[1].id]), "only the two pins")
            browser.pairPickedTabs()
            let pair = browser.pinnedPair(of: tabs[0])
            XCTAssertNotNil(pair)
            XCTAssertEqual(pair?.tabs.count, 2, "no copy tab beside the pins")
            XCTAssertEqual(tabs[0].listed, tabs[1].listed, "one kind, both")
            XCTAssertEqual(browser.tabs.count, before, "no tab added or lost")
        }
    }

    func testTakingAPinIntoASplitUsesItsLivePageAndUndoReturnsIt() throws {
        try withBrowser { browser, t in
            browser.pin(t[0], listed: true)
            let pin = try XCTUnwrap(t[0].pinID)
            let home = try XCTUnwrap(t[0].home)
            let elsewhere = try XCTUnwrap(URL(string: "http://127.0.0.1:9/elsewhere"))
            t[0].restore(url: elsewhere, title: "Elsewhere", name: "Working")
            browser.select(t[0])
            browser.pair(t[2], with: t[0], on: .bottom)
            XCTAssertEqual(browser.activeSplit?.tabs, [t[0].id, t[2].id])
            XCTAssertNil(t[0].pin)
            XCTAssertEqual(t[0].address, elsewhere)
            let fresh = try XCTUnwrap(browser.tabs.first)
            XCTAssertEqual(fresh.pinID, pin)
            XCTAssertEqual(fresh.address, home)
            XCTAssertTrue(fresh.asleep)
            XCTAssertEqual(fresh.name, "Working")
            browser.undoMove()
            XCTAssertEqual(browser.tabs.map(\.id), t.map(\.id))
            XCTAssertTrue(browser.active === t[0])
            XCTAssertTrue(t[0].listed)
            XCTAssertEqual(t[0].pinID, pin)
            XCTAssertEqual(t[0].name, "Working")
            XCTAssertEqual(t[0].address, elsewhere)
            XCTAssertEqual(t[0].home, home)
        }
    }

    func testAddingADraftToAPinnedStackLeavesItsPinIntact() throws {
        try withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .bottom)
            browser.pin(t[0])
            let original = try XCTUnwrap(browser.pinnedPair(of: t[0]))
            let pins = browser.tabs.compactMap(\.pinID)
            browser.addPaneToSplit()
            let draft = try XCTUnwrap(browser.active)
            XCTAssertTrue(draft.isBlank)
            XCTAssertEqual(browser.activeSplit?.tabs, [t[0].id, t[1].id, draft.id])
            let saved = try XCTUnwrap(browser.squarePins.first)
            XCTAssertEqual(browser.pinnedPair(of: saved)?.id, original.id)
            XCTAssertEqual(browser.tabs.compactMap(\.pinID), pins)
            XCTAssertTrue(browser.tabs.filter { $0.pin != nil }.allSatisfy(\.asleep))
            browser.undoMove()
            XCTAssertEqual(browser.activeSplit, original)
            XCTAssertEqual(browser.tabs.map(\.id), t.map(\.id))
            XCTAssertEqual(browser.tabs.compactMap(\.pinID), pins)
        }
    }

    func testAPageOfAPinnedSplitCanStartAnotherSplitWithoutBreakingThePin() throws {
        try withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            browser.pin(t[0])
            let pinned = try XCTUnwrap(browser.pinnedPair(of: t[0]))
            browser.pair(t[2], with: t[0], on: .right)
            let fresh = try XCTUnwrap(browser.squarePins.first)
            XCTAssertFalse(fresh === t[0])
            XCTAssertNil(t[0].pin)
            XCTAssertEqual(browser.pinnedPair(of: fresh)?.id, pinned.id)
            XCTAssertEqual(browser.pinnedPair(of: fresh)?.tabs, [fresh.id, t[1].id])
            XCTAssertEqual(browser.split(for: t[2])?.tabs, [t[0].id, t[2].id])
        }
    }

    func testPinnedSplitMovesBetweenSquaresFolderAndTabsAsOne() throws {
        try withBrowser { browser, t in
            browser.prefs.usesTabGroups = true
            browser.pair(t[1], with: t[0], on: .bottom)
            browser.pin(t[0])
            browser.pin(t[2])
            browser.moveDisplayedTab(t[0], to: 1)
            XCTAssertEqual(browser.tabs.prefix(3).map(\.id), [t[2], t[0], t[1]].map(\.id))
            browser.setListed(t[1], true)
            let folder = try XCTUnwrap(browser.newKeptGroup(holding: t[1], rename: false))
            XCTAssertEqual(t[0].keptGroupID, folder)
            XCTAssertEqual(t[1].keptGroupID, folder)
            XCTAssertEqual(browser.keptItems().first?.tabs.map(\.id), [t[0].id])
            XCTAssertTrue(browser.move(t[1], to: ColumnPlace(area: .open, index: 0)))
            XCTAssertEqual(browser.split(for: t[0])?.tabs, [t[0].id, t[1].id])
            XCTAssertNil(t[0].pin)
            XCTAssertNil(t[1].pin)
            XCTAssertEqual(browser.squarePins.map(\.id), [t[2].id])
        }
    }

    func testDeletingAndReopeningAPinRestoresTheWholeStack() throws {
        try withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            browser.pair(t[2], with: t[1], on: .bottom)
            let id = try XCTUnwrap(browser.activeSplit?.id)
            browser.setSplitSizes(id, [0.4, 0.6], across: [1, 0.75, 0.25])
            browser.pin(t[1])
            let pins = browser.tabs.compactMap(\.pinID)
            browser.deletePin(t[0])
            XCTAssertTrue(browser.squarePins.isEmpty)
            browser.reopen()
            let first = try XCTUnwrap(browser.squarePins.first)
            let pair = try XCTUnwrap(browser.pinnedPair(of: first))
            XCTAssertEqual(browser.squarePins.count, 1)
            XCTAssertEqual(browser.tabs.compactMap(\.pinID), pins)
            XCTAssertEqual(pair.lanes, [1, 2])
            XCTAssertEqual(pair.across, [1, 0.75, 0.25])
            XCTAssertEqual(pair.sizes, [0.4, 0.6])
            XCTAssertEqual(Pins.defs(browser.spaceID).compactMap(\.pair), [id, id, id])
        }
    }

    func testReopenRestoresTheClosedPageToItsPlaceInTheGrid() throws {
        try withBrowser { browser, t in
            browser.pair(t[2], with: t[0], on: .right)
            browser.pair(t[3], with: t[2], on: .bottom)
            browser.pair(t[1], with: t[0], on: .bottom)
            let id = try XCTUnwrap(browser.activeSplit?.id)
            browser.setSplitSizes(id, [0.4, 0.6], across: [0.5, 0.5, 0.25, 0.75])
            browser.closeTab(t[2])
            browser.reopen()
            let pair = try XCTUnwrap(browser.activeSplit)
            XCTAssertEqual(pair.lanes, [2, 2])
            XCTAssertEqual(pair.sizes, [0.4, 0.6])
            XCTAssertEqual(pair.across, [0.5, 0.5, 0.25, 0.75])
            XCTAssertEqual(pair.tabs[2], browser.activeID)
            XCTAssertTrue(Browser.holds(pair, in: browser.tabs))
        }
    }

    // MARK: - Undo

    func testAPairMadeFromTwoTabsUndoesWithOneCommandZ() {
        withBrowser { browser, t in
            let before = browser.tabs.map(\.id)
            let active = browser.activeID
            browser.pair(t[1], with: t[0], on: .right)
            XCTAssertEqual(browser.splits.count, 1)
            XCTAssertTrue(browser.canUndoMove)

            browser.undoMove()
            XCTAssertTrue(browser.splits.isEmpty, "the split goes")
            XCTAssertEqual(browser.tabs.map(\.id), before, "both tabs stay, in their places")
            XCTAssertEqual(browser.activeID, active, "and so does the tab in front")
            XCTAssertFalse(browser.canUndoMove)
        }
    }

    func testAPairMadeFromPickedTabsUndoesAsOneStep() {
        withBrowser { browser, t in
            let before = browser.tabs.map(\.id)
            browser.select(t[0])
            browser.extendTabSelection(to: t[1], modifiers: .command)
            browser.pairPickedTabs()
            XCTAssertEqual(browser.splits.count, 1)
            XCTAssertTrue(browser.canUndoMove)

            browser.undoMove()
            XCTAssertTrue(browser.splits.isEmpty)
            XCTAssertEqual(browser.tabs.map(\.id), before)
        }
    }

    func testFillingAnEmptyPaneCanBeUndoneWithoutBringingBackTheDraft() throws {
        try withBrowser { browser, t in
            browser.select(t[1])
            browser.startSplit()
            let blank = try XCTUnwrap(browser.active)
            browser.fill(blank, with: t[4])
            XCTAssertEqual(browser.activeSplit?.tabs, [t[1].id, t[4].id])
            browser.undoMove()
            XCTAssertEqual(browser.tabs.map(\.id), t.map(\.id))
            XCTAssertTrue(browser.splits.isEmpty)
            XCTAssertTrue(browser.active === t[1])
        }
    }

    func testAddingAPageToASplitUndoesOnlyThatPage() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            let pair = browser.splits
            browser.pair(t[2], with: t[1], on: .bottom)
            XCTAssertEqual(browser.splits.first?.tabs.count, 3)

            browser.undoMove()
            XCTAssertEqual(browser.splits, pair, "the pair is back, not the page after it")
        }
    }

    func testResizingASplitUndoesWithOneCommandZ() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            let id = browser.splits[0].id
            let before = browser.splits[0].sizes
            browser.setSplitSizes(id, [0.7, 0.3])
            XCTAssertEqual(browser.splits[0].sizes[0], 0.7, accuracy: 0.0001)
            XCTAssertEqual(browser.splits[0].sizes[1], 0.3, accuracy: 0.0001)
            XCTAssertTrue(browser.canUndoMove)

            browser.undoMove()
            XCTAssertEqual(browser.splits[0].sizes, before, "the sizes it had before")
            XCTAssertEqual(browser.splits.count, 1, "the split stays")
        }
    }

    func testEveningASplitUndoesWithOneCommandZ() {
        withBrowser { browser, t in
            browser.pair(t[1], with: t[0], on: .right)
            let id = browser.splits[0].id
            browser.setSplitSizes(id, [0.7, 0.3])
            browser.evenSplit()
            XCTAssertEqual(browser.splits[0].sizes[0], 0.5, accuracy: 0.0001)

            browser.undoMove()
            XCTAssertEqual(browser.splits[0].sizes[0], 0.7, accuracy: 0.0001, "back to the sizes before Even Out")
            XCTAssertEqual(browser.splits[0].sizes[1], 0.3, accuracy: 0.0001)
        }
    }

    // MARK: - helpers

    override func tearDown() async throws {
        // Pins are kept for the space in every window (Pins.swift): put
        // down, or the next test's window would start with them.
        for browser in browsers {
            for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
            browser.closeAll()
        }
        browsers.removeAll()
        CleanWorld.reset()
        try await super.tearDown()
    }

    private var browsers: [Browser] = []

    private func withBrowser(_ body: (Browser, [Tab]) throws -> Void) rethrows {
        _ = NSApplication.shared
        CleanWorld.reset()
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView, prefs.newTabPlace, prefs.pinCommandOpensTab)
        defer { (prefs.usesTabGroups, prefs.splitView, prefs.newTabPlace, prefs.pinCommandOpensTab) = saved }
        prefs.pinCommandOpensTab = false
        prefs.usesTabGroups = false
        prefs.splitView = true
        prefs.newTabPlace = .next
        for number in 1...5 {
            if number > 1 || browser.tabs.isEmpty { browser.newTab() }
            guard let url = URL(string: "http://127.0.0.1:9/\(number)") else { return XCTFail("Invalid test URL") }
            browser.tabs.last?.restore(url: url, title: "Tab \(number)")
        }
        try body(browser, browser.tabs)
    }
}
