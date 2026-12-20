import XCTest
@testable import EdenCore

/// Folders of pinned rows, the same on every device: their file, how rows
/// and folders are drawn (PinTree), and how they sync (SyncItems), with an
/// Eden from before folders synced on either side.
final class PinFolderSyncTests: XCTestCase {
    private let space = UUID()

    private func row(_ letter: String, in folder: UUID? = nil, id: UUID = UUID()) -> PinDef {
        PinDef(id: id, letter: letter, home: "https://\(letter.lowercased()).example/", title: letter, listed: true, group: folder)
    }

    private func square(_ letter: String) -> PinDef {
        PinDef(id: UUID(), letter: letter, home: "https://\(letter.lowercased()).example/", title: letter)
    }

    /// A profile's pins and folders as one device writes them.
    private func items(_ defs: [PinDef], _ folders: [PinFolder], shared: [PinDef] = []) -> [String: String] {
        var out = SyncItems.spaces([Space(id: space, name: "Space", colour: 0)])
        out.merge(SyncItems.pins(bySpace: [space: defs], shared: shared, base: [:])) { mine, _ in mine }
        out.merge(SyncItems.pinFolders([space: folders])) { mine, _ in mine }
        return out
    }

    private func applied(_ live: [String: String], local: [PinDef] = []) -> [PinDef] {
        SyncItems.applyPins(live, spaces: [space], local: [space: local], localShared: []).bySpace[space] ?? []
    }

    func testSplitLayoutStaysOnTheDeviceThatPinnedIt() throws {
        var left = square("A"), right = square("B")
        let live = items([left, right], [])
        let id = UUID()
        left.pair = id
        right.pair = id
        left.shape = .init(axis: .vertical, lanes: [1, 1], sizes: [0.4, 0.6], across: [1, 1])
        let local = [left, right]
        XCTAssertEqual(try JSONDecoder().decode([PinDef].self, from: JSONEncoder().encode(local)), local)
        XCTAssertEqual(items(local, []), live)
        XCTAssertEqual(applied(live, local: local), local)
        XCTAssertTrue(applied(live).allSatisfy { $0.pair == nil && $0.shape == nil })
    }

    func testRecoveryKeepsNewFoldersButNotDeletedFoldersOrMemberships() {
        let gone = PinFolder(name: "Gone"), kept = PinFolder(name: "Kept"), new = PinFolder(name: "New")
        let a = row("A", in: gone.id), b = row("B", in: kept.id), c = row("C", in: new.id)
        let live = items([row("A", id: a.id), row("B", id: b.id)], [kept])
        let removed = SyncEntry(v: nil, t: 1, d: "phone")
        let restored = SyncItems.restoringPins(live, spaces: [space], local: [space: [a, b, c]],
                                               localShared: [], folders: [space: [gone, kept, new]],
                                               entries: [SyncItems.folderKey(space.uuidString, gone.id): removed,
                                                         SyncItems.pinFolderKey(b.id): removed])
        XCTAssertEqual(restored.folders[space]?.map(\.id), [kept.id, new.id])
        XCTAssertEqual(restored.pins[space]?.map(\.group), [nil, nil, new.id])
    }

    // MARK: - the file

    func testTheFileGoesAndComesBackTheSame() throws {
        let folders = [space: [PinFolder(name: "Work", folded: true, colour: "sage", icon: "symbol:leaf.fill"),
                               PinFolder(name: "Reading")]]
        XCTAssertEqual(PinFoldersFile.decode(try PinFoldersFile.encode(folders)), PinFoldersFile.Read(bySpace: folders, whole: true))
    }

