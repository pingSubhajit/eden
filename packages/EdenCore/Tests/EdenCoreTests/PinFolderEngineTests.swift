import EdenCoreTesting
import XCTest
@testable import EdenCore

/// A device whose scope holds its folders as the Mac's ProfileScope and the
/// iPhone's PersonalScope do (PinFolderSync): the same calls in the same
/// order, over stores in memory.
@MainActor
private final class FolderDevice: SyncScope {
    final class Clock { var now: Double = 0 }

    let name = "profile-x"
    var isReady = true
    var spaces: [Space]
    var pins: [UUID: [PinDef]] = [:]
    var folders: [UUID: [PinFolder]] = [:]
    var kept: String?
    var applies = 0
    var fingerprintWrites = 0
    var whileApplying: (() -> Void)?
    /// Pins wait on their space, as the iPhone's do: the Mac speaks for a
    /// pin before its space, which is no matter of the folders'.
    var pinsWaitOnSpace = true

    let transport: SimulatedTransport
    let store: TestStore
    let sync: CloudSync
    let clock = Clock()
    private var step = PinFolderSync(agreed: [:], kept: nil)
    private var tookIn = false
    private var agreedSpaces: Set<String> = []
    private var lastAgreed: [String: String] = [:]

    init(_ id: String, server: SimulatedServer, spaces: [Space], folder: URL) {
        self.spaces = spaces
        transport = SimulatedTransport(server: server)
        store = TestStore(url: folder.appendingPathComponent("\(id).sqlite"))
        let clock = self.clock
        sync = CloudSync(transport: transport, device: id, store: store, clock: { Date(timeIntervalSince1970: clock.now) })
        sync.scopes = [self]
    }

    var held: [String: String] {
        var out = SyncItems.spaces(spaces)
        out.merge(SyncItems.pins(bySpace: pins.filter { id, _ in spaces.contains { $0.id == id } }, shared: [], base: lastAgreed)) { a, _ in a }
        out.merge(SyncItems.pinFolders(folders.filter { id, _ in spaces.contains { $0.id == id } })) { a, _ in a }
        return out
    }

    func snapshot(agreed: [String: String]) -> [String: String] {
        step = PinFolderSync(agreed: agreed, kept: kept)
        tookIn = false
        lastAgreed = agreed
        agreedSpaces = Set(agreed.keys.compactMap { $0.hasPrefix("space:") ? String($0.dropFirst(6)) : nil })
        return step.snapshot(held, agreed: agreed)
    }

    func owns(_ key: String, _ text: String) -> Bool {
        if SyncItems.isPinFolderItem(key) { return step.owns(key, text) }
        if pinsWaitOnSpace, key.hasPrefix("pin:") || key.hasPrefix("order:pins:") {
            let parts = key.split(separator: ":").map(String.init)
            let space = key.hasPrefix("pin:") ? parts[1] : parts[2]
            guard agreedSpaces.contains(space) else { return false }
        }
        return SyncItems.understood(key, text)
    }

    func apply(_ live: [String: String]) {
        if !step.inStep { tookIn = true }
        take(live, owned: step.inStep)
        whileApplying?()
    }

    private func take(_ live: [String: String], owned: Bool) {
        applies += 1
        spaces = SyncItems.applySpaces(live, to: spaces, profile: Space.personalProfileID, home: spaces.first?.id ?? UUID())
        let ids = spaces.map(\.id)
        let given = SyncItems.applyPins(live, spaces: ids, local: pins, localShared: [])
        var newFolders = SyncItems.applyPinFolders(live, spaces: ids, local: folders)
        var bySpace = given.bySpace
        if !owned {
            (newFolders, bySpace) = SyncItems.keepingOwnFolders(given: newFolders, pins: bySpace, local: folders, localPins: pins)
        }
        folders = newFolders
        pins = bySpace
    }

