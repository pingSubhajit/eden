import XCTest
@testable import EdenCore

/// Your other devices' pages as this one offers them (Elsewhere): one to
/// carry on with, the ones just closed, those answering to what is typed,
/// and each device's grouped by space — and the item they travel in, read
/// the same by an Eden from before.
final class ElsewhereTests: XCTestCase {
    private let now: Double = 1_000_000
    private let work = UUID()

    func testCloseTargetsOnlyTheReportedTab() throws {
        var one = page("one", space: work)
        one.tabID = UUID()
        var copy = one
        copy.tabID = UUID()
        let live = SyncItems.ask(close: one, on: "mac", now: now, seen: now)
        let due = SyncItems.dueAsks(live, on: "mac", now: now, answered: [], answering: [], ready: { _ in true })
        XCTAssertEqual(due.tabsToClose(in: [one, copy]), [try XCTUnwrap(one.tabID)])
        var moved = one
        moved.space = UUID()
        XCTAssertTrue(due.tabsToClose(in: [moved, copy]).isEmpty)
        moved = one
        moved.url += "#new"
        XCTAssertTrue(due.tabsToClose(in: [moved, copy]).isEmpty)
        var old = DueAsks()
        old.closing["old"] = CloseAsk(url: one.url, at: now)
        XCTAssertTrue(old.tabsToClose(in: [one, copy]).isEmpty)
        XCTAssertTrue(SyncItems.ask(close: page("legacy"), on: "mac", now: now, seen: now).isEmpty)
    }

    func testIndependentClosesTogetherAndAcrossPasses() throws {
        var one = page("one", space: work)
        one.tabID = UUID()
        var two = one
        two.tabID = UUID()
        let a = SyncItems.ask(close: one, on: "mac", now: now, seen: now)
        let b = SyncItems.ask(close: two, on: "mac", now: now + 1, seen: now)
        func due(_ live: [String: String], _ pages: AnsweredPages = .init()) -> DueAsks {
            SyncItems.dueAsks(live, on: "mac", now: now + 2, answered: [], answering: [], pages: pages, ready: { _ in true })
        }
        XCTAssertEqual(due(a.merging(b) { x, _ in x }).tabsToClose(in: [one, two]).count, 2)
        for (first, second) in [(a, b), (b, a)] {
            var pages = AnsweredPages()
            pages.done(due(first).pagesDone(Set(first.keys)), at: now + 2)
            XCTAssertEqual(due(second, pages).closing.count, 1)
            XCTAssertTrue(due(first, pages).closing.isEmpty)
            let stale = SyncItems.ask(open: one, on: "mac", now: now, seen: now)
            XCTAssertTrue(due(stale, pages).opening.isEmpty)
        }
    }

    private func page(_ path: String, space: UUID? = nil) -> DeviceTabs.Page {
        DeviceTabs.Page(url: "https://\(path).example/", title: path.capitalized, space: space)
    }

    private func device(_ id: String, seen: Double? = nil, front: Int? = nil, tabs: [DeviceTabs.Page],
                        closed: [DeviceTabs.Closed]? = nil) -> DeviceTabs {
        DeviceTabs(device: id, name: id.capitalized, kind: .mac, tabs: tabs, at: now - 60, front: front, seen: seen, closed: closed)
    }

    private func identity(_ path: String) -> String {
        History.identity(for: URL(string: "https://\(path).example/")!)
    }

    func testTheItemReadsTheSameByAnEdenFromBefore() throws {
        let old = #"{"device":"mac","name":"Mac","kind":"mac","tabs":[{"url":"https://a.example/","title":"A"}],"at":5}"#
        let read = try XCTUnwrap(SyncMerge.value(DeviceTabs.self, old))
        XCTAssertNil(read.front)
        XCTAssertNil(read.tabs.first?.space)
        let full = device("mac", seen: now, front: 0, tabs: [DeviceTabs.Page(url: "https://a.example/", title: "A", space: work,
                                                                              scroll: 0.4, reading: true)])
        XCTAssertEqual(SyncMerge.value(DeviceTabs.self, try XCTUnwrap(SyncMerge.text(full))), full)
    }

    func testAReadingPositionGoesInTwentiethsTheTopIncluded() {
        XCTAssertEqual(DeviceTabs.Page.scroll(0.43), 0.45)
        XCTAssertEqual(DeviceTabs.Page.scroll(0.01), 0, "the top said, not left unknown")
        XCTAssertEqual(DeviceTabs.Page.scroll(3), 1)
    }

    func testOnlyAChangeOfWhatItSaysIsANewItem() {
        let one = device("mac", tabs: [page("a")])
        var later = one
        later.at += 500
        XCTAssertTrue(one.says(later))
        later.tabs[0].scroll = 0.5
        XCTAssertFalse(one.says(later))
    }