    /// The Mac's kept groups are written with the same keys: either reads
    /// the other's, a group without its fold open, an icon that isn't text
    /// none, and a list that won't read leaving the others.
    func testTheMacsGroupsReadAsFolders() throws {
        let id = UUID(), other = UUID()
        let json = """
        {"\(space.uuidString)": [{"id": "\(id.uuidString)", "name": "Work", "colour": "sky", "icon": 3}],
         "\(other.uuidString)": "not a list", "moved": {"a": "b"}}
        """
        let read = try XCTUnwrap(PinFoldersFile.decode(Data(json.utf8)))
        XCTAssertEqual(read.bySpace[space], [PinFolder(id: id, name: "Work", folded: false, colour: "sky", icon: nil)])
        XCTAssertNil(read.bySpace[other])
        XCTAssertFalse(read.whole, "a list that won't read: what it held isn't known")
        XCTAssertNil(PinFoldersFile.decode(Data("[]".utf8)), "not a file of folders at all")
    }

    /// One folder that won't read leaves the others, and says the file
    /// isn't whole, so the device doesn't take the space for having none.
    func testOneFolderThatWontReadKeepsTheOthers() throws {
        let id = UUID()
        let json = """
        {"\(space.uuidString)": [{"name": "No id"}, {"id": "\(id.uuidString)", "name": "Kept"}]}
        """
        let read = try XCTUnwrap(PinFoldersFile.decode(Data(json.utf8)))
        XCTAssertEqual(read.bySpace[space]?.map(\.id), [id])
        XCTAssertFalse(read.whole)
    }

    func testAPlainFolderIsWrittenWithoutAColourOrIcon() throws {
        let data = try JSONEncoder().encode(PinFolder(name: "Work"))
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        XCTAssertEqual(Set(keys), ["id", "name", "collapsed"])
    }

    // MARK: - drawn

    func testFoldersStandWhereTheirFirstRowIsAndEmptyOnesAfterTheOneBefore() {
        let work = PinFolder(name: "Work"), empty = PinFolder(name: "Empty")
        let news = PinFolder(name: "News"), first = PinFolder(name: "First")
        let a = row("A"), b = row("B", in: work.id), c = row("C"), d = row("D", in: work.id), e = row("E", in: news.id)
        let lost = row("L", in: UUID())
        let drawn = PinTree.items(rows: [a, b, c, d, lost, e], folders: [first, work, empty, news])
        XCTAssertEqual(drawn, [.folder(first, []), .row(a), .folder(work, [b, d]), .folder(empty, []), .row(c), .row(lost),
                               .folder(news, [e])])
    }

    // MARK: - synced

    func testFoldersGoAndComeBackInTheirOrderEachFoldedAsItWasHere() {
        let work = PinFolder(name: "Work", folded: false, colour: "sage"), news = PinFolder(name: "News", folded: false)
        let live = SyncItems.pinFolders([space: [news, work]])
        var mine = work
        mine.folded = true
        let back = SyncItems.applyPinFolders(live, spaces: [space], local: [space: [mine]])
        XCTAssertEqual(back[space]?.map(\.id), [news.id, work.id])
        XCTAssertEqual(back[space]?.first(where: { $0.id == work.id })?.folded, true, "folded here, it stays folded here")
        XCTAssertEqual(back[space]?.first(where: { $0.id == news.id })?.folded, true, "a folder new here comes folded")
        XCTAssertEqual(back[space]?.first(where: { $0.id == work.id })?.colour, "sage")
    }

    func testAFoldersFoldNeverSyncs() {
        var open = PinFolder(name: "Work", folded: false)
        let before = SyncItems.pinFolders([space: [open]])
        open.folded = true
        XCTAssertEqual(SyncItems.pinFolders([space: [open]]), before)
    }

    func testARowsFolderSyncs() {
        let work = PinFolder(name: "Work")
        let mail = row("M", in: work.id), cal = row("C")
        let back = applied(items([mail, cal], [work]))
        XCTAssertEqual(back.map(\.group), [work.id, nil])
    }

    /// A folder deleted on one device while a row went into it on another:
    /// the row is kept, at the top, where it stood.
    func testARowWhoseFolderIsGoneIsAtTheTop() {
        let gone = UUID()
        let back = applied(items([row("A"), row("M", in: gone)], []))
        XCTAssertEqual(back.map(\.letter), ["A", "M"])
        XCTAssertEqual(back.map(\.group), [nil, nil])
    }

