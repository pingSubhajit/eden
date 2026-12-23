import CryptoKit
import EdenCore
import Foundation
import Testing
import WebKit
@testable import Eden

/// Spaces on iPhone and iPad (Spaces.swift): each space's tabs, kept in a
/// file of its own and back at launch with the one in front; whose a tab is,
/// whatever is in front when its page answers; a space deleted with
/// everything it had; and whose sign-ins each space's pages have.
@MainActor
struct SpacesTests {
    private let folder: URL
    private let defaults: UserDefaults
    private let a = URL(string: "https://a.example/")!
    private let b = URL(string: "https://b.example/")!
    private let c = URL(string: "https://c.example/")!

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-spaces-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "eden-spaces-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    private var tabsFile: URL { folder.appendingPathComponent("tabs.json") }

    /// A browser as a launch makes one, over this test's folder and settings.
    private func launch(spaces: Bool = true, library: SpaceLibrary? = nil) -> Browser {
        let settings = Settings(store: defaults)
        settings.usesSpaces = spaces
        return Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                       bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                       settings: settings, curtain: Curtain(file: folder.appendingPathComponent("hidden.json")),
                       library: library ?? SpaceLibrary(file: folder.appendingPathComponent("spaces.json"), store: defaults),
                       pins: PinStore(file: folder.appendingPathComponent("pins.json")),
                       stores: WebsiteStores(settings: defaults), sessionFile: tabsFile)
    }

    private func session(_ space: UUID) throws -> Browser.Session {
        let file = folder.appendingPathComponent(SpaceSessionFile.name(for: space, stem: "tabs"))
        return try JSONDecoder().decode(Browser.Session.self, from: Data(contentsOf: file))
    }

    @Test func aNewGradientIsSavedWithItsSpaceAndFallsBackToItsColour() throws {
        let browser = launch()
        var look = SpaceGradient.presets[3].gradient
        look.angle = 315
        look.grain = true
        let made = browser.addSpace(named: "Study", colour: 2, sharesSignIns: false, gradient: look, strength: .bold)
        Disk.drain()
        let again = launch()
        let space = try #require(again.library.space(made.id))
        #expect(space.gradient == look)
        #expect(space.lookName == "Dusk")
        #expect(space.washStrength == .bold)
        again.library.edit(made.id) { $0.chooseLook(.preset(2)) }
        let changed = try #require(again.library.space(made.id))
        #expect(changed.lookName == "Orchard")
        #expect(changed.gradient?.angle == 315)
        #expect(changed.gradient?.grain == true)
        again.library.edit(made.id) { $0.setGradient(nil) }
        #expect(again.library.space(made.id)?.look == .colour(2))
        #expect(again.library.space(made.id)?.strength == .bold)
        #expect(again.library.space(made.id)?.sharesSignIns == false)
    }

    @Test func switchingAndReorderingSpacesAcrossProfiles() throws {
        let file = folder.appendingPathComponent("profiles.json")
        let personal = launch()
        let profiles = Profiles(personal: personal, file: file)
        let garden = personal.addSpace(named: "Garden", sharesSignIns: false)
        let studio = try #require(profiles.add("Studio"))
        let work = profiles.current
        let trip = work.addSpace(named: "Trip", sharesSignIns: true)
        work.library.move(trip.id, before: garden.id)
        let order = [Space.firstID, trip.id, garden.id, studio.home]
        #expect(personal.switchableSpaces.map(\.id) == order)
        let privateTab = work.newTab(url: a, private: true)
        #expect(work.columnHolding(in: trip.id).contents.privates == [privateTab.id])
        work.selectSpace(garden)
        #expect(work.columnHolding(in: trip.id).contents.privates.isEmpty)
        #expect(profiles.current === personal)
        #expect(personal.spaceID == garden.id)
        personal.selectSpace(studio.first)
        #expect(profiles.current === work)
        #expect(work.spaceID == studio.home)
        personal.library.edit(garden.id) { $0.name = "Plants" }
        var renamed = trip
        renamed.name = "Travel"
        work.library.adopt([renamed, studio.first])
        #expect(work.switchableSpaces.map(\.id) == order)
        Disk.drain()
        let next = Profiles(personal: launch(), file: file)
        #expect(next.current.switchableSpaces.map(\.id) == order)
        #expect(next.current.switchableSpaces.map(\.name) == ["Personal", "Travel", "Plants", "Studio"])
        next.personal.deleteSpace(garden.id)
        #expect(next.current.switchableSpaces.map(\.id) == [Space.firstID, trip.id, studio.home])
        next.current.selectSpace(garden)
        #expect(next.current.profile.id == studio.id)
    }

    @Test func profilesKeepTheirOwnStoresPinsAndLastSpace() throws {
        let file = folder.appendingPathComponent("profiles.json")
        let personal = launch()
        let profiles = Profiles(personal: personal, file: file)
        let leisure = personal.addSpace(named: "Leisure", sharesSignIns: true)
        let work = try #require(profiles.add("  Work  "))
        let owner = profiles.current
        #expect(work.name == "Work")
        #expect(owner.spaces == [work.first])
        #expect(owner.bookmarks !== personal.bookmarks)
        #expect(owner.history !== personal.history)
        #expect(owner.settings === personal.settings)
        owner.enter(leisure.id)
        owner.deleteSpace(work.home)
        personal.deleteSpace(work.home)
        #expect(owner.spaceID == work.home)
        let store = owner.store(for: .space(work.home))
        #expect(store !== Tab.ordinaryStore)
        let tab = owner.newTab(url: a)
        owner.pin(tab)
        owner.showEverywhere(tab)
        let research = owner.addSpace(named: "Research", sharesSignIns: false)
        #expect(owner.store(for: .space(research.id)) !== store)
        let team = owner.addSpace(named: "Team", sharesSignIns: true)
        #expect(owner.store(for: .space(team.id)) === store)
        #expect(owner.shownPins.count == 1)
        #expect(personal.shownPins.isEmpty)
        #expect(personal.pins.shared.isEmpty)
        owner.library.move(team.id, before: work.home)
        profiles.rename(work.id, to: "Studio")
        profiles.open(Space.personalProfileID)
        #expect(profiles.current.spaceID == leisure.id)
        profiles.open(work.id)
        #expect(profiles.current.spaceID == team.id)
        owner.flush()
        let next = Profiles(personal: launch(), file: file)
        #expect(next.current.profile.name == "Studio")
        #expect(next.current.spaces.map(\.id) == [team.id, work.home, research.id])
        #expect(next.current.spaceID == team.id)
        #expect(next.current.shownPins.count == 1)
        #expect(next.personal.spaceID == leisure.id)
        next.current.settings.usesSpaces = false
        next.current.spacesPreferenceChanged()
        #expect(next.current.spaceID == work.home)
        #expect(next.personal.spaceID == Space.firstID)
        #expect(next.current.spaces.count == 3)
    }

    @Test func editingAnImportedPinDoesNotChangeAnotherProfilesCopy() throws {
        let personal = launch()
        let profiles = Profiles(personal: personal, file: folder.appendingPathComponent("profiles.json"))
        let pin = PinDef(id: UUID(), letter: "A", home: a.absoluteString, title: "A")
        personal.pins.add(pin, in: Space.firstID)
        let work = try #require(profiles.add("Work"))
        let owner = profiles.current
        #expect(owner.pins.def(pin.id) == nil)
        owner.pins.add(pin, in: work.home)
        owner.pins.edit(pin.id) { $0.name = "Work only" }
        #expect(owner.pins.def(pin.id)?.name == "Work only")
        #expect(personal.pins.def(pin.id) == pin)
        owner.pins.remove(pin.id)
        #expect(personal.pins.def(pin.id) == pin)
    }

    @Test func deletingTheActiveProfileReturnsToPersonalAndKeepsItsData() throws {
        let file = folder.appendingPathComponent("profiles.json")
        let personal = launch()
        let profiles = Profiles(personal: personal, file: file)
        let page = personal.newTab(url: a)
        personal.pin(page)
        let work = try #require(profiles.add("Work"))
        let owner = profiles.current
        let tab = owner.newTab(url: b)
        owner.pin(tab)
        owner.showEverywhere(tab)
        let extra = owner.addSpace(named: "Other", sharesSignIns: false)
        owner.newTab(url: c)
        personal.settings.phone.externalSpace = extra.id
        profiles.open(Space.personalProfileID)
        personal.openExternal(b)
        #expect(profiles.current === owner)
        #expect(personal.active === page)
        profiles.delete(Space.personalProfileID)
        profiles.delete(work.id)
        #expect(profiles.current === personal)
        #expect(profiles.list == [.personal])
        #expect(personal.shownPins.first?.tab === page)
        #expect(personal.settings.phone.externalSpace == nil)
        #expect(personal.library.all.map(\.id) == [Space.firstID])
        #expect(personal.pins.catalog.shared(by: work.id).isEmpty)
        #expect(tab.browser == nil)
        for id in [work.home, extra.id] {
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("tabs-\(id).json").path))
        }
        #expect(Profiles(personal: launch(), file: file).list == [.personal])
    }

    @Test func backgroundReadsAnUnannouncedSessionEvenWhenNothingIsPending() async throws {
        let key = SymmetricKey(size: .bits256)
        let first = SessionCookies(folder: folder, key: { key })
        let work = WKWebsiteDataStore.nonPersistent()
        // Keep a page alive in each store so WebKit can service cookie reads on iOS.
        let view = WKWebView(frame: .zero, configuration: Tab.configuration(store: work))
        defer { withExtendedLifetime(view) {} }
        first.keep(work, as: "Work", restoring: true)
        // Force the missed notification even on WebKit versions that send it.
        work.httpCookieStore.remove(first)
        let cookie = try #require(HTTPCookie(properties: [
            .domain: "work.example", .path: "/", .name: "session", .value: "fixture"
        ]))
        await work.httpCookieStore.setCookie(cookie)
        #expect(!first.unwritten)
        await SessionWrite().start(first).value

        let next = SessionCookies(folder: folder, key: { key })
        next.protectedData(open: true)
        let empty = WKWebsiteDataStore.nonPersistent()
        let after = WKWebView(frame: .zero, configuration: Tab.configuration(store: empty))
        defer { withExtendedLifetime(after) {} }
        next.keep(empty, as: "Work", restoring: true)
        var ready = false
        next.whenRestored(empty) { ready = true }
        for _ in 0..<100 where !ready { try await Task.sleep(for: .milliseconds(50)) }
        try #require(ready)
        let restored = await empty.httpCookieStore.allCookies()
        #expect(restored.map(\.name) == ["session"])

        let personal = WKWebsiteDataStore.nonPersistent()
        next.keep(personal, as: "Personal", restoring: true)
        var separateReady = false
        next.whenRestored(personal) { separateReady = true }
        try #require(separateReady)
        let separate = await personal.httpCookieStore.allCookies()
        #expect(separate.isEmpty)
    }

    @Test func movingATabKeepsItsNameAndChangesItsStore() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        browser.enter(Space.firstID)
        let page = browser.newTab(url: b)
        page.nickname = "Travel"
        #expect(browser.matchingTabs("travel", private: false).first === page)
        let other = browser.newTab(url: c)
        browser.moveTab(page, to: work.id)
        let moved = try #require(browser.tabs.first { $0.owner == .space(work.id) && $0.url == b })
        #expect(moved.storeID != page.storeID)
        #expect(moved.displayTitle == "Travel")
        #expect(browser.active === other)
        #expect(browser.recentlyClosed.isEmpty)
        #expect(browser.session(of: work.id).tabs.first?.nickname == "Travel")
    }

    @Test func reopenUsesTheOriginalSpaceEvenWithoutANeighbour() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        let tab = try #require(browser.active)
        tab.load(a)
        browser.close(tab)
        browser.enter(Space.firstID)
        let back = try #require(browser.reopenCard(a, owner: tab.owner, after: nil))
        #expect(back.owner == .space(work.id))
        #expect(browser.spaceID == work.id)
        #expect(browser.active === back)
    }

    @Test func tabsFromBeforeSpacesComeBackAsPersonalsWithTheOneInFront() throws {
        let old = #"{"tabs":[{"url":"https://a.example/","title":"A"},{"url":"","title":"?"},{"url":"https://b.example/","title":"B"}],"active":2}"#
        try Data(old.utf8).write(to: tabsFile)
        let browser = launch(spaces: false)
        #expect(browser.spaceID == Space.firstID)
        #expect(browser.spaceTabs.map(\.url) == [a, b])
        #expect(browser.active?.url == b, "the one in front by its place in the file")
    }

    @Test func eachSpaceKeepsItsTabsAndTheOneInFront() throws {
        let browser = launch()
        browser.go(a.absoluteString, in: browser.active)
        browser.newTab(url: b)
        let personalFront = try #require(browser.active)
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        #expect(browser.spaceID == work.id)
        #expect(browser.spaceTabs.isEmpty, "a new space has no cards")
        browser.go(c.absoluteString, in: browser.active)
        browser.newTab(url: a, private: true)

        browser.enter(Space.firstID)
        #expect(browser.active === personalFront, "back to the tab left in front")
        browser.enter(work.id)
        #expect(browser.active?.url == c, "a private tab is no space's")
        #expect(browser.privateTabs.count == 1)

        Disk.drain()
        #expect(try session(Space.firstID).tabs.map(\.url) == [a.absoluteString, b.absoluteString])
        #expect(try session(Space.firstID).active == 1)
        #expect(try session(work.id).tabs.map(\.url) == [c.absoluteString])

        // And at the next launch, in the space that was in front.
        let again = launch()
        #expect(again.spaceID == work.id)
        #expect(again.active?.url == c)
        #expect(again.privateTabs.isEmpty)
        again.enter(Space.firstID)
        #expect(again.active?.url == b)
    }

    @Test func spacesOffShowPersonalAndKeepTheRest() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        browser.go(c.absoluteString, in: browser.active)
        browser.settings.usesSpaces = false
        browser.leaveSpaces()
        #expect(browser.spaceID == Space.firstID)
        browser.enter(work.id)
        #expect(browser.spaceID == Space.firstID, "no other space while they are off")
        #expect(browser.ordinaryTabs.contains { $0.url == c }, "kept for when they come back")
    }

    @Test func aPageAnsweringInASpaceOutOfSightIsWrittenInItsOwn() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let worker = browser.newTab(url: a)
        browser.enter(Space.firstID)
        // The page arrives somewhere while Personal is in front.
        worker.restore(url: c, title: "C")
        browser.tabChanged(worker)
        Disk.drain()
        #expect(try session(work.id).tabs.map(\.url) == [c.absoluteString])
        #expect(try session(Space.firstID).tabs.isEmpty)
    }

    @Test func aPopUpFromASpaceOutOfSightWaitsThere() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let opener = browser.newTab(url: a)
        browser.enter(Space.firstID)
        let personal = browser.active
        let popUp = try #require(browser.adopt(configuration: Tab.configuration(private: false),
                                               request: URLRequest(url: c), from: opener))
        #expect(popUp.owner == .space(work.id))
        #expect(browser.active === personal, "nothing changes under you")
        browser.enter(work.id)
        #expect(browser.active === popUp, "there on going back")
    }

    @Test func aDeletedSpaceTakesItsTabsFileAndStoreWithIt() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        browser.go(c.absoluteString, in: browser.active)
        Disk.drain()
        let file = folder.appendingPathComponent(SpaceSessionFile.name(for: work.id, stem: "tabs"))
        #expect(FileManager.default.fileExists(atPath: file.path))

        let opener = try #require(browser.active)
        browser.peek(a, from: opener)
        let preview = try #require(browser.peek?.tab)
        browser.deleteSpace(work.id)
        #expect(browser.peek == nil)
        #expect(preview.browser == nil)
        Disk.drain()
        #expect(browser.spaceID == Space.firstID)
        #expect(!browser.tabs.contains { $0.owner == .space(work.id) })
        #expect(!browser.tabs.contains { $0.url == c }, "never reopened in Personal")
        #expect(!browser.spaces.contains { $0.id == work.id })
        #expect(!FileManager.default.fileExists(atPath: file.path))
        // Its store is written down to be removed, and still is at the next
        // launch until WebKit lets it go.
        let identifier = WebsiteStores(settings: defaults).identifier(for: work.id)
        #expect((defaults.stringArray(forKey: WebsiteStores.erasingKey) ?? []).contains(identifier.uuidString))
        // Personal can't be deleted.
        browser.deleteSpace(Space.firstID)
        #expect(browser.spaces.contains { $0.id == Space.firstID })
    }

    @Test func eachSpaceHasTheSignInsItWasMadeWith() throws {
        let browser = launch()
        let shared = browser.addSpace(named: "Shared", sharesSignIns: true)
        let own = browser.addSpace(named: "Own", sharesSignIns: false)
        #expect(browser.store(for: .space(Space.firstID)) === Tab.ordinaryStore)
        #expect(browser.store(for: .space(shared.id)) === Tab.ordinaryStore)
        let isolated = browser.store(for: .space(own.id))
        #expect(isolated !== Tab.ordinaryStore)
        #expect(browser.store(for: .space(own.id)) === isolated, "one store per space, made once")
        #expect(!browser.store(for: .private).isPersistent)
        // A test run's spaces never get a real space's store.
        #expect(isolated.identifier != own.id)
        #expect(isolated.identifier == WebsiteStores(settings: defaults).identifier(for: own.id))
        // Changing a space never changes whose sign-ins it has.
        browser.library.edit(own.id) { $0.sharesSignIns = true; $0.name = "Renamed" }
        #expect(browser.library.space(own.id)?.sharesSignIns == false)
        #expect(browser.library.space(own.id)?.name == "Renamed")
    }

    @Test func theSpacesListIsTheMacsFile() throws {
        let theirs = Space(id: UUID(), name: "Accounts", colour: 0, profile: UUID())
        let work = Space(id: UUID(), name: "Work", colour: 2, icon: "terminal", sharesSignIns: false)
        try SpacesFile.encode([work, Space.first(), theirs]).write(to: folder.appendingPathComponent("spaces.json"))
        let library = SpaceLibrary(file: folder.appendingPathComponent("spaces.json"), store: defaults)
        #expect(library.spaces.map(\.id) == [work.id, Space.firstID], "moved on the Mac, Personal's alone")
        library.move(work.id, before: nil)
        Disk.drain()
        let written = try SpacesFile.decode(Data(contentsOf: folder.appendingPathComponent("spaces.json")))
        #expect(written.map(\.id) == [Space.firstID, theirs.id, work.id], "another profile's kept")
    }

    // MARK: - pins

    /// A browser with one tab, on `url`.
    private func opened(_ url: URL, spaces: Bool = true) throws -> (Browser, Tab) {
        let browser = launch(spaces: spaces)
        let tab = try #require(browser.active)
        tab.restore(url: url, title: "Page")
        return (browser, tab)
    }

    @Test func pinningKeepsTheTabAndUnpinningKeepsThePage() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        let pin = try #require(browser.shownPins.first)
        #expect(pin.tab === tab, "the same tab, its page and history with it")
        #expect(pin.def.home == a.absoluteString)
        #expect(pin.def.letter == "A")
        #expect(browser.looseTabs.isEmpty)
        browser.unpin(tab)
        #expect(browser.shownPins.isEmpty)
        #expect(browser.looseTabs.first === tab)
        #expect(browser.active === tab)
        #expect(browser.pins.catalog == PinCatalog())
    }

    /// Closed, a pin rests at home, as on the Mac: there is no setting to
    /// leave it where it was (#8).
    @Test func closingAPinRestsItAtHome() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        tab.restore(url: b, title: "Elsewhere")
        let other = browser.newTab(url: c)
        browser.select(tab)
        browser.close(tab)
        let pin = try #require(browser.shownPins.first)
        #expect(pin.tab !== tab, "its page let go")
        #expect(pin.tab.url == a)
        #expect(browser.active === other, "the tab beside it in front")
    }

    @Test func deletingAClosedPinRequiresTheSameRestingPage() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        browser.newFolder(holding: tab, named: "Reading")
        let other = browser.newTab(url: c)
        browser.closeWithUndo(tab)
        let before = try #require(browser.shownPins.first)
        browser.editPin(before.tab) { $0.name = "Changed elsewhere" }
        browser.deleteClosedPin(before)
        let changed = try #require(browser.shownPins.first)
        browser.select(changed.tab)
        browser.deleteClosedPin(changed)
        #expect(browser.active === changed.tab)
        #expect(browser.shownPins.count == 1)
        browser.close(changed.tab)
        browser.deleteClosedPin(changed)
        let current = try #require(browser.shownPins.first)
        browser.deleteClosedPin(current)
        #expect(browser.shownPins.isEmpty)
        #expect(browser.tabs.map(\.id) == [other.id])
    }

    @Test func aPinComesBackAtHome() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        tab.restore(url: b, title: "Elsewhere")
        browser.tabChanged(tab)
        Disk.drain()
        let again = launch()
        #expect(again.shownPins.count == 1)
        #expect(again.shownPins.first?.tab.url == a)
    }

    @Test func aPinIsARowUnlessAskedForASquare() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        #expect(browser.shownPins.first?.def.listed == true)
        let other = browser.newTab(url: b)
        browser.pin(other, listed: false)
        #expect(browser.pinDef(of: other)?.listed == nil)
    }

    @Test func aSharedPinIsEachSpacesOwnTab() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        #expect(browser.shownPins.isEmpty, "Personal's own, not Work's")
        browser.enter(Space.firstID)
        browser.showEverywhere(tab)
        browser.enter(work.id)
        let theirs = try #require(browser.shownPins.first)
        #expect(theirs.tab !== tab, "Work's own tab for it, with Work's sign-ins")
        #expect(theirs.tab.owner == .space(work.id))
        #expect(theirs.shared)
        // Kept by Personal alone: Work's tab for it, only resting, goes.
        browser.enter(Space.firstID)
        browser.keepHere(tab)
        browser.enter(work.id)
        #expect(browser.shownPins.isEmpty)
        #expect(!browser.tabs.contains { $0.owner == .space(work.id) && $0.pin != nil })
    }

    @Test func deletingAClosedSharedPinKeepsTheLivePageInItsOwnSpace() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        browser.enter(Space.firstID)
        browser.showEverywhere(tab)
        tab.restore(url: b, title: "Reading")
        browser.enter(work.id)
        let closed = try #require(browser.shownPins.first)
        browser.deleteClosedPin(closed)
        #expect(browser.shownPins.isEmpty)
        #expect(!browser.tabs.contains { $0 === closed.tab })
        browser.enter(Space.firstID)
        #expect(browser.shownPins.isEmpty)
        #expect(browser.looseTabs.contains { $0 === tab })
        #expect(tab.url == b)
    }

    @Test func hidingSharedPinsDoesNotWakeAClosedGroupMember() throws {
        let (browser, pin) = try opened(a)
        browser.pin(pin)
        browser.showEverywhere(pin)
        let member = browser.newTab(url: b, select: false)
        let group = DeviceTabs.Group(id: UUID(), name: "Reading")
        browser.assign(group, to: [member])
        browser.closeWithUndo(member)
        browser.settings.usesSpaces = false
        browser.leaveSpaces()
        #expect(browser.active?.url == nil)
        #expect(browser.active != nil)
        #expect(browser.members(of: group.id).first?.putAway == true)
    }

    @Test func sharedPinsWaitWhileSpacesAreOff() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        browser.showEverywhere(tab)
        browser.settings.usesSpaces = false
        browser.pinsChanged()
        #expect(browser.shownPins.isEmpty, "hidden, as on the Mac")
        #expect(browser.tabs.contains { $0.pin == tab.pin }, "kept for when they come back")
        #expect(browser.pins.isShared(try #require(tab.pin)))
    }

    @Test func closeAllKeepsThePinsAndOpenAsNewTabFreesAPage() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        browser.newTab(url: b)
        browser.closeAll(private: false)
        #expect(browser.shownPins.count == 1)
        // At home: its page in a new tab.
        browser.openAsNewTab(tab)
        #expect(browser.looseTabs.last?.url == a)
        // Taken elsewhere: that page to an ordinary tab, the pin fresh at home.
        tab.restore(url: c, title: "C")
        browser.openAsNewTab(tab)
        #expect(tab.pin == nil)
        #expect(browser.looseTabs.contains { $0 === tab })
        #expect(browser.shownPins.first?.tab.url == a)
        #expect(browser.shownPins.first?.tab !== tab)
    }

    @Test func aDeletedSpacesPinsGoAndTheSharedOnesStay() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        let tab = try #require(browser.active)
        tab.restore(url: a, title: "A")
        browser.pin(tab)
        let other = browser.newTab(url: b)
        browser.pin(other)
        browser.showEverywhere(other)
        browser.deleteSpace(work.id)
        #expect(browser.pins.catalog.bySpace[work.id] == nil)
        #expect(browser.pins.shared.map(\.home) == [b.absoluteString])
        #expect(browser.shownPins.map(\.def.home) == [b.absoluteString], "Personal has its own tab for it")
    }

    // MARK: - after the first review

    @Test func aRestedPinStaysTheBrowsersTab() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        browser.newTab(url: b)
        browser.close(tab)
        let resting = try #require(browser.shownPins.first?.tab)
        #expect(resting.browser === browser, "it can open pop-ups and say where it went")
        #expect(tab.browser == nil, "the one closed says nothing more")
    }

    @Test func theTabOfAPinThatGaveWayInAMergeIsTheOthersNow() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        let id = try #require(tab.pin)
        let mine = try #require(browser.pins.def(id))
        // Gone on from its home, to a message say.
        tab.restore(url: b, title: "A message")
        let count = browser.tabs.count
        // Pinned apart on the Mac at the same page, its id the lower
        // (SyncItems.applyPins): one pin, the Mac's.
        let theirs = PinDef(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, letter: "M",
                            home: a.absoluteString, title: "Mac's")
        let merged = SyncItems.applyPins(SyncItems.pins(bySpace: [Space.firstID: [theirs, mine]], shared: [], base: [:]),
                                         spaces: [Space.firstID], local: [:], localShared: [])
        let handed = SyncItems.handedOver(before: browser.pins.catalog.bySpace, beforeShared: browser.pins.shared,
                                          after: merged.bySpace, afterShared: merged.shared)
        #expect(handed == [mine.id: theirs.id])
        browser.pins.adopt(merged.bySpace, in: [Space.firstID], shared: merged.shared)
        browser.pinsMerged(handed)
        browser.pinsChanged()
        #expect(tab.pin == theirs.id, "the same tab, the pin that stayed, where it had gone")
        #expect(tab.url == b)
        #expect(browser.tabs.count == count, "no new tab beside it, none closed")
        #expect(browser.shownPins.map(\.def.id) == [theirs.id])
    }

    @Test func aPinRestingAtHomeGoesWithItsPin() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        browser.enter(Space.firstID)
        browser.showEverywhere(tab)
        let theirs = try #require(browser.shownPins(in: work.id).first?.tab)
        browser.keepHere(tab)
        #expect(!browser.tabs.contains { $0 === theirs }, "nothing of yours was in it")
    }

    @Test func aNewSpaceHasThePinsEverySpaceShowsBesideAnEmptyTab() throws {
        let (browser, tab) = try opened(a)
        browser.pin(tab)
        browser.showEverywhere(tab)
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        #expect(browser.shownPins.map(\.def.id) == [try #require(tab.pin)])
        #expect(browser.shownPins.first?.tab.owner == .space(work.id))
        #expect(browser.active?.pin == nil)
        #expect(browser.active?.url == nil)
    }

    @Test func aDeletedSpacesTabsCanAskForNothing() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        let stale = try #require(browser.active)
        browser.deleteSpace(work.id)
        let made = browser.newTab(url: c, after: stale)
        #expect(made.owner == .space(Space.firstID), "in the space in front, never the one gone")
        #expect(browser.adopt(configuration: Tab.configuration(private: false), request: URLRequest(url: c), from: stale) == nil)
        #expect(!browser.store(for: .space(work.id)).isPersistent, "never Personal's sign-ins")
    }

    @Test func aPendingSyncDeletionKeepsItsReasonAcrossLaunch() {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: false)
        browser.go(c.absoluteString, in: browser.active)
        Disk.drain()
        browser.settings.deletingSpaces[work.id] = .bySync
        #expect(Settings(store: defaults).deletingSpaces[work.id] == .bySync)
        let again = launch()
        #expect(again.settings.deletingSpaces.isEmpty)
        #expect(again.spaceID == Space.firstID)
        #expect(!again.tabs.contains { $0.owner == .space(work.id) })
    }

    @Test func aDeletionCutShortIsFinishedAtTheNextLaunch() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        browser.go(c.absoluteString, in: browser.active)
        Disk.drain()
        // The app stopped right after writing down the deletion.
        defaults.set([work.id.uuidString], forKey: "spaces.deleting")
        let again = launch()
        Disk.drain()
        #expect(!again.spaces.contains { $0.id == work.id })
        #expect(!again.tabs.contains { $0.url == c }, "its tabs never came back")
        #expect(again.settings.deletingSpaces.isEmpty)
        let file = folder.appendingPathComponent(SpaceSessionFile.name(for: work.id, stem: "tabs"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        // It was in front: Personal is now, and what is opened there is kept.
        #expect(again.spaceID == Space.firstID)
        #expect(again.settings.currentSpace == Space.firstID)
        #expect(again.active?.owner == .space(Space.firstID))
        again.go(a.absoluteString, in: again.active)
        Disk.drain()
        #expect(try session(Space.firstID).tabs.map(\.url).contains(a.absoluteString))
    }

    @Test func aDeletionWhoseFilesDidntLandIsTriedAgain() throws {
        let browser = launch()
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        Disk.drain()
        // pins.json can't be written: a folder with something in it is there.
        let pinsFile = folder.appendingPathComponent("pins.json")
        try FileManager.default.createDirectory(at: pinsFile, withIntermediateDirectories: true)
        try Data().write(to: pinsFile.appendingPathComponent("in-the-way"))
        browser.deleteSpace(work.id)
        #expect(browser.settings.deletingSpaces[work.id] == .byYou, "kept until it is all on disk")
        try FileManager.default.removeItem(at: pinsFile)
        let again = launch()
        #expect(again.settings.deletingSpaces.isEmpty)
        #expect(!again.spaces.contains { $0.id == work.id })
        #expect(FileManager.default.fileExists(atPath: pinsFile.path))
    }

    @Test func everyEditHereTellsSyncAndNothingFromElsewhereDoes() throws {
        let (browser, tab) = try opened(a)
        var told = 0
        browser.library.changed = { told += 1 }
        browser.pins.changed = { told += 1 }
        browser.pin(tab)
        #expect(told == 1)
        browser.editPin(tab) { $0.name = "Mail" }
        tab.restore(url: b, title: "B")
        browser.setHome(tab)
        browser.movePins([try #require(tab.pin)])
        let work = browser.addSpace(named: "Work", sharesSignIns: true)
        browser.library.edit(work.id) { $0.name = "Office" }
        browser.library.move(work.id, before: Space.firstID)
        #expect(told == 6, "pin, rename, home, space, its name, its place (the order was already so)")
        browser.library.adopt([Space.first()])
        browser.pins.adopt([:], in: [Space.firstID], shared: [])
        #expect(told == 6, "what came from another device isn't sent back")
    }

    // MARK: - folders and bookmarks (#8)

    /// Three rows of Personal, pinned.
    private func rows() throws -> (Browser, [Tab]) {
        let (browser, first) = try opened(a)
        browser.pin(first)
        let second = browser.newTab(url: b)
        browser.pin(second)
        let third = browser.newTab(url: c)
        browser.pin(third)
        return (browser, [first, second, third])
    }

    @Test func deckKeepsFolderAndRowOrderApartFromShortcuts() throws {
        let (browser, tabs) = try rows()
        browser.newFolder(holding: tabs[0], named: "Projects")
        browser.editPin(tabs[2]) { $0.listed = nil }
        let folder = try #require(browser.pins.folders(in: Space.firstID).first)
        let deck = DeckPins(browser.pinPlaces)
        let row = try #require(tabs[1].pin)
        #expect(deck.rows.map(\.id) == [folder.id, row])
        #expect(deck.pages.map(\.tab) == [tabs[0], tabs[1]])
        #expect(deck.squares.map(\.tab) == [tabs[2]])
        browser.deleteFolder(folder.id)
        #expect(DeckPins(browser.pinPlaces).pages.map(\.tab) == [tabs[0], tabs[1]])
    }

    @Test func aNewFolderHoldsItsRowWhereTheRowStood() throws {
        let (browser, tabs) = try rows()
        browser.newFolder(holding: tabs[1], named: "  Reading  ")
        let folder = try #require(browser.pins.folders(in: Space.firstID).first)
        #expect(folder.name == "Reading")
        #expect(browser.pinPlaces.map(\.id) == [tabs[0].pin, folder.id, tabs[2].pin].compactMap { $0 })
        if case .folder(_, let held) = browser.pinPlaces[1] { #expect(held.map(\.tab) == [tabs[1]]) }
    }

    @Test func rowsGoIntoAFolderTogetherAndOutAfterIt() throws {
        let (browser, tabs) = try rows()
        browser.newFolder(holding: tabs[0], named: "Work")
        let folder = try #require(browser.pins.folders(in: Space.firstID).first)
        browser.file(tabs[2], into: folder.id)
        #expect(browser.pinPlaces.map(\.id) == [folder.id, tabs[1].pin].compactMap { $0 })
        #expect(browser.pinFolder(folder.id)?.rows.map(\.tab) == [tabs[0], tabs[2]])
        browser.file(tabs[0], into: nil)
        #expect(browser.pinPlaces.map(\.id) == [folder.id, tabs[0].pin, tabs[1].pin].compactMap { $0 },
                "right after the folder it left")
        #expect(browser.pinDef(of: tabs[0])?.group == nil)
    }

    /// Into a folder with rows, after them; out of one, right after the rows
    /// it leaves; into a folder that's gone, nowhere.
    @Test func aRowGoesAfterItsFoldersRowsAndOutAfterThem() throws {
        let (browser, tabs) = try rows()
        let fourth = browser.newTab(url: URL(string: "https://d.example/"))
        browser.pin(fourth)
        browser.newFolder(holding: tabs[0], named: "Work")
        let work = try #require(browser.pins.folders(in: Space.firstID).first)
        browser.file(tabs[1], into: work.id)
        browser.file(fourth, into: work.id)
        #expect(browser.pinFolder(work.id)?.rows.map(\.tab) == [tabs[0], tabs[1], fourth])
        #expect(browser.pinPlaces.map(\.id) == [work.id, tabs[2].pin].compactMap { $0 })
        browser.file(tabs[0], into: nil)
        #expect(browser.pinPlaces.map(\.id) == [work.id, tabs[0].pin, tabs[2].pin].compactMap { $0 })
        browser.file(tabs[2], into: UUID())
        #expect(browser.pinDef(of: tabs[2])?.group == nil, "a folder gone meanwhile: left as it was")
    }

    /// A new folder from the only row of another folder stands where that row
    /// stood: after the row before it, not ahead of it.
    @Test func aNewFolderFromAFoldersOnlyRowStaysInPlace() throws {
        let (browser, tabs) = try rows()
        browser.newFolder(holding: tabs[0], named: "A")
        browser.newFolder(holding: tabs[2], named: "B")
        browser.newFolder(holding: tabs[2], named: "N")
        let folders = browser.pins.folders(in: Space.firstID)
        let n = try #require(folders.last)
        #expect(n.name == "N")
        let a = try #require(folders.first)
        #expect(browser.pinPlaces.map(\.id).firstIndex(of: n.id) ?? 0 > browser.pinPlaces.map(\.id).firstIndex(of: tabs[1].pin ?? UUID()) ?? 0)
        #expect(browser.pinFolder(a.id)?.rows.map(\.tab) == [tabs[0]])
        #expect(browser.pinFolder(n.id)?.rows.map(\.tab) == [tabs[2]])
    }

    @Test func deletingAFolderKeepsItsPinsWhereItStood() throws {
        let (browser, tabs) = try rows()
        browser.newFolder(holding: tabs[1], named: "Work")
        let folder = try #require(browser.pins.folders(in: Space.firstID).first)
        browser.renameFolder(folder.id, to: "")
        #expect(browser.pins.folders(in: Space.firstID).first?.name == "New Folder", "a folder always has a name")
        browser.deleteFolder(folder.id)
        #expect(browser.pins.folders(in: Space.firstID).isEmpty)
        #expect(browser.pinPlaces.map(\.id) == tabs.compactMap(\.pin))
        #expect(browser.shownPins.allSatisfy { $0.def.group == nil })
    }

    @Test func aSquareOrAPinEverySpaceShowsGoesInNoFolder() throws {
        let (browser, tabs) = try rows()
        browser.editPin(tabs[0]) { $0.listed = nil }
        #expect(!browser.canFile(tabs[0]))
        browser.showEverywhere(tabs[1])
        #expect(!browser.canFile(tabs[1]))
        #expect(browser.canFile(tabs[2]))
    }

    @Test func foldersAreKeptAcrossALaunch() throws {
        let (browser, tabs) = try rows()
        browser.newFolder(holding: tabs[2], named: "Later")
        browser.tabChanged(tabs[2])
        Disk.drain()
        let again = launch()
        #expect(again.pins.folders(in: Space.firstID).map(\.name) == ["Later"])
        #expect(again.pinPlaces.count == 3)
    }

    /// Without a Mac to bring them, this device brings the bookmarks in as
    /// rows, each once: the top's in a folder named Bookmarks, a folder's in
    /// a folder of its name.
    @Test func bookmarksComeInOnceAsRowsInTheirFolders() throws {
        let browser = launch()
        let docs = Bookmark.site("Docs", try #require(URL(string: "https://docs.example/")))
        let news = Bookmark.site("News", try #require(URL(string: "https://news.example/")))
        let work = Bookmark.folder("Work", [docs])
        browser.bookmarks.adopt([work, Bookmark.site("Pinned", a), news])
        let first = try #require(browser.active)
        first.restore(url: a, title: "A")
        browser.pin(first)
        browser.bringBookmarks()
        let workFolder = try #require(browser.pinFolder(work.id))
        #expect(workFolder.folder.name == "Work")
        #expect(workFolder.rows.map(\.def.id) == [docs.id])
        let loose = try #require(browser.pinFolder(BookmarkPins.folderID))
        #expect(loose.folder.name == "Bookmarks")
        #expect(loose.rows.map(\.def.id) == [news.id], "the page pinned already isn't pinned twice")
        // Unpinned, it doesn't come back.
        browser.unpin(try #require(workFolder.rows.first?.tab))
        browser.bringBookmarks()
        #expect(!browser.shownPins.contains { $0.def.id == docs.id })
    }

    @Test func unpinningAPendingPagePreventsItsImport() throws {
        let browser = launch()
        browser.bookmarks.adopt([Bookmark.site("Pending", a)])
        let tab = try #require(browser.active)
        tab.restore(url: a, title: "Pending")
        browser.pin(tab)
        browser.unpin(tab)
        #expect(browser.pendingBookmarks.isEmpty)
        browser.bringBookmarks()
        #expect(browser.shownPins.isEmpty)
    }

    @Test func pendingPagesRemainReachableAndDeletedPinsStayGone() throws {
        let browser = launch()
        let docs = Bookmark.site("Docs", try #require(URL(string: "https://docs.example/")))
        browser.bookmarks.adopt([docs])
        #expect(browser.pendingBookmarks == [docs])
        let key = SyncItems.pinKey(Space.firstID.uuidString, docs.id)
        browser.bringBookmarks(entries: [key: SyncEntry(v: nil, t: 1, d: "mac")])
        #expect(browser.pendingBookmarks.isEmpty)
        #expect(browser.pins.folders(in: Space.firstID).isEmpty)
        #expect(browser.settings.broughtBookmarks == [docs.id])
        browser.bringBookmarks()
        #expect(browser.shownPins.isEmpty)
    }
}