    func settled(_ live: [String: String]) {
        if !step.inStep, !tookIn {
            applies += 1
            let taken = SyncItems.takeInFolders(live, spaces: spaces.map(\.id), local: folders, localPins: pins)
            folders = taken.folders
            pins = taken.pins
        }
        let fingerprint = PinFolderSync.digest(live)
        if kept != fingerprint {
            kept = fingerprint
            fingerprintWrites += 1
        }
    }

    func persist() {}

    func pass(at now: Double) async {
        clock.now = now
        await sync.refresh()
    }
}

/// The folders through the real sync engine (CloudSync over the simulated
/// server): devices in step send and take in nothing more once they agree;
/// a projection left unfinished keeps an edit made since; what this build
/// can't read is carried; folders deleted at once go everywhere; and items
/// arriving one by one in any order are never deleted or rewritten by the
/// device taking them in, which ends holding what was sent.
@MainActor
final class PinFolderEngineTests: XCTestCase {
    private var folder: URL!
    private let space = Space(id: UUID(), name: "Home", colour: 1)

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("folders-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func row(_ letter: String, in group: UUID? = nil) -> PinDef {
        PinDef(id: UUID(), letter: letter, home: "https://\(letter.lowercased()).example/", title: letter, listed: true, group: group)
    }

    private func key(_ item: String) -> String { "profile-x/" + item }

    func testTwoDevicesAgreeAndThenSendAndTakeInNothing() async {
        let server = SimulatedServer()
        let work = PinFolder(name: "Work", colour: "sage")
        let mac = FolderDevice("mac", server: server, spaces: [space], folder: folder)
        mac.folders = [space.id: [work]]
        mac.pins = [space.id: [row("M", in: work.id), row("C")]]
        let phone = FolderDevice("phone", server: server, spaces: [space], folder: folder)
        for time in 0..<3 {
            await mac.pass(at: 1000 + Double(time))
            await phone.pass(at: 1000.5 + Double(time))
        }
        XCTAssertEqual(phone.folders[space.id]?.map(\.id), [work.id])
        XCTAssertEqual(phone.pins[space.id]?.map(\.group), [work.id, nil])
        let saves = server.saves
        let counts = [mac.applies, mac.fingerprintWrites, phone.applies, phone.fingerprintWrites]
        for time in 0..<4 {
            await mac.pass(at: 2000 + Double(time))
            await phone.pass(at: 2000.5 + Double(time))
        }
        XCTAssertEqual(server.saves, saves, "nothing sent again")
        XCTAssertEqual([mac.applies, mac.fingerprintWrites, phone.applies, phone.fingerprintWrites], counts,
                       "nothing taken in again, no fingerprint written again")
    }

    /// A projection cut short by a crash, finished at the next launch, then a
    /// folder renamed before the first pass: the rename is kept and sent.
    func testARenameAfterAnUnfinishedProjectionIsKeptAndSent() async throws {
        let server = SimulatedServer()
        let work = PinFolder(name: "Work")
        let mac = FolderDevice("mac", server: server, spaces: [space], folder: folder)
        mac.folders = [space.id: [work]]
        mac.pins = [space.id: [row("M", in: work.id)]]
        let other = FolderDevice("other", server: server, spaces: [space], folder: folder)
        for time in 0..<3 {
            await mac.pass(at: 1000 + Double(time))
            await other.pass(at: 1000.5 + Double(time))
        }
        other.folders[space.id]?.append(PinFolder(name: "Made"))
        await other.pass(at: 1010)

        var crashed: Replica?
        let keptBefore = mac.kept
        mac.whileApplying = { crashed = mac.store.commits.last }
        await mac.pass(at: 1011)
        mac.sync.stop(forgetting: true)
        let journal = try XCTUnwrap(crashed)
        XCTAssertNotNil(journal.projecting["profile-x"])
        try SQLiteReplicaStore(url: folder.appendingPathComponent("mac.sqlite")).commit(journal)

        // Relaunched: its stores as they reached disk, the fingerprint as it
        // was before the pass that never ended; renamed before the first pass.
        let again = FolderDevice("mac", server: server, spaces: mac.spaces, folder: folder)
        again.folders = mac.folders
        again.pins = mac.pins
        again.kept = keptBefore
        again.folders[space.id]?[0].name = "Office"
        await again.pass(at: 1012)
        await again.pass(at: 1013)
        XCTAssertEqual(again.folders[space.id]?.first?.name, "Office", "the rename made here is kept")
        XCTAssertTrue(server.value(key(SyncItems.folderKey(space.id.uuidString, work.id)))?.contains("Office") == true, "and sent")
    }