    func testOnlyASpacesOwnRowsAreInAFolder() {
        let work = PinFolder(name: "Work")
        var tile = square("S")
        tile.group = work.id
        var everywhere = row("E")
        everywhere.group = work.id
        let live = items([tile], [work], shared: [everywhere])
        XCTAssertNil(live[SyncItems.pinFolderKey(tile.id)], "a square is in no folder")
        XCTAssertNil(live[SyncItems.pinFolderKey(everywhere.id)], "a pin every space shows is in no folder")
        let both = SyncItems.applyPins(live, spaces: [space], local: [:], localShared: [])
        XCTAssertNil(both.bySpace[space]?.first?.group)
        XCTAssertNil(both.shared.first?.group)
    }

    // MARK: - with an Eden from before

    /// An Eden from before folders synced renames a row and writes the pin
    /// without a folder: the folder is an item of its own, which it carries,
    /// so the row stays in it.
    func testAnOlderEdensEditKeepsTheRowInItsFolder() throws {
        let work = PinFolder(name: "Work")
        let mail = row("M", in: work.id)
        var live = items([mail], [work])
        let older = SyncedPin(letter: "P", home: mail.home, name: "Post", listed: true)
        live[SyncItems.pinKey(space.uuidString, mail.id)] = try XCTUnwrap(SyncMerge.text(older))
        let back = try XCTUnwrap(applied(live).first)
        XCTAssertEqual(back.name, "Post")
        XCTAssertEqual(back.group, work.id)
    }

    /// What an Eden from before wrote, with no folders, reads as rows at the
    /// top and no folders: nothing is lost or made up.
    func testAnOlderEdensItemsReadAsRowsInNoFolder() {
        let live = SyncItems.pins(bySpace: [space: [row("A"), row("B")]], shared: [], base: [:])
            .filter { !SyncItems.isPinFolderItem($0.key) }
        XCTAssertEqual(applied(live).map(\.group), [nil, nil])
        XCTAssertTrue(SyncItems.applyPinFolders(live, spaces: [space], local: [:]).isEmpty)
    }

    /// An Eden from before reads an item it understands as one it speaks
    /// for, and deletes it everywhere when it hasn't one: no folder item
    /// may look like one of those.
    func testAnOlderEdenCarriesEveryFolderItem() {
        let work = PinFolder(name: "Work")
        let earlier = ["space:", "pin:", "bm:", "order:", "kids:", "title:pin:", "set:", "visit:", "tabs:", "close:", "open:"]
        XCTAssertFalse(SyncItems.foldersOrder(space.uuidString).hasPrefix("folder:"), "told apart from a folder by more than a letter")
        let written = items([row("M", in: work.id)], [work]).filter { SyncItems.isPinFolderItem($0.key) }
        XCTAssertEqual(written.count, 3, "the folder, their order, and the row's")
        for (key, text) in written {
            XCTAssertFalse(earlier.contains { key.hasPrefix($0) }, key)
            XCTAssertTrue(SyncItems.understood(key, text), "this build reads \(key)")
        }
    }

    /// Not yet speaking for folders, a device given less than it has keeps
    /// its own: an unfinished projection from an Eden from before knew none.
    func testADeviceKeepsItsOwnFoldersUntilItSpeaksForThem() {
        let mine = PinFolder(name: "Mine"), theirs = PinFolder(name: "Theirs")
        let kept = row("K", in: mine.id), filed = row("F", in: theirs.id)
        var given = kept
        given.group = nil
        let both = SyncItems.keepingOwnFolders(given: [space: [theirs]], pins: [space: [given, filed]],
                                               local: [space: [mine]], localPins: [space: [kept]])
        XCTAssertEqual(both.folders[space]?.map(\.id), [theirs.id, mine.id])
        XCTAssertEqual(both.pins[space]?.map(\.group), [mine.id, theirs.id])
    }

