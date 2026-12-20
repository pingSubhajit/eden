import EdenCore
import XCTest
@testable import Eden

@MainActor
final class LayoutArchiveTests: XCTestCase {
    override class func setUp() {
        setenv("EDEN_PROBE", "layout-archive-\(getpid())", 1)
        super.setUp()
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(Store.testing && Store.world != nil)
        Disk.drain()
        try FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
    }

    private func page(_ name: String) -> Session.Entry {
        Session.Entry(url: "https://example.org/\(name)", title: name)
    }

    private func pin(_ name: String) -> PinDef {
        PinDef(id: UUID(), letter: String(name.prefix(1)), home: page(name).url, title: name)
    }

    private func entry(_ pin: PinDef) -> Session.Entry {
        Session.Entry(url: pin.home, title: pin.title, pin: pin.letter, home: pin.home, pinID: pin.id)
    }

    func testOnlyThePersistedWebLayoutTravels() throws {
        let unsafe = ["file:///Users/hidden", "data:text/html,hidden", "javascript:hidden()", "about:blank",
                      "https:///hidden", "https://hidden@example.org", "https://user:hidden@example.org",
                      "https://example.org/?password=hidden", "https://example.org/#access_token=hidden"]
        var first = Space.first()
        first.downloads = "/Users/hidden/Downloads"
        var tab = page("safe")
        tab.touched = Date()
        tab.letGo = Date()
        let tabs = [tab] + unsafe.map { Session.Entry(url: $0, title: "hidden") }
        let pins = unsafe.map { PinDef(id: UUID(), letter: "h", home: $0, title: "hidden") }
        let row = Session.Shape(tabs: tabs, active: 0, looked: ["hidden": Date()])
        let other = try JSONEncoder().encode(Session.Shape(tabs: [page("hidden")], active: 0))
        let archive = try LayoutArchive.capture(files: [
            "spaces.json": SpacesFile.encode([first]),
            "pins.json": PinsFile.encode(.init(bySpace: [first.id: pins], sharedByProfile: [Profile.personalID: pins])),
            "session.json": JSONEncoder().encode(row),
            "tabs.json": other, "session-\(UUID().uuidString).json": other,
            "private.json": other, "history.json": other, "cookies.json": other
        ])
        XCTAssertEqual(archive.summary, "1 profile, 1 space, 0 pins, 1 tab")
        let text = String(decoding: try JSONEncoder().encode(archive), as: UTF8.self)
        XCTAssertTrue(text.contains("safe"))
        for word in ["hidden", "downloads", "touched", "letGo", "looked", "keepsake"] {
            XCTAssertFalse(text.contains(word), word)
        }
    }

