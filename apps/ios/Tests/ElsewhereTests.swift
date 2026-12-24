import EdenCore
import Foundation
import Testing
import UIKit
import WebKit
@testable import Eden

/// Your other devices' pages here (OtherDevices.swift, Syncing): opened in
/// their own space, never twice, carried on as they were left; what this
/// device tells them; and what the address field offers of theirs.
@MainActor
struct ElsewhereTests {
    private let folder: URL
    private let defaults: UserDefaults
    private let a = URL(string: "https://a.example/")!
    private let b = URL(string: "https://b.example/")!

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-elsewhere-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "eden-elsewhere-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    @Test func automaticPicturesSkipLocalAndCredentialledAddresses() throws {
        #expect(RemotePicture.publicPage(a))
        for ip in ["127.0.0.1", "10.0.0.1", "172.20.2.1", "192.168.0.1", "169.254.1.1",
                   "100.64.0.1", "::1", "fc00::1", "fe80::2", "::ffff:127.0.0.1"] {
            #expect(!RemotePicture.routable(ip))
        }
        #expect(RemotePicture.routable("1.1.1.1"))
        #expect(RemotePicture.routable("2606:4700:4700::1111"))
        for address in ["http://a.example/", "https://user@a.example/", "https://localhost/",
                        "https://192.168.1.1/", "https://[::1]/", "https://printer.local/",
                        "https://printer.local./", "https://home.arpa/"] {
            let url = try #require(URL(string: address))
            #expect(!RemotePicture.publicPage(url))
        }
    }

    private func pageImage(blank: Bool = false) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 100, height: 180)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 180))
            if !blank {
                UIColor.black.setFill()
                context.fill(CGRect(x: 25, y: 30, width: 50, height: 100))
            }
        }
    }

    /// A white page with a black header, under a clock 60 points tall, in a
    /// private `tab`: loaded, and only then put in the window. A tab
    /// photographs a page that finishes in a window by itself a moment
    /// later, and of two pictures being taken only the newer is kept, which
    /// could leave the test without the one it asked for.
    private func headedPage(in tab: Tab) async throws -> WKWebView {
        let stage = try #require(CardPictures.shared.stageInWindow())
        let view = tab.webView
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 600)
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.obscuredContentInsets.top = 60
        view.scrollView.contentInset.top = 60
        view.scrollView.contentOffset.y = -60
        view.loadHTMLString("""
            <meta name="viewport" content="width=device-width">
            <title>Header</title>
            <body style="margin:0;background:white"><header style="height:30px;background:black"></header></body>
            """, baseURL: a)
        for _ in 0..<300 where view.isLoading || view.title != "Header" || tab.clockIsLight != false {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(!view.isLoading && tab.clockIsLight == false)
        stage.addSubview(view)
        // Let WebKit finish painting before asking for the current frame.
        do {
            _ = try await view.takeSnapshot(configuration: nil)
        } catch {
            view.removeFromSuperview()
            throw error
        }
        return view
    }

    /// A page cleared from history leaves no picture, not even one being
    /// taken as it was cleared. Another browser's history is no matter.
    @Test func clearingHistoryTurnsAwayOnlyItsOwnPictures() async throws {
        let (browser, _) = launch()
        let (other, _) = launch()
        let tab = browser.newTab(private: true)
        let view = try await headedPage(in: tab)
        defer { view.removeFromSuperview() }

        func capture(whileClearing cleared: Browser) async -> UIImage? {
            // Started at once and left waiting for WebKit, so the clearing
            // always lands while the picture is being taken.
            let taking = Task.immediate { await tab.capture() }
            cleared.clearHistory(since: Date())
            return await taking.value
        }
        #expect(await capture(whileClearing: browser) != nil)
        #expect(tab.snapshot == nil)
        #expect(await capture(whileClearing: other) != nil)
        #expect(tab.snapshot != nil)
    }

    @Test func aNewCaptureFollowsTheDisplayedDeviceCard() async throws {
        let (browser, _) = launch()
        let url = a.appendingPathComponent(UUID().uuidString)
        func request(_ url: URL) throws -> RemotePicture {
            let page = DeviceTabs.Page(url: url.absoluteString, title: "Page", space: Space.firstID)
            return try #require(RemotePicture(page, browser: browser))
        }
        let page = try request(url)
        let fragment = try request(#require(URL(string: url.absoluteString + "#section")))
        let fronts = ownFronts()
        let cache = fronts.pages
        cache.keep(try #require(pageImage().pngData()), for: url, store: page.store, ticket: cache.ticket())
        await fronts.prepare([fragment])
        let deck = RemotePictures(fronts: fronts)
        await deck.fill([page, fragment], visit: false)
        let fresh = pageImage()
        fronts.captured(fresh, for: url, store: page.store)
        #expect(deck.image(for: fragment) === fresh)
        #expect(deck.image(for: page) === fresh)
        // The Mac switches pages, but the phone is still looking at this one.
        await fronts.prepare([try request(b)])
        #expect(deck.image(for: fragment) === fresh)
        let newer = pageImage()
        fronts.captured(newer, for: url, store: page.store)
        #expect(deck.image(for: page) === newer)
        #expect(deck.image(for: fragment) === newer)
        // The Mac picks this page again before the phone's JPEG write finishes.
        await fronts.prepare([fragment])
        #expect(deck.image(for: fragment) === newer)
        #expect(RemotePictures(fronts: fronts).image(for: fragment) === newer)
        fronts.clear()
        #expect(deck.image(for: page) == nil)
    }

    @Test func savedPreviewReturnsInANewDeck() async throws {
        let (browser, _) = launch()
        let url = a.appendingPathComponent(UUID().uuidString)
        let page = DeviceTabs.Page(url: url.absoluteString, title: "Page", space: Space.firstID)
        let request = try #require(RemotePicture(page, browser: browser))
        let image = pageImage()
        let fronts = ownFronts()
        fronts.saved.keep(try #require(image.pngData()), for: url, store: request.space, ticket: fronts.saved.ticket())
        await fronts.prepare([request])
        let deck = RemotePictures(fronts: fronts)
        #expect(deck.image(for: request) != nil)
        await deck.fill([request, request])
        #expect(deck.image(for: request) != nil)
        let reopened = RemotePictures(fronts: fronts)
        #expect(reopened.image(for: request) === deck.image(for: request))
        fronts.clear()
        #expect(reopened.image(for: request) == nil)
        await fronts.prepare([request])
        #expect(reopened.image(for: request) != nil)
        await fronts.prepare([])
        #expect(reopened.image(for: request) == nil)
    }

    @Test func remotePictureUsesOnlyItsOwnSpace() async throws {
        let (browser, _) = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        let address = a.appendingPathComponent(UUID().uuidString)
        func picture(_ space: UUID?) throws -> RemotePicture {
            let page = DeviceTabs.Page(url: address.absoluteString, title: "A", space: space)
            return try #require(RemotePicture(page, browser: browser))
        }
        let personal = try picture(Space.firstID)
        let separate = try picture(work.id)
        #expect(personal.canRecall && separate.canRecall)
        #expect(personal.store != separate.store)
        let image = pageImage()
        let fronts = ownFronts()
        let cache = fronts.pages
        cache.keep(try #require(image.pngData()), for: address, store: separate.store, ticket: cache.ticket())
        let pictures = RemotePictures(fronts: fronts)
        #expect(await pictures.recalled(separate) != nil)
        #expect(await pictures.recalled(personal) == nil)
        #expect(try picture(nil).canRecall == false)
        #expect(try picture(UUID()).canRecall == false)
        let invalid = DeviceTabs.Page(url: "file:///test", title: "Test")
        #expect(RemotePicture(invalid, browser: browser) == nil)
    }

    private func ownFronts() -> RemotePictures.Fronts { .own(in: folder) }

    private func launch() -> (Browser, Syncing) {
        let settings = Settings(store: defaults)
        settings.usesSpaces = true
        let browser = Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                              bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                              settings: settings, curtain: Curtain(file: folder.appendingPathComponent("hidden.json")),
                              library: SpaceLibrary(file: nil, store: defaults), pins: PinStore(file: nil, store: defaults),
                              stores: WebsiteStores(settings: defaults),
                              pictures: CardPictures(fronts: ownFronts()),
                              icons: SiteIcons(folder: folder.appendingPathComponent("icons")), sessionFile: nil)
        let syncing = Syncing(browser: browser)
        browser.sync = syncing
        return (browser, syncing)
    }

    private func mac(_ pages: [DeviceTabs.Page], seen: Double? = nil, front: Int? = nil,
                     closed: [DeviceTabs.Closed]? = nil) -> DeviceTabs {
        DeviceTabs(device: "mac", name: "Mac", kind: .mac, tabs: pages, at: Date().timeIntervalSince1970,
                   front: front, seen: seen, closed: closed)
    }

    @Test func newTabSearchSwitchesSpacesAndKeepsPrivateTabsSeparate() throws {
        let (browser, syncing) = launch()
        let local = browser.newTab(url: a)
        let remote = DeviceTabs.Page(url: a.absoluteString, title: "Quarterly sales report")
        syncing.showOtherTabs([mac([remote])])
        browser.addSpace(named: "Work", sharesSignIns: true)
        let typing = Typing()
        typing.start(over: browser.active)
        typing.text = "quarterly report"
        let row = try #require(typing.offers(in: browser).first { $0.tab == local.id })
        #expect(row.devices.map(\.id) == ["mac"])
        typing.pick(row, in: browser)
        #expect(browser.active === local)
        let other = browser.newTab(url: a.appendingPathComponent("another"))
        typing.start(over: browser.newTab())
        typing.text = "a.example"
        let rows = typing.offers(in: browser)
        #expect(rows.first?.tab == local.id)
        #expect(rows.filter { History.identity(for: $0.url) == History.identity(for: a) }.count == 1)
        typing.submit(in: browser)
        #expect(browser.active === local)
        typing.start(over: browser.newTab())
        typing.text = "a.example"
        let choices = typing.offers(in: browser)
        let otherIndex = try #require(choices.firstIndex { $0.tab == other.id })
        typing.mark(by: otherIndex, in: choices)
        typing.submit(in: browser)
        #expect(browser.active === other)
        let draft = browser.newTab(private: true)
        typing.start(over: draft)
        typing.text = "quarterly"
        #expect(!typing.offers(in: browser).contains { $0.tab != nil || $0.elsewhere != nil })
        typing.pick(Suggestion(Elsewhere.Offer(device: mac([remote]), page: remote)), in: browser)
        #expect(browser.active === draft)
        typing.pick(row, in: browser)
        #expect(browser.active === draft)
        typing.text = "private words"
        browser.openExternal(b)
        let opened = browser.active
        #expect(typing.query(in: browser) == nil)
        #expect(typing.offers(in: browser).isEmpty)
        typing.submit(in: browser)
        #expect(browser.active === opened && opened?.url == b)
        typing.checkTab(in: browser)
        #expect(!typing.editing && typing.text.isEmpty)
    }

    @Test func onlyAnExactCommandTakesReturn() throws {
        let (browser, _) = launch()
        let typing = Typing()
        typing.start(over: browser.active)
        typing.text = "git"
        let rows = typing.offers(in: browser)
        let target = try #require(rows.first?.url)
        #expect(target.host == "github.com")
        typing.submit(in: browser)
        #expect(browser.active?.url == target)
        let original = try #require(URL(string: "https://www.acme.example/"))
        browser.history.record(original, title: "Acme")
        typing.start(over: browser.newTab())
        typing.text = "acm"
        let matches = typing.offers(in: browser)
        #expect(typing.acceptCompletion(in: browser, offers: matches))
        typing.submit(in: browser)
        #expect(browser.active?.url?.host == "www.acme.example")
        typing.start(over: browser.newTab())
        typing.text = "sett"
        #expect(typing.offers(in: browser).first?.kind == .search)
        typing.text = "preferences"
        typing.submit(in: browser)
        #expect(typing.requestedSheet == .settings)
        #expect(browser.active?.url == nil)
    }

    @Test func columnDeviceActionsOnlySeeTheListedSpace() throws {
        let (browser, syncing) = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        let personal = DeviceTabs.Page(url: a.absoluteString, title: "A", space: Space.firstID, group: group.id)
        let here = DeviceTabs.Page(url: b.absoluteString, title: "B", space: work.id)
        var device = mac([personal, here], front: 0)
        device.groups = [group]
        syncing.showOtherTabs([device])
        let visible = try #require(browser.columnHolding(in: work.id).devices["mac"])
        #expect(visible.tabs == [here])
        #expect(visible.groups?.isEmpty == true)
        #expect(visible.frontPage == nil)
        browser.openAllHere(visible)
        #expect(browser.looseTabs.compactMap(\.url) == [b])
        #expect(syncing.otherTabs.first == device)
    }

    @Test func importingRemotePagesKeepsDeviceOrderAndMakesIndependentGroups() throws {
        let (browser, _) = launch()
        let local = try #require(browser.active)
        local.restore(url: a, title: "Already here")
        let group = DeviceTabs.Group(id: UUID(), name: "Reading", colour: "sage")
        let first = DeviceTabs.Page(url: a.absoluteString, title: "A", scroll: 0.5, reading: true, group: group.id)
        let next = DeviceTabs.Page(url: b.absoluteString, title: "B", group: group.id)
        var device = mac([first, next, DeviceTabs.Page(url: "file:///private", title: "Skip")])
        device.groups = [group]
        browser.openAllHere(device)
        browser.openAllHere(device)
        #expect(browser.active === local)
        #expect(browser.looseTabs.map(\.url) == [a, b])
        #expect(browser.looseTabs.last?.isBuilt == false)
        browser.openCopy(first, from: device.name)
        #expect(browser.active !== local)
        #expect(browser.active?.url == a)
        #expect(browser.active?.group == nil)
        browser.importGroup(group, from: device)
        let copy = try #require(browser.active?.group)
        #expect(copy.id != group.id && copy.name == group.name && copy.colour == group.colour)
        let members = browser.members(of: copy.id)
        #expect(members.map(\.url) == [a, b])
        #expect(members.first === browser.active)
        #expect(members.first?.arrival?.scroll == 0.5)
        #expect(members.first?.arrival?.reading == true)
        #expect(members.allSatisfy { $0.owner == .space(browser.spaceID) })
    }

    @Test func deviceDropSendsOneCopyAndLeavesTheTabHere() throws {
        let (browser, syncing) = launch()
        browser.settings.syncs = true
        let scope = AppScope(syncing: syncing, browser: browser)
        let target = mac([DeviceTabs.Page(url: a.absoluteString, title: "A")])
        syncing.showOtherTabs([target])
        let tab = browser.newTab(url: b)
        let secret = browser.newTab(url: b, private: true, select: false)
        browser.sendDraggedTab(secret.id, to: target.device)
        browser.sendDraggedTab(tab.id, to: "gone")
        browser.sendDraggedTab(browser.newTab(url: a, select: false).id, to: target.device)
        #expect(scope.snapshot(agreed: [:]).keys.filter(SyncItems.isAsk).isEmpty)
        #expect(browser.toasts.current?.text == "Already open on Mac")
        browser.toasts.dismiss()
        browser.sendDraggedTab(tab.id, to: target.device)
        #expect(browser.toasts.current == nil)
        browser.sendDraggedTab(tab.id, to: target.device)
        #expect(scope.snapshot(agreed: [:]).keys.filter(SyncItems.isAsk).count == 1)
        #expect(syncing.otherTabs == [target])
        #expect(browser.toasts.current == nil)
        #expect(syncing.pendingOpens[target.device]?.count == 1)
        var arrived = target
        arrived.tabs.append(DeviceTabs.Page(url: b.absoluteString, title: "B"))
        syncing.showOtherTabs([arrived])
        #expect(syncing.otherTabs == [arrived])
        #expect(syncing.pendingOpens.isEmpty)
        #expect(browser.active === tab)
        #expect(browser.looseTabs.contains { $0 === tab })
    }

    @Test func folderDropKeepsTheLiveTabAndChecksTheSpaceAtRelease() throws {
        let (browser, _) = launch()
        let first = browser.newTab(url: a)
        browser.pin(first)
        browser.newFolder(holding: first, named: "Reading")
        let folder = try #require(browser.pinDef(of: first)?.group)
        let tab = browser.newTab(url: b)
        tab.nickname = "Research"
        browser.assign(DeviceTabs.Group(id: UUID(), name: "Loose"), to: [tab])
        let secret = browser.newTab(url: b, private: true, select: false)
        #expect(!browser.fileFromDeck(secret.id, into: folder))
        #expect(!browser.fileFromDeck(tab.id, into: UUID()))
        #expect(tab.pin == nil && tab.group != nil)
        #expect(browser.fileFromDeck(tab.id, into: folder))
        #expect(browser.pinFolder(folder)?.rows.map(\.tab.id) == [first.id, tab.id])
        #expect(browser.active === tab && tab.group == nil)
        #expect(browser.pinDef(of: tab)?.name == "Research")
        #expect(browser.pinDef(of: tab)?.homeURL == b)
        let other = browser.newTab(url: a)
        browser.pin(other)
        let pin = other.pin
        #expect(browser.fileFromDeck(other.id, into: folder))
        #expect(other.pin == pin)
        _ = browser.addSpace(named: "Work", sharesSignIns: false)
        let work = browser.newTab(url: b)
        #expect(!browser.fileFromDeck(work.id, into: folder))
        #expect(work.pin == nil)
    }

    @Test func aSendCanUndoAPendingCloseAndPrivatePagesStayHere() throws {
        let (browser, syncing) = launch()
        browser.settings.syncs = true
        let scope = AppScope(syncing: syncing, browser: browser)
        let page = DeviceTabs.Page(url: a.absoluteString, title: "A", tabID: UUID())
        let target = mac([page])
        syncing.showOtherTabs([target])
        syncing.send(browser.newTab(url: b, private: true), to: target)
        #expect(scope.snapshot(agreed: [:]).keys.filter(SyncItems.isAsk).isEmpty)
        var refreshed = target
        refreshed.at += 1
        syncing.showOtherTabs([refreshed])
        syncing.close(page, on: target)
        #expect(syncing.otherTabs.first?.tabs.isEmpty == true)
        syncing.send(browser.newTab(url: a), to: target)
        #expect(syncing.otherTabs.first?.tabs.map(\.url) == [a.absoluteString])
        let snapshot = scope.snapshot(agreed: [:])
        #expect(snapshot.keys.filter(SyncItems.isAsk).count == 2)
        scope.settled(snapshot)
        #expect(scope.snapshot(agreed: snapshot).keys.filter(SyncItems.isAsk).isEmpty)
        syncing.turnOff()
        #expect(syncing.otherTabs.isEmpty)
    }

    @Test func aPageFromTheMacOpensInItsOwnSpaceAsItWasLeft() throws {
        let (browser, syncing) = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        browser.enter(Space.firstID)
        let page = DeviceTabs.Page(url: a.absoluteString, title: "A", space: work.id, scroll: 0.6, reading: true)
        syncing.showOtherTabs([mac([page])])
        browser.open(Elsewhere.Offer(device: mac([page]), page: page))
        #expect(browser.spaceID == work.id, "in the space it was open in")
        #expect(browser.active?.url == a)
        #expect(browser.active?.arrival == Tab.Arrival(page: a, scroll: 0.6, reading: true, from: "Mac"))
        #expect(browser.isOpenHere(page))
        withExtendedLifetime(syncing) {}
    }

    @Test func aPageAlreadyOpenHereIsSwitchedToNeverOpenedTwice() throws {
        let (browser, syncing) = launch()
        let mine = try #require(browser.active)
        mine.restore(url: a, title: "A")
        browser.newTab(url: b)
        let page = DeviceTabs.Page(url: a.absoluteString, title: "A", space: Space.firstID, scroll: 0.7, reading: true)
        browser.open(Elsewhere.Offer(device: mac([page]), page: page))
        #expect(browser.active === mine)
        #expect(browser.ordinaryTabs.count == 2)
        #expect(mine.arrival == Tab.Arrival(page: a, scroll: 0.7, reading: true, from: "Mac"),
                "read as it was left there, once its page is in")
        withExtendedLifetime(syncing) {}
    }

    @Test func groupingStaysInOneSpaceAndTravelsWithTheSnapshot() throws {
        let (browser, syncing) = launch()
        let page = browser.newTab(url: a)
        let hidden = browser.newTab(url: b, private: true)
        let group = DeviceTabs.Group(id: UUID(), name: "Reading", colour: "sage")
        browser.assign(group, to: [hidden])
        #expect(hidden.group == nil)
        browser.assign(group, to: [page])
        browser.addSpace(named: "Work", sharesSignIns: true)
        browser.assign(nil, to: [page])
        #expect(page.group == group)
        let scope = AppScope(syncing: syncing, browser: browser)
        let raw = try #require(scope.snapshot(agreed: [:])[SyncItems.tabsKey(syncing.device)])
        let snapshot = try #require(SyncMerge.value(DeviceTabs.self, raw))
        #expect(snapshot.groups == [group])
        #expect(snapshot.tabs.map(\.group) == [group.id])
        syncing.showOtherTabs([snapshot])
        #expect(browser.remoteMatches("reading a.example").first?.page.url == a.absoluteString)
    }

    @Test func whatThisDeviceTellsTheOthers() throws {
        let (browser, syncing) = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let reading = try #require(browser.active)
        reading.restore(url: a, title: "A")
        let gone = browser.newTab(url: b)
        browser.close(gone)
        browser.select(reading)
        let scope = AppScope(syncing: syncing, browser: browser)
        let item = try #require(scope.snapshot(agreed: [:])[SyncItems.tabsKey(syncing.device)])
        let mine = try #require(SyncMerge.value(DeviceTabs.self, item))
        #expect(mine.tabs.map(\.url) == [a.absoluteString])
        #expect(mine.tabs.first?.space == work.id)
        #expect(mine.frontPage?.url == a.absoluteString)
        #expect(mine.closed?.map(\.url) == [b.absoluteString], "closed a moment ago")
        #expect(mine.closed?.first?.space == work.id)
        // Asked again with nothing changed, the same item: no edit.
        let again = try #require(scope.snapshot(agreed: [:])[SyncItems.tabsKey(syncing.device)])
        #expect(again == item)
    }

    @Test func handoffAndSendRespectTheProfileThatOwnsThePage() throws {
        let (personal, syncing) = launch()
        personal.settings.syncs = true
        let profiles = Profiles(personal: personal, file: folder.appendingPathComponent("profiles.json"))
        let tab = personal.newTab(url: a)
        let work = try #require(profiles.add("Work"))
        let owner = profiles.current
        let duplicate = owner.newTab(url: a)
        let target = mac([DeviceTabs.Page(url: b.absoluteString, title: "B")])
        syncing.showOtherTabs([target])
        #expect(owner.elsewhere == [target])
        owner.sendDraggedTab(duplicate.id, to: target.device)
        let scope = AppScope(syncing: syncing, browser: personal)
        let items = scope.snapshot(agreed: [:])
        #expect(items.keys.filter(SyncItems.isAsk).count == 1)
        let item = try #require(items[SyncItems.tabsKey(syncing.device)])
        let mine = try #require(SyncMerge.value(DeviceTabs.self, item))
        #expect(mine.frontPage == nil)
        #expect(mine.tabs.map(\.space) == [Space.firstID])
        let info = Continuity.info(scroll: nil, reading: false, space: Space.firstID, device: "Mac", kind: .mac)
        owner.open(Continuity.offer(a, title: "A", info: info))
        #expect(profiles.current === personal)
        #expect(personal.active === tab)
        #expect(owner.active === duplicate)
        #expect(owner.spaceID == work.home)
    }

    @Test func thePageInFrontIsKeptWhenItIsOpenTwice() throws {
        let (browser, syncing) = launch()
        let first = try #require(browser.active)
        first.restore(url: a, title: "A")
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let second = try #require(browser.active)
        second.restore(url: a, title: "A")
        let scope = AppScope(syncing: syncing, browser: browser)
        let item = try #require(scope.snapshot(agreed: [:])[SyncItems.tabsKey(syncing.device)])
        let mine = try #require(SyncMerge.value(DeviceTabs.self, item))
        #expect(mine.tabs.count == 1, "each page once")
        #expect(mine.frontPage?.space == work.id, "the one in front, with its space")
    }

    @Test func aDeviceWithOnlyClosedPagesOffersThemButListsNoTabs() throws {
        let closed = [DeviceTabs.Closed(url: a.absoluteString, title: "A", at: Date().timeIntervalSince1970)]
        let item = try #require(SyncMerge.text(mac([], closed: closed)))
        let heard = SyncItems.otherTabs(["tabs:mac": item], except: "me", now: Date().timeIntervalSince1970)
        #expect(heard.count == 1, "still heard, for what it closed")
        #expect(heard.filter(\.hasTabs).isEmpty, "with no tabs to list")
        #expect(Elsewhere.closed(on: heard, now: Date().timeIntervalSince1970, openHere: []).count == 1)
    }

    @Test func aPrivateTabOrAPinIsNeverClosedForTheOthers() throws {
        let (browser, syncing) = launch()
        browser.close(browser.newTab(url: a, private: true))
        let pinned = try #require(browser.active)
        pinned.restore(url: b, title: "B")
        browser.pin(pinned)
        browser.close(pinned)
        #expect(browser.recentlyClosed.isEmpty)
        withExtendedLifetime(syncing) {}
    }

    /// What another device asked of this one, done: the main queue's turn
    /// after the pass, where the asks are acted on.
    private func answer(_ live: [String: String], with syncing: Syncing) async {
        syncing.answerAsks(in: live)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    @Test func remoteCloseLeavesTheOtherSpacesCopyAlone() async throws {
        let (browser, syncing) = launch()
        let personal = try #require(browser.active)
        personal.restore(url: a, title: "Personal")
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        let selected = browser.newTab(url: a)
        let page = DeviceTabs.Page(url: a.absoluteString, title: "Work", space: work.id, tabID: selected.id)
        let now = Date().timeIntervalSince1970
        await answer(SyncItems.ask(close: page, on: syncing.device, now: now, seen: now), with: syncing)
        #expect(browser.tabs.contains { $0 === personal })
        #expect(!browser.tabs.contains { $0 === selected })
    }

    @Test func theNewestAskForAPageDecidesAndTheOlderGoWithIt() async throws {
        let (browser, syncing) = launch()
        browser.active?.restore(url: a, title: "A")
        let now = Date().timeIntervalSince1970
        let pageA = DeviceTabs.Page(url: a.absoluteString, title: "A", space: Space.firstID)
        let pageB = DeviceTabs.Page(url: b.absoluteString, title: "B", space: Space.firstID)
        // B sent, then closed; A closed, then sent again.
        var live = SyncItems.ask(open: pageB, on: syncing.device, now: now - 20, id: "1")
        live.merge(SyncItems.ask(close: b.absoluteString, on: syncing.device, now: now - 10, id: "2")) { x, _ in x }
        live.merge(SyncItems.ask(close: a.absoluteString, on: syncing.device, now: now - 20, id: "3")) { x, _ in x }
        live.merge(SyncItems.ask(open: pageA, on: syncing.device, now: now - 10, id: "4")) { x, _ in x }
        await answer(live, with: syncing)
        #expect(browser.ordinaryTabs.map(\.url) == [a], "B never opened, A never closed")
        #expect(syncing.answered == Set(live.keys), "the older asks answered with the newest")
        let scope = AppScope(syncing: syncing, browser: browser)
        #expect(scope.snapshot(agreed: live).keys.filter(SyncItems.isAsk).isEmpty, "all four go everywhere")
        // Heard again before they are gone: nothing done twice.
        await answer(live, with: syncing)
        #expect(browser.ordinaryTabs.map(\.url) == [a])
    }
}

extension RemotePictures.Fronts {
    /// Fronts with pictures of their own on disk, somewhere in `folder`. The
    /// app's are cleared by any test that clears history without its own,
    /// and tests run beside each other.
    static func own(in folder: URL) -> RemotePictures.Fronts {
        let place = folder.appendingPathComponent("pictures-\(UUID().uuidString)")
        return RemotePictures.Fronts(pages: PagePictures(folder: place.appendingPathComponent("pages")),
                                     saved: PagePictures(folder: place.appendingPathComponent("saved")))
    }
}