    /// Taken in at the end of a pass, the folders and which a row is in
    /// change, and nothing else: a pin made here since stays, and its own
    /// folder with it.
    func testTakingInTheFoldersTouchesNothingElse() {
        let theirs = PinFolder(name: "Theirs"), mine = PinFolder(name: "Mine")
        let filed = row("F"), kept = row("K", in: mine.id), new = row("N")
        var live = items([filed], [theirs])
        live[SyncItems.pinFolderKey(filed.id)] = SyncMerge.text(theirs.id.uuidString)
        var renamed = filed
        renamed.name = "Renamed here"
        let taken = SyncItems.takeInFolders(live, spaces: [space], local: [space: [mine]], localPins: [space: [renamed, kept, new]])
        XCTAssertEqual(taken.folders[space]?.map(\.id), [theirs.id, mine.id])
        XCTAssertEqual(taken.pins[space]?.map(\.id), [filed.id, kept.id, new.id], "every pin here, none taken away")
        XCTAssertEqual(taken.pins[space]?.map(\.group), [theirs.id, mine.id, nil])
        XCTAssertEqual(taken.pins[space]?.first?.name, "Renamed here", "an edit not yet sent stays")
    }

    /// Five or more rows leaving their folders at once is a move, sent as one.
    func testManyRowsLeavingTheirFolderAtOnceGoEverywhere() {
        let work = PinFolder(name: "Work")
        let rows = (0..<6).map { row("R\($0)", in: work.id) }
        let base = items(rows, [work]).mapValues { SyncEntry(v: $0, t: 1, d: "mac") }
        let out = rows.map { row -> PinDef in
            var row = row
            row.group = nil
            return row
        }
        let stamped = SyncMerge.stamp(current: items(out, [work]), base: base, device: "mac", now: 2)
        for row in rows { XCTAssertNil(stamped[SyncItems.pinFolderKey(row.id)]?.v) }
    }

    // MARK: - in step

    func testPinOwnershipNeedsAReadableSpaceUnlessShared() {
        let own = SyncItems.pins(bySpace: [space: [square("A")]], shared: [], base: [:])
        let shared = SyncItems.pins(bySpace: [:], shared: [row("B")], base: [:])
        var agreed = own.merging(shared) { mine, _ in mine }
        agreed[SyncItems.spaceKey(space)] = "{broken"
        let waiting = PinFolderSync(agreed: agreed, kept: nil)
        let local = PinFolderSync(agreed: agreed, kept: nil, localSpaces: [space])
        for (key, text) in own {
            XCTAssertFalse(waiting.ownsPin(key, text), key)
            XCTAssertTrue(local.ownsPin(key, text), key)
        }
        for (key, text) in shared { XCTAssertTrue(waiting.ownsPin(key, text), key) }
        XCTAssertFalse(waiting.ownsPin(SyncItems.pinTitle(UUID()), "\"Early\""))
    }

    /// A device's folders are in step while what is agreed is what it last
    /// took in: then it sends its own and speaks for them.
    func testInStepADeviceSpeaksForItsFolders() {
        let work = PinFolder(name: "Work")
        let agreed = items([row("M", in: work.id)], [work])
        let step = PinFolderSync(agreed: agreed, kept: PinFolderSync.digest(agreed))
        XCTAssertTrue(step.inStep)
        let key = SyncItems.folderKey(space.uuidString, work.id)
        XCTAssertTrue(step.owns(key, agreed[key] ?? ""))
        XCTAssertEqual(step.snapshot(["a": "1"], agreed: agreed), ["a": "1"])
    }

