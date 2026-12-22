import CryptoKit
import EdenCore
import Foundation

// Pinned tabs are the same in every window: pinned, unpinned, moved,
// relettered or renamed in one, so they are in the others. Each window holds
// its own tab for each pin — its own page, wherever you took it — but for
// the rows of a folded folder, which it holds as data until they are shown
// (HeldPins.swift); and only what makes the pin a pin is shared: its letter,
// its name, the page it was pinned at, its place among the pins. Per space,
// as the pins always were.
//
// pins.json holds them. The oldest window's session file keeps its pins as
// it always did, so 1.0.3 finds them there; the first launch of 1.0.4 takes
// them from there.
//
// Beside the spaces' pins, the ones every space shows first, while Settings ›
// Tabs › Pins in every space is on: Arc's favourites, above every space.
// The file, and how the two lists make a row, are EdenCore's (PinsFile,
// PinLists), the same on iPhone and iPad.
//
// The kept area's groups are kept here too, with the pins they hold (see
// Column.swift, KeptGroups.swift): per space, shared by every window, and
// passed on with Pins.changed as the pins are.

@MainActor
enum Pins {
    /// Pins by space, in their order.
    private(set) static var bySpace: [UUID: [PinDef]] = [:] { didSet { byID = nil } }
    /// The pins every space of a profile shows before its own (see
    /// Browser.reconcilePins), by profile.
    private static var sharedBy: [UUID: [PinDef]] = [:] { didSet { byID = nil } }
    /// Every pin by its id, made again when first asked after either list
    /// changes: a window writing its pins asks after each of them.
    private static var byID: [UUID: PinDef]?
    private static var loaded = false
    /// Each space's kept groups, in order (KeptGroups.swift).
    private(set) static var groupsBySpace: [UUID: [TabGroup]] = [:]
    /// By space, the group each folder flattened on its way in went into,
    /// while the rows in it may not be on disk there yet (see readGroups).
    private(set) static var moved: [UUID: [UUID: UUID]] = [:]

    /// A space's pins changed in one window; the others follow.
    static let changed = Notification.Name("EdenPinsChanged")

    private static var file: URL { Store.file("pins.json") }
    private static var groupsFile: URL { Store.file(KeptGroupsFile.name) }
    private static var legacyGroupsFile: URL { Store.file(LegacyPinFolders.name) }

    static func defs(_ space: UUID) -> [PinDef] {
        load()
        return bySpace[space] ?? []
    }

    /// The pin of that id, in whichever space or profile it is kept.
    static func def(_ id: UUID) -> PinDef? {
        load()
        if let byID { return byID[id] }
        var made: [UUID: PinDef] = [:]
        for defs in bySpace.values { for def in defs { made[def.id] = def } }
        for defs in sharedBy.values { for def in defs { made[def.id] = def } }
        byID = made
        return made[id]
    }

    /// What a pin's home calls itself, as a window has just seen it there
    /// (Tab.onHomeTitle): kept with the pin, wherever it is kept, and passed
    /// to the other windows. The one place a pin's title is learnt, so no
    /// window holds an older one to write back over it. This Mac's own: sync
    /// keeps it here rather than sending it (SyncItems.applyPins).
    static func retitle(_ id: UUID, _ title: String, from browser: Browser) {
        load()
        if let space = bySpace.first(where: { $0.value.contains { $0.id == id } })?.key,
           var defs = bySpace[space], let at = defs.firstIndex(where: { $0.id == id }) {
            guard defs[at].title != title else { return }
            defs[at].title = title
            bySpace[space] = defs
            save()
            NotificationCenter.default.post(name: changed, object: browser, userInfo: ["space": space])
        } else if let profile = sharedBy.first(where: { $0.value.contains { $0.id == id } })?.key,
                  var defs = sharedBy[profile], let at = defs.firstIndex(where: { $0.id == id }) {
            guard defs[at].title != title else { return }
            defs[at].title = title
            sharedBy[profile] = defs
            save()
            NotificationCenter.default.post(name: changed, object: browser, userInfo: ["shared": true, "profile": profile])
        }
    }

    /// The pins every space of a profile shows, in their order.
    static func shared(_ profile: UUID) -> [PinDef] {
        load()
        return sharedBy[profile] ?? []
    }

