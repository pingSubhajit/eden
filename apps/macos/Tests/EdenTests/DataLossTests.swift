import AppKit
import EdenCore
import XCTest
@testable import Eden

/// A damaged list must never become an empty list at the next save.
@MainActor
final class DataLossTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "data-loss-\(getpid())", 1)
        super.setUp()
    }

    private let files = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(Store.testing && Store.world != nil)
        Disk.drain()
        try files.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        try? files.removeItem(at: Backups.folder)
    }

    override func tearDown() {
        Disk.drain()
        if Store.testing, Store.world != nil { try? files.removeItem(at: Backups.folder) }
        super.tearDown()
    }

    private func entry(_ url: String) -> Session.Entry { Session.Entry(url: url, title: url) }

    private func row(_ count: Int) -> Session.Shape {
        Session.Shape(tabs: (0..<count).map { entry("https://site\($0).example/a/long/enough/path/to/make/the/file/grow") }, active: 0)
    }

    private func copies(_ sub: String) -> [String] {
        ((try? files.contentsOfDirectory(atPath: Backups.folder.appendingPathComponent(sub).path)) ?? []).sorted()
    }

    /// A full row written over by an empty one: the full one is kept twice,
    /// as the day's copy and as the one before it shrank.
    func testAFileReplacedIsKeptAndAShrinkIsKeptApart() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(30))
        XCTAssertTrue(copies("").filter { $0.first?.isNumber == true }.isEmpty, "nothing to keep before the first write")
        Session.write(now: true, space: space, row(31))
        let day = try XCTUnwrap(copies("").first { $0.first?.isNumber == true })
        let kept = Backups.folder.appendingPathComponent(day).appendingPathComponent("session-\(space.uuidString).json")
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: Data(contentsOf: kept)).tabs.count, 30)
        // The day's copy is the first of the day: later writes leave it.
        Session.write(now: true, space: space, row(32))
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: Data(contentsOf: kept)).tabs.count, 30)
        XCTAssertTrue(copies("shrunk").isEmpty)
        // Emptied: kept apart, whatever the day's copy holds.
        Session.write(now: true, space: space, Session.Shape(tabs: [], active: 0))
        let shrunk = copies("shrunk")
        XCTAssertEqual(shrunk.count, 1)
        XCTAssertTrue(shrunk[0].hasPrefix("session-\(space.uuidString)."))
        let before = try Data(contentsOf: Backups.folder.appendingPathComponent("shrunk").appendingPathComponent(shrunk[0]))
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: before).tabs.count, 32)
        XCTAssertEqual(Session.read(space: space).tabs.count, 0, "an empty row written on purpose still reads as empty")
    }

    /// A session file cut short (a disk full, a copy interrupted): set aside,
    /// and the newest kept copy that reads comes back, not an empty row.
    func testATruncatedSessionComesBackFromItsCopy() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(12))
        Session.write(now: true, space: space, row(13))
        let file = Store.file("session-\(space.uuidString).json")
        let whole = try Data(contentsOf: file)
        try whole.prefix(whole.count / 2).write(to: file)
        XCTAssertEqual(Session.read(space: space).tabs.count, 13, "what was last written, from Backups/latest")
        XCTAssertEqual(try JSONDecoder().decode(Session.Shape.self, from: Data(contentsOf: file)).tabs.count, 13,
                       "and put back in its place")
        let aside = try files.contentsOfDirectory(atPath: Store.folder.path)
            .filter { $0.hasPrefix("session-\(space.uuidString).unreadable-") }
        XCTAssertEqual(aside.count, 1, "what didn't read is set aside, not lost")
        aside.forEach { try? files.removeItem(at: Store.file($0)) }
    }

    /// No copy to go back to: an empty row, as before, and the file aside.
    func testATruncatedSessionWithNoCopyIsSetAside() throws {
        let space = UUID()
        let file = Store.file("session-\(space.uuidString).json")
        try Data(#"{"tabs":[{"url":"https://a.exa"#.utf8).write(to: file)
        XCTAssertEqual(Session.read(space: space).tabs.count, 0)
        XCTAssertFalse(files.fileExists(atPath: file.path))
        let aside = try files.contentsOfDirectory(atPath: Store.folder.path)
            .filter { $0.hasPrefix("session-\(space.uuidString).unreadable-") }
        XCTAssertEqual(aside.count, 1)
        aside.forEach { try? files.removeItem(at: Store.file($0)) }
    }

    /// spaces.json that doesn't read was every space but the first gone, in
    /// every window, then written so for good. Now its copy comes back.
    func testSpacesThatDontReadComeBackFromTheirCopy() throws {
        let file = Store.file("spaces.json")
        let had = try? Data(contentsOf: file)
        let revision = Store.settings.object(forKey: "sync.recovered.spaces")
        defer {
            Store.settings.set(revision, forKey: "sync.recovered.spaces")
            if let had { try? had.write(to: file) } else { try? files.removeItem(at: file) }
            try? files.contentsOfDirectory(atPath: Store.folder.path)
                .filter { $0.hasPrefix("spaces.unreadable-") }
                .forEach { try? files.removeItem(at: Store.file($0)) }
        }
        let work = Space(id: UUID(), name: "Work", colour: 1), play = Space(id: UUID(), name: "Play", colour: 2)
        // No list before it: the day's copy is then this one, whatever
        // another suite left today.
        try? files.removeItem(at: file)
        Spaces.write([Space.first(), work, play])
        let more = Space(id: UUID(), name: "More", colour: 3)
        Spaces.write([Space.first(), work, play, more])
        try Data("[{\"id\":".utf8).write(to: file)
        let back = Spaces.read()
        XCTAssertEqual(back.map(\.id), [Space.firstID, work.id, play.id, more.id])
        // Without the latest copy, the day's.
        try? files.removeItem(at: Backups.folder.appendingPathComponent("latest"))
        try Data("[{\"id\":".utf8).write(to: file)
        XCTAssertEqual(Spaces.read().map(\.id), [Space.firstID, work.id, play.id])
    }

    /// A deleted space's tabs are set aside, not removed.
    func testADeletedSpacesSessionIsSetAside() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(3))
        Session.erase(space: space, .bySync)
        XCTAssertFalse(files.fileExists(atPath: Store.file("session-\(space.uuidString).json").path))
        let removed = copies("removed")
        XCTAssertEqual(removed.count, 1)
        XCTAssertTrue(removed[0].hasPrefix("session-\(space.uuidString)."))
    }

    func testSyncRemovalWithAnOpenWindowKeepsTheSyncArchive() throws {
        _ = NSApplication.shared
        let before = Spaces.read()
        let synced = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: true)
        let local = Space(id: UUID(), name: "Home", colour: 0, sharesSignIns: true)
        Spaces.write(before + [synced, local])
        let browser = Browser(record: WindowRecord(space: Space.firstID))
        Browsers.register(browser)
        defer {
            Browsers.discard(browser)
            Spaces.write(before)
        }
        XCTAssertTrue(browser.spaces.contains { $0.id == synced.id })
        Session.write(now: true, space: synced.id, row(2))
        Session.write(now: true, space: local.id, row(3))
        Sync.removeSpace(synced, profile: Profile.personalID)
        browser.deleteSpace(local.id)
        XCTAssertFalse(browser.spaces.contains { $0.id == synced.id || $0.id == local.id })
        XCTAssertTrue(copies("removed").contains { $0.hasPrefix("session-\(synced.id).") })
        XCTAssertTrue(copies("deleted").contains { $0.hasPrefix("session-\(local.id).") })
        Backups.expire(now: Date().addingTimeInterval(8 * 24 * 3600))
        XCTAssertTrue(copies("removed").contains { $0.hasPrefix("session-\(synced.id).") })
        XCTAssertTrue(copies("deleted").isEmpty)
    }

    func testBlockedArchiveKeepsTheLastSessionOutsideAutomaticRecovery() throws {
        let synced = UUID(), local = UUID()
        defer { Backups.forget(spaces: [synced, local]) }
        func blocked(_ id: UUID, _ kind: String, _ reason: Backups.Going) throws -> URL {
            let file = Store.file(SpaceSessionFile.name(for: id, stem: "session"))
            Session.write(now: true, space: id, row(32))
            Session.write(now: true, space: id, row(2))
            let latest = try Data(contentsOf: file)
            // A regular file in the directory's place makes the move fail
            // even when the test process can ignore permission bits.
            try Data().write(to: Backups.folder.appendingPathComponent(kind))
            Session.erase(space: id, reason)
            XCTAssertFalse(files.fileExists(atPath: file.path))
            XCTAssertNil(Store.readRecovering(file, ifMissing: true) { $0 })
            let names = try files.contentsOfDirectory(atPath: Store.folder.path)
            let name = try XCTUnwrap(names.first { $0.hasPrefix("session-\(id).\(kind)-") })
            XCTAssertFalse(Backups.keeps(name))
            let saved = Store.file(name)
            XCTAssertEqual(try Data(contentsOf: saved), latest)
            return saved
        }
        let removed = try blocked(synced, "removed", .bySync)
        let deleted = try blocked(local, "deleted", .byYou)
        Backups.expire(now: Date().addingTimeInterval(8 * 24 * 3600))
        XCTAssertFalse(files.fileExists(atPath: deleted.path))
        XCTAssertTrue(files.fileExists(atPath: removed.path))
        Backups.forget(spaces: [synced])
        XCTAssertFalse(files.fileExists(atPath: removed.path))
    }

    /// A space you deleted yourself: kept a week, then gone; one gone with
    /// its profile, not kept at all.
    func testASpaceYouDeletedIsKeptAWeek() throws {
        let mine = UUID(), profiles = UUID()
        Session.write(now: true, space: mine, row(3))
        Session.erase(space: mine, .byYou)
        XCTAssertEqual(copies("deleted").count, 1)
        XCTAssertTrue(copies("removed").isEmpty)
        Backups.expire(now: Date().addingTimeInterval(6 * 24 * 3600))
        XCTAssertEqual(copies("deleted").count, 1, "six days on: still there")
        Backups.expire(now: Date().addingTimeInterval(7 * 24 * 3600 + 60))
        XCTAssertTrue(copies("deleted").isEmpty, "a week on: gone")
        Session.write(now: true, space: profiles, row(3))
        Session.erase(space: profiles, .forGood)
        XCTAssertFalse(files.fileExists(atPath: Store.file("session-\(profiles.uuidString).json").path))
        XCTAssertTrue(copies("deleted").isEmpty && copies("removed").isEmpty)
    }

    /// A clear removes damaged originals as well, even when the write
    /// it is clearing was still on the queue.
    func testClearingHistoryEmptiesBackups() throws {
        let space = UUID()
        let aside = Store.file("session-\(space.uuidString).unreadable-1.json")
        defer { Session.erase(space: space) }
        Session.write(space: space, row(4))
        try Data("{".utf8).write(to: aside)
        Backups.wipe()
        XCTAssertFalse(files.fileExists(atPath: Backups.folder.path))
        XCTAssertFalse(files.fileExists(atPath: aside.path))
    }

    func testARecentClearKeepsOlderDaysOnly() throws {
        for name in ["2026-02-03", "2026-02-04", "latest", "shrunk"] {
            try files.createDirectory(at: Backups.folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let calendar = Calendar(identifier: .gregorian)
        let cutoff = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 4, hour: 10)))
        Backups.wipe(since: cutoff, calendar: calendar)
        XCTAssertEqual(copies(""), ["2026-02-03"])
    }

    func testForgettingAProfileErasesItsSessionsAndSharedCopies() throws {
        let mine = UUID(), theirs = UUID()
        defer { Session.erase(space: mine); Session.erase(space: theirs) }
        for space in [mine, theirs] {
            Session.write(now: true, space: space, row(3))
            Session.write(now: true, space: space, row(4))
        }
        let latest = Backups.folder.appendingPathComponent("latest")
        let shared = latest.appendingPathComponent("kept-groups.json")
        try Data("{}".utf8).write(to: shared)
        Backups.forget(spaces: [theirs])
        let left = (files.enumerator(atPath: Backups.folder.path)?.allObjects as? [String]) ?? []
        XCTAssertFalse(left.contains { $0.contains(theirs.uuidString) })
        XCTAssertTrue(left.contains { $0.hasSuffix("session-\(mine.uuidString).json") })
        XCTAssertFalse(files.fileExists(atPath: shared.path))
    }

    func testPinRecoveryKeepsItsGroupAndSharedStatus() throws {
        let file = Store.file("pins.json")
        let had = try? Data(contentsOf: file)
        defer {
            if let had { try? had.write(to: file, options: .atomic) } else { try? files.removeItem(at: file) }
        }
        let space = UUID(), profile = UUID()
        let pin = PinDef(id: UUID(), letter: "M", home: "https://mail.example/", title: "Mail", listed: true, group: UUID())
        let shared = PinDef(id: UUID(), letter: "C", home: "https://calendar.example/", title: "Calendar")
        let catalog = PinCatalog(bySpace: [space: [pin]], sharedByProfile: [profile: [shared]])
        Disk.write(file, now: true) { try? PinsFile.encode(catalog) }
        try files.removeItem(at: file)
        let found = Store.readRecovering(file, ifMissing: true) { try? PinsFile.decode($0) }
        XCTAssertEqual(found, catalog)
        XCTAssertEqual(try PinsFile.decode(Data(contentsOf: file)), catalog)
    }

    func testAPhoneSessionIsRecoveredWithTheSameStoreRules() throws {
        let file = Store.file(SpaceSessionFile.name(for: UUID(), stem: "tabs"))
        defer { Disk.removeSession(file, .forGood) }
        let saved = Data(#"{"tabs":[{"url":"https://read.example/","title":"Read"}]}"#.utf8)
        Disk.write(file, now: true) { saved }
        try Data("{".utf8).write(to: file)
        let found = Store.readRecovering(file) { try? JSONDecoder().decode([String: [[String: String]]].self, from: $0) }
        XCTAssertEqual(found?["tabs"]?.first?["title"], "Read")
        XCTAssertEqual(try Data(contentsOf: file), saved)
    }

    func testSnapshotNeverFollowsLinksOrIncludesOtherStoreFiles() throws {
        let id = UUID()
        let file = Store.file(SpaceSessionFile.name(for: id, stem: "session"))
        let other = Store.file("history-\(id.uuidString).json")
        defer {
            try? files.removeItem(at: other)
            try? files.removeItem(at: file)
        }
        try Data("[]".utf8).write(to: other)
        Session.write(now: true, space: id, row(2))
        let filesToKeep = try Backups.snapshot()
        XCTAssertEqual(filesToKeep[file.lastPathComponent], try Data(contentsOf: file))
        XCTAssertNil(filesToKeep[other.lastPathComponent])
        try files.removeItem(at: file)
        try files.createSymbolicLink(at: file, withDestinationURL: other)
        XCTAssertThrowsError(try Backups.snapshot())
        XCTAssertTrue(Backups.keeps("kept-groups.json"))
        for name in ["cookies.json", "session-keys.json", "../tabs.json", "pins.unreadable-1.json", "tabs-test.json"] {
            XCTAssertFalse(Backups.keeps(name), name)
        }
    }

    /// The day's copy can be older and still read (an empty list from the
    /// morning): what was last written comes first.
    func testTheLatestWinsOverAnOlderDayCopy() throws {
        let space = UUID()
        Session.write(now: true, space: space, Session.Shape(tabs: [], active: 0))
        Session.write(now: true, space: space, row(4))
        Session.write(now: true, space: space, row(6))
        let file = Store.file("session-\(space.uuidString).json")
        try Data("{".utf8).write(to: file)
        XCTAssertEqual(Session.read(space: space).tabs.count, 6)
        try? files.contentsOfDirectory(atPath: Store.folder.path)
            .filter { $0.hasPrefix("session-\(space.uuidString).unreadable-") }
            .forEach { try? files.removeItem(at: Store.file($0)) }
        try? files.removeItem(at: file)
    }

    /// A write killed half way (kill -9, a power cut) never leaves the file
    /// half written: it goes beside it and is renamed into place.
    func testAWriteNeverLandsHalfWritten() throws {
        let space = UUID()
        Session.write(now: true, space: space, row(5))
        let file = Store.file("session-\(space.uuidString).json")
        // What a write killed before its rename leaves: a stray beside it.
        let stray = Store.folder.appendingPathComponent(".session-\(space.uuidString).json.99999.writing")
        try Data(#"{"tabs":["#.utf8).write(to: stray)
        XCTAssertEqual(Session.read(space: space).tabs.count, 5)
        try? files.removeItem(at: stray)
        try? files.removeItem(at: file)
    }
}