    /// Never taken in, or what was agreed moved on without it (an earlier
    /// build run in between, a file lost): it sends exactly what was agreed
    /// and deletes nothing, so a folder made elsewhere meanwhile stays.
    func testOutOfStepItSendsWhatWasAgreedAndDeletesNothing() {
        let work = PinFolder(name: "Work"), made = PinFolder(name: "Made Meanwhile")
        let mail = row("M", in: work.id)
        let before = items([mail], [work])
        let agreed = items([mail], [work, made])
        let step = PinFolderSync(agreed: agreed, kept: PinFolderSync.digest(before))
        XCTAssertFalse(step.inStep)
        let key = SyncItems.folderKey(space.uuidString, made.id)
        XCTAssertFalse(step.owns(key, agreed[key] ?? ""))
        // Its stale file has only Work; what it sends has both, unchanged.
        let sent = step.snapshot(items([mail], [work]), agreed: agreed)
        let base = agreed.mapValues { SyncEntry(v: $0, t: 1, d: "mac") }
        let stamped = SyncMerge.stamp(current: sent, base: base, device: "phone", now: 2, understood: step.owns)
        XCTAssertEqual(stamped, base, "no edit, no deletion")
        XCTAssertFalse(PinFolderSync(agreed: agreed, kept: nil).inStep, "never taken in")
    }

    /// A page of a fetch can bring the folder a row is in before the pin,
    /// or before the folder: the device can't hold it yet, and so doesn't
    /// speak for it.
    func testARowsFolderAheadOfItsPinOrFolderIsCarried() {
        let work = PinFolder(name: "Work")
        let mail = row("M", in: work.id)
        let all = items([mail], [work])
        let key = SyncItems.pinFolderKey(mail.id)
        let noPin = all.filter { !$0.key.hasPrefix("pin:") }
        let noFolder = all.filter { !$0.key.hasPrefix("folder:") }
        let noSpace = all.filter { !$0.key.hasPrefix("space:") }
        for agreed in [noPin, noFolder, noSpace] {
            let step = PinFolderSync(agreed: agreed, kept: PinFolderSync.digest(agreed))
            XCTAssertTrue(step.inStep)
            XCTAssertFalse(step.owns(key, all[key] ?? ""))
        }
        // A folder and the folders' order wait on their space too.
        let step = PinFolderSync(agreed: noSpace, kept: PinFolderSync.digest(noSpace))
        let folderKey = SyncItems.folderKey(space.uuidString, work.id), orderKey = SyncItems.foldersOrder(space.uuidString)
        XCTAssertFalse(step.owns(folderKey, all[folderKey] ?? ""))
        XCTAssertFalse(step.owns(orderKey, all[orderKey] ?? ""))
        // A row's folder in another space is no folder of its.
        var elsewhere = all
        elsewhere.removeValue(forKey: folderKey)
        elsewhere[SyncItems.folderKey(UUID().uuidString, work.id)] = all[folderKey]
        XCTAssertFalse(PinFolderSync(agreed: elsewhere, kept: PinFolderSync.digest(elsewhere)).owns(key, all[key] ?? ""))
        // A pin, folder or space this build can't read is nothing it holds
        // a row or a folder in.
        for unreadable in [SyncItems.pinKey(space.uuidString, mail.id), folderKey, SyncItems.spaceKey(space)] {
            var odd = all
            odd[unreadable] = #"{"newer":true}"#
            let step = PinFolderSync(agreed: odd, kept: PinFolderSync.digest(odd))
            XCTAssertFalse(step.owns(key, all[key] ?? ""), unreadable)
        }
        // A pin agreed only as a square, or shown by every space, is in no
        // folder here yet: the folder an item says it is in waits for it.
        var square = all
        square[SyncItems.pinKey(space.uuidString, mail.id)] = SyncItems.pins(bySpace: [space: [PinDef(id: mail.id, letter: "M",
            home: mail.home, title: "M")]], shared: [], base: [:])[SyncItems.pinKey(space.uuidString, mail.id)]
        XCTAssertFalse(PinFolderSync(agreed: square, kept: PinFolderSync.digest(square)).owns(key, all[key] ?? ""), "a square")
        var everywhere = all
        everywhere[SyncItems.pinKey(SyncItems.sharedSpace, mail.id)] = all[SyncItems.pinKey(space.uuidString, mail.id)]
        XCTAssertFalse(PinFolderSync(agreed: everywhere, kept: PinFolderSync.digest(everywhere)).owns(key, all[key] ?? ""),
                       "shown by every space")
        // A malformed folder key is never one to delete.
        let inStep = PinFolderSync(agreed: all, kept: PinFolderSync.digest(all))
        XCTAssertFalse(inStep.owns("folder:\(space.uuidString):not-an-id", all[folderKey] ?? ""))
        let whole = PinFolderSync(agreed: all, kept: PinFolderSync.digest(all))
        XCTAssertTrue(whole.owns(key, all[key] ?? ""))
    }