    func testTheDevicePutDownLatelyOffersItsPageInFront() {
        let mac = device("mac", seen: now - 120, front: 1, tabs: [page("a"), page("b")])
        let pad = device("pad", seen: now - 600, front: 0, tabs: [page("c")])
        XCTAssertEqual(Elsewhere.continuing(from: [pad, mac], now: now, frontHere: nil)?.page, page("b"))
        XCTAssertNil(Elsewhere.continuing(from: [mac], now: now, frontHere: identity("b")), "already in front here")
        let long = device("mac", seen: now - DeviceTabs.continueLife - 1, front: 0, tabs: [page("a")])
        XCTAssertNil(Elsewhere.continuing(from: [long], now: now, frontHere: nil), "put down too long ago")
        XCTAssertNil(Elsewhere.continuing(from: [device("old", tabs: [page("a")])], now: now, frontHere: nil),
                     "an Eden from before says neither")
    }

    func testContinueSkipsDevicesWithoutAShareableFrontPage() {
        let mac = device("mac", seen: now - 120, front: 0, tabs: [page("a")])
        let pad = device("pad", seen: now - 60, front: nil, tabs: [page("b")])
        let invalid = device("bad", seen: now, front: 0, tabs: [.init(url: "file:///private", title: "")])
        let expired = device("old", seen: now - DeviceTabs.continueLife, front: 0, tabs: [page("c")])
        let devices = [invalid, pad, expired, mac]
        XCTAssertEqual(Elsewhere.continuing(from: devices, now: now, frontHere: nil)?.device, "mac")
        XCTAssertEqual(Elsewhere.continuations(from: devices, now: now).map(\.device), ["mac"])
    }

    func testContinueKeepsDeviceOrderButRefreshesPages() {
        var mac = device("mac", seen: now - 120, front: 0, tabs: [page("a"), page("b")])
        let pad = device("pad", seen: now - 60, front: 0, tabs: [page("a")])
        let order = Elsewhere.continuations(from: [mac, pad], now: now).map(\.device)
        XCTAssertEqual(order, ["pad", "mac"])
        mac.seen = pad.seen
        for devices in [[mac, pad], [pad, mac]] {
            XCTAssertEqual(Elsewhere.continuations(from: devices, now: now).map(\.device), ["mac", "pad"])
        }
        mac.front = 1
        mac.seen = now
        let phone = device("phone", seen: now, front: 0, tabs: [page("c")])
        let refreshed = Elsewhere.continuations(from: [phone, mac, pad], now: now, keeping: order)
        XCTAssertEqual(refreshed.map(\.device), ["pad", "mac", "phone"])
        XCTAssertEqual(refreshed[1].page, page("b"))
        XCTAssertEqual(Elsewhere.continuing(from: [mac, pad], now: now, frontHere: identity("b"))?.device, "pad")
        XCTAssertEqual(Elsewhere.continuations(from: [mac, pad], now: now + 840, keeping: order).map(\.device), ["mac"])
    }

    func testPagesJustClosedElsewhereNewestFirstNoneOpenHere() {
        let closed = [DeviceTabs.Closed(url: "https://a.example/", title: "A", at: now - 30),
                      DeviceTabs.Closed(url: "https://b.example/", title: "B", at: now - 10),
                      DeviceTabs.Closed(url: "https://c.example/", title: "C", at: now - DeviceTabs.closedLife - 1)]
        let mac = device("mac", tabs: [page("z")], closed: closed)
        let offered = Elsewhere.closed(on: [mac], now: now, openHere: [identity("a")])
        XCTAssertEqual(offered.map(\.page.url), ["https://b.example/"])
        XCTAssertEqual(DeviceTabs.recent(closed, now: now).map(\.title), ["A", "B"], "the old one gone")
    }

    func testWhatIsTypedFindsOtherDevicesPagesNotOpenHere() {
        let mac = device("mac", tabs: [page("github"), page("gitlab"), page("news")])
        let found = Elsewhere.matching("git", in: [mac], openHere: [identity("gitlab")])
        XCTAssertEqual(found.map(\.page.title), ["Github"])
        XCTAssertEqual(found.first?.deviceName, "Mac")
        XCTAssertTrue(Elsewhere.matching("  ", in: [mac], openHere: []).isEmpty)
        let row = Suggestion(found[0])
        XCTAssertEqual(row.kind, .elsewhere)
        XCTAssertEqual(row.elsewhere, found[0])
    }