    func testLayoutKeepsPinShapeAndRemovesOnlyTheUnsafePageFromAGrid() throws {
        let existing = Profiles.shared.list
        defer {
            for profile in Profiles.shared.list where !existing.contains(profile) { Profiles.shared.delete(profile.id) }
            Disk.drain()
        }
        let id = UUID()
        var a = pin("A"), b = pin("B")
        a.pair = id
        b.pair = id
        a.shape = .init(axis: .vertical, lanes: [1, 1], sizes: [0.4, 0.6], across: [1, 1])
        let pinned = Session.Split(tabs: [0, 1], axis: .vertical, sizes: [0.4, 0.6], focused: 0)
        let grid = Session.Split(tabs: [2, 3, 4, 5], sizes: [0.5, 0.5], focused: 5,
                                 lanes: [2, 2], across: [0.5, 0.5, 0.25, 0.75])
        let hidden = Session.Entry(url: "file:///private/hidden", title: "hidden")
        let row = Session.Shape(tabs: [entry(a), entry(b), page("one"), hidden, page("two"), page("three")],
                                active: 5, splits: [pinned, grid])
        let archive = try LayoutArchive.capture(files: [
            "spaces.json": SpacesFile.encode([Space.first()]),
            "pins.json": PinsFile.encode(.init(bySpace: [Space.firstID: [a, b]], sharedByProfile: [:])),
            "session.json": JSONEncoder().encode(row)
        ])
        let data = try JSONEncoder().encode(archive)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("hidden"))
        let restored = try XCTUnwrap(JSONDecoder().decode(LayoutArchive.self, from: data).restore().first)
        let pins = Pins.defs(restored.home)
        let fresh = try XCTUnwrap(pins.first?.pair)
        XCTAssertNotEqual(fresh, id)
        XCTAssertEqual(pins.compactMap(\.pair), [fresh, fresh])
        XCTAssertEqual(pins.first?.shape, a.shape)
        let saved = Session.read(space: restored.home)
        XCTAssertEqual(saved.active, 4)
        XCTAssertEqual(saved.splits.count, 1)
        let remaining = try XCTUnwrap(saved.splits.first)
        XCTAssertEqual(remaining.tabs, [2, 3, 4])
        XCTAssertEqual(remaining.focused, 4)
        XCTAssertEqual(remaining.lanes, [1, 2])
        XCTAssertEqual(remaining.across, [1, 0.25, 0.75])
    }

    func testRestoreTwiceMakesIndependentCopiesWithMovedHomeAndFreshLinks() throws {
        let existing = Profiles.shared.list
        let existingSpaces = Spaces.read()
        let existingPins = Pins.defs(Space.firstID)
        let existingRow = try? Data(contentsOf: Store.file("session.json"))
        let away = Space(id: UUID(), name: "Away", colour: 3, icon: "book", sharesSignIns: false, downloads: "/private",
                         gradient: SpaceGradient(colours: ["#125577", "#AACCEE"], angle: 225, grain: true), strength: .rich)
        let kept = TabGroup(id: UUID(), name: "Saved", collapsed: true, colour: .rose, icon: .symbol("leaf.fill"))
        let open = TabGroup(id: UUID(), name: "Reading", collapsed: false, colour: .sky)
        let shared = pin("Shared")
        var own = pin("Listed")
        own.group = kept.id
        own.listed = true
        var a = page("a"), b = page("b")
        a.name = "One"
        a.muted = true
        a.groupID = open.id
        b.groupID = open.id
        let split = Session.Split(tabs: [3, 4], axis: .vertical, sizes: [0.4, 0.6], focused: 4)
        let row = Session.Shape(tabs: [entry(shared), entry(own), Session.Entry(url: "file:///local", title: ""), a, b],
                                active: 4, groups: [open], splits: [split])
        let home = Session.Shape(tabs: [entry(shared)], active: 0)
        let archive = try LayoutArchive.capture(files: [
            "spaces.json": SpacesFile.encode([away, Space.first()]),
            "pins.json": PinsFile.encode(.init(bySpace: [away.id: [own]], sharedByProfile: [Profile.personalID: [shared]])),
            KeptGroupsFile.name: XCTUnwrap(KeptGroupsFile.encode(.init(bySpace: [away.id: [kept]]))),
            SpaceSessionFile.name(for: away.id, stem: "session"): JSONEncoder().encode(row),
            "session.json": JSONEncoder().encode(home)
        ])
        XCTAssertEqual(archive.summary, "1 profile, 2 spaces, 2 pins, 2 tabs")
        let copy = try JSONDecoder().decode(LayoutArchive.self, from: JSONEncoder().encode(archive))
        var ids: Set<UUID> = [Profile.personalID, Space.firstID, away.id, own.id, shared.id, kept.id, open.id]
        defer {
            for profile in Profiles.shared.list where !existing.contains(profile) { Profiles.shared.delete(profile.id) }
            Disk.drain()
        }
        for _ in 0..<2 {
            let recovered = try XCTUnwrap(copy.restore().first)
            XCTAssertEqual(recovered.name, "Recovered Personal")
            XCTAssertTrue(Profiles.read().contains(recovered))
            let spaces = Spaces.read(profile: recovered.id)
            XCTAssertEqual(spaces.map(\.name), ["Away", "Personal"])
            XCTAssertEqual(spaces.last?.id, recovered.home)
            let space = try XCTUnwrap(spaces.first)
            XCTAssertEqual(space.sharesSignIns, false)
            XCTAssertNil(space.downloads)
            XCTAssertEqual(space.icon, "book")
            XCTAssertEqual(space.colour, 3)
            XCTAssertEqual(space.gradient, away.gradient)
            XCTAssertEqual(space.strength, away.strength)
            let saved = try XCTUnwrap(Pins.groups(space.id).first)
            XCTAssertTrue(saved.collapsed)
            XCTAssertEqual(saved.colour, .rose)
            XCTAssertEqual(saved.icon, kept.icon)
            let listed = try XCTUnwrap(Pins.defs(space.id).first)
            XCTAssertEqual(listed.group, saved.id)
            let every = try XCTUnwrap(Pins.shared(recovered.id).first)
            XCTAssertEqual(Session.read(space: recovered.home).tabs.first?.pinID, every.id)
            let restored = Session.read(space: space.id)
            XCTAssertEqual(restored.tabs.map(\.title), ["Shared", "Listed", "a", "b"])
            XCTAssertEqual(restored.tabs.compactMap(\.pinID), [every.id, listed.id])
            let group = try XCTUnwrap(restored.groups?.first)
            XCTAssertEqual(restored.tabs.compactMap(\.groupID), [group.id, group.id])
            XCTAssertEqual(restored.tabs.compactMap(\.name), ["One"])
            XCTAssertTrue(restored.tabs.contains(where: \.muted))
            XCTAssertEqual(restored.active, 3)
            let pair = try XCTUnwrap(restored.splits.first)
            XCTAssertEqual(pair.tabs, [2, 3])
            XCTAssertEqual(pair.focused, 3)
            XCTAssertEqual(pair.axis, .vertical)
            XCTAssertEqual(pair.sizes, [0.4, 0.6])
            for id in [recovered.id, recovered.home, space.id, saved.id, listed.id, every.id, group.id] {
                XCTAssertTrue(ids.insert(id).inserted)
            }
        }
        XCTAssertEqual(Array(Profiles.shared.list.prefix(existing.count)), existing)
        XCTAssertEqual(Array(Spaces.read().prefix(existingSpaces.count)), existingSpaces)
        XCTAssertEqual(Pins.defs(Space.firstID), existingPins)
        XCTAssertEqual(try? Data(contentsOf: Store.file("session.json")), existingRow)
    }

    func testOtherWindowsAddTabsInOrderWithoutRepeatingTheFileOwnersRow() throws {
        let work = Profile(id: UUID(), name: "Work", home: UUID())
        let space = Space(id: work.home, name: "Office", colour: 0, profile: work.id)
        let row = Session.Shape(tabs: [page("first")], active: 0)
        var owner = WindowRecord(space: space.id)
        owner.rows[space.id.uuidString] = row
        var extra = WindowRecord(space: space.id)
        extra.rows[space.id.uuidString] = Session.Shape(tabs: [page("first"), page("last")], active: 1)
        extra.rows[Space.firstID.uuidString] = Session.Shape(tabs: [page("wrong")], active: 0)
        let archive = try LayoutArchive.capture(files: [
            "profiles.json": JSONEncoder().encode([Profile.personal, work]),
            "spaces.json": SpacesFile.encode([Space.first(), space]),
            SpaceSessionFile.name(for: space.id, stem: "session"): JSONEncoder().encode(row),
            "windows.json": JSONEncoder().encode([WindowRecord(), owner, extra])
        ])
        XCTAssertEqual(archive.summary, "2 profiles, 2 spaces, 0 pins, 3 tabs")
        let made = try archive.restore()
        defer {
            for profile in made { Profiles.shared.delete(profile.id) }
            Disk.drain()
        }
        XCTAssertEqual(made.map(\.name), ["Recovered Personal", "Recovered Work"])
        let recovered = try XCTUnwrap(made.last)
        XCTAssertNotEqual(recovered.id, work.id)
        XCTAssertNotEqual(recovered.home, work.home)
        XCTAssertEqual(Session.read(space: recovered.home).tabs.map(\.title), ["first", "first", "last"])
    }

    func testInvalidCopiesFailBeforeCreatingEvenTheFirstProfile() throws {
        let work = Profile(id: UUID(), name: "Work", home: UUID())
        let space = Space(id: work.home, name: "Office", colour: 0, profile: work.id)
        let catalog = PinCatalog(bySpace: [space.id: [pin("a"), pin("b")]])
        let split = Session.Split(tabs: [0, 1], sizes: [0.5, 0.5], focused: 1)
        let row = Session.Shape(tabs: [page("a"), page("b")], active: 1, splits: [split])
        let copy = try LayoutArchive.capture(files: [
            "profiles.json": JSONEncoder().encode([Profile.personal, work]),
            "spaces.json": SpacesFile.encode([Space.first(), space]),
            "pins.json": PinsFile.encode(catalog),
            SpaceSessionFile.name(for: space.id, stem: "session"): JSONEncoder().encode(row)
        ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let json = String(decoding: try encoder.encode(copy), as: UTF8.self)
        let first = try XCTUnwrap(catalog.pins(of: space.id).first)
        let last = try XCTUnwrap(catalog.pins(of: space.id).last)
        let before = Profiles.shared.list
        let files = try Backups.snapshot()
        for (old, new) in [
            (#""version":1"#, #""version":2"#),
            (#""home":0"#, #""home":-1"#),
            (last.id.uuidString, first.id.uuidString),
            (#""url":"https://example.org/a""#, #""url":"file:///a""#),
            (#""home":"https://example.org/b""#, #""home":"https://user@example.org/b""#),
            (#""active":1"#, #""active":12"#),
            (#""tabs":[0,1]"#, #""tabs":[0,0]"#),
            (#""tabs":[0,1]"#, #""tabs":[0,9223372036854775807]"#),
            (#""focused":1"#, #""focused":2"#)
        ] {
            let altered = json.replacingOccurrences(of: old, with: new)
            XCTAssertNotEqual(altered, json)
            XCTAssertThrowsError(try JSONDecoder().decode(LayoutArchive.self, from: Data(altered.utf8)))
        }
        XCTAssertEqual(Profiles.shared.list, before)
        XCTAssertEqual(try Backups.snapshot(), files)
    }

    func testCorruptSourcesAndDuplicateIDsDoNotBecomeEmptyLayouts() throws {
        XCTAssertThrowsError(try LayoutArchive.capture(files: ["tabs.json": Data()]))
        XCTAssertThrowsError(try LayoutArchive.capture(files: ["session.json": Data("{".utf8)]))
        let malformed = try JSONEncoder().encode([Space.firstID.uuidString: 3])
        XCTAssertThrowsError(try LayoutArchive.capture(files: [KeptGroupsFile.name: malformed]))
        XCTAssertThrowsError(try LayoutArchive.capture(files: ["spaces.json": SpacesFile.encode([Space.first(), Space.first()])]))
        let a = pin("a")
        let catalog = PinCatalog(bySpace: [Space.firstID: [a, a]])
        XCTAssertThrowsError(try LayoutArchive.capture(files: ["pins.json": PinsFile.encode(catalog)]))
    }

    func testADamagedLocalListIsNeverReplacedByTheRecoveredOne() throws {
        let archive = try LayoutArchive.capture(files: ["spaces.json": SpacesFile.encode([Space.first()])])
        let file = Store.file("spaces.json")
        let previous = try? Data(contentsOf: file)
        let profiles = Profiles.shared.list
        defer {
            if let previous { try? previous.write(to: file, options: .atomic) }
            else { try? FileManager.default.removeItem(at: file) }
        }
        let damaged = Data("[".utf8)
        try damaged.write(to: file, options: .atomic)
        XCTAssertThrowsError(try archive.restore())
        XCTAssertEqual(Profiles.shared.list, profiles)
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }
}