    /// Every pin gone at once is a file that didn't read: which folder each
    /// row was in isn't deleted with them.
    func testEveryPinGoneKeepsTheRowsFolders() {
        let work = PinFolder(name: "Work")
        let rows = (0..<SyncMerge.wholeKindFloor).map { row("R\($0)", in: work.id) }
        let base = items(rows, [work]).mapValues { SyncEntry(v: $0, t: 1, d: "mac") }
        let stamped = SyncMerge.stamp(current: SyncItems.pinFolders([space: [work]]), base: base, device: "mac", now: 2)
        for row in rows { XCTAssertNotNil(stamped[SyncItems.pinFolderKey(row.id)]?.v) }
    }

    // MARK: - merged

    /// One device renames a folder while another puts a row into it: both
    /// stand once merged.
    func testARenameAndARowMovedInMeet() {
        var work = PinFolder(name: "Work")
        let mail = row("M")
        let start = items([mail], [work]).mapValues { SyncEntry(v: $0, t: 1, d: "mac") }

        work.name = "Office"
        let mac = SyncMerge.stamp(current: items([mail], [work]), base: start, device: "mac", now: 5)
        var filed = mail
        filed.group = work.id
        let phone = SyncMerge.stamp(current: items([filed], [PinFolder(id: work.id, name: "Work")]), base: start, device: "phone",
                                    now: 6)
        let live = SyncMerge.live(SyncMerge.merge([mac, phone]))
        XCTAssertEqual(SyncItems.applyPinFolders(live, spaces: [space], local: [:])[space]?.first?.name, "Office",
                       "the phone's write of an unchanged folder is no edit")
        XCTAssertEqual(applied(live).first?.group, work.id)
    }

    func testAFolderDeletedIsATombstoneItsRowsKept() {
        let work = PinFolder(name: "Work")
        let mail = row("M", in: work.id)
        let base = items([mail], [work]).mapValues { SyncEntry(v: $0, t: 1, d: "mac") }
        let stamped = SyncMerge.stamp(current: items([row("M", id: mail.id)], []), base: base, device: "mac", now: 2)
        XCTAssertNil(stamped[SyncItems.folderKey(space.uuidString, work.id)]?.v)
        XCTAssertNotNil(stamped[SyncItems.folderKey(space.uuidString, work.id)], "deleted, not forgotten")
        XCTAssertNil(stamped[SyncItems.pinFolderKey(mail.id)]?.v, "the row out of it")
        XCTAssertNotNil(stamped[SyncItems.pinKey(space.uuidString, mail.id)]?.v, "the row kept")
    }

    /// Folders deleted, however many at once, are deleted everywhere: a
    /// folders file lost or read in part is caught by PinFolderSync instead.
    func testManyFoldersDeletedAtOnceGoEverywhere() {
        let folders = (0..<6).map { PinFolder(name: "F\($0)") }
        let base = SyncItems.pinFolders([space: folders]).mapValues { SyncEntry(v: $0, t: 1, d: "mac") }
        let stamped = SyncMerge.stamp(current: [:], base: base, device: "mac", now: 2)
        for folder in folders { XCTAssertNil(stamped[SyncItems.folderKey(space.uuidString, folder.id)]?.v) }
        XCTAssertNil(stamped[SyncItems.foldersOrder(space.uuidString)]?.v)
    }
}
