import EdenCore
import Foundation
import Testing
@testable import Eden

/// An iPhone that synced before it kept spaces and pins, taking them over
/// (Syncing's SyncOwnership): through the real engine and its replica on
/// disk, against iCloud in memory. The release gate: nothing the Mac has is
/// edited or deleted by the upgrade, and the iPhone ends up holding it.
@MainActor
struct SyncOwnershipTests {
    private let folder: URL
    private let defaults: UserDefaults
    private let server = SimulatedServer()

    private let home = Space(id: Space.firstID, name: "Home", colour: 1, icon: "house")
    private let work = Space(id: UUID(), name: "Work", colour: 2, icon: "terminal", sharesSignIns: false)
    private let reading = PinFolder(name: "Reading", colour: "sage")
    private let later = PinFolder(name: "Later")
    private let mail: PinDef
    private let news = PinDef(id: UUID(), letter: "N", home: "https://news.example/", title: "News", listed: true)
    private let docs = PinDef(id: UUID(), letter: "D", home: "https://docs.example/", title: "Docs")
    private let notes = PinDef(id: UUID(), letter: "N", home: "https://notes.example/", title: "Notes")

    init() throws {
        mail = PinDef(id: UUID(), letter: "M", home: "https://mail.example/", title: "Mail", listed: true, group: reading.id)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-ownership-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "eden-ownership-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    /// A scope that holds what it is given, of what it keeps: the Mac, or an
    /// iPhone from before spaces.
    private final class Held: SyncScope {
        let name: String
        var items: [String: String]
        let keeps: (String) -> Bool
        var isReady: Bool { true }

        init(_ name: String, _ items: [String: String] = [:], keeps: @escaping (String) -> Bool = { _ in true }) {
            self.name = name
            self.items = items
            self.keeps = keeps
        }

        func snapshot(agreed: [String: String]) -> [String: String] { items }
        func owns(_ key: String, _ text: String) -> Bool { keeps(key) }
        func apply(_ live: [String: String]) { items = live.filter { keeps($0.key) } }
        func persist() {}
    }

    /// One device's sync pass, with its replica in `file`.
    @discardableResult
    private func sync(_ scopes: [SyncScope], as device: String, replica file: String) async -> CloudSync {
        let cloud = CloudSync(transport: SimulatedTransport(server: server), device: device,
                              store: SQLiteReplicaStore(url: folder.appendingPathComponent(file)))
        cloud.scopes = scopes
        await cloud.start()
        await cloud.refresh()
        return cloud
    }

    private var macPersonal: [String: String] {
        var items = SyncItems.spaces([work, home])
        items.merge(SyncItems.pins(bySpace: [home.id: [news, mail], work.id: [docs]], shared: [notes], base: [:])) { a, _ in a }
        items.merge(SyncItems.pinFolders([home.id: [reading, later]])) { a, _ in a }
        items.merge(SyncItems.bookmarks([Bookmark(id: news.id, title: news.title, url: news.home, children: nil)])) { a, _ in a }
        return items
    }

    /// A Mac that last sent its tabs long ago.
    private let macApp: [String: String] = {
        var items = ["set:spaces": "true", "set:pins.list": "true", "set:pins.home": "false",
                     "set:search.engine": "\"kagi\"", "set:look": "\"dark\""]
        items.merge(SyncItems.tabs(DeviceTabs(device: "mac", name: "Mac", kind: .mac, tabs: [], at: 1))) { a, _ in a }
        return items
    }()

    /// The Mac's items on the server, and an iPhone from before spaces that
    /// synced them: its own settings and bookmarks kept, as that build kept
    /// them, the rest carried; its replica left on disk.
    private func upgradeFrom(extra: Bookmark? = nil, duplicate: Bool = false) async {
        var personal = macPersonal
        if let extra {
            let roots = SyncItems.applyBookmarks(personal)
            var extras = [extra]
            if duplicate { extras.append(Bookmark(title: "Copy", url: extra.url, children: nil)) }
            personal.merge(SyncItems.bookmarks(roots + extras)) { _, new in new }
        }
        let mac = await sync([Held("app", macApp), Held(Syncing.personal, personal)], as: "mac", replica: "mac.sqlite")
        _ = mac.stop(forgetting: false)
        let oldSettings: Set<String> = ["set:search.engine", "set:search.custom", "set:shield"]
        let mine = Settings(store: defaults).syncItems.filter { oldSettings.contains($0.key) }
        let oldApp = Held("app", mine, keeps: { oldSettings.contains($0) })
        let oldPersonal = Held(Syncing.personal, keeps: { $0.hasPrefix("bm:") || $0.hasPrefix("kids:") })
        let old = await sync([oldApp, oldPersonal], as: "iphone", replica: "iphone.sqlite")
        _ = old.stop(forgetting: false)
        // What it applied, in its files.
        Settings(store: defaults).applySynced(oldApp.items)
        BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")).adopt(SyncItems.applyBookmarks(oldPersonal.items))
        Disk.drain()
    }

    /// This build's browser over the iPhone's folder, as the old one left it.
    private func browser(pins file: String = "pins.json") -> Browser {
        let settings = Settings(store: defaults)
        return Browser(history: History(file: "history-\(UUID().uuidString).json", read: { _ in nil }),
                       bookmarks: BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")),
                       settings: settings, curtain: Curtain(file: folder.appendingPathComponent("hidden.json")),
                       library: SpaceLibrary(file: folder.appendingPathComponent("spaces.json"), store: defaults),
                       pins: PinStore(file: folder.appendingPathComponent(file), store: defaults),
                       stores: WebsiteStores(settings: defaults),
                       sessionFile: folder.appendingPathComponent("tabs.json"))
    }

    /// This build syncing, as the app does once its history has read its
    /// file. The scopes hold their Syncing unowned, as the app's Syncing holds
    /// them through its engine: it is kept with them here.
    private func upgraded(_ browser: Browser) async -> (cloud: CloudSync, syncing: Syncing) {
        for _ in 0..<500 where !browser.history.isLoaded { try? await Task.sleep(for: .milliseconds(10)) }
        let syncing = Syncing(browser: browser)
        browser.sync = syncing
        let cloud = await sync([AppScope(syncing: syncing, browser: browser), ProfileScope(browser: browser)],
                               as: "iphone", replica: "iphone.sqlite")
        return (cloud, syncing)
    }

    /// What is on the server, its tabs items (written by each device for
    /// itself) left out.
    private var held: [String: SyncEntry] {
        server.records.filter { !$0.key.contains("/tabs:") }.mapValues(\.entry)
    }

    @Test func adoptingLooksKeepsOfflineChoicesAndWaitsForTheirSpace() throws {
        let browser = browser()
        let scope = ProfileScope(browser: browser)
        browser.settings.setOwnership(SyncOwnership.version, of: scope.name)
        var coloured = home
        coloured.chooseLook(.preset(0))
        coloured.setStrength(.bold)
        var other = work
        other.chooseLook(.preset(2))
        let agreed = SyncItems.spaces([coloured, other])
        browser.library.adopt([coloured, work])
        browser.library.edit(home.id) { $0.chooseLook(.none) }
        let items = scope.snapshot(agreed: agreed)
        #expect(items[SyncItems.gradientKey(home.id)] == nil)
        #expect(items[SyncItems.strengthKey(home.id)] == nil)
        #expect(browser.library.space(work.id)?.gradient == other.gradient)
        let key = SyncItems.gradientKey(work.id)
        let text = try #require(agreed[key])
        #expect(scope.owns(key, text))
        _ = scope.snapshot(agreed: [key: text])
        #expect(!scope.owns(key, text))
    }

    @Test func aGradientSentFromThePhoneCanBeClearedThere() async throws {
        await upgradeFrom()
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        browser.library.edit(work.id) { space in
            space.chooseLook(.preset(3))
            space.gradient?.grain = true
            space.gradient?.angle = 270
            space.setStrength(.vivid)
        }
        await cloud.refresh()
        let gradient = Syncing.personal + "/" + SyncItems.gradientKey(work.id)
        let strength = Syncing.personal + "/" + SyncItems.strengthKey(work.id)
        let text = try #require(server.value(gradient))
        #expect(SyncMerge.value(SpaceGradient.self, text) == browser.library.space(work.id)?.gradient)
        #expect(server.value(strength) != nil)
        browser.library.edit(work.id) { $0.chooseLook(.none) }
        await cloud.refresh()
        #expect(server.value(gradient) == nil)
        #expect(server.value(strength) == nil)
    }

    @Test func eachProfilesSpacesAndPinsUseTheirOwnScope() async throws {
        let personal = browser()
        personal.settings.usesSpaces = true
        let profiles = Profiles(personal: personal, file: folder.appendingPathComponent("profiles.json"))
        let profile = try #require(profiles.add("Work"))
        let owner = profiles.current
        let extra = owner.addSpace(named: "Team", sharesSignIns: true)
        owner.pins.add(docs, in: extra.id)
        personal.pins.add(news, in: Space.firstID)
        for _ in 0..<500 where !owner.history.isLoaded || !personal.history.isLoaded {
            try await Task.sleep(for: .milliseconds(10))
        }
        let syncing = Syncing(browser: personal)
        let cloud = await sync([AppScope(syncing: syncing, browser: personal),
                                ProfileScope(browser: personal), ProfileScope(browser: owner)],
                               as: "iphone", replica: "iphone.sqlite")
        defer { _ = cloud.stop(forgetting: false) }
        let mine = Syncing.personal + "/"
        let theirs = "profile-\(profile.id)/"
        let ownPin = SyncItems.pinKey(Space.firstID.uuidString, news.id)
        let otherPin = SyncItems.pinKey(extra.id.uuidString, docs.id)
        #expect(server.value(mine + ownPin) != nil)
        #expect(server.value(theirs + otherPin) != nil)
        #expect(server.value(mine + otherPin) == nil)
        #expect(server.value(theirs + ownPin) == nil)
        #expect(server.value(theirs + SyncItems.spaceKey(extra.id)) != nil)
        #expect(server.value(mine + SyncItems.spaceKey(extra.id)) == nil)
        #expect(owner.spaces.map(\.id) == [profile.home, extra.id])
        #expect(personal.spaces.map(\.id) == [Space.firstID])
    }

    @Test func suggestionsFollowTheEngineBothWays() async {
        let key = "set:search.suggest"
        let shortcut = Keyword(keyword: "ex", template: "https://example.org/?q=%s")
        let mac = Held("app", [key: "false", "set:search.engine": #""kagi""#,
                               "set:search.keywords": SyncMerge.text([shortcut]) ?? "[]"])
        let desktop = await sync([mac], as: "mac", replica: "mac.sqlite")
        let original = held["app/" + key]
        let phone = browser()
        #expect(phone.settings.suggestions)
        let (cloud, syncing) = await upgraded(phone)
        defer { withExtendedLifetime(syncing) {} }
        #expect(!phone.settings.suggestions && phone.settings.engine == .kagi)
        #expect(held["app/" + key] == original)
        #expect(phone.settings.keywords == [shortcut])
        phone.settings.keywords = []
        phone.settings.suggestions = true
        await cloud.refresh()
        await desktop.refresh()
        #expect(mac.items[key] == "true")
        #expect(mac.items["set:search.keywords"] == "[]")
        let future = #"[{"format":"newer"}]"#
        mac.items[Settings.keywordItem] = future
        mac.items[key] = "false"
        await desktop.refresh()
        await cloud.refresh()
        #expect(!phone.settings.suggestions && !Settings(store: defaults).suggestions)
        await cloud.refresh()
        await desktop.refresh()
        #expect(mac.items[Settings.keywordItem] == future)
    }

    @Test func aPhoneThatAlreadySyncedKeepsTheMacsSuggestionChoice() async {
        let key = "set:search.suggest"
        let mac = await sync([Held("app", [key: "true"])], as: "mac", replica: "mac.sqlite")
        _ = mac.stop(forgetting: false)
        let old = await sync([Held("app", keeps: { $0 != key })], as: "iphone", replica: "iphone.sqlite")
        _ = old.stop(forgetting: false)
        defaults.set(Data(#"{"suggestions":false}"#.utf8), forKey: "phone.options")
        let phone = browser()
        phone.settings.setOwnership(SyncOwnership.version, of: "app")
        #expect(!phone.settings.suggestions)
        let original = held["app/" + key]
        let (cloud, syncing) = await upgraded(phone)
        defer { withExtendedLifetime(syncing) {} }
        await cloud.refresh()
        #expect(phone.settings.suggestions && Settings(store: defaults).suggestions)
        #expect(held["app/" + key] == original)
    }

    @Test func aDeletionAfterTheLastFetchWinsOverCachedBookmarks() async throws {
        let site = Bookmark.site("Example", try #require(URL(string: "https://example.com/")))
        await upgradeFrom(extra: site, duplicate: true)
        // The Mac pinned and then unpinned the page while this phone was off.
        let key = Syncing.personal + "/" + SyncItems.pinKey(Space.firstID.uuidString, site.id)
        let deletion = SyncEntry(v: nil, t: Date().timeIntervalSince1970 - 60, d: "mac")
        _ = try server.save(key, deletion, over: nil).get()
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        await cloud.refresh()
        #expect(browser.pins.def(site.id) == nil)
        #expect(browser.pendingBookmarks.isEmpty)
        #expect(server.records[key]?.entry == deletion)
        #expect(browser.pins.catalog.pins(of: Space.firstID).map(\.id) == [news.id, mail.id])
    }

    @Test func aRetiredMacDoesNotHideAnUnmigratedBookmark() async throws {
        let site = Bookmark.site("Example", try #require(URL(string: "https://example.com/")))
        await upgradeFrom(extra: site)
        let browser = browser()
        #expect(browser.pendingBookmarks.contains(site))
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        await cloud.refresh()
        #expect(browser.pins.def(site.id)?.home == site.url)
        #expect(browser.pendingBookmarks.isEmpty)
        #expect(browser.pins.def(news.id)?.group == nil)
    }

    @Test func anUpgradeEditsAndDeletesNothingAndHoldsWhatTheMacHas() async throws {
        await upgradeFrom()
        let before = held
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)

        #expect(held == before, "nothing the Mac has edited, nothing deleted")
        #expect(!server.records.values.contains { $0.entry.v == nil })

        #expect(browser.library.spaces.map(\.id) == [work.id, Space.firstID], "the Mac's order, home moved")
        #expect(browser.library.space(Space.firstID)?.name == "Home")
        #expect(browser.library.space(work.id)?.sharesSignIns == false)
        #expect(browser.pins.catalog.pins(of: Space.firstID).map(\.id) == [news.id, mail.id])
        #expect(browser.pins.catalog.pins(of: Space.firstID).map(\.group) == [nil, reading.id], "in the Mac's folder")
        #expect(browser.pins.folders(in: Space.firstID).map(\.id) == [reading.id, later.id])
        #expect(browser.pins.folders(in: Space.firstID).first?.colour == "sage")
        #expect(browser.pins.catalog.pins(of: work.id).map(\.id) == [docs.id])
        #expect(browser.pins.shared.map(\.id) == [notes.id])
        #expect(browser.settings.usesSpaces)
        #expect(browser.shownPins.map(\.def.id).contains(notes.id))
        #expect(server.value("app/set:pins.list") == "true", "the switches it no longer has, carried for an Eden from before")
        #expect(browser.pins.folders(in: Space.firstID).allSatisfy { $0.id != BookmarkPins.folderID },
                "a Mac brings the bookmarks in itself")
        #expect(browser.settings.broughtBookmarks.count == 1, "noted, so they aren't brought here later")

        // And a second pass is as quiet.
        await cloud.refresh()
        #expect(held == before)
        withExtendedLifetime(syncing) {}
    }

    @Test func whatWasMadeHereBeforeTheFirstSyncIsKeptAndSent() async throws {
        await upgradeFrom()
        let before = held
        let browser = browser()
        let travel = browser.library.add(named: "Travel", icon: nil, colour: 0, sharesSignIns: true)
        browser.settings.usesSpaces = false
        _ = await upgraded(browser)

        #expect(!server.records.values.contains { $0.entry.v == nil }, "nothing deleted")
        let personal = Syncing.personal + "/"
        for (key, entry) in before where key != personal + SyncItems.spacesOrder && key != "app/set:spaces" {
            #expect(held[key] == entry, "\(key) untouched")
        }
        #expect(server.value(personal + SyncItems.spaceKey(travel.id)) != nil, "the space made here, sent")
        let order = server.value(personal + SyncItems.spacesOrder).flatMap { SyncMerge.value([String].self, $0) }
        #expect(order == [work.id, Space.firstID, travel.id].map(\.uuidString))
        #expect(server.value("app/set:spaces") == "false", "chosen here, so this device's choice")
        #expect(browser.library.spaces.map(\.id) == [work.id, Space.firstID, travel.id])
    }

    @Test func aPinsFileThatWontReadIsTakenOverAgainNotTakenForNothing() async throws {
        await upgradeFrom()
        let first = browser()
        _ = await upgraded(first)
        let before = held
        Disk.drain()
        try Data("{not json".utf8).write(to: folder.appendingPathComponent("pins.json"))

        let again = browser()
        #expect(again.pins.damaged)
        _ = await upgraded(again)
        #expect(held == before, "no pin deleted everywhere")
        #expect(again.pins.catalog.pins(of: Space.firstID).map(\.id) == [news.id, mail.id], "back from what was agreed")
        #expect(!again.pins.damaged)
    }

    @Test func aSpaceRecoveredAfterItsSyncedDeletionLosesItsOpenPages() throws {
        try SpacesFile.encode([home, work]).write(to: folder.appendingPathComponent("spaces.json"))
        Backups.Recovery.spaces.record(in: defaults)
        let again = browser()
        again.settings.usesSpaces = true
        again.enter(work.id)
        _ = again.newTab(url: URL(string: "https://work.example/"))
        Disk.drain()
        #expect(again.spaceID == work.id)
        #expect(again.tabs.contains { $0.owner == .space(work.id) })
        let scope = ProfileScope(browser: again)
        let deleted = SyncEntry(v: nil, t: Date().timeIntervalSince1970, d: "mac")
        _ = scope.snapshot(agreed: SyncItems.spaces([home]), entries: [SyncItems.spaceKey(work.id): deleted])
        #expect(again.spaceID == home.id)
        #expect(again.settings.currentSpace == home.id)
        #expect(!again.tabs.contains { $0.owner == .space(work.id) })
        #expect(again.library.space(work.id) == nil)
        let file = folder.appendingPathComponent(SpaceSessionFile.name(for: work.id, stem: "tabs"))
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func readableOlderCopiesStillNeedTheLastAgreementAfterRestart() async throws {
        await upgradeFrom()
        let first = browser()
        _ = await upgraded(first)
        let before = held
        Disk.drain()
        let spaces = folder.appendingPathComponent("spaces.json")
        let pins = folder.appendingPathComponent("pins.json")
        let folders = folder.appendingPathComponent(PinFoldersFile.name)
        for file in [spaces, pins, folders] { try Data("{bad".utf8).write(to: file) }
        let damaged = browser()
        #expect(damaged.library.damaged)
        #expect(damaged.pins.damaged)

        // This suite uses an isolated folder, outside Store's backup tree.
        // Leave the older copies there as recovery would, then relaunch
        // before this phone has had a chance to talk to iCloud.
        Disk.drain()
        try SpacesFile.encode([home]).write(to: spaces)
        try PinsFile.encode(PinCatalog(bySpace: [home.id: [news]])).write(to: pins)
        try PinFoldersFile.encode([home.id: [reading]]).write(to: folders)
        let again = browser()
        #expect(again.library.spaces.map(\.id) == [home.id])
        #expect(again.pins.catalog.pins(of: home.id).map(\.id) == [news.id])
        #expect(again.library.damaged)
        #expect(again.pins.damaged)
        _ = await upgraded(again)
        #expect(held == before, "an older copy deleted nothing")
        let restored = browser()
        #expect(!restored.library.damaged)
        #expect(!restored.pins.damaged)
        #expect(restored.library.spaces.map(\.id) == [work.id, home.id])
        #expect(restored.pins.catalog.pins(of: home.id).map(\.id) == [news.id, mail.id])
        #expect(restored.pins.catalog.pins(of: work.id).map(\.id) == [docs.id])
        #expect(restored.pins.shared.map(\.id) == [notes.id])
        #expect(restored.pins.folders(in: home.id).map(\.id) == [reading.id, later.id])
    }

    @Test func onceTakenOverAPinUnpinnedHereIsDeletedEverywhereAlone() async throws {
        await upgradeFrom()
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        let before = held
        let pin = try #require(browser.shownPins.first { $0.def.id == mail.id })
        browser.unpin(pin.tab)
        await cloud.refresh()
        let personal = Syncing.personal + "/"
        let gone = personal + SyncItems.pinKey(Space.firstID.uuidString, mail.id)
        #expect(server.value(gone) == nil)
        let itsFolder = personal + SyncItems.pinFolderKey(mail.id)
        #expect(server.value(itsFolder) == nil, "nor in its folder")
        for (key, entry) in before where key != gone && key != itsFolder && !key.hasPrefix(personal + "order:pins")
            && !key.hasPrefix(personal + "title:pin") {
            #expect(held[key] == entry, "\(key) untouched")
        }
    }

    @Test func aTakeOverWhoseFileDidntLandIsDoneAgainUntilItDoes() async throws {
        await upgradeFrom()
        // pins.json can't be written: a folder with something in it is there.
        let pinsFile = folder.appendingPathComponent("pins.json")
        try FileManager.default.createDirectory(at: pinsFile, withIntermediateDirectories: true)
        try Data().write(to: pinsFile.appendingPathComponent("in-the-way"))
        let before = held
        let first = browser()
        _ = await upgraded(first)
        #expect(first.settings.ownership(of: Syncing.personal) == 0, "not taken over while its file isn't on disk")
        #expect(held == before, "and nothing said for it meanwhile")

        try FileManager.default.removeItem(at: pinsFile)
        _ = await upgraded(first)
        #expect(first.settings.ownership(of: Syncing.personal) == SyncOwnership.version)
        Disk.drain()
        let kept = try PinsFile.decode(Data(contentsOf: pinsFile))
        #expect(kept.pins(of: Space.firstID).map(\.id) == [news.id, mail.id], "written, though nothing changed since")
        let relaunched = browser()
        _ = await upgraded(relaunched)
        #expect(held == before)
    }

    /// An iPhone that kept spaces and pins before folders synced carried the
    /// Mac's folders without holding them. This build holds them as they
    /// are, and only then speaks for them: none is read as deleted here.
    @Test func foldersCarriedBeforeAreHeldNotDeleted() async throws {
        let mac = await sync([Held("app", macApp), Held(Syncing.personal, macPersonal)], as: "mac", replica: "mac.sqlite")
        _ = mac.stop(forgetting: false)
        let oldApp = Held("app")
        let oldPersonal = Held(Syncing.personal, keeps: { !SyncItems.isPinFolderItem($0) })
        let old = await sync([oldApp, oldPersonal], as: "iphone", replica: "iphone.sqlite")
        _ = old.stop(forgetting: false)
        // What that build held, in its files, its spaces and pins its own.
        Settings(store: defaults).applySynced(oldApp.items)
        BookmarkStore(file: folder.appendingPathComponent("bookmarks.json")).adopt(SyncItems.applyBookmarks(oldPersonal.items))
        let library = SpaceLibrary(file: folder.appendingPathComponent("spaces.json"), store: defaults)
        library.adopt(SyncItems.applySpaces(oldPersonal.items, to: library.spaces, profile: Space.personalProfileID,
                                            home: Space.firstID))
        library.save()
        let ids = library.spaces.map(\.id)
        let pins = PinStore(file: folder.appendingPathComponent("pins.json"), store: defaults)
        let held = SyncItems.applyPins(oldPersonal.items, spaces: ids, local: [:], localShared: [])
        pins.adopt(held.bySpace, in: ids, shared: held.shared)
        pins.save()
        let settings = Settings(store: defaults)
        settings.setOwnership(SyncOwnership.version, of: Syncing.personal)
        settings.setOwnership(SyncOwnership.version, of: "app")
        Disk.drain()
        #expect(pins.folders.isEmpty)

        // Personal's items, where the folders are: the settings in "app"
        // this test leaves as the iPhone has them.
        let personal = Syncing.personal + "/"
        var heldHere: [String: SyncEntry] { self.held.filter { $0.key.hasPrefix(personal) } }
        let before = heldHere
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        #expect(heldHere == before, "no folder deleted, nothing edited")
        #expect(browser.pins.folders(in: Space.firstID).map(\.id) == [reading.id, later.id])
        #expect(browser.pins.catalog.pins(of: Space.firstID).map(\.group) == [nil, reading.id])
        #expect(browser.settings.foldersFingerprint(of: Syncing.personal) != nil, "its to speak for from now on")
        await cloud.refresh()
        #expect(heldHere == before)
    }

    /// A folders file that won't read is set aside and the folders taken
    /// over again from what every device agreed: none is deleted for it.
    @Test func aFoldersFileThatWontReadIsTakenOverAgainNotTakenForNothing() async throws {
        await upgradeFrom()
        let first = browser()
        _ = await upgraded(first)
        let before = held
        Disk.drain()
        try Data("{not json".utf8).write(to: folder.appendingPathComponent(PinFoldersFile.name))

        let again = browser()
        #expect(again.pins.damaged)
        _ = await upgraded(again)
        #expect(held == before, "no folder deleted everywhere")
        #expect(again.pins.folders(in: Space.firstID).map(\.id) == [reading.id, later.id], "back from what was agreed")
        #expect(!again.pins.damaged)
    }

    /// Once its own, a folder deleted here goes everywhere, its row kept.
    @Test func aFolderDeletedHereGoesEverywhereItsRowsKept() async throws {
        await upgradeFrom()
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        await cloud.refresh()
        browser.pins.adoptFolders([Space.firstID: [later]], in: [Space.firstID])
        browser.pins.edit(mail.id) { $0.group = nil }
        await cloud.refresh()
        let personal = Syncing.personal + "/"
        #expect(server.value(personal + SyncItems.folderKey(Space.firstID.uuidString, reading.id)) == nil)
        #expect(server.value(personal + SyncItems.pinFolderKey(mail.id)) == nil)
        #expect(server.value(personal + SyncItems.pinKey(Space.firstID.uuidString, mail.id)) != nil, "the row kept")
        #expect(server.value(personal + SyncItems.folderKey(Space.firstID.uuidString, later.id)) != nil)
    }

    @Test func aSpaceDeletedHereTakesItsPinsWithItEverywhere() async throws {
        await upgradeFrom()
        let browser = browser()
        let (cloud, syncing) = await upgraded(browser)
        defer { withExtendedLifetime(syncing) {} }
        browser.deleteSpace(work.id)
        await cloud.refresh()
        let personal = Syncing.personal + "/"
        #expect(server.value(personal + SyncItems.spaceKey(work.id)) == nil)
        #expect(server.value(personal + SyncItems.pinKey(work.id.uuidString, docs.id)) == nil, "its pin, deleted")
        #expect(server.value(personal + SyncItems.pinOrder(work.id.uuidString)) == nil, "and their order")
        #expect(server.value(personal + SyncItems.pinKey(Space.firstID.uuidString, mail.id)) != nil, "Personal's stay")
        #expect(server.value(personal + SyncItems.pinKey(SyncItems.sharedSpace, notes.id)) != nil, "and the shared ones")
    }
}
