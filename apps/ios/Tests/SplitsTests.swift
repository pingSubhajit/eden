import EdenCore
import Foundation
import Testing
import UIKit
import WebKit
@testable import Eden

/// Pages shown together on iPad (Splits.swift): what closing, pinning,
/// moving and relaunching do to them, and what they never do to a private
/// page.
@MainActor
struct SplitsTests {
    private let folder: URL
    private let defaults: UserDefaults
    private let pages = ["a", "b", "c", "d"].compactMap { URL(string: "https://\($0).example/") }
    private let undo = UndoManager()

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-splits-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "eden-splits-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    private func launch(room: CGSize? = CGSize(width: 900, height: 700)) -> Browser {
        let browser = Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                              bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                              settings: Settings(store: defaults), curtain: Curtain(file: folder.appendingPathComponent("hidden.json")),
                              library: SpaceLibrary(file: folder.appendingPathComponent("spaces.json"), store: defaults),
                              pins: PinStore(file: folder.appendingPathComponent("pins.json"), store: defaults),
                              stores: WebsiteStores(settings: defaults), sessionFile: folder.appendingPathComponent("tabs.json"))
        browser.splitRoom = room
        return browser
    }

    /// Four tabs open, the first in front, none of them loaded.
    private func opened() throws -> (Browser, [Eden.Tab]) {
        let browser = launch()
        let tabs = pages.map { browser.backgroundTab(url: $0, title: $0.host() ?? "", in: Space.firstID) }
        browser.select(tabs[0])
        return (browser, tabs)
    }

    /// One step for the window's undo, as one event is.
    private func step(_ change: () -> Void) {
        undo.beginUndoGrouping()
        change()
        undo.endUndoGrouping()
    }

    private func hosts(_ tabs: [Eden.Tab]) -> [String?] { tabs.map { $0.url?.host()?.first.map(String.init) } }

    @Test func aSplitStandsTogetherAndComesBackAfterARelaunch() throws {
        let (browser, tabs) = try opened()
        #expect(browser.openBeside(tabs[2]))
        browser.openBeside(tabs[3])
        let made = try #require(browser.activeSplit)
        #expect(made.tabs == [tabs[0], tabs[2], tabs[3]].map(\.id))
        #expect(made.lanes == [1, 2], "no room for three across: the third goes under the page it is beside")
        #expect(hosts(browser.looseTabs) == ["a", "c", "d", "b"], "together in the column, where the first of them stood")
        #expect(browser.columnHolding(in: Space.firstID).contents.open.count == 2, "one row for all three")
        browser.resize(made, as: made.moving(.lanes(0), by: 100, in: CGSize(width: 900, height: 700), gutter: 8,
                                             least: Browser.leastPage, snap: 0).split)
        let sizes = try #require(browser.activeSplit?.sizes)
        browser.focusPage(tabs[2])
        browser.flush()

        let again = launch()
        let back = try #require(again.activeSplit)
        #expect(hosts(again.pages(with: try #require(again.active))) == ["a", "c", "d"])
        #expect(again.active?.url == pages[2], "the page last touched has the keys")
        #expect(back.lanes == [1, 2] && back.sizes == sizes)
    }

    @Test func closingAPageLeavesTheOthersAndReopeningPutsItBack() throws {
        let (browser, tabs) = try opened()
        browser.openTogether([tabs[0], tabs[1], tabs[2]])
        browser.focusPage(tabs[1])
        browser.closeWithUndo(tabs[1])
        #expect(browser.activeSplit?.tabs == [tabs[0].id, tabs[2].id])
        #expect(browser.active === tabs[2])
        browser.toasts.current?.action?.perform()
        #expect(hosts(browser.pages(with: try #require(browser.active))) == ["a", "b", "c"])

        browser.closeWithUndo(browser.pages(with: tabs[0]))
        #expect(browser.splits.isEmpty)
        browser.toasts.current?.action?.perform()
        #expect(browser.activeSplit?.tabs.count == 3)

        // The two left changed since: they stay so, and it is a tab.
        let all = browser.pages(with: try #require(browser.active))
        browser.closeWithUndo(all[0])
        browser.swapPages(of: try #require(browser.split(of: all[1])))
        browser.toasts.current?.action?.perform()
        #expect(browser.splits.map(\.tabs) == [[all[2].id, all[1].id]])
    }

    @Test func aPinnedSplitIsOnePlaceKeepsItsLayoutAndRestsWhole() throws {
        let (browser, tabs) = try opened()
        browser.openTogether([tabs[0], tabs[1]])
        browser.swapPages(of: try #require(browser.activeSplit))
        browser.pin(tabs[0])
        #expect(browser.shownPins.map(\.tab.id) == [tabs[1].id, tabs[0].id])
        browser.setListed(tabs[0], false)
        #expect(browser.columnHolding(in: Space.firstID).contents.squares == [tabs[1].id], "one square")
        let split = try #require(browser.activeSplit)
        browser.resize(split, as: TabSplit(id: split.id, tabs: split.tabs, sizes: [0.6, 0.4]))
        browser.flush()

        let again = launch()
        let pin = try #require(again.shownPins.first)
        #expect(again.split(of: pin.tab)?.sizes == [0.6, 0.4])
        // A menu opened before another page was touched still acts on it,
        // and it comes back to that page.
        let shown = try #require(again.split(of: pin.tab)), other = again.shownPins[1].tab
        again.select(other)
        again.select(again.looseTabs[0])
        again.evenOut(shown)
        #expect(again.splits.map(\.sizes) == [[0.5, 0.5]] && again.lastPage(with: pin.tab) === other)
        #expect(hosts(again.pages(with: pin.tab)) == ["b", "a"])
        again.select(pin.tab)
        again.closeWithUndo(again.pages(with: pin.tab))
        #expect(again.shownPins.map(\.tab).allSatisfy(again.isClosed))
        #expect(again.active?.pin == nil && again.shownPins.count == 2, "the pins stay, both at rest")

        // Closing one says nothing of the page beside it, which may have
        // something half done on it. Closed in turn, they are both left.
        let kept = try #require(again.shownPins.last).tab
        for tab in again.shownPins.map(\.tab) { _ = tab.webView }
        again.select(kept)
        again.select(try #require(again.shownPins.first).tab)
        again.closeWithUndo(try #require(again.active))
        #expect(again.shownPins.last?.tab === kept && again.active === kept)
        #expect(again.activeSplit?.tabs.count == 2)
        _ = again.shownPins.first?.tab.webView
        again.closeWithUndo(kept)
        #expect(again.active?.pin == nil)
        again.toasts.current?.action?.perform()
        #expect(again.active?.pin == again.shownPins.last?.id && again.looseTabs.count == 2, "back in its pin")
        again.unpin(again.shownPins)
        #expect(again.shownPins.isEmpty)
        #expect(again.splits.first?.tabs.count == 2, "still shown together")
    }

    @Test func aPinLendsItsPageAndHasItBack() throws {
        let (browser, tabs) = try opened()
        undo.groupsByEvent = false
        browser.splitUndo = undo
        browser.pin(tabs[1])
        let pin = try #require(tabs[1].pin)
        step { browser.openBeside(tabs[1]) }
        #expect(browser.activeSplit?.tabs == [tabs[0].id, tabs[1].id])
        #expect(tabs[1].pin == nil)
        let resting = try #require(browser.shownPins.first?.tab)
        #expect(resting !== tabs[1] && resting.restsAtHome)

        undo.undo()
        #expect(browser.splits.isEmpty && browser.shownPins.map(\.tab.id) == [tabs[1].id])
        #expect(browser.tabs.count == tabs.count, "nothing left over")
        undo.redo()
        #expect(browser.activeSplit?.tabs == [tabs[0].id, tabs[1].id] && browser.shownPins.count == 1)

        // Pinned whole, it takes that pin back: a second of the same page
        // would be merged away when they sync, and the split with it.
        browser.pin(tabs[0])
        #expect(browser.shownPins.map(\.tab.id) == [tabs[0].id, tabs[1].id] && tabs[1].pin == pin)
        #expect(browser.activeSplit?.tabs.count == 2)

        // Lent whole, given back and lent again, each page is in one split.
        step { browser.openBeside(tabs[2]) }
        let three = browser.activeSplit?.tabs
        undo.undo()
        #expect(browser.activeSplit?.tabs == [tabs[0].id, tabs[1].id] && browser.shownPins.map(\.tab.id) == [tabs[0].id, tabs[1].id])
        undo.redo()
        #expect(browser.activeSplit?.tabs == three && three?.count == 3)
        #expect(browser.splits.filter { $0.contains(tabs[0].id) }.count == 1)
    }

    @Test func aPrivatePageIsNeverBesideAnOrdinaryOneNorWrittenDown() throws {
        let (browser, tabs) = try opened()
        let shy = pages.prefix(2).map { browser.newTab(url: $0, private: true) }
        #expect(!browser.openBeside(tabs[0]))
        #expect(!browser.canOpenTogether([shy[0], tabs[0]]))
        browser.openTogether(shy)
        #expect(browser.activeSplit?.tabs == shy.map(\.id))
        #expect(browser.splitAction(for: shy[0])?.choices.contains { $0.title.hasPrefix("Pin") } == false)
        #expect(browser.session.splits == nil && browser.session.tabs.count == tabs.count)
    }

    @Test func aNewPageBesideThisOneLeavesNothingWhenGivenUp() throws {
        let (browser, tabs) = try opened()
        browser.splitWithNewPage()
        let draft = try #require(browser.draft)
        #expect(browser.stageSplit(for: draft)?.tabs == [tabs[0].id, draft.id])
        browser.close(draft)
        #expect(browser.active === tabs[0] && browser.splits.isEmpty && browser.draftPlace == nil)

        browser.splitWithNewPage()
        browser.go("https://e.example/", in: browser.draft)
        #expect(hosts(browser.pages(with: tabs[0])) == ["a", "e"])
        browser.nextTab()
        #expect(browser.active === tabs[1], "on from the split, which is one stop")
        browser.stepTab(-1)
        #expect(browser.active?.url?.host() == "e.example", "and back to the page of it last in front")
        // Without the room, nothing is split and nothing is offered.
        browser.splitRoom = CGSize(width: 500, height: 400)
        #expect(!browser.openBeside(tabs[2]) && !browser.hasRoomBeside(tabs[0]))
    }

    @Test func undoTakesBackTheLastChangeButNeverBringsBackAClosedPage() throws {
        let (browser, tabs) = try opened()
        undo.groupsByEvent = false
        browser.splitUndo = undo
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [tabs[0]])
        step { browser.openBeside(tabs[3]) }
        #expect(tabs[3].group?.id == group.id, "it goes into the page's group")
        step { browser.swapPages(of: browser.splits[0]) }
        undo.undo()
        #expect(browser.splits.map(\.tabs) == [[tabs[0].id, tabs[3].id]])
        undo.undo()
        #expect(browser.splits.isEmpty && tabs[3].group == nil)
        #expect(hosts(browser.looseTabs) == ["a", "b", "c", "d"] && browser.active === tabs[0])
        undo.redo()
        #expect(browser.activeSplit?.tabs == [tabs[0].id, tabs[3].id])

        // Separated and undone from another tab, it is come back to where it
        // was left.
        step { browser.separate(browser.splits[0]) }
        browser.select(tabs[1])
        undo.undo()
        #expect(browser.active === tabs[1] && browser.lastPage(with: tabs[0]) === tabs[3])

        step { browser.separate(browser.splits[0]) }
        browser.close(tabs[3])
        undo.undo()
        #expect(browser.splits.isEmpty && browser.tabs.allSatisfy { $0 !== tabs[3] })
    }

    @Test func undoLeavesAloneWhatWasDoneSince() throws {
        let (browser, tabs) = try opened()
        browser.openTogether([tabs[0], tabs[1]])
        let made = try #require(browser.activeSplit)
        undo.groupsByEvent = false
        browser.splitUndo = undo
        step { browser.resize(made, as: TabSplit(id: made.id, tabs: made.tabs, sizes: [0.6, 0.4])) }
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [tabs[0]])
        browser.put(.tab(tabs[3].id), at: .open(0), in: Space.firstID)
        let row = hosts(browser.looseTabs)
        undo.undo()
        #expect(browser.split(of: tabs[0])?.sizes == [0.5, 0.5])
        #expect(tabs[1].group?.id == group.id && hosts(browser.looseTabs) == row)

        // Neither the row's own place, moved since, nor the page last touched.
        step { browser.openTogether([tabs[2], tabs[3]]) }
        browser.focusPage(tabs[3])
        step { browser.swapPages(of: browser.splits[1]) }
        browser.put(.tab(tabs[3].id), at: .open(1), in: Space.firstID)
        #expect(hosts(browser.looseTabs) == ["a", "b", "d", "c"])
        undo.undo()
        browser.select(tabs[0])
        #expect(browser.lastPage(with: tabs[2]) === tabs[3])
        undo.undo()
        #expect(browser.split(of: tabs[2]) == nil)
        #expect(hosts(browser.looseTabs) == ["a", "b", "c", "d"])
    }

    /// Pinned in every space and then unpinned, each space is left with its
    /// own two pages, and changing one's says nothing about the other's.
    @Test func undoInOneSpaceLeavesAnothersSplit() throws {
        let (browser, tabs) = try opened()
        browser.settings.usesSpaces = true
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        browser.select(tabs[0])
        browser.openTogether([tabs[0], tabs[1]])
        browser.pin(tabs[0])
        browser.showEverywhere(tabs[0])
        let theirs = browser.shownPins(in: work.id).map(\.tab)
        for tab in theirs {
            browser.select(tab)
            tab.restsAtHome = false
        }
        browser.unpin(browser.shownPins(with: theirs[0]))
        #expect(browser.splits.count == 2 && Set(browser.splits.map(\.id)).count == 2)
        undo.groupsByEvent = false
        browser.splitUndo = undo
        let made = try #require(browser.split(of: tabs[0]))
        step { browser.resize(made, as: TabSplit(id: made.id, tabs: made.tabs, sizes: [0.6, 0.4])) }
        undo.undo()
        #expect(browser.split(of: tabs[0])?.sizes == [0.5, 0.5] && browser.split(of: theirs[0])?.tabs == theirs.map(\.id))
    }

    /// A layout that can't be read, or that has a tab of another's, is the
    /// only thing lost.
    @Test func aDamagedSplitNeverCostsTheTabs() throws {
        let (browser, _) = try opened()
        var whole = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(browser.session)) as? [String: Any])
        whole["splits"] = [["tabs": [0, 1], "shape": ["axis": "round"]], ["tabs": [1, 2]], ["tabs": "none"], ["tabs": [2, 9]]]
        let read = try JSONDecoder().decode(Browser.Session.self, from: JSONSerialization.data(withJSONObject: whole))
        try JSONEncoder().encode(read).write(to: folder.appendingPathComponent("tabs.json"))
        let again = launch()
        #expect(again.looseTabs.count == 4)
        #expect(again.splits.map { hosts(again.pages(with: again.looseTabs[0])) == ["a", "b"] && $0.sizes == [0.5, 0.5] } == [true])
    }

    @Test func carryingASplitInTheColumnTakesAllOfIt() throws {
        let (browser, tabs) = try opened()
        browser.openTogether([tabs[0], tabs[1]])
        browser.put(.tab(tabs[0].id), at: .open(2), in: Space.firstID)
        #expect(hosts(browser.looseTabs) == ["c", "d", "a", "b"])
        browser.put(.tab(tabs[0].id), at: .kept(0), in: Space.firstID)
        #expect(browser.shownPins.map(\.tab.id) == [tabs[0].id, tabs[1].id])
        #expect(browser.split(of: tabs[1]) != nil)
        browser.put(.tab(tabs[0].id), at: .open(0), in: Space.firstID)
        #expect(browser.shownPins.isEmpty && hosts(browser.looseTabs) == ["a", "b", "c", "d"])
        #expect(browser.splits.count == 1)
    }

    /// A split coming apart draws the place its page left once more before it
    /// goes: the page stays where it went, or it would go with it.
    @Test func aPageStaysWithTheLastPlaceThatTookIt() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let left = PageHost(), right = PageHost(), page = WKWebView()
        for host in [left, right] { window.addSubview(host) }
        right.show(page)
        #expect(left.canTake(page))
        left.show(page)
        #expect(!right.canTake(page))
        left.removeFromSuperview()
        #expect(right.canTake(page), "nobody on screen has it now")
    }
}