    /// Read once. Before there is a pins.json, the pins are the oldest
    /// window's, from its session files — every space's. The kept groups
    /// are read with them, before any window makes its rows, as taking in
    /// the folders of before may move a pin (readGroups).
    static func load() {
        guard !loaded else { return }
        loaded = true
        readPins()
        readGroups()
    }

    static func readPins() {
        if let saved = Store.readRecovering(file, ifMissing: true, onRestore: { Backups.Recovery.pins.record() },
                                            decode: { try? PinsFile.decode($0) }) {
            bySpace = saved.bySpace
            sharedBy = saved.sharedByProfile
            return
        }
        // Made again from the sessions, the pins have their ids but not
        // which folder each row was in: the folders are not known to be in
        // step until they are taken in again (Sync.foldersLost), so no row
        // is taken out of its folder everywhere for it.
        Sync.foldersLost()
        bySpace = [:]
        sharedBy = [:]
        let spaces = Spaces.read()
        for space in spaces {
            let defs = Session.read(space: space.id).tabs.compactMap { entry -> PinDef? in
                guard let letter = entry.pin else { return nil }
                return PinDef(id: entry.pinID ?? UUID(), letter: letter, home: entry.home ?? entry.url,
                              title: entry.title, name: entry.name, listed: entry.listed)
            }
            if !defs.isEmpty { bySpace[space.id] = defs }
        }
        // A folded row may have no tab, and an older session may not
        // say which pins were rows. Remember what the sessions did have
        // so a real unpin or change to a square before sync still counts.
        // The rebuilt file can outlive this launch before sync runs.
        for (profile, list) in Dictionary(grouping: spaces, by: \.profileID) {
            // Copies of a shared pin can come from sessions of different ages.
            var copies: RebuiltPins = [:]
            for space in list {
                for pin in bySpace[space.id] ?? [] {
                    copies[pin.id, default: [:]][space.id] = SessionPin(pin)
                }
            }
            Store.settings.set(try? PropertyListEncoder().encode(copies), forKey: rebuiltKey(profile))
        }
        save()
    }

    private static func rebuiltKey(_ profile: UUID) -> String { "sync.rebuiltPins." + profile.uuidString }

    /// Pin id, then space id. Keep enough to recognise an edit after a
    /// restart without copying page addresses or names into preferences.
    private typealias RebuiltPins = [UUID: [UUID: SessionPin]]

    private struct SessionPin: Codable, Equatable {
        let listed: Bool
        let details: Data

        init(_ pin: PinDef) {
            listed = pin.listed == true
            // A page can change its title without the user editing the pin.
            let fields = SyncMerge.text([pin.home, pin.letter, pin.name]) ?? ""
            details = Data(SHA256.hash(data: Data(fields.utf8)))
        }
    }

