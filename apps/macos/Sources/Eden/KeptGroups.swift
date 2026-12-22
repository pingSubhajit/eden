import EdenCore
import Foundation

// The kept area's groups on disk (see Column.swift). They are kept with the
// pins, by the pins store (Pins.groups), per space and shared by every
// window, and written and passed on as the pins are (Pins.changed); which
// group a row is in is the row's own (PinDef.group, in pins.json).
//
// They have a file of their own, kept-groups.json, beside pins.json rather
// than in it: an Eden from before reads pins.json as nothing but lists of
// pins, and a file it can't read is one it starts again from its sessions
// and writes over, every row's group with it.
//
// Before, the same groups were folders of pinned rows, in pin-folders.json.
// That file is read once (Pins.readGroups) and taken in whole: each folder
// becomes the kept group of the same id, so every row stays in it, with its
// name, colour, icon and whether it was folded; folders an Eden before that
// kept inside others are flattened as they always were (LegacyPinFolders).
// It goes only once kept-groups.json is on disk.

/// kept-groups.json: each space's kept groups under its id, in order, and,
/// under `movedKey`, where the rows of each folder flattened on the way in
/// go, while those rows may not be on disk in it yet (see Pins.readGroups).
enum KeptGroupsFile {
    static let name = "kept-groups.json"

    /// The key the moves wait under, beside the spaces': not a space's id,
    /// so a reader that doesn't know it passes it by.
    static let movedKey = "moved"

    /// The file as read: each space's groups, and, by space, the group each
    /// flattened folder's rows go into.
    struct Read: Equatable {
        var bySpace: [UUID: [TabGroup]] = [:]
        var moved: [UUID: [UUID: UUID]] = [:]
        /// Only these spaces need their subscriptions from a backup. A
        /// space absent from the file may have had its last folder deleted.
        var unreadable: Set<UUID> = []
        var whole: Bool { unreadable.isEmpty }

        func recoveringLive(from backup: [UUID: [TabGroup]]) -> [UUID: [TabGroup]] {
            let here = Set(bySpace.values.flatMap { $0.filter(\.isLive).map(\.id) })
            var result = backup
            for space in Set(backup.keys).union(bySpace.keys) {
                // A live folder may already have moved to another space.
                let copy = (backup[space] ?? []).filter { !here.contains($0.id) }
                let local = unreadable.contains(space) ? copy : bySpace[space] ?? []
                let groups = KeptGroupsFile.keepingLive(local, among: copy)
                result[space] = groups.isEmpty ? nil : groups
            }
            return result
        }
    }

    /// Keep the old group keys at the top level. Only this file adds the
    /// subscription and the last posts, so they are available offline.
    private struct Record: Codable {
        var group: TabGroup
        private enum Keys: String, CodingKey { case feed, items }

        init(_ group: TabGroup) { self.group = group }

        init(from decoder: Decoder) throws {
            group = try TabGroup(from: decoder)
            let c = try decoder.container(keyedBy: Keys.self)
            guard let url = try? c.decode(URL.self, forKey: .feed), Feed.isWeb(url) else { return }
            group.feed = url
            if let posts = try? c.decode([FeedItem].self, forKey: .items) {
                var seen = Set<UUID>()
                group.items = Array(posts.filter { Feed.isWeb($0.link) && seen.insert($0.id).inserted }.prefix(LiveFolders.most))
            }
        }

        func encode(to encoder: Encoder) throws {
            try group.encode(to: encoder)
            guard let feed = group.feed else { return }
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(feed, forKey: .feed)
            try c.encodeIfPresent(group.items, forKey: .items)
        }
    }