    /// A projection cut short, then a pin added here before the next pass:
    /// kept and sent, whether the folders were in step or not, as taking
    /// the folders in at the end of a pass touches nothing else.
    func testAPinAddedAfterAnUnfinishedProjectionIsKeptInStepOrNot() async throws {
        for inStep in [true, false] {
            let server = SimulatedServer()
            let here = folder.appendingPathComponent(inStep ? "in" : "out")
            try FileManager.default.createDirectory(at: here, withIntermediateDirectories: true)
            let work = PinFolder(name: "Work")
            let mac = FolderDevice("mac", server: server, spaces: [space], folder: here)
            mac.folders = [space.id: [work]]
            mac.pins = [space.id: [row("M", in: work.id)]]
            let other = FolderDevice("other", server: server, spaces: [space], folder: here)
            for time in 0..<3 {
                await mac.pass(at: 1000 + Double(time))
                await other.pass(at: 1000.5 + Double(time))
            }
            other.pins[space.id]?.append(row("Q"))
            await other.pass(at: 1010)

            var crashed: Replica?
            let keptBefore = mac.kept
            mac.whileApplying = { crashed = mac.store.commits.last }
            await mac.pass(at: 1011)
            mac.sync.stop(forgetting: true)
            try SQLiteReplicaStore(url: here.appendingPathComponent("mac.sqlite")).commit(try XCTUnwrap(crashed))

            let again = FolderDevice("mac", server: server, spaces: mac.spaces, folder: here)
            again.folders = mac.folders
            again.pins = mac.pins
            again.kept = inStep ? keptBefore : nil
            let added = row("N")
            again.pins[space.id]?.append(added)
            await again.pass(at: 1012)
            await again.pass(at: 1013)
            XCTAssertEqual(again.pins[space.id]?.map(\.letter), ["M", "Q", "N"], "in step: \(inStep)")
            XCTAssertEqual(again.pins[space.id]?.first?.group, work.id, "in step: \(inStep)")
            XCTAssertNotNil(server.value(key(SyncItems.pinKey(space.id.uuidString, added.id))), "in step: \(inStep)")
        }
    }

    /// A square carried into a folder on the Mac, one edit sent as two
    /// items that come a page apart, the row's folder first: the device
    /// taking them in can't hold a square in a folder, so it doesn't speak
    /// for that item, and the row ends in the folder everywhere.
    func testASquareMovedIntoAFolderArrivingInTwoPagesStaysInIt() async {
        let server = SimulatedServer()
        let work = PinFolder(name: "Work")
        let mac = FolderDevice("mac", server: server, spaces: [space], folder: folder)
        let square = PinDef(id: UUID(), letter: "S", home: "https://s.example/", title: "S")
        mac.folders = [space.id: [work]]
        mac.pins = [space.id: [row("M", in: work.id), square]]
        let phone = FolderDevice("phone", server: server, spaces: [space], folder: folder)
        for time in 0..<3 {
            await mac.pass(at: 1000 + Double(time))
            await phone.pass(at: 1000.5 + Double(time))
        }
        XCTAssertEqual(phone.pins[space.id]?.map(\.group), [work.id, nil])
        let rowKey = key(SyncItems.pinFolderKey(square.id))
        let pinKey = key(SyncItems.pinKey(space.id.uuidString, square.id))
        _ = server.save(rowKey, SyncEntry(v: SyncMerge.text(work.id.uuidString), t: 2000, d: "mac"), over: nil)
        await phone.pass(at: 2001)
        let listed = SyncMerge.text(SyncedPin(letter: "S", home: square.home, name: nil, listed: true))
        _ = server.save(pinKey, SyncEntry(v: listed, t: 2000, d: "mac"), over: server.item(pinKey)?.tag)
        await phone.pass(at: 2002)
        await phone.pass(at: 2003)
        XCTAssertEqual(server.records[rowKey]?.entry.d, "mac", "not rewritten by the device taking it in")
        XCTAssertNotNil(server.value(rowKey), "not deleted everywhere")
        XCTAssertEqual(phone.pins[space.id]?.last?.group, work.id)
    }

