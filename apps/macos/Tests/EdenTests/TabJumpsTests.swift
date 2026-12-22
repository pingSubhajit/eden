import AppKit
import EdenCore
import XCTest
@testable import Eden

/// Previous and Next Visited Tab: each press goes one tab further along the
/// trail, rather than back and forth between two as a quick ⌃Tab does.
final class TabJumpsTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    private func trail(_ ids: UUID...) -> TabJumps {
        var jumps = TabJumps()
        ids.forEach { jumps.visit($0) }
        return jumps
    }

    private func step(_ jumps: inout TabJumps, back: Bool, usable: (UUID) -> Bool = { _ in true }) -> UUID? {
        jumps.step(back: back, usable: usable)
    }

    func testBackGoesFurtherEachPressAndForwardComesAgain() {
        var jumps = trail(a, b, c, d)
        XCTAssertEqual(step(&jumps, back: true), c)
        XCTAssertEqual(step(&jumps, back: true), b)
        XCTAssertEqual(step(&jumps, back: true), a)
        XCTAssertNil(step(&jumps, back: true), "at the start: nowhere further")
        XCTAssertEqual(step(&jumps, back: false), b)
        XCTAssertEqual(step(&jumps, back: false), c)
        XCTAssertEqual(step(&jumps, back: false), d)
        XCTAssertNil(step(&jumps, back: false))
    }

    func testATabIsInTheTrailOnceWhereYouLastWereOnIt() {
        // A, B, A, B: back from B is A, and then nothing, not B again.
        var jumps = trail(a, b, a, b)
        XCTAssertEqual(jumps.trail, [a, b])
        XCTAssertEqual(step(&jumps, back: true), a)
        XCTAssertNil(step(&jumps, back: true))
    }

    func testGoingElsewhereAfterWalkingBackDropsTheStepsAhead() {
        var jumps = trail(a, b, c)
        _ = step(&jumps, back: true)
        _ = step(&jumps, back: true)
        jumps.visit(d)
        XCTAssertEqual(jumps.trail, [a, d])
        XCTAssertNil(step(&jumps, back: false))
        XCTAssertEqual(step(&jumps, back: true), a)
    }

    func testTabsOutOfReachArePassedOverButKept() {
        var jumps = trail(a, b, c, d)
        // B and C closed or in another space.
        XCTAssertEqual(step(&jumps, back: true, usable: { $0 != self.b && $0 != self.c }), a)
        XCTAssertEqual(jumps.trail, [a, b, c, d])
        XCTAssertEqual(step(&jumps, back: false, usable: { $0 != self.b }), c, "its space back: there again")
    }

    func testNothingToGoToLeavesTheTrailWhereItWas() {
        var jumps = trail(a, b)
        XCTAssertNil(step(&jumps, back: true, usable: { _ in false }))
        XCTAssertEqual(jumps.index, 1)
        XCTAssertEqual(step(&jumps, back: true), a)
    }

    func testTheTrailIsKeptShort() {
        var jumps = TabJumps()
        for _ in 0..<(TabJumps.limit + 20) { jumps.visit(UUID()) }
        XCTAssertEqual(jumps.trail.count, TabJumps.limit)
        XCTAssertEqual(jumps.index, TabJumps.limit - 1)
    }
}