    /// Leniently: a space whose list won't read is passed by, and the file
    /// said not to be whole, never a file that loses every other space's.
    /// Nil only for a file that isn't one at all, to be set aside rather
    /// than written over.
    static func decode(_ data: Data) -> Read? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var out = Read(moved: moves(top[movedKey]))
        for (key, value) in top {
            guard let space = UUID(uuidString: key) else { continue }
            guard value is [Any], let raw = try? JSONSerialization.data(withJSONObject: value),
                  let read = try? JSONDecoder().decode([Record].self, from: raw)
            else {
                out.unreadable.insert(space)
                continue
            }
            var seen = Set<UUID>()
            let groups = read.map(\.group).filter { seen.insert($0.id).inserted }
            if !groups.isEmpty { out.bySpace[space] = groups }
        }
        return out
    }

    /// Every space's groups, an empty list never written. Always a file, an
    /// empty one too: that it is there says pin-folders.json was taken in.
    static func encode(_ read: Read) -> Data? {
        var out: [String: Any] = [:]
        for (space, groups) in read.bySpace where !groups.isEmpty {
            guard let raw = try? JSONEncoder().encode(groups.map(Record.init)),
                  let list = try? JSONSerialization.jsonObject(with: raw) else { return nil }
            out[space.uuidString] = list
        }
        let moves = read.moved.filter { !$0.value.isEmpty }
        if !moves.isEmpty {
            out[movedKey] = Dictionary(uniqueKeysWithValues: moves.map { space, into in
                (space.uuidString, Dictionary(uniqueKeysWithValues: into.map { ($0.key.uuidString, $0.value.uuidString) }))
            })
        }
        return try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    }

    /// Sync orders only ordinary folders. Leave each live folder after
    /// its nearest surviving neighbour, even if a stale copy of its id
    /// comes back as an ordinary folder.
    static func keepingLive(_ local: [TabGroup], among incoming: [TabGroup]) -> [TabGroup] {
        let live = Set(local.filter(\.isLive).map(\.id))
        let ordinary = incoming.filter { !$0.isLive && !live.contains($0.id) }
        guard !live.isEmpty else { return ordinary }
        let remaining = Set(ordinary.map(\.id))
        var after: [UUID?: [TabGroup]] = [:]
        var previous: UUID?
        for group in local {
            if group.isLive { after[previous, default: []].append(group) }
            else if remaining.contains(group.id) { previous = group.id }
        }
        var groups = after[nil] ?? []
        for group in ordinary {
            groups.append(group)
            groups += after[group.id] ?? []
        }
        return groups
    }

    /// The moves as written, by space: anything that doesn't read is passed by.
    static func moves(_ value: Any?) -> [UUID: [UUID: UUID]] {
        var out: [UUID: [UUID: UUID]] = [:]
        for (key, value) in value as? [String: [String: String]] ?? [:] {
            guard let space = UUID(uuidString: key) else { continue }
            for (from, to) in value {
                guard let from = UUID(uuidString: from), let to = UUID(uuidString: to) else { continue }
                out[space, default: [:]][from] = to
            }
        }
        return out
    }
}

/// pin-folders.json, as the Edens before kept groups wrote it: each space's
/// folders of pinned rows, and the moves a flattening was still waiting on.
/// Only read, once, into kept-groups.json (Pins.readGroups).
enum LegacyPinFolders {
    static let name = "pin-folders.json"

    /// A folder as it was written: a kept group's fields under the same
    /// keys, read as leniently (TabGroup's decoding), and, from an Eden
    /// before folders were one level deep, the folder it was in.
    private struct Nesting: Decodable {
        let id: UUID
        let parent: UUID?