    func testTabSearchKeepsEveryDeviceAndPrefersALocalCopy() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/report"))
        let local = Suggestion(key: "Budget", title: "", url: url, kind: .open, tab: UUID())
        let a = DeviceTabs.Page(url: url.absoluteString + "#notes", title: "Quarterly sales report")
        let b = DeviceTabs.Page(url: url.absoluteString, title: "Report")
        let devices = [device("mac", tabs: [a, a]), device("pad", tabs: [b])]
        let found = TabSearch.results(for: "quarterly report", local: [.init(local), .init(local)], devices: devices)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.tab, local.tab)
        XCTAssertEqual(found.first?.devices.map(\.id), ["mac", "pad"])
        let remote = TabSearch.results(for: "report", local: [], devices: devices)
        XCTAssertEqual(remote.first?.elsewhere?.page, a)
        XCTAssertEqual(remote.first?.devices.map(\.id), ["mac", "pad"])
    }

    // MARK: - tab groups

    /// The item as an Eden from before tab groups went up reads it: the
    /// same fields, groups unknown to it.
    private struct BeforeGroups: Decodable, Equatable {
        struct Page: Decodable, Equatable {
            var url: String
            var title: String
            var space: UUID?
            var scroll: Double?
            var reading: Bool?
        }
        var device: String
        var name: String
        var tabs: [Page]
        var at: Double
        var front: Int?
    }

    private let reading = DeviceTabs.Group(id: UUID(), name: "Reading", colour: "sage")
    private let trip = DeviceTabs.Group(id: UUID(), name: "Trip")

    private func page(_ path: String, in group: DeviceTabs.Group?) -> DeviceTabs.Page {
        DeviceTabs.Page(url: "https://\(path).example/", title: path.capitalized, group: group?.id)
    }

    func testAnEdenFromBeforeReadsTheTabsOfAnItemWithGroupsAndPassesOverThem() throws {
        let mac = DeviceTabs(device: "mac", name: "Mac", kind: .mac, tabs: [page("a", in: reading), page("b", in: nil)],
                             at: now, front: 1, groups: [reading])
        let text = try XCTUnwrap(SyncMerge.text(mac))
        let old = try XCTUnwrap(SyncMerge.value(BeforeGroups.self, text))
        XCTAssertEqual(old.tabs.map(\.url), ["https://a.example/", "https://b.example/"])
        XCTAssertEqual(old.front, 1)
        XCTAssertEqual(SyncMerge.value(DeviceTabs.self, text), mac, "and this one reads it whole")
    }

    func testAnItemWithNoGroupsIsWrittenAsBefore() throws {
        let text = try XCTUnwrap(SyncMerge.text(device("mac", tabs: [page("a")])))
        XCTAssertFalse(text.contains("group"), text)
    }

    func testAnItemFromBeforeGroupsShowsItsPagesInNone() throws {
        let old = #"{"device":"mac","name":"Mac","kind":"mac","tabs":[{"url":"https://a.example/","title":"A"},{"url":"https://b.example/","title":"B"}],"at":5}"#
        let read = try XCTUnwrap(SyncMerge.value(DeviceTabs.self, old))
        XCTAssertNil(read.groups)
        XCTAssertNil(read.tabs.first?.group)
        XCTAssertEqual(Elsewhere.byGroup(read.tabs, groups: read.groups),
                       [Elsewhere.Section(group: nil, pages: read.tabs)])
    }

    func testOnlyTheGroupsItsPagesNameGoUpInTheOrderTheyNameThem() {
        let unknown = UUID()
        let empty = DeviceTabs.Group(id: UUID(), name: "Empty")
        var lost = page("c", in: nil)
        lost.group = unknown
        let sent = DeviceTabs.grouping([page("a", in: trip), page("b", in: reading), lost, page("d", in: trip)],
                                       in: [reading, empty, trip])
        XCTAssertEqual(sent.groups, [trip, reading], "each once, the empty one left out")
        XCTAssertEqual(sent.tabs.map(\.group), [trip.id, reading.id, nil, trip.id], "a group not there is none")
        XCTAssertNil(DeviceTabs.grouping([page("a", in: nil)], in: [reading]).groups, "none: as before groups")
    }

    func testADevicesPagesGroupWhereEachGroupFirstStands() {
        let lost = DeviceTabs.Page(url: "https://x.example/", title: "X", group: UUID())
        let pages = [page("a", in: nil), page("b", in: reading), page("c", in: nil), lost,
                     page("d", in: trip), page("e", in: reading)]
        let sections = Elsewhere.byGroup(pages, groups: [trip, reading])
        XCTAssertEqual(sections.map(\.group), [nil, reading, nil, trip])
        XCTAssertEqual(sections.map { $0.pages.map(\.title) }, [["A"], ["B", "E"], ["C", "X"], ["D"]],
                       "a group holds all its pages; one naming a group not said is in none")
    }

    func testAGroupChangedIsANewItemAndTheNewerWinsWhole() throws {
        let grouped = DeviceTabs(device: "mac", name: "Mac", kind: .mac, tabs: [page("a", in: reading)],
                                 at: now, groups: [reading])
        var renamed = grouped
        renamed.groups = [DeviceTabs.Group(id: reading.id, name: "Later", colour: "sky")]
        XCTAssertFalse(grouped.says(renamed))
        var none = grouped
        none.tabs = [page("a", in: nil)]
        none.groups = nil
        XCTAssertFalse(grouped.says(none))

        // The Mac's item, carried by the phone, which speaks only for its
        // own; then the Mac's groups gone, and the newer item replaces the
        // older whole: nothing of the group is left behind.
        let key = SyncItems.tabsKey("mac")
        let first = try XCTUnwrap(SyncItems.tabs(grouped)[key])
        let mac = SyncMerge.pass(current: [key: first], base: [:], theirs: [], device: "mac", now: now,
                                 understood: SyncItems.understood)
        let phone = SyncMerge.pass(current: [:], base: [:], theirs: [mac], device: "phone", now: now + 1,
                                   understood: SyncItems.understood)
        XCTAssertEqual(SyncMerge.live(phone)[key].flatMap { SyncMerge.value(DeviceTabs.self, $0) }, grouped)
        let second = try XCTUnwrap(SyncItems.tabs(none)[key])
        let later = SyncMerge.pass(current: [key: second], base: mac, theirs: [phone], device: "mac", now: now + 2,
                                   understood: SyncItems.understood)
        let merged = SyncMerge.pass(current: [:], base: phone, theirs: [later], device: "phone", now: now + 3,
                                    understood: SyncItems.understood)
        let read = try XCTUnwrap(SyncMerge.live(merged)[key].flatMap { SyncMerge.value(DeviceTabs.self, $0) })
        XCTAssertEqual(read, none)
        XCTAssertEqual(Elsewhere.byGroup(read.tabs, groups: read.groups).map(\.group), [nil])
    }

    func testADevicesPagesGroupByTheSpacesThisDeviceHas() {
        let other = UUID()
        let pages = [page("a", space: work), page("b"), page("c", space: Space.firstID), page("d", space: other)]
        let groups = Elsewhere.bySpace(pages, order: [Space.firstID, work])
        XCTAssertEqual(groups.map(\.space), [Space.firstID, work, nil])
        XCTAssertEqual(groups.last?.pages.map(\.title), ["B", "D"], "no space said, or one unknown here, last")
    }

    func testAHandedOffPageCarriesHowItWasLeftInAFewShortStrings() throws {
        let url = URL(string: "https://a.example/story")!
        let info = Continuity.info(scroll: 0.43, reading: true, space: work, device: "MacBook", kind: .mac)
        let offer = Continuity.offer(url, title: "Story", info: info)
        XCTAssertEqual(offer.page, DeviceTabs.Page(url: url.absoluteString, title: "Story", space: work, scroll: 0.45, reading: true))
        XCTAssertEqual(offer.deviceName, "MacBook")
        XCTAssertEqual(offer.kind, .mac)
        // Whatever the page or the device's name, the payload stays small.
        let long = Continuity.info(scroll: 1, reading: false, space: work, device: String(repeating: "名", count: 500), kind: .iphone)
        XCTAssertLessThan(long.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }, 300)
        XCTAssertEqual(Continuity.offer(url, title: nil, info: long).deviceName, String(repeating: "名", count: 42),
                       "128 bytes, whole characters")
        // One character of a letter and ten thousand marks: none of it goes.
        let marked = "A" + String(repeating: "\u{301}", count: 10_000)
        XCTAssertEqual(Continuity.info(scroll: nil, reading: false, space: nil, device: marked, kind: .mac)["eden.device"], "")
        XCTAssertEqual(Continuity.offer(url, title: nil, info: ["eden.device": marked]).deviceName, "another device")
        // From an Eden from before, or Safari: nothing but the address.
        let bare = Continuity.offer(url, title: nil, info: nil)
        XCTAssertEqual(bare.page.url, url.absoluteString)
        XCTAssertEqual(bare.deviceName, "another device")
    }

    // MARK: - closing a page on another device

    func testOnlyThisDevicesStandingAsksToCloseAreRead() {
        var live = SyncItems.ask(close: "https://a.example/", on: "phone", now: now, id: "1")
        live.merge(SyncItems.ask(close: "https://b.example/", on: "mac", now: now, id: "2")) { a, _ in a }
        live.merge(SyncItems.ask(close: "https://c.example/", on: "phone", now: now - CloseAsk.life - 1, id: "3")) { a, _ in a }
        live["tabs:phone"] = "{}"
        let asks = SyncItems.closeAsks(live, on: "phone", now: now)
        XCTAssertEqual(asks.keys.sorted(), [SyncItems.closeKey("phone", id: "1")], "the mac's, and a stale one, aren't")
        XCTAssertEqual(asks.values.first?.url, "https://a.example/")
    }

    func testAPageAskedClosedIsHiddenWhileTheAskStands() {
        let phone = device("phone", front: 1, tabs: [page("a"), page("b"), page("c")])
        let asked = [Elsewhere.Asked(device: "phone", page: identity("a"), at: now - 30, key: "close:phone:1")]
        let (shown, waiting) = Elsewhere.asAsked([phone], asked: asked, standing: ["close:phone:1"], now: now)
        XCTAssertEqual(shown.first?.tabs.map(\.url), [page("b").url, page("c").url])
        XCTAssertEqual(shown.first?.frontPage, page("b"), "the page in front stays in front")
        XCTAssertEqual(waiting, asked)

        // The phone saying its tabs again isn't an answer: a newer list may
        // be from before the ask reached it.
        var newer = phone
        newer.at = now
        XCTAssertEqual(Elsewhere.asAsked([newer], asked: asked, standing: ["close:phone:1"], now: now).waiting, asked)

        // The ask gone: answered, and what the phone says stands.
        let after = Elsewhere.asAsked([newer], asked: asked, standing: [], now: now)
        XCTAssertEqual(after.devices, [newer])
        XCTAssertEqual(after.waiting, [])
    }

    func testAnAskStandsUntilItsDeviceHasDoneIt() {
        var agreed = SyncItems.ask(close: page("a").url, on: "phone", now: now, id: "1")
        agreed.merge(SyncItems.ask(open: page("b"), on: "phone", now: now, id: "2")) { a, _ in a }
        agreed.merge(SyncItems.ask(open: page("c"), on: "phone", now: now - CloseAsk.life - 1, id: "3")) { a, _ in a }
        agreed.merge(SyncItems.ask(close: page("d").url, on: "mac", now: now, id: "4")) { a, _ in a }
        agreed["tabs:phone"] = "{}"
        let standing = SyncItems.standingAsks(agreed, of: "phone", answered: [SyncItems.openKey("phone", id: "2")], now: now)
        XCTAssertEqual(standing.keys.sorted(), [SyncItems.closeKey("phone", id: "1")],
                       "not one done, a stale one, or one for another device")
        XCTAssertEqual(standing.values.first, agreed[SyncItems.closeKey("phone", id: "1")], "said back as it was")
    }

    func testOnlyThisDevicesStandingAsksToOpenAreRead() {
        var live = SyncItems.ask(open: page("a", space: work), on: "phone", now: now, id: "1")
        live.merge(SyncItems.ask(open: page("b"), on: "mac", now: now, id: "2")) { a, _ in a }
        live.merge(SyncItems.ask(close: page("c").url, on: "phone", now: now, id: "3")) { a, _ in a }
        let asks = SyncItems.openAsks(live, on: "phone", now: now)
        XCTAssertEqual(asks.keys.sorted(), [SyncItems.openKey("phone", id: "1")], "not the mac's, nor an ask to close")
        XCTAssertEqual(asks.values.first?.page, page("a", space: work), "the page whole, its space with it")
        XCTAssertTrue(SyncItems.asks(SyncItems.openKey("phone", id: "1"), of: "phone"))
        XCTAssertTrue(SyncItems.asks(SyncItems.closeKey("phone", id: "3"), of: "phone"))
        XCTAssertFalse(SyncItems.asks(SyncItems.openKey("mac", id: "2"), of: "phone"))
    }

    func testPendingSendSurvivesRefreshUntilConfirmedClosedOrExpired() {
        let phone = device("phone", tabs: [page("a")])
        var items = SyncItems.ask(open: page("b"), on: "phone", now: now)
        XCTAssertEqual(Elsewhere.pendingOpens(items, on: [phone], now: now), ["phone": [identity("b")]])
        let arrived = device("phone", tabs: [page("a"), page("b")])
        XCTAssertTrue(Elsewhere.pendingOpens(items, on: [arrived], now: now).isEmpty)
        XCTAssertTrue(Elsewhere.pendingOpens(items, on: [phone], now: now + CloseAsk.life + 1).isEmpty)
        items.merge(SyncItems.ask(close: page("b").url, on: "phone", now: now + 1)) { _, last in last }
        XCTAssertTrue(Elsewhere.pendingOpens(items, on: [phone], now: now + 2).isEmpty)
    }

    func testOnlyTheReceivingDeviceCanAddAPageToItsList() {
        let phone = device("phone", tabs: [page("a")])
        let asked = [Elsewhere.Asked(device: "phone", page: identity("b"), at: now - 30, key: "open:phone:1", opening: page("b")),
                     Elsewhere.Asked(device: "phone", page: identity("a"), at: now - 30, key: "open:phone:2", opening: page("a"))]
        let standing: Set<String> = ["open:phone:1", "open:phone:2"]
        let (shown, waiting) = Elsewhere.asAsked([phone], asked: asked, standing: standing, now: now)
        XCTAssertEqual(shown, [phone])
        XCTAssertEqual(waiting, asked)
        XCTAssertEqual(Elsewhere.asAsked([phone], asked: asked, standing: [], now: now).devices, [phone])
    }

    @MainActor
    func testAnAskIsDoneOnlyOnceWhatItWroteHasLanded() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("answer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let written = folder.appendingPathComponent("tabs.json")
        XCTAssertTrue(SyncItems.answer({}, rewrite: { Disk.write(written) { Data("[]".utf8) } }))
        XCTAssertEqual(try Data(contentsOf: written), Data("[]".utf8), "on disk by the time it says so")
        // A file where its folder should be: the write can't land.
        let blocked = written.appendingPathComponent("inside.json")
        let rewrite = { Disk.write(blocked) { Data("[]".utf8) } }
        XCTAssertFalse(SyncItems.answer({}, rewrite: rewrite), "not done: it stands")
        // Tried again with nothing left to change: still written again, and
        // still not done while the write can't land.
        XCTAssertFalse(SyncItems.answer({}, rewrite: rewrite), "a retry that changes nothing isn't done either")
        try FileManager.default.removeItem(at: written)
        try FileManager.default.createDirectory(at: written, withIntermediateDirectories: true)
        XCTAssertTrue(SyncItems.answer({}, rewrite: rewrite), "done once it lands")
        XCTAssertTrue(FileManager.default.fileExists(atPath: blocked.path))
    }

    func testAnAskWhoseTabsDidntLandWaitsLongerEachTime() {
        var retries = AskRetries()
        XCTAssertTrue(retries.ready("close:mac:1", now: now))
        retries.failed(["close:mac:1"], now: now)
        XCTAssertFalse(retries.ready("close:mac:1", now: now + 1), "not at the very next pass")
        XCTAssertTrue(retries.ready("close:mac:1", now: now + AskRetries.first))
        retries.failed(["close:mac:1"], now: now + AskRetries.first)
        XCTAssertFalse(retries.ready("close:mac:1", now: now + AskRetries.first * 2), "twice as long the second time")
        XCTAssertTrue(retries.ready("close:mac:1", now: now + AskRetries.first * 3))
        XCTAssertTrue(retries.ready("open:mac:2", now: now), "each ask its own")
        for _ in 0..<20 { retries.failed(["close:mac:1"], now: now) }
        XCTAssertTrue(retries.ready("close:mac:1", now: now + AskRetries.longest), "never longer than the longest")
        retries.forget(["close:mac:1"])
        XCTAssertTrue(retries.ready("close:mac:1", now: now))
        retries.failed(["close:mac:1", "open:mac:2"], now: now)
        retries.keep(["open:mac:2"])
        XCTAssertTrue(retries.ready("close:mac:1", now: now), "gone from the items: forgotten")
        XCTAssertFalse(retries.ready("open:mac:2", now: now))
        XCTAssertEqual(retries.failed(["open:mac:2", "close:mac:3"], now: now), AskRetries.first * 2,
                       "says the longest wait, for the log")
    }

    // MARK: - the newest ask for a page wins

    /// Asks of the phone, by key, as they stand among the items.
    private func asks(_ list: [(kind: String, page: String, at: Double, id: String)]) -> [String: String] {
        var live: [String: String] = [:]
        for ask in list {
            let item = ask.kind == "close"
                ? SyncItems.ask(close: page(ask.page).url, on: "phone", now: ask.at, id: ask.id)
                : SyncItems.ask(open: page(ask.page), on: "phone", now: ask.at, id: ask.id)
            live.merge(item) { a, _ in a }
        }
        return live
    }

    private func due(_ live: [String: String], answered: Set<String> = [], answering: Set<String> = [],
                     ready: (String) -> Bool = { _ in true }) -> DueAsks {
        SyncItems.dueAsks(live, on: "phone", now: now, answered: answered, answering: answering, ready: ready)
    }

    func testAnOpenThatWaitsKeepsTheAsksItOvertakesStanding() {
        let live = asks([("close", "a", now - 20, "1"), ("open", "a", now - 10, "2"), ("close", "b", now - 5, "3")])
        let due = due(live)
        let older = SyncItems.closeKey("phone", id: "1"), other = SyncItems.closeKey("phone", id: "3")
        XCTAssertEqual(due.done(opened: false), [other], "no window to open it in: the close it overtook waits with it")
        XCTAssertEqual(due.done(opened: true), due.keys)
        XCTAssertTrue(due.keys.contains(older))
    }

    func testAnAskIsTimedAfterTheNewestAboutItsPage() {
        // A close from a device whose clock runs a minute ahead.
        let ahead = asks([("close", "a", now + 60, "1"), ("close", "b", now + 120, "2")])
        let at = SyncItems.askTime(for: identity("a"), of: "phone", among: ahead, now: now)
        XCTAssertGreaterThan(at, now + 60)
        XCTAssertLessThan(at, now + 61)
        XCTAssertEqual(SyncItems.askTime(for: identity("c"), of: "phone", among: ahead, now: now), now)
        XCTAssertEqual(SyncItems.askTime(for: identity("a"), of: "laptop", among: ahead, now: now), now,
                       "another device's asks don't count")
        let reopened = asks([("close", "a", now + 60, "1"), ("open", "a", at, "3")])
        XCTAssertEqual(due(reopened).opening.keys.sorted(), [SyncItems.openKey("phone", id: "3")],
                       "the later choice is the one done")
    }

    func testAPageSentAndThenClosedIsClosed() {
        let due = due(asks([("open", "a", now - 20, "1"), ("close", "a", now - 10, "2")]))
        XCTAssertEqual(due.closing.keys.sorted(), [SyncItems.closeKey("phone", id: "2")])
        XCTAssertEqual(due.opening, [:], "the open it overtook isn't done")
        XCTAssertEqual(due.overtaken, [SyncItems.openKey("phone", id: "1"): SyncItems.closeKey("phone", id: "2")],
                       "but answered with the close")
        XCTAssertEqual(due.pagesToClose, [identity("a")])
    }

    func testAPageClosedAndThenSentAgainIsOpen() {
        let due = due(asks([("close", "a", now - 20, "1"), ("open", "a", now - 10, "2")]))
        XCTAssertEqual(due.opening.keys.sorted(), [SyncItems.openKey("phone", id: "2")])
        XCTAssertEqual(due.closing, [:])
        XCTAssertEqual(due.overtaken, [SyncItems.closeKey("phone", id: "1"): SyncItems.openKey("phone", id: "2")])
        XCTAssertEqual(due.pagesToOpen, [page("a")])
    }

    func testOfManyAsksForOnePageOnlyTheNewestIsDoneAndEachPageOnItsOwn() {
        let live = asks([("open", "a", now - 50, "1"), ("close", "a", now - 40, "2"), ("close", "a", now - 30, "3"),
                         ("open", "a", now - 20, "4"), ("close", "a", now - 10, "5"),
                         ("open", "b", now - 45, "6"), ("close", "c", now - 5, "7")])
        let due = due(live)
        XCTAssertEqual(due.closing.keys.sorted(), [SyncItems.closeKey("phone", id: "5"), SyncItems.closeKey("phone", id: "7")])
        XCTAssertEqual(due.opening.keys.sorted(), [SyncItems.openKey("phone", id: "6")], "another page's ask stands on its own")
        let newest = SyncItems.closeKey("phone", id: "5")
        XCTAssertEqual(due.overtaken, [SyncItems.openKey("phone", id: "1"): newest, SyncItems.closeKey("phone", id: "2"): newest,
                                       SyncItems.closeKey("phone", id: "3"): newest, SyncItems.openKey("phone", id: "4"): newest])
        XCTAssertEqual(due.keys.count, 7, "every ask answered in the one step")
    }

    func testTwoAsksOfOneMomentGoTheSameWayEverywhere() {
        let live = asks([("open", "a", now, "1"), ("close", "a", now, "2")])
        // "open:…" sorts after "close:…": the open wins, whichever order the
        // items are read in.
        XCTAssertEqual(due(live).opening.keys.sorted(), [SyncItems.openKey("phone", id: "1")])
        let shuffled = Dictionary(uniqueKeysWithValues: live.reversed().map { ($0.key, $0.value) })
        XCTAssertEqual(due(shuffled), due(live))
    }

    func testTheNewestAskBeingDoneOrWaitingHoldsItsPageBack() {
        let live = asks([("open", "a", now - 20, "1"), ("close", "a", now - 10, "2")])
        let close = SyncItems.closeKey("phone", id: "2"), open = SyncItems.openKey("phone", id: "1")
        XCTAssertTrue(due(live, answering: [close]).isEmpty, "being done: the older one isn't done meanwhile")
        XCTAssertTrue(due(live, ready: { $0 != close }).isEmpty, "waiting to be tried again: the older one waits with it")
        // The older one a step of its own already took up, the newest alone.
        let alone = due(live, answering: [open])
        XCTAssertEqual(alone.closing.keys.sorted(), [close])
        XCTAssertEqual(alone.overtaken, [:])
        // The newest done already, and an older one heard of since: nothing
        // to do, the older one answered with nothing more.
        let late = due(live, answered: [close])
        XCTAssertEqual(late.closing, [:])
        XCTAssertEqual(late.opening, [:])
        XCTAssertEqual(late.overtaken, [open: close])
        XCTAssertEqual(late.done(opened: false), [open], "its winner done already, it goes even with no window")
        XCTAssertTrue(due(live, answered: [close, open]).isEmpty)
    }

    func testTheNewestAskDecidesWhatTheListShows() {
        let phone = device("phone", tabs: [page("a")])
        func asked(_ list: [(String, Double, String, Bool)]) -> [Elsewhere.Asked] {
            list.map { path, at, key, opening in
                Elsewhere.Asked(device: "phone", page: identity(path), at: at, key: key, opening: opening ? page(path) : nil)
            }
        }
        // Sent, then closed: gone, however many times the cross was pressed.
        let closed = asked([("b", now - 30, "open:phone:1", true), ("b", now - 20, "close:phone:2", false),
                            ("b", now - 10, "close:phone:3", false)])
        let afterClose = Elsewhere.asAsked([phone], asked: closed, standing: Set(closed.map(\.key)), now: now)
        XCTAssertEqual(afterClose.devices.first?.tabs.map(\.url), [page("a").url])
        XCTAssertEqual(afterClose.waiting, closed, "each kept until it is gone")
        // Closed, then sent again: there.
        let sent = asked([("a", now - 20, "close:phone:4", false), ("a", now - 10, "open:phone:5", true)])
        let afterSend = Elsewhere.asAsked([phone], asked: sent, standing: Set(sent.map(\.key)), now: now)
        XCTAssertEqual(afterSend.devices.first?.tabs.map(\.url), [page("a").url], "still there, once")
        // The newest gone from the items, answered: the one left decides.
        let older = Elsewhere.asAsked([phone], asked: sent, standing: ["close:phone:4"], now: now)
        XCTAssertEqual(older.devices.first?.tabs, [])
    }

    @MainActor
    func testOnlyTheFilesRewrittenSayWhetherAnAskIsDone() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("answer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tabs = folder.appendingPathComponent("tabs.json")
        // A file where a folder should be: a write under it can't land.
        let blocker = folder.appendingPathComponent("pictures")
        try Data().write(to: blocker)
        let elsewhere = blocker.appendingPathComponent("closed.json")
        let rewrite = { Disk.write(tabs) { Data("[]".utf8) } }
        XCTAssertTrue(SyncItems.answer({ Disk.write(elsewhere) { Data("[]".utf8) } }, rewrite: rewrite),
                      "something else's file failing as the tab closes has no say")
        XCTAssertFalse(SyncItems.answer({}, rewrite: {
            rewrite()
            Disk.write(elsewhere, now: true) { Data("[]".utf8) }
        }), "one the rewrite writes does")
        XCTAssertEqual(Disk.recording { Disk.write(tabs) { Data("[]".utf8) } }, [tabs])
        XCTAssertEqual(Disk.recording {}, [], "only what is written while it records")
        var inner: Set<URL> = []
        let outer = Disk.recording { inner = Disk.recording { Disk.write(tabs) { Data("[]".utf8) } } }
        XCTAssertEqual(inner, [tabs])
        XCTAssertEqual(outer, [tabs], "a recording inside another counts for both")
        Disk.drain()
    }

    // MARK: - asks made from tabs out of date (#13)

    private func ask(_ kind: String, _ name: String, at: Double, seen: Double?, id: String) -> [String: String] {
        kind == "close"
            ? SyncItems.ask(close: page(name).url, on: "phone", now: at, seen: seen, id: id)
            : SyncItems.ask(open: page(name), on: "phone", now: at, seen: seen, id: id)
    }

    func testALateAskMadeBeforeTheLastDoingIsAnsweredNotDone() {
        // The phone's tabs were stamped 100 when a Mac went offline and sent
        // page a; another Mac closed a from tabs stamped 200, done at 300.
        var pages = AnsweredPages()
        pages.done([identity("a")], at: now - 300)
        let late = ask("open", "a", at: now - 10, seen: now - 400, id: "1")
        let due = SyncItems.dueAsks(late, on: "phone", now: now, answered: [], answering: [], pages: pages, ready: { _ in true })
        XCTAssertEqual(due.opening, [:], "not opened again")
        XCTAssertEqual(due.outdated, [SyncItems.openKey("phone", id: "1")], "but answered, to go everywhere")
        XCTAssertEqual(due.done(opened: false), due.outdated)
        XCTAssertEqual(due.pagesDone(due.done(opened: true)), [], "nothing was done about the page")
    }

    func testAnAskMadeAfterSeeingTheDoingIsDone() {
        var pages = AnsweredPages()
        pages.done([identity("a")], at: now - 300)
        let after = ask("open", "a", at: now - 10, seen: now - 300, id: "1")
        let due = SyncItems.dueAsks(after, on: "phone", now: now, answered: [], answering: [], pages: pages, ready: { _ in true })
        XCTAssertEqual(due.opening.keys.sorted(), [SyncItems.openKey("phone", id: "1")])
        XCTAssertEqual(due.pagesDone(due.done(opened: true)), [identity("a")])
    }

    func testAnAskMadeFromLaterTabsWinsWhateverTheClocks() {
        // A Mac whose clock runs ahead asked first, from older tabs; the one
        // asking after it had seen newer tabs, by a clock that runs behind.
        var live = ask("close", "a", at: now + 600, seen: now - 200, id: "1")
        live.merge(ask("open", "a", at: now - 5, seen: now - 100, id: "2")) { a, _ in a }
        let due = SyncItems.dueAsks(live, on: "phone", now: now, answered: [], answering: [], ready: { _ in true })
        XCTAssertEqual(due.opening.keys.sorted(), [SyncItems.openKey("phone", id: "2")])
        XCTAssertEqual(due.overtaken, [SyncItems.closeKey("phone", id: "1"): SyncItems.openKey("phone", id: "2")])
    }

    func testAnAskFromAnEdenFromBeforeIsWeighedAsItWas() {
        var pages = AnsweredPages()
        pages.done([identity("a")], at: now - 300)
        let old = ask("open", "a", at: now - 10, seen: nil, id: "1")
        let due = SyncItems.dueAsks(old, on: "phone", now: now, answered: [], answering: [], pages: pages, ready: { _ in true })
        XCTAssertEqual(due.opening.keys.sorted(), [SyncItems.openKey("phone", id: "1")])
        XCTAssertEqual(due.outdated, [])
    }

    func testTabsAreStampedAfreshAfterAnAskIsDone() {
        var pages = AnsweredPages()
        XCTAssertEqual(pages.stamp(kept: now - 500, published: nil, now: now), now - 500,
                       "nothing done: the same tabs keep their stamp")
        pages.done([identity("a")], at: now - 100)
        XCTAssertEqual(pages.stamp(kept: now - 500, published: nil, now: now), now, "stamped before an ask was done: stamped now")
        XCTAssertEqual(pages.stamp(kept: now, published: nil, now: now), now)
    }

    func testAClockPutBackKeepsStampsAndDoingsInOrder() {
        var pages = AnsweredPages()
        pages.done([identity("a")], at: now)
        let after = pages.stamp(kept: nil, published: nil, now: now - 100)
        XCTAssertGreaterThan(after, now, "tabs stamped after the doing, though the clock went back")
        XCTAssertFalse(pages.outdated(identity("a"), seen: after), "an ask made from them saw the doing")
        pages.done([identity("b")], at: now - 50)
        XCTAssertTrue(pages.outdated(identity("b"), seen: after), "and one made from them came before the next")
    }

    func testAfterARelaunchStampsComeAfterTheLastOnesPublished() {
        // Nothing kept of the stamps themselves: the last one the other
        // devices had says where to go on from.
        var pages = AnsweredPages()
        let stamp = pages.stamp(kept: nil, published: now + 500, now: now)
        XCTAssertGreaterThan(stamp, now + 500)
        pages.done([identity("a")], at: now)
        XCTAssertTrue(pages.outdated(identity("a"), seen: now + 500), "an ask made from the published tabs came before")
    }

    func testDoingsAreKeptLongerThanAnyAskStands() {
        // A clock of today: a month before it is a time a clock can show.
        let now: Double = 1_800_000_000
        var pages = AnsweredPages()
        pages.done([identity("a")], at: now - AnsweredPages.life - 1)
        pages.done([identity("b")], at: now - CloseAsk.life - 1)
        pages.prune(now: now)
        XCTAssertEqual(Set(pages.pages.keys), [identity("b")],
                       "an ask from a device whose clock runs days ahead may still arrive about b")
    }
}