    /// Fill gaps in the sessions once, before sync compares them with
    /// what this profile last held. A readable pins file needs no repair.
    static func recover(_ agreed: [String: String], in spaces: [UUID], profile: UUID) {
        let key = rebuiltKey(profile)
        guard let data = Store.settings.data(forKey: key),
              let rebuilt = try? PropertyListDecoder().decode(RebuiltPins.self, from: data) else { return }
        let ids = Set(spaces)
        let local = bySpace.filter { ids.contains($0.key) }
        let shared = sharedBy[profile] ?? []
        let saved = SyncItems.applyPins(agreed, spaces: spaces, local: local, localShared: shared, keepsOwnTitles: true)
        guard !saved.bySpace.isEmpty || !saved.shared.isEmpty else {
            Store.settings.removeObject(forKey: key)
            return
        }
        let knownPins = saved.shared + saved.bySpace.values.flatMap { $0 }
        var rows = Set(knownPins.filter {
            $0.listed == true && rebuilt[$0.id]?.values.contains(where: { !$0.listed }) == true
        }.map(\.id))
        var here = Dictionary(shared.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var edited = Set(here.keys)
        var missing = rebuilt
        for space in spaces {
            for pin in local[space] ?? [] {
                // An edit to any copy wins over the other sessions.
                let before = missing[pin.id]?.removeValue(forKey: space)
                if before != SessionPin(pin) {
                    if before?.listed == true, pin.listed != true { rows.remove(pin.id) }
                    edited.insert(pin.id)
                    here[pin.id] = pin
                } else if here[pin.id] == nil {
                    here[pin.id] = pin
                }
            }
        }
        // Unpinning in one space leaves old copies in the other sessions.
        // Deleting a space or moving the pin is not an unpin.
        let unpinned = Set(saved.shared.map(\.id).filter {
            !edited.contains($0) && missing[$0]?.keys.contains(where: ids.contains) == true
        })
        for id in unpinned { here[id] = nil }

        func restore(_ mine: [PinDef], from known: [PinDef], shared: Bool = false) -> [PinDef] {
            let present = Set(mine.map(\.id))
            var pins = mine
            for (index, pin) in known.enumerated() where !present.contains(pin.id) {
                if rebuilt[pin.id] == nil, here[pin.id] == nil {
                    pins.insert(pin, at: min(index, pins.count))
                } else if shared, rebuilt[pin.id] != nil, let copy = here[pin.id] {
                    // Each space showing a shared pin kept a copy in its session.
                    pins.insert(copy, at: min(index, pins.count))
                }
            }
            for i in pins.indices where rows.contains(pins[i].id) { pins[i].listed = true }
            return pins
        }

        let every = restore(shared, from: saved.shared, shared: true)
        let sharedIDs = Set(every.map(\.id)).union(unpinned)
        var own: [UUID: [PinDef]] = [:]
        for space in spaces {
            let mine = (local[space] ?? []).filter { !sharedIDs.contains($0.id) }
            own[space] = restore(mine, from: saved.bySpace[space] ?? [])
        }
        let mark = Disk.mark()
        adopt(own, in: spaces, shared: every, profile: profile)
        // Retry a failed write even if the pins in memory already match.
        save()
        if Disk.drain(since: mark) { Store.settings.removeObject(forKey: key) }
    }

    /// Old pins or a row from sync may still name a live folder. Such a
    /// row belongs at the top, even if the folder is folded.
    private static func outsideFeeds(_ defs: [PinDef], excluding live: Set<UUID>) -> [PinDef] {
        guard !live.isEmpty else { return defs }
        var rows = defs
        for i in rows.indices where rows[i].group.map(live.contains) == true { rows[i].group = nil }
        return rows
    }

    private static func liveIDs(in space: UUID) -> Set<UUID> {
        Set((groupsBySpace[space] ?? []).filter(\.isLive).map(\.id))
    }

    private static func repairMembership(in space: UUID) -> Bool {
        guard let defs = bySpace[space] else { return false }
        let rows = outsideFeeds(defs, excluding: liveIDs(in: space))
        guard rows != defs else { return false }
        bySpace[space] = rows
        return true
    }

    /// A window's pins for a space, as they now are: kept, written, and
    /// passed to the other windows when they differ from what was there.
    static func set(_ space: UUID, _ defs: [PinDef], from browser: Browser) {
        load()
        let defs = outsideFeeds(defs, excluding: liveIDs(in: space))
        guard (bySpace[space] ?? []) != defs else { return }
        bySpace[space] = defs.isEmpty ? nil : defs
        save()
        NotificationCenter.default.post(name: changed, object: browser, userInfo: ["space": space])
    }

    /// A space's pins in the groups `into` names for theirs, as the folders
    /// of before are taken in (readGroups): kept, with no window to tell,
    /// none having made its rows from them yet.
    static func refile(_ space: UUID, into: [UUID: UUID]) {
        load()
        guard let defs = bySpace[space] else { return }
        let refiled = outsideFeeds(LegacyPinFolders.refiled(defs, into: into), excluding: liveIDs(in: space))
        guard refiled != defs else { return }
        bySpace[space] = refiled
        save()
    }

    // MARK: - the kept groups

    /// A space's kept groups, in order.
    static func groups(_ space: UUID) -> [TabGroup] {
        load()
        return groupsBySpace[space] ?? []
    }

    /// Only ordinary folders have counterparts on other devices.
    static func syncedFolders(_ space: UUID, base: [String: String] = [:]) -> [PinFolder] {
        groups(space).compactMap { group in
            guard !group.isLive else { return nil }
            return group.pinFolder(agreed: base[SyncItems.folderKey(space.uuidString, group.id)])
        }
    }

    /// The kept group of that id, and the space it is kept in: nil for any
    /// other, a window's own open group among them. Which area a group is
    /// in comes from here alone (Browser.area(ofGroup:)).
    static func keptGroup(_ id: UUID) -> (space: UUID, group: TabGroup)? {
        load()
        for (space, groups) in groupsBySpace {
            if let group = groups.first(where: { $0.id == id }) { return (space, group) }
        }
        return nil
    }

    /// A space's kept groups as they now are, kept and passed to the other
    /// windows when they changed. The groups first when rows go into a new
    /// one, so the rows rebuilt for the pins find theirs.
    static func setGroups(_ space: UUID, _ groups: [TabGroup], from browser: Browser?) {
        load()
        var seen = Set<UUID>()
        let groups = groups.filter { seen.insert($0.id).inserted }
        guard (groupsBySpace[space] ?? []) != groups else { return }
        groupsBySpace[space] = groups.isEmpty ? nil : groups
        saveGroups()
        if groups.contains(where: \.isLive), repairMembership(in: space) { save() }
        NotificationCenter.default.post(name: changed, object: browser, userInfo: ["space": space])
    }

    /// The kept groups read from disk, as the pins are first read and again
    /// whenever a test asks. kept-groups.json when it is there; before it
    /// ever was, the folders of pin-folders.json taken in once, whole: each
    /// the group of its id, so every row (PinDef.group) stays in it, its
    /// name, colour, icon and fold kept, folders once inside others
    /// flattened (LegacyPinFolders), and the moves that flattening was
    /// still waiting on honoured.
    ///
    /// Those moves are kept, in the new file, until the rows are on disk in
    /// their new groups: dropped sooner, a pins file that failed to write
    /// would leave its rows pointing at folders gone for good. Kept, the
    /// next read makes them again. The old file goes only once the new one
    /// is known to be on disk (Disk.drain(since:)); till then it is read
    /// again next time, and nothing is lost either way. A file that isn't
    /// one at all is set aside, never written over.
    static func readGroups() {
        let files = FileManager.default
        var read: KeptGroupsFile.Read?
        var migrating = false
        var restored = false
        // What the groups were isn't known when the file won't read, or
        // reads only in part, or is gone though it was written: sync must not
        // take that for none, but bring them back from what every device
        // agreed before it speaks for them again (Sync.foldersLost).
        let original = (try? Data(contentsOf: groupsFile)).flatMap(KeptGroupsFile.decode)
        if let original, original.whole {
            Store.settings.set(true, forKey: groupsKeptKey)
            read = original
        } else if files.fileExists(atPath: groupsFile.path) || Store.settings.bool(forKey: groupsKeptKey) {
            Sync.foldersLost()
            // An absent file alongside a legacy file can be an unfinished
            // migration. Finish it rather than restoring stale groups.
            let missing = !files.fileExists(atPath: legacyGroupsFile.path)
            read = Store.readRecovering(groupsFile, ifMissing: missing, onRestore: {
                restored = true
                Backups.Recovery.folders.record()
            }) { data -> KeptGroupsFile.Read? in
                guard let copy = KeptGroupsFile.decode(data), copy.whole else { return nil }
                return copy
            }
            // No complete copy survived. Keep what was legible, and sync
            // will ask for the other spaces' groups again.
            if read == nil, let original {
                read = original
                groupsBySpace = original.bySpace
                moved = original.moved
                saveGroups()
            }
        }
        if read == nil, let data = try? Data(contentsOf: legacyGroupsFile) {
            read = LegacyPinFolders.decode(data)
            if read == nil { Store.quarantine(legacyGroupsFile) } else { migrating = true }
        }
        groupsBySpace = read?.bySpace ?? [:]
        moved = read?.moved ?? [:]
        // A damaged list in one space can restore an older copy for all
        // of them. Sync can repair ordinary folders, never subscriptions.
        if restored, let original {
            groupsBySpace = original.recoveringLive(from: groupsBySpace)
            if groupsBySpace != read?.bySpace { saveGroups() }
        }
        var repaired = false
        for (space, groups) in groupsBySpace where groups.contains(where: \.isLive) {
            if repairMembership(in: space) { repaired = true }
        }
        if repaired { save() }
        let leftOver = !migrating && read != nil && files.fileExists(atPath: legacyGroupsFile.path)
        guard migrating || !moved.isEmpty || leftOver else { return }
        let mark = Disk.mark()
        for (space, into) in moved { refile(space, into: into) }
        if migrating || !moved.isEmpty { saveGroups() }
        guard Disk.drain(since: mark) else { return }
        // On disk, the rows in their groups and the groups with them.
        if !moved.isEmpty {
            moved = [:]
            saveGroups()
        }
        if files.fileExists(atPath: legacyGroupsFile.path) { Disk.remove(legacyGroupsFile) }
    }

    private static func saveGroups() {
        let read = KeptGroupsFile.Read(bySpace: groupsBySpace, moved: moved)
        Disk.write(groupsFile) { KeptGroupsFile.encode(read) }
        Store.settings.set(true, forKey: groupsKeptKey)
    }

    /// Set once kept-groups.json has been written: from then on, its being
    /// gone is a loss, not a Mac that never had groups.
    private static let groupsKeptKey = "pins.groups.kept"

    /// The shared pins as they now are, passed to the other windows, which
    /// take them into every space they hold. True when they changed.
    @discardableResult
    static func setShared(_ defs: [PinDef], from browser: Browser) -> Bool {
        load()
        let profile = browser.profileID
        guard (sharedBy[profile] ?? []) != defs else { return false }
        sharedBy[profile] = defs.isEmpty ? nil : defs
        save()
        NotificationCenter.default.post(name: changed, object: browser, userInfo: ["shared": true, "profile": profile])
        return true
    }

    /// Pins as another device left them (see Sync.swift): each of `spaces`
    /// given its list and the profile its shared one, and every window
    /// told of what changed, as when another window changes them. With
    /// `groups`, each of `spaces` given its kept groups too, before the rows
    /// rebuilt for the pins look for theirs.
    static func adopt(_ defs: [UUID: [PinDef]], in spaces: [UUID], shared: [PinDef], profile: UUID,
                      groups: [UUID: [TabGroup]]? = nil, localMove: Bool = false) {
        load()
        var changed: [UUID] = []
        // A stale copy may still refer to the space a folder moved from.
        let reserved = Set(groupsBySpace.values.flatMap { $0.filter(\.isLive).map(\.id) })
        if let groups {
            var regrouped = false
            for space in spaces {
                let local = groupsBySpace[space] ?? []
                // A move supplies both complete local lists. Sync only
                // knows ordinary folders and must leave feeds in place.
                let incoming = groups[space] ?? []
                let merged = localMove ? incoming : KeptGroupsFile.keepingLive(
                    local, among: incoming.filter { !reserved.contains($0.id) })
                guard local != merged else { continue }
                groupsBySpace[space] = merged.isEmpty ? nil : merged
                changed.append(space)
                regrouped = true
            }
            if regrouped { saveGroups() }
        }
        var repinned = false
        for space in spaces {
            let rows = outsideFeeds(defs[space] ?? [], excluding: reserved)
            guard (bySpace[space] ?? []) != rows else { continue }
            bySpace[space] = rows.isEmpty ? nil : rows
            if !changed.contains(space) { changed.append(space) }
            repinned = true
        }
        let sharedChanged = (sharedBy[profile] ?? []) != shared
        if sharedChanged { sharedBy[profile] = shared.isEmpty ? nil : shared }
        guard !changed.isEmpty || sharedChanged else { return }
        if repinned || sharedChanged { save() }
        for space in changed {
            NotificationCenter.default.post(name: Pins.changed, object: nil, userInfo: ["space": space])
        }
        if sharedChanged {
            NotificationCenter.default.post(name: Pins.changed, object: nil, userInfo: ["shared": true, "profile": profile])
        }
    }

    /// A profile deleted: the pins its spaces all showed go with it.
    static func forgetShared(of profile: UUID) {
        load()
        guard sharedBy.removeValue(forKey: profile) != nil else { return }
        save()
    }

    /// A space deleted: its pins go with it, and its kept groups.
    static func forget(_ space: UUID) {
        load()
        let removed = groupsBySpace.removeValue(forKey: space)
        for group in removed ?? [] where group.isLive { LiveFolders.forget(group.id) }
        let hadGroups = removed != nil
        let hadMoves = moved.removeValue(forKey: space) != nil
        if hadGroups || hadMoves { saveGroups() }
        guard bySpace.removeValue(forKey: space) != nil else { return }
        save()
    }

    /// The pins and the kept groups written again as they now are, changed
    /// or not: for something that is recorded as done only once it is on
    /// disk (PinShelf.bringBookmarks), so a write that failed before is
    /// tried again rather than taken as landed because nothing changed.
    static func write() {
        load()
        saveGroups()
        save()
    }

    private static func save() {
        let catalog = PinCatalog(bySpace: bySpace, sharedByProfile: sharedBy)
        Disk.write(file) { try? PinsFile.encode(catalog) }
    }
}