    /// A newer Eden's folder, and a row put in it there: carried, the row
    /// still in it everywhere.
    func testAFolderThisBuildCantReadKeepsItsRows() async {
        let server = SimulatedServer()
        let mac = FolderDevice("mac", server: server, spaces: [space], folder: folder)
        let odd = UUID()
        let mail = row("M")
        mac.pins = [space.id: [mail]]
        await mac.pass(at: 1000)
        let folderKey = key(SyncItems.folderKey(space.id.uuidString, odd))
        let rowKey = key(SyncItems.pinFolderKey(mail.id))
        _ = server.save(folderKey, SyncEntry(v: #"{"title":{"text":"Newer"}}"#, t: 1001, d: "newer"), over: nil)
        _ = server.save(rowKey, SyncEntry(v: SyncMerge.text(odd.uuidString), t: 1001, d: "newer"), over: nil)
        for time in 0..<3 { await mac.pass(at: 1002 + Double(time)) }
        XCTAssertNotNil(server.value(folderKey), "the folder carried")
        XCTAssertNotNil(server.value(rowKey), "and the row still in it")
    }

    /// A newer Eden's pin in a folder: the row's folder carried with it.
    func testAPinThisBuildCantReadKeepsItsFolder() async {
        let server = SimulatedServer()
        let work = PinFolder(name: "Work")
        let mac = FolderDevice("mac", server: server, spaces: [space], folder: folder)
        mac.folders = [space.id: [work]]
        await mac.pass(at: 1000)
        let pin = UUID()
        let rowKey = key(SyncItems.pinFolderKey(pin))
        _ = server.save(key(SyncItems.pinKey(space.id.uuidString, pin)), SyncEntry(v: #"{"page":"https://x.example/"}"#, t: 1001,
                                                                                   d: "newer"), over: nil)
        _ = server.save(rowKey, SyncEntry(v: SyncMerge.text(work.id.uuidString), t: 1001, d: "newer"), over: nil)
        for time in 0..<3 { await mac.pass(at: 1002 + Double(time)) }
        XCTAssertNotNil(server.value(rowKey), "the row's folder carried with the pin")
    }

    /// Five folders deleted at once, a choice: gone on every device, their
    /// rows kept in none.
    func testFoldersDeletedAtOnceGoEverywhere() async {
        let server = SimulatedServer()
        let folders = (0..<5).map { PinFolder(name: "F\($0)") }
        let rows = folders.map { row("R\($0.name)", in: $0.id) }
        let mac = FolderDevice("mac", server: server, spaces: [space], folder: folder)
        mac.folders = [space.id: folders]
        mac.pins = [space.id: rows]
        let phone = FolderDevice("phone", server: server, spaces: [space], folder: folder)
        for time in 0..<3 {
            await mac.pass(at: 1000 + Double(time))
            await phone.pass(at: 1000.5 + Double(time))
        }
        XCTAssertEqual(phone.pins[space.id]?.compactMap(\.group).count, 5)
        mac.folders = [:]
        mac.pins[space.id] = rows.map { row in
            var row = row
            row.group = nil
            return row
        }
        await mac.pass(at: 1010)
        await phone.pass(at: 1011)
        phone.pins[space.id]?.append(row("Z"))
        await phone.pass(at: 1012)
        await mac.pass(at: 1013)
        XCTAssertTrue(phone.folders[space.id]?.isEmpty ?? true)
        XCTAssertTrue(mac.folders[space.id]?.isEmpty ?? true, "and not given back")
        XCTAssertEqual(phone.pins[space.id]?.compactMap(\.group).count, 0)
    }

    /// Every item arriving alone, in any order, then a folder's deletion and
    /// a row moved the same way: the device taking them in deletes and
    /// rewrites none but the folders' order, and ends holding what was sent.
    func testItemsArrivingInAnyOrderAreNeverDeletedOrRewritten() async {
        var generator = SystemRandomNumberGenerator()
        for round in 0..<40 {
            let server = SimulatedServer()
            let work = PinFolder(name: "Work"), news = PinFolder(name: "News", colour: "sky"), empty = PinFolder(name: "Empty")
            let rows = [row("A", in: work.id), row("B"), row("C", in: news.id), row("D", in: work.id)]
            var sent = SyncItems.spaces([space])
            sent.merge(SyncItems.pins(bySpace: [space.id: rows], shared: [], base: [:])) { a, _ in a }
            sent.merge(SyncItems.pinFolders([space.id: [work, news, empty]])) { a, _ in a }
            let here = folder.appendingPathComponent("r\(round)")
            try? FileManager.default.createDirectory(at: here, withIntermediateDirectories: true)
            let phone = FolderDevice("phone", server: server, spaces: [], folder: here)
            await phone.pass(at: 999)
            var now = 1000.0
            func check(_ label: String, groups: [PinDef], folders: [PinFolder]) {
                for (full, record) in server.records where SyncItems.isPinFolderItem(String(full.dropFirst("profile-x/".count))) {
                    guard !full.contains("folderorder:") else { continue }
                    XCTAssertEqual(record.entry.d, "mac", "round \(round) \(label): \(full) rewritten as \(String(describing: record.entry.v))")
                }
                XCTAssertEqual(Set(phone.folders[space.id]?.map(\.id) ?? []), Set(folders.map(\.id)), "round \(round) \(label)")
                let held = Dictionary(uniqueKeysWithValues: (phone.pins[space.id] ?? []).map { ($0.id, $0.group) })
                for def in groups { XCTAssertEqual(held[def.id] ?? nil, def.group, "round \(round) \(label): \(def.letter)") }
                XCTAssertEqual(held.count, groups.count, "round \(round) \(label)")
            }
            for item in sent.keys.shuffled(using: &generator) {
                _ = server.save(key(item), SyncEntry(v: sent[item], t: 1000, d: "mac"), over: nil)
                now += 1
                await phone.pass(at: now)
            }
            await phone.pass(at: now + 0.5)
            check("first", groups: rows, folders: [work, news, empty])

            // Work deleted, its rows at the top, and B moved into News.
            var after = rows.map { row -> PinDef in
                var row = row
                if row.group == work.id { row.group = nil }
                return row
            }
            after[1].group = news.id
            var next = SyncItems.spaces([space])
            next.merge(SyncItems.pins(bySpace: [space.id: after], shared: [], base: sent)) { a, _ in a }
            next.merge(SyncItems.pinFolders([space.id: [news, empty]])) { a, _ in a }
            for item in Set(sent.keys).union(next.keys).filter({ sent[$0] != next[$0] }).shuffled(using: &generator) {
                let full = key(item)
                _ = server.save(full, SyncEntry(v: next[item], t: now + 5000, d: "mac"), over: server.item(full)?.tag)
                now += 1
                await phone.pass(at: now)
            }
            await phone.pass(at: now + 0.5)
            check("after", groups: after, folders: [news, empty])
        }
    }
}