@MainActor
final class TabJumpsBrowserTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "tab-jumps-\(getpid())", 1)
        super.setUp()
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        // Drop any row left by another suite in this process.
        browser.closeAll()
        addTeardownBlock { @MainActor in browser.closeAll() }
        return browser
    }

    func testPreviousVisitedTabWalksBackOneTabEachPress() throws {
        let browser = makeBrowser()
        let (a, b, c, d) = (Tab(), Tab(), Tab(), Tab())
        browser.showRow([a, b, c, d], active: a.id)
        for tab in [c, b, d] { browser.select(tab) }

        let previous = try XCTUnwrap(Command.named("tabs.visitedBack"))
        let next = try XCTUnwrap(Command.named("tabs.visitedForward"))
        XCTAssertEqual(previous.section, .tabs)
        XCTAssertEqual(next.section, .tabs)
        XCTAssertNil(previous.defaultKey)
        XCTAssertNil(next.defaultKey)
        previous.run(browser)
        XCTAssertEqual(browser.activeID, b.id)
        previous.run(browser)
        XCTAssertEqual(browser.activeID, c.id)
        next.run(browser)
        XCTAssertEqual(browser.activeID, b.id)

        browser.close(c)
        previous.run(browser)
        XCTAssertEqual(browser.activeID, a.id)
        next.run(browser)
        XCTAssertEqual(browser.activeID, b.id)
        next.run(browser)
        XCTAssertEqual(browser.activeID, d.id)
    }

    func testPrivateTabsHaveTheirOwnTrail() {
        let browser = makeBrowser()
        let (a, b) = (Tab(), Tab())
        let (p, q) = (Tab(shy: true), Tab(shy: true))
        browser.showRow([a, b, p, q], active: a.id)
        for tab in [p, b, q] { browser.select(tab) }

        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, p.id)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, p.id)
        browser.select(b)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, a.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, b.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, b.id)
        browser.select(p)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, q.id)
    }

    func testVisitingAPinWakesIt() throws {
        let browser = makeBrowser()
        let pin = Tab(), other = Tab()
        let home = try XCTUnwrap(URL(string: "about:blank#pin"))
        pin.pin = "P"
        pin.home = home
        pin.restore(url: home, title: "Pin")
        browser.showRow([pin, other], active: other.id)
        browser.select(pin)
        browser.select(other)
        browser.close(pin)
        XCTAssertTrue(pin.asleep)

        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, pin.id)
        XCTAssertFalse(pin.asleep)
    }

    func testPreviousWakesAPinWhenNoPageIsSelected() throws {
        let browser = makeBrowser()
        let a = Tab(), b = Tab()
        for (tab, name) in [(a, "Garden"), (b, "Library")] {
            let home = try XCTUnwrap(URL(string: "about:blank#\(name)"))
            tab.pin = name
            tab.home = home
            tab.restore(url: home, title: name)
        }
        browser.showRow([a, b], active: nil)
        browser.select(a)
        browser.select(b)
        browser.close(b)
        XCTAssertEqual(browser.activeID, a.id)
        browser.close(a)
        XCTAssertNil(browser.activeID)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, b.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, a.id)
    }

    func testParkingASpaceKeepsItsWayForward() {
        let browser = makeBrowser()
        let current = Spaces.current
        let key = "space.current.\(browser.profileID.uuidString)"
        let saved = Store.settings.string(forKey: key)
        defer {
            Spaces.current = current
            Store.settings.set(saved, forKey: key)
        }
        let first = browser.spaceID, second = UUID()
        let (a, b, c) = (Tab(), Tab(), Tab())
        browser.showRow([a, b, c], active: a.id)
        browser.select(b)
        browser.select(c)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, b.id)

        browser.spaces.append(Space(id: second, name: "Second", colour: 1))
        let d = Tab(space: second)
        browser.parked[second] = Parked(tabs: [d], active: d.id)
        browser.enter(second)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, d.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, d.id)
        XCTAssertEqual(browser.spaceID, second)

        browser.enter(first)
        XCTAssertEqual(browser.activeID, b.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, c.id)
        browser.jumpTab(back: true)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, a.id)
    }

    func testClosingTheOriginalPaneKeepsTheSurvivingSplit() {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d, e) = (Tab(), Tab(), Tab(), Tab(), Tab())
        let split = TabSplit(tabs: [b.id, c.id, e.id])
        browser.showRow([a, b, c, e, d], active: a.id, splits: [split])
        browser.select(b)
        browser.focusPane(c)
        browser.close(b)
        browser.select(d)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, c.id)
        browser.select(d)
        browser.close(c)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, a.id, "The split is gone and its last focused pane is closed")
    }

    func testJoiningVisitedPanesWithoutChangingFocusMakesOneStop() {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d, e) = (Tab(), Tab(), Tab(), Tab(), Tab())
        browser.showRow([a, b, c, d, e], active: a.id)
        for tab in [b, d, c] { browser.select(tab) }
        browser.pair(c, with: b, on: .right)
        XCTAssertNotNil(browser.activeSplit)
        browser.select(e)
        for expected in [c, d, a] {
            browser.jumpTab(back: true)
            XCTAssertEqual(browser.activeID, expected.id)
        }
        for expected in [d, c, e] {
            browser.jumpTab(back: false)
            XCTAssertEqual(browser.activeID, expected.id)
        }
    }

    func testRearrangingTheFocusedPaneKeepsTheWayForward() {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d, e) = (Tab(), Tab(), Tab(), Tab(), Tab())
        let split = TabSplit(tabs: [b.id, c.id, e.id])
        browser.showRow([a, b, c, e, d], active: a.id, splits: [split])
        browser.select(b)
        browser.focusPane(c)
        browser.select(d)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, c.id)
        browser.pair(c, with: b, on: .left)
        XCTAssertEqual(browser.activeSplit?.tabs, [c.id, b.id, e.id])
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, d.id)
    }

    func testDetachingTheFocusedPaneVisitsItWithoutChangingFocus() {
        checkDetachedFocus { $0.leaveSplit($1) }
    }

    func testDraggingTheFocusedPaneToTheSidebarVisitsItsNewRow() {
        checkDetachedFocus { $0.dropTabIntoStrip($1, before: nil) }
    }

    private func checkDetachedFocus(_ detach: (Browser, Tab) -> Void) {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d, e) = (Tab(), Tab(), Tab(), Tab(), Tab())
        let split = TabSplit(tabs: [b.id, c.id, e.id])
        browser.showRow([a, b, c, e, d], active: a.id, splits: [split])
        browser.select(b)
        browser.focusPane(c)
        detach(browser, c)
        XCTAssertEqual(browser.activeID, c.id)
        browser.select(d)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, c.id)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeSplit?.id, split.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, c.id)
    }

    func testDetachedPaneAndRemainingSplitHaveSeparateStops() {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d, e) = (Tab(), Tab(), Tab(), Tab(), Tab())
        let split = TabSplit(tabs: [b.id, c.id, e.id])
        browser.showRow([a, b, c, e, d], active: a.id, splits: [split])
        browser.select(c)
        browser.select(d)
        browser.leaveSplit(c)
        browser.select(c)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, d.id)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeSplit?.id, split.id)
        browser.jumpTab(back: false)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, c.id)
    }

    func testSwappingPanesKeepsTheSplitInBothDirections() {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d) = (Tab(), Tab(), Tab(), Tab())
        let split = TabSplit(tabs: [b.id, c.id])
        browser.showRow([a, b, c, d], active: a.id, splits: [split])
        browser.select(b)
        browser.swapSplit()
        browser.select(d)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeSplit?.id, split.id)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, a.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeSplit?.id, split.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, d.id)
    }

    func testSplitIsOneStopAndReturnsToItsLastFocusedPage() {
        let browser = makeBrowser()
        let saved = browser.prefs.splitView
        defer { browser.prefs.splitView = saved }
        browser.prefs.splitView = true
        let (a, b, c, d) = (Tab(), Tab(), Tab(), Tab())
        let split = TabSplit(tabs: [b.id, c.id])
        browser.showRow([a, b, c, d], active: a.id, splits: [split])
        for tab in [b, c, d] { browser.select(tab) }

        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, c.id)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, a.id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, c.id)
        browser.focusPane(b)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, d.id)
    }
}