        private enum Keys: String, CodingKey { case id, parent }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = try c.decode(UUID.self, forKey: .id)
            parent = try? c.decodeIfPresent(UUID.self, forKey: .parent)
        }
    }

    /// The file as kept groups: each folder the group of its id, one level
    /// deep, and where the rows of every folder that was inside another
    /// go, the moves the file was already waiting on among them. Leniently,
    /// as the file was always read; nil for a file that isn't one at all.
    static func decode(_ data: Data) -> KeptGroupsFile.Read? {
        guard let top = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var out = KeptGroupsFile.Read(moved: KeptGroupsFile.moves(top[KeptGroupsFile.movedKey]))
        for (key, value) in top {
            guard let space = UUID(uuidString: key),
                  let raw = try? JSONSerialization.data(withJSONObject: value),
                  let read = try? JSONDecoder().decode([TabGroup].self, from: raw), !read.isEmpty
            else { continue }
            var seen = Set<UUID>()
            let groups = read.filter { seen.insert($0.id).inserted }
            let nesting = (try? JSONDecoder().decode([Nesting].self, from: raw)) ?? []
            let parents = Dictionary(nesting.compactMap { nest in nest.parent.map { (nest.id, $0) } },
                                     uniquingKeysWith: { first, _ in first })
            let flat = flattened(groups, parents: parents)
            out.bySpace[space] = flat.groups
            out.moved[space, default: [:]].merge(flat.into) { _, nested in nested }
            if out.moved[space]?.isEmpty == true { out.moved[space] = nil }
        }
        return out
    }

    /// The folders an Eden from before kept, some inside others by
    /// `parents`, one level deep: each folder inside another goes, and what
    /// it held belongs to the folder at the top it was in (`into`, by the
    /// folder that went). Past a parent that is gone, a folder is at the
    /// top already; round a loop, the one of it listed first is the top.
    static func flattened(_ groups: [TabGroup], parents: [UUID: UUID]) -> (groups: [TabGroup], into: [UUID: UUID]) {
        let place = Dictionary(groups.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var into: [UUID: UUID] = [:]
        for group in groups {
            var chain = [group.id]
            var top = group.id
            while let current = chain.last, let parent = parents[current], place[parent] != nil {
                if let looped = chain.firstIndex(of: parent) {
                    top = chain[looped...].min { (place[$0] ?? 0) < (place[$1] ?? 0) } ?? parent
                    break
                }
                chain.append(parent)
                top = parent
            }
            if top != group.id { into[group.id] = top }
        }
        return (groups.filter { into[$0.id] == nil }, into)
    }

    /// The rows of a folder that went (`into`, see flattened) in the group
    /// at the top it was in.
    static func refiled(_ pins: [PinDef], into: [UUID: UUID]) -> [PinDef] {
        pins.map { pin in
            guard let group = pin.group, let top = into[group] else { return pin }
            var pin = pin
            pin.group = top
            return pin
        }
    }
}

/// A kept group as the other devices know it, a folder of pinned rows
/// (EdenCore's PinFolder, which syncs): the same id, name and fold, its
/// colour by name, Stone being none, and its icon as it is kept.
extension TabGroup {
    var pinFolder: PinFolder {
        PinFolder(id: id, name: name, folded: collapsed, colour: colour == .stone ? nil : colour.rawValue, icon: icon?.text)
    }

    /// As it is sent, given what was last agreed for it (its item's text):
    /// a colour or an icon another device gave it, which this Mac can't
    /// show and so keeps as Stone or none, goes back as it came rather than
    /// taken away everywhere.
    func pinFolder(agreed text: String?) -> PinFolder {
        var folder = pinFolder
        guard let agreed = text.flatMap({ SyncMerge.value(SyncedPinFolder.self, $0) }) else { return folder }
        if colour == .stone, let other = agreed.colour, GroupColour(rawValue: other) == nil { folder.colour = other }
        if icon == nil, let other = agreed.icon, GroupIcon(text: other) == nil { folder.icon = other }
        return folder
    }

    /// A colour or an icon this Eden doesn't know is none here.
    init(_ folder: PinFolder) {
        self.init(id: folder.id, name: folder.name, collapsed: folder.folded,
                  colour: folder.colour.flatMap(GroupColour.init(rawValue:)) ?? .stone,
                  icon: folder.icon.flatMap(GroupIcon.init(text:)))
    }
}
