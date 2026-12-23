import EdenCore
import Foundation
import Testing
@testable import Eden

/// What putting something down in the iPad's column does to the browser
/// (ColumnMoves.swift): pinned over the line and let go of under it, folders
/// and tab groups turned into each other, and the order all of it is in.
@MainActor
struct ColumnMovesTests {
    private let folder: URL
    private let defaults: UserDefaults
    private let a = URL(string: "https://a.example/")!
    private let b = URL(string: "https://b.example/")!
    private let c = URL(string: "https://c.example/")!
    private let d = URL(string: "https://d.example/")!

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-column-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "eden-column-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    private func launch() -> Browser {
        let settings = Settings(store: defaults)
        settings.usesSpaces = true
        return Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                       bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                       settings: settings, curtain: Curtain(file: folder.appendingPathComponent("hidden.json")),
                       library: SpaceLibrary(file: folder.appendingPathComponent("spaces.json"), store: defaults),
                       pins: PinStore(file: folder.appendingPathComponent("pins.json")),
                       stores: WebsiteStores(settings: defaults), sessionFile: folder.appendingPathComponent("tabs.json"))
    }

    /// Four tabs open, on a, b, c and d, none of them loaded.
    private func opened() throws -> (Browser, [Eden.Tab]) {
        let browser = launch()
        let first = try #require(browser.active)
        first.restore(url: a, title: "a")
        let rest = [b, c, d].map { browser.backgroundTab(url: $0, title: $0.host() ?? "", in: Space.firstID) }
        return (browser, [first] + rest)
    }

    private func contents(_ browser: Browser) -> ColumnContents { browser.columnHolding(in: Space.firstID).contents }

    private func put(_ tab: Eden.Tab, at place: ColumnPlace, in browser: Browser) {
        browser.put(.tab(tab.id), at: place, in: Space.firstID)
    }

    @Test func closeAboveAndBelowRespectTheGroupAndRecheckTheMenu() throws {
        let (browser, tabs) = try opened()
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [tabs[3]])
        let menu = browser.neighbourActions(for: tabs[1])
        let above = try #require(menu.first { $0.title == "Close Tabs Above" })
        let below = try #require(menu.first { $0.title == "Close Tabs Below" })
        browser.pin(tabs[2])
        below.perform()
        #expect(browser.tabs.count == 4)
        above.perform()
        #expect(browser.looseTabs.map(\.id) == [tabs[1].id, tabs[3].id])
        #expect(browser.shownPins.count == 1)
        browser.assign(group, to: [tabs[1]])
        let action = try #require(browser.neighbourActions(for: tabs[1]).first { $0.title == "Close Tabs Below" })
        action.perform()
        #expect(browser.members(of: group.id).map(\.id) == [tabs[1].id])
    }

    @Test func selectionFollowsColumnOrderAndStaysInOneRoom() throws {
        let (browser, tabs) = try opened()
        let column = ColumnState()
        browser.assign(DeviceTabs.Group(id: UUID(), name: "Reading"), to: [tabs[0], tabs[2]])
        column.toggle(tabs[0], in: browser)
        column.toggle(tabs[1], in: browser, range: true)
        #expect(column.selection(in: browser).map(\.id) == [tabs[0].id, tabs[2].id, tabs[1].id])
        column.toggle(tabs[2], in: browser)
        #expect(column.selected == [tabs[0].id, tabs[1].id])
        let secret = browser.newTab(url: a, private: true, select: false)
        column.toggle(secret, in: browser)
        #expect(column.selected == [secret.id])
        column.closeSelection(in: browser)
        #expect(column.confirmingPrivateClose)
        #expect(browser.privateTabs.first === secret)
        column.confirmingPrivateClose = false
        column.toggle(tabs[3], in: browser)
        column.toggle(tabs[1], in: browser)
        browser.close(tabs[3])
        column.pruneSelection(in: browser)
        #expect(column.selected == [tabs[1].id])
        column.closeSelection(in: browser)
        #expect(!column.selecting)
        #expect(browser.looseTabs.map(\.id) == [tabs[0].id, tabs[2].id])
        #expect(browser.privateTabs.first === secret)
    }

    @Test func aTabIsPinnedWhereItIsPutDownAndLetGoOfUnderTheLine() throws {
        let (browser, tabs) = try opened()
        put(tabs[1], at: .square(0), in: browser)
        put(tabs[2], at: .kept(0), in: browser)
        put(tabs[3], at: .kept(0), in: browser)
        #expect(contents(browser).squares == [tabs[1].id])
        #expect(contents(browser).kept == [.row(tabs[3].id), .row(tabs[2].id)])
        #expect(contents(browser).open == [.row(tabs[0].id)])
        #expect(browser.pinDef(of: tabs[1])?.listed == nil)
        #expect(browser.pinDef(of: tabs[2])?.listed == true)
        put(tabs[2], at: .open(0), in: browser)
        #expect(tabs[2].pin == nil)
        #expect(contents(browser).open == [.row(tabs[2].id), .row(tabs[0].id)])
        #expect(browser.tabs.count == 4, "the tabs that there were, and no others")
    }

    @Test func aRowBecomesASquareAndASquareARow() throws {
        let (browser, tabs) = try opened()
        for tab in tabs.dropFirst() { browser.pin(tab) }
        let pin = tabs[2].pin
        put(tabs[2], at: .square(0), in: browser)
        #expect(contents(browser).squares == [tabs[2].id])
        put(tabs[2], at: .kept(2), in: browser)
        #expect(contents(browser).kept == [.row(tabs[1].id), .row(tabs[3].id), .row(tabs[2].id)])
        #expect(tabs[2].pin == pin, "the same pin all along")
    }

    @Test func aTabIsFiledInAFolderAndOutOfItAgain() throws {
        let (browser, tabs) = try opened()
        browser.pin(tabs[1])
        browser.newFolder(holding: tabs[1], named: "Reading")
        let id = try #require(browser.pins.folders(in: Space.firstID).first?.id)
        put(tabs[2], at: .folder(id, 0), in: browser)
        #expect(contents(browser).block(id)?.rows == [tabs[2].id, tabs[1].id])
        #expect(browser.pinDef(of: tabs[2])?.group == id)
        put(tabs[2], at: .kept(0), in: browser)
        #expect(contents(browser).kept.first == .row(tabs[2].id))
        #expect(browser.pinDef(of: tabs[2])?.group == nil)
        put(tabs[3], at: .folder(UUID(), 0), in: browser)
        #expect(tabs[3].pin == nil, "a folder gone meanwhile takes nothing")
    }

    @Test func tabsTakeTheOrderAndTheGroupTheyArePutIn() throws {
        let (browser, tabs) = try opened()
        let group = DeviceTabs.Group(id: UUID(), name: "Garden", colour: "sage")
        browser.assign(group, to: [tabs[1]])
        put(tabs[3], at: .group(group.id, 0), in: browser)
        #expect(tabs[3].group == group)
        #expect(contents(browser).block(group.id)?.rows == [tabs[3].id, tabs[1].id])
        put(tabs[1], at: .open(0), in: browser)
        #expect(tabs[1].group == nil)
        #expect(contents(browser).open.first == .row(tabs[1].id))
        browser.put(.block(group.id), at: .open(0), in: Space.firstID)
        #expect(contents(browser).open.first?.id == group.id)
    }

    @Test func aGroupPutOverTheLineIsAFolderAndBack() throws {
        let (browser, tabs) = try opened()
        let group = DeviceTabs.Group(id: UUID(), name: "Garden", colour: "sage")
        browser.assign(group, to: [tabs[1], tabs[2]])
        browser.fold(group: group.id, true)
        browser.put(.block(group.id), at: .kept(0), in: Space.firstID)
        let kept = try #require(browser.pins.folders(in: Space.firstID).first)
        #expect(kept.name == "Garden" && kept.colour == "sage" && kept.folded)
        #expect(contents(browser).block(kept.id)?.rows == [tabs[1].id, tabs[2].id])
        #expect(tabs[1].group == nil && tabs[1].pin != nil)
        browser.put(.block(kept.id), at: .open(1), in: Space.firstID)
        #expect(browser.pins.folders(in: Space.firstID).isEmpty)
        #expect(browser.pins.catalog.pins(of: Space.firstID).isEmpty)
        let back = try #require(tabs[1].group)
        #expect(back.name == "Garden" && back.colour == "sage")
        #expect(browser.foldedGroups.contains(back.id))
        #expect(contents(browser).open.map(\.id) == [tabs[0].id, back.id, tabs[3].id])
    }

    @Test func aGroupWithNothingToPinStaysOpen() throws {
        let browser = launch()
        let blank = browser.backgroundTab(url: try #require(URL(string: "about:blank")), title: "", in: Space.firstID)
        let group = DeviceTabs.Group(id: UUID(), name: "Blank")
        browser.assign(group, to: [blank])
        try #require(blank.group == group)
        browser.put(.block(group.id), at: .kept(0), in: Space.firstID)
        #expect(browser.pins.folders(in: Space.firstID).isEmpty)
        #expect(blank.group == group)
        put(blank, at: .square(0), in: browser)
        #expect(blank.pin == nil && blank.group == group, "nor is it pinned by itself")
    }

    /// One page of the group has nothing to pin: it stays open where the
    /// group stood, and the rest are kept where they were put.
    @Test func aGroupKeptLeavesBehindWhatCantBePinned() throws {
        let (browser, tabs) = try opened()
        browser.pin(tabs[3])
        let blank = browser.backgroundTab(url: try #require(URL(string: "about:blank")), title: "", in: Space.firstID)
        let group = DeviceTabs.Group(id: UUID(), name: "Garden")
        browser.assign(group, to: [tabs[1], blank])
        put(tabs[2], at: .open(2), in: browser)
        try #require(contents(browser).open.map(\.id) == [tabs[0].id, group.id, tabs[2].id])
        browser.put(.block(group.id), at: .kept(1), in: Space.firstID)
        let folder = try #require(browser.pins.folders(in: Space.firstID).first)
        #expect(contents(browser).kept.map(\.id) == [tabs[3].id, folder.id])
        #expect(contents(browser).block(folder.id)?.rows == [tabs[1].id])
        #expect(contents(browser).open.map(\.id) == [tabs[0], blank, tabs[2]].map(\.id))
        #expect(blank.group == nil)
    }

    /// Other spaces' tabs keep their places in the one list they share.
    @Test func arrangingOneSpaceMovesNobodyElses() throws {
        let (browser, tabs) = try opened()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let theirs = browser.backgroundTab(url: a, title: "Theirs", in: work.id)
        let before = browser.spaceTabs(in: work.id).map(\.id)
        put(tabs[3], at: .open(0), in: browser)
        #expect(browser.looseTabs(in: Space.firstID).map(\.id) == [tabs[3], tabs[0], tabs[1], tabs[2]].map(\.id))
        #expect(browser.spaceTabs(in: work.id).map(\.id) == before)
        #expect(browser.tabs.contains { $0 === theirs })
    }

    @Test func aFoldedGroupComesBackFoldedAndIsForgottenWithItsTabs() throws {
        let (browser, tabs) = try opened()
        let group = DeviceTabs.Group(id: UUID(), name: "Garden")
        browser.assign(group, to: [tabs[1]])
        browser.foldBlock(group.id, true)
        browser.flush()
        #expect(contents(launch()).block(group.id)?.folded == true)
        browser.assign(nil, to: [tabs[1]])
        browser.flush()
        #expect(launch().foldedGroups.isEmpty)
    }

    @Test func clearLeavesTheGroupsAndThePinsAndWakesNoPin() throws {
        let (browser, tabs) = try opened()
        browser.pin(tabs[1])
        let group = DeviceTabs.Group(id: UUID(), name: "Garden")
        browser.assign(group, to: [tabs[2]])
        #expect(!tabs[1].isBuilt)
        browser.clearOpenTabs(in: Space.firstID)
        #expect(contents(browser).kept == [.row(tabs[1].id)])
        #expect(contents(browser).block(group.id)?.rows == [tabs[2].id])
        #expect(!tabs[1].isBuilt, "a pin asleep beside what closed stays asleep")
        #expect(browser.active !== tabs[1])
    }

    // MARK: - over a folded folder

    /// Something held over a folded folder until it opens.
    private func spring(_ id: UUID, in browser: Browser, by column: ColumnState) async throws {
        column.aim(at: .folder(id, 0), in: browser)
        for _ in 0..<100 where browser.isFolded(id) { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!browser.isFolded(id))
    }

    /// A link has no row here to say when its drag is over, so leaving is
    /// the last the column hears of it.
    @Test func aFolderOpenedByALinkFoldsAgainWhenTheLinkLeaves() async throws {
        let browser = launch(), column = ColumnState()
        let folder = PinFolder(name: "Reading", folded: true)
        browser.pins.addFolder(folder, in: Space.firstID)

        try #require(column.enter(Space.firstID, isLink: true))
        try await spring(folder.id, in: browser, by: column)
        column.leave(in: browser)
        #expect(browser.isFolded(folder.id))
        #expect(column.carry == nil)

        // Put down in it, the folder stays open.
        try #require(column.enter(Space.firstID, isLink: true))
        try await spring(folder.id, in: browser, by: column)
        column.end(in: browser, keeping: folder.id)
        #expect(!browser.isFolded(folder.id))
        #expect(column.carry == nil)
    }

    @Test func aFolderOpenedByARowFoldsAgainUnlessTheRowStaysInIt() async throws {
        let (browser, tabs) = try opened()
        let column = ColumnState()
        let folder = PinFolder(name: "Reading", folded: true)
        browser.pins.addFolder(folder, in: Space.firstID)

        _ = column.lift(.tab(tabs[0].id), from: Space.firstID, page: a)
        try #require(column.enter(Space.firstID, isLink: false))
        try await spring(folder.id, in: browser, by: column)
        column.leave(in: browser)
        #expect(!browser.isFolded(folder.id), "still carried, it may come back")
        column.end(in: browser)
        #expect(browser.isFolded(folder.id))

        _ = column.lift(.tab(tabs[0].id), from: Space.firstID, page: a)
        try #require(column.enter(Space.firstID, isLink: false))
        try await spring(folder.id, in: browser, by: column)
        column.end(in: browser, keeping: folder.id)
        #expect(!browser.isFolded(folder.id))
    }

    /// A link doesn't say it came from a private page, and one put down here
    /// is kept.
    @Test func noLinkIsTakenOverAPrivatePage() throws {
        let (browser, _) = try opened()
        #expect(browser.columnTakesLinks)
        browser.newTab(url: a, private: true)
        #expect(!browser.columnTakesLinks)
    }

    /// Nor when it was the last private page that closed.
    @Test func leavingThePrivatePagesWakesNoPin() throws {
        let (browser, tabs) = try opened()
        browser.pin(tabs[1])
        browser.clearOpenTabs(in: Space.firstID)
        let secret = browser.newTab(url: a, private: true)
        browser.close(secret)
        #expect(browser.active !== tabs[1])
        #expect(!tabs[1].isBuilt)
        #expect(browser.active?.isPrivate == false)
    }

    @Test func theKeysCountPinsFirstThenTabsAFoldedFoldersToo() throws {
        let (browser, tabs) = try opened()
        browser.pin(tabs[3])
        browser.newFolder(holding: tabs[3], named: "Reading")
        let id = try #require(browser.pins.folders(in: Space.firstID).first?.id)
        browser.foldBlock(id, true)
        #expect(contents(browser).block(id)?.folded == true)
        browser.pin(tabs[2], listed: false)
        #expect(browser.columnTabs(in: Space.firstID).map(\.id) == [tabs[2], tabs[3], tabs[0], tabs[1]].map(\.id))
    }
}
