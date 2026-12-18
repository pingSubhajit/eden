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
        for space in Spaces.read(profile: profile.id) { Pins.forget(space.id) }
        Pins.forgetShared(of: profile.id)
        Spaces.write([], profile: profile.id)
        Store.settings.set(orderKept, forKey: "spaces.orderKept")
        Store.settings.removeObject(forKey: Sync.foldersKey(profile.id))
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
}
