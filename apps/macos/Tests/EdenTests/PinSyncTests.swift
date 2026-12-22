import EdenCore
import EdenCoreTesting
import XCTest
@testable import Eden

/// The Mac's own profile stores, with a fetch between each batch of items.
@MainActor
final class PinSyncTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "pin-sync-\(getpid())", 1)
        super.setUp()
    }

    private let profile = Profile(id: UUID(), name: "Work", home: UUID())
    private let server = SimulatedServer()
    private lazy var scope = ProfileScope(profile: profile)
    private lazy var sync = CloudSync(transport: SimulatedTransport(server: server), device: "mac",
                                      store: SQLiteReplicaStore(url: Store.file("\(profile.id).sqlite")))
    private var home: Space { Space(id: profile.home, name: "Home", colour: 0, profile: profile.id) }
    private var orderKept: Bool?

    override func setUp() async throws {
        orderKept = Store.settings.object(forKey: "spaces.orderKept") as? Bool
        Spaces.write([home], profile: profile.id)
        scope.history.flush()
        sync.scopes = [scope]
        await sync.start()
    }

    override func tearDown() async throws {
        sync.stop(forgetting: true)
        Session.erase(space: home.id)
        for space in Spaces.read(profile: profile.id) { Pins.forget(space.id) }
        Pins.forgetShared(of: profile.id)
        Spaces.write([], profile: profile.id)
        Store.settings.set(orderKept, forKey: "spaces.orderKept")
        Store.settings.removeObject(forKey: Sync.foldersKey(profile.id))
        Store.settings.removeObject(forKey: scope.looksKey)
        Disk.drain()
    }

    private func full(_ key: String) -> String { Replica.full(scope.name, key) }

    private func receive(_ items: [String: String]) async {
        for (key, text) in items {
            let entry = SyncEntry(v: text, t: Date().timeIntervalSince1970, d: "phone")
            _ = server.save(full(key), entry, over: server.item(full(key))?.tag)
        }
        await sync.refresh()
    }

    func testLiveFoldersStayLocalThroughSyncAndRecovery() throws {
        let feed = try XCTUnwrap(URL(string: "https://local.example/rss"))
        let post = FeedItem(id: UUID(), title: "For this Mac", link: feed.appendingPathComponent("story"))
        let live = TabGroup(id: UUID(), name: "My feed", collapsed: false, feed: feed, items: [post])
        let work = TabGroup(id: UUID(), name: "Work", collapsed: false)
        Pins.setGroups(home.id, [work, live], from: nil)
        let localKey = SyncItems.folderKey(home.id.uuidString, live.id)
        let remote = UUID()
        let remoteKey = SyncItems.folderKey(home.id.uuidString, remote)
        let order = SyncItems.foldersOrder(home.id.uuidString)
        let out = Sync.items(of: profile.id, spaces: [home], base: [:])
        XCTAssertNil(out[localKey])
        XCTAssertEqual(out[order], SyncMerge.text([work.id.uuidString]))
        XCTAssertFalse(out.values.contains { $0.contains("local.example") || $0.contains("For this Mac") })

        // The other device has a stale folder id, a pin in it, and extra
        // fields on its own folder which must never trigger a fetch.
        let row = PinDef(id: UUID(), letter: "A", home: "https://a.example/", title: "A", listed: true, group: live.id)
        var other = SyncItems.spaces([home])
        other.merge(SyncItems.pins(bySpace: [home.id: [row]], shared: [], base: [:])) { a, _ in a }
        other[localKey] = #"{"name":"Old"}"#
        other[remoteKey] = #"{"name":"Remote","feed":"https://remote.example/rss","items":[]}"#
        other[order] = SyncMerge.text([live.id.uuidString, remote.uuidString])
        for owned in [false, true] {
            Sync.apply(other, to: profile, foldersOwned: owned)
            XCTAssertEqual(Pins.groups(home.id).filter(\.isLive), [live])
            XCTAssertEqual(Pins.groups(home.id).first { $0.id == remote }?.isLive, false)
            XCTAssertEqual(Pins.defs(home.id).map(\.id), [row.id])
            XCTAssertNil(Pins.defs(home.id).first?.group)
        }
        Sync.takeInFolders(other, to: profile)
        XCTAssertEqual(Pins.groups(home.id).filter(\.isLive), [live])
        XCTAssertNil(Pins.defs(home.id).first?.group)
        let sent = Sync.items(of: profile.id, spaces: [home], base: other)
        XCTAssertNil(sent[localKey])
        XCTAssertNil(sent[SyncItems.pinFolderKey(row.id)])
        XCTAssertEqual(sent[order], SyncMerge.text([remote.uuidString]))

        let key = "sync.recovered.folders"
        let own = key + "." + profile.id.uuidString
        let prior = Store.settings.string(forKey: key), priorOwn = Store.settings.string(forKey: own)
        defer {
            Store.settings.set(prior, forKey: key)
            Store.settings.set(priorOwn, forKey: own)
        }
        Backups.Recovery.folders.record()
        let deletion = SyncEntry(v: nil, t: 1, d: "phone")
        _ = scope.snapshot(agreed: [:], entries: [localKey: deletion, remoteKey: deletion])
        XCTAssertEqual(Pins.groups(home.id), [live])
        Disk.drain()
        Pins.readGroups()
        XCTAssertEqual(Pins.groups(home.id), [live])
    }

    func testAMovedFeedCannotBeRecreatedByAStaleFolderOrPin() throws {
        let other = UUID()
        defer { Pins.forget(other) }
        let feed = try XCTUnwrap(URL(string: "https://local.example/rss"))
        let live = TabGroup(id: UUID(), name: "News", collapsed: false, feed: feed, items: [])
        let stale = TabGroup(id: live.id, name: "Old", collapsed: true)
        let row = PinDef(id: UUID(), letter: "A", home: "https://a.example/", title: "A", listed: true, group: live.id)
        Pins.adopt([other: [row]], in: [other], shared: [], profile: profile.id, groups: [other: [stale]])
        Pins.setGroups(other, [live], from: nil)
        XCTAssertNil(Pins.defs(other).first?.group)
        Pins.adopt([home.id: [row]], in: [home.id, other], shared: [], profile: profile.id, groups: [home.id: [stale]])
        XCTAssertTrue(Pins.groups(home.id).isEmpty)
        XCTAssertEqual(Pins.groups(other), [live])
        XCTAssertEqual(Pins.defs(home.id).map(\.id), [row.id])
        XCTAssertNil(Pins.defs(home.id).first?.group)
    }

    func testGradientBeforeItsSpaceSurvivesThenClearsOnAnotherPass() async throws {
        let space = Space(id: UUID(), name: "Away", colour: 2, profile: profile.id)
        let gradient = SpaceGradient(colours: ["#BB3333", "#99CC99"], angle: 225, grain: true)
        let key = SyncItems.gradientKey(space.id), strength = SyncItems.strengthKey(space.id)
        let text = try XCTUnwrap(SyncMerge.text(gradient))
        await receive([key: text, strength: #""rich""#])
        await sync.refresh()
        XCTAssertEqual(server.value(full(key)), text)
        XCTAssertEqual(server.value(full(strength)), #""rich""#)
        await receive(SyncItems.spaces([home, space]))
        let saved = try XCTUnwrap(Spaces.read(profile: profile.id).first { $0.id == space.id })
        XCTAssertEqual(saved.gradient, gradient)
        XCTAssertEqual(saved.strength, .rich)
        Spaces.write([home, space], profile: profile.id)
        await sync.refresh()
        XCTAssertNil(server.value(full(key)))
        XCTAssertNil(server.value(full(strength)))
        XCTAssertEqual(Spaces.read(profile: profile.id).last, space)
    }

    func testUpgradeTakesInAnAlreadyCarriedLookOnlyOnce() throws {
        var coloured = home
        coloured.gradient = SpaceGradient.presets[0].gradient
        coloured.strength = .bold
        let agreed = SyncItems.spaces([coloured])
        let key = SyncItems.gradientKey(home.id)
        Store.settings.removeObject(forKey: scope.looksKey)
        XCTAssertEqual(scope.snapshot(agreed: agreed)[key], agreed[key])
        XCTAssertEqual(Spaces.read(profile: profile.id), [coloured])
        Spaces.write([home], profile: profile.id)
        XCTAssertNil(scope.snapshot(agreed: agreed)[key])
        XCTAssertTrue(scope.owns(key, try XCTUnwrap(agreed[key])))
    }

    func testPinsWaitForTheirSpaceThenFollowItsDeletion() async {
        let space = Space(id: UUID(), name: "Renamed", colour: 1, profile: profile.id)
        let rows = ["B", "A"].map {
            PinDef(id: UUID(), letter: $0, home: "https://\($0).example/", title: "Page \($0)", listed: true)
        }
        let items = SyncItems.pins(bySpace: [space.id: rows], shared: [], base: [:])
        await receive(items)
        await sync.refresh()
        XCTAssertTrue(Pins.defs(space.id).isEmpty)
        for (key, text) in items { XCTAssertEqual(server.value(full(key)), text, key) }

        await receive(SyncItems.spaces([home, space]))
        await sync.refresh()
        XCTAssertEqual(Pins.defs(space.id), rows)
        for key in items.keys { XCTAssertEqual(server.records[full(key)]?.entry.d, "phone", key) }

        Spaces.write([home], profile: profile.id)
        Pins.forget(space.id)
        await sync.refresh()
        for key in items.keys {
            XCTAssertEqual(server.records[full(key)]?.entry.d, "mac", key)
            XCTAssertNil(server.value(full(key)), key)
        }
    }

    func testOlderCopiesDoNotDeleteAgreedSpacesOrPinsAfterRestart() async throws {
        let first = PinDef(id: UUID(), letter: "A", home: "https://a.example/", title: "A")
        let second = PinDef(id: UUID(), letter: "B", home: "https://b.example/", title: "B")
        let extra = Space(id: UUID(), name: "Second", colour: 1, profile: profile.id)
        await receive(SyncItems.pins(bySpace: [home.id: [first]], shared: [], base: [:]))
        Disk.drain()
        let spaces = Store.file("spaces.json"), pins = Store.file("pins.json")
        let oldSpaces = try Data(contentsOf: spaces), oldPins = try Data(contentsOf: pins)
        var agreed = SyncItems.spaces([home, extra])
        agreed.merge(SyncItems.pins(bySpace: [home.id: [first, second]], shared: [], base: [:])) { a, _ in a }
        await receive(agreed)
        XCTAssertEqual(Pins.defs(home.id), [first, second])
        XCTAssertEqual(Spaces.read(profile: profile.id).map(\.id), [home.id, extra.id])
        Disk.drain()

        let prior = Store.settings.dictionaryRepresentation().filter { $0.key.hasPrefix("sync.recovered.") }
        defer {
            for key in Store.settings.dictionaryRepresentation().keys where key.hasPrefix("sync.recovered.") {
                Store.settings.removeObject(forKey: key)
            }
            for (key, value) in prior { Store.settings.set(value, forKey: key) }
        }
        // Both surviving copies predate the second pin and second space.
        let latest = Backups.folder.appendingPathComponent("latest")
        try oldSpaces.write(to: latest.appendingPathComponent("spaces.json"))
        try oldPins.write(to: latest.appendingPathComponent("pins.json"))
        try Data("{bad".utf8).write(to: spaces)
        try Data("{bad".utf8).write(to: pins)
        for _ in 0..<2 { // Read the repaired files again before sync runs.
            Pins.readPins()
            XCTAssertEqual(Pins.defs(home.id), [first])
            XCTAssertEqual(Spaces.read(profile: profile.id).map(\.id), [home.id])
        }

        await sync.refresh()
        await sync.refresh()
        Pins.readPins()
        XCTAssertEqual(Pins.defs(home.id), [first, second])
        XCTAssertEqual(Spaces.read(profile: profile.id).map(\.id), [home.id, extra.id])
        for key in agreed.keys { XCTAssertEqual(server.value(full(key)), agreed[key], key) }
        XCTAssertFalse(Backups.Recovery.spaces.pending(profile.id))
        XCTAssertFalse(Backups.Recovery.pins.pending(profile.id))
        XCTAssertTrue(Backups.Recovery.pins.pending(UUID()), "each profile recovers on its own pass")

        let bothSpaces = try Data(contentsOf: spaces), bothPins = try Data(contentsOf: pins)
        // Once repaired, an intentional removal is still a deletion.
        Pins.adopt([home.id: [first]], in: [home.id], shared: [], profile: profile.id)
        Spaces.write([home], profile: profile.id)
        await sync.refresh()
        XCTAssertNil(server.value(full(SyncItems.pinKey(home.id.uuidString, second.id))))
        XCTAssertNil(server.value(full(SyncItems.spaceKey(extra.id))))

        // Now only the pre-deletion files survive. Keep the new local pin,
        // but don't let the backup add the deleted pin or space again.
        Disk.drain()
        try bothSpaces.write(to: latest.appendingPathComponent("spaces.json"))
        try bothPins.write(to: latest.appendingPathComponent("pins.json"))
        try Data("{bad".utf8).write(to: spaces)
        try Data("{bad".utf8).write(to: pins)
        Pins.readPins()
        XCTAssertEqual(Spaces.read(profile: profile.id).map(\.id), [home.id, extra.id])
        XCTAssertEqual(Pins.defs(home.id), [first, second])
        let session = Store.file(SpaceSessionFile.name(for: extra.id, stem: "session"))
        Session.write(now: true, space: extra.id, Session.Shape(tabs: [], active: 0))
        XCTAssertTrue(FileManager.default.fileExists(atPath: session.path))
        let fresh = PinDef(id: UUID(), letter: "C", home: "https://c.example/", title: "C")
        Pins.adopt([home.id: [first, second, fresh]], in: [home.id], shared: [], profile: profile.id)
        await sync.refresh()
        await sync.refresh()
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.path))
        XCTAssertEqual(Pins.defs(home.id), [first, fresh])
        XCTAssertEqual(Spaces.read(profile: profile.id).map(\.id), [home.id])
        XCTAssertNil(server.value(full(SyncItems.pinKey(home.id.uuidString, second.id))))
        XCTAssertNil(server.value(full(SyncItems.spaceKey(extra.id))))
        XCTAssertNotNil(server.value(full(SyncItems.pinKey(home.id.uuidString, fresh.id))))
    }

    func testMissingPinsFileKeepsRows() async throws {
        try await rebuild(corrupt: false)
    }

    func testUnreadablePinsFileKeepsRows() async throws {
        try await rebuild(corrupt: true)
    }

    func testRebuiltSharedRowCanBecomeASquareBeforeSync() async throws {
        try await rebuild(corrupt: false) { $0[0].listed = nil }
    }

    func testRenameInTheSecondSessionSurvivesRecovery() async throws {
        try await rebuild(corrupt: false) { $0[0].name = "Plans" }
    }

    func testUnpinInTheSecondSessionSurvivesRecovery() async throws {
        try await rebuild(corrupt: false) { $0.removeAll() }
    }

    private func rebuild(corrupt: Bool, edit: ((inout [PinDef]) -> Void)? = nil) async throws {
        func pin(_ letter: String, listed: Bool? = true) -> PinDef {
            PinDef(id: UUID(), letter: letter, home: "https://\(letter).example/", title: letter, listed: listed)
        }
        let square = pin("S", listed: nil), row = pin("R"), older = pin("O"), shared = pin("A")
        let unpinned = pin("U"), changed = pin("C")
        let folder = PinFolder(name: "Work")
        var folded = pin("F")
        folded.group = folder.id
        let rows = [square, row, folded, older]
        var items = SyncItems.pins(bySpace: [home.id: rows + [unpinned, changed]], shared: [shared], base: [:])
        items.merge(SyncItems.pinFolders([home.id: [folder]])) { first, _ in first }
        await receive(items)
        XCTAssertEqual(Pins.defs(home.id), rows + [unpinned, changed])

        // Only one session remembers that the shared pin was a row.
        // The folded row has no tab at all.
        let second = Space(id: UUID(), name: "Second", colour: 0, profile: profile.id)
        Spaces.write([home, second], profile: profile.id)
        let copy = Session.Entry(url: shared.home, title: shared.title, pin: shared.letter, pinID: shared.id, listed: true)
        Session.write(now: true, space: second.id, .init(tabs: [copy], active: 0))
        defer { Session.erase(space: second.id) }
        let tabs = [shared, square, row, older, unpinned, changed].map {
            Session.Entry(url: $0.home, title: $0.title, pin: $0.letter, pinID: $0.id,
                          listed: $0.id == older.id || $0.id == shared.id ? nil : $0.listed)
        }
        Session.write(now: true, space: home.id, .init(tabs: tabs, active: 0))
        Disk.drain()
        let file = Store.file("pins.json")
        let before = try Data(contentsOf: file)
        let settings = Store.settings.dictionaryRepresentation().filter {
            $0.key.hasPrefix("sync.folders.") || $0.key.hasPrefix("sync.rebuiltPins.")
        }
        defer {
            Disk.drain()
            try? before.write(to: file, options: .atomic)
            Pins.readPins()
            for key in Store.settings.dictionaryRepresentation().keys
                where key.hasPrefix("sync.folders.") || key.hasPrefix("sync.rebuiltPins.") {
                Store.settings.removeObject(forKey: key)
            }
            for (key, value) in settings { Store.settings.set(value, forKey: key) }
        }
        // Exercise the session fallback on a machine without a local copy.
        // When one survives, it already knows which rows were shared.
        try FileManager.default.removeItem(at: Backups.folder)
        if corrupt { try Data("{bad".utf8).write(to: file) }
        else { try FileManager.default.removeItem(at: file) }
        Pins.readPins()
        Disk.drain()
        Pins.readPins() // Another launch before sync gets a turn.
        XCTAssertEqual(Pins.def(row.id)?.listed, true)
        XCTAssertNil(Pins.def(square.id)?.listed)

        // Edits made after the rebuild but before the next pass count.
        var madeSquare = changed
        madeSquare.listed = nil
        let mine = Pins.defs(home.id).filter { $0.id != unpinned.id && $0.id != changed.id }
        Pins.adopt([home.id: mine + [madeSquare]], in: [home.id], shared: [], profile: profile.id)
        var expectedShared = [shared]
        if let edit {
            // Edit the row in the newer session, then quit
            // before sync. The older session never knew it was a row.
            XCTAssertEqual(Pins.defs(second.id).first?.listed, true)
            edit(&expectedShared)
            Pins.adopt([second.id: expectedShared], in: [second.id], shared: [], profile: profile.id)
            Disk.drain()
            Pins.readPins()
        }
        await sync.refresh()
        await sync.refresh()
        XCTAssertEqual(Pins.defs(home.id), rows + [madeSquare])
        XCTAssertTrue(Pins.defs(second.id).isEmpty)
        XCTAssertEqual(Pins.shared(profile.id), expectedShared)
        let restored = SyncItems.pins(bySpace: [home.id: rows + [madeSquare]], shared: expectedShared, base: items)
        for key in items.keys {
            let text = SyncItems.isPinFolderItem(key) ? items[key] : restored[key]
            XCTAssertEqual(server.value(full(key)), text, key)
        }

        // A deliberate change to a square, rename and unpin still travel.
        var edited = row
        edited.listed = nil
        edited.name = "Changed"
        Pins.adopt([home.id: [square, edited, folded]], in: [home.id], shared: [], profile: profile.id)
        await sync.refresh()
        let expected = SyncItems.pins(bySpace: [home.id: [square, edited, folded]], shared: [], base: items)
        for key in items.keys where !SyncItems.isPinFolderItem(key) {
            XCTAssertEqual(server.value(full(key)), expected[key], key)
        }
    }
}
