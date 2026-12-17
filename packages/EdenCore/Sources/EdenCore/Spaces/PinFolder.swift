import Foundation

// A folder of pinned rows: a space's own, holding rows and never another
// folder. On the Mac it is a kept group (KeptGroups.swift there), drawn as
// a tab group is; on iPhone and iPad it is kept as this, in a file of its
// own (PinFoldersFile). Which folder a row is in is the row's own
// (PinDef.group). What syncs is its name, colour and icon (SyncItems);
// whether it is folded is each device's own.

public struct PinFolder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Folded on this device: its rows out of sight.
    public var folded: Bool
    /// Its colour by name, as the Mac keeps it ("sage"); nil for the plain
    /// one. Kept as it came, so a colour a device can't show still goes
    /// back as it was.
    public var colour: String?
    /// Its icon, "emoji:🌿" or "symbol:leaf.fill"; nil for none. Kept as it
    /// came, as the colour is.
    public var icon: String?

    public init(id: UUID = UUID(), name: String, folded: Bool = false, colour: String? = nil, icon: String? = nil) {
        self.id = id
        self.name = name
        self.folded = folded
        self.colour = colour
        self.icon = icon
    }

    /// The same keys as the Mac's kept groups, so either reads the other's.
    private enum CodingKeys: String, CodingKey {
        case id, name, colour, icon
        case folded = "collapsed"
    }

    /// Leniently, as the Mac reads its groups: no fold is open, and a colour
    /// or an icon that isn't text is none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        folded = (try? c.decodeIfPresent(Bool.self, forKey: .folded)) ?? false
        colour = try? c.decodeIfPresent(String.self, forKey: .colour)
        icon = try? c.decodeIfPresent(String.self, forKey: .icon)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(folded, forKey: .folded)
        try c.encodeIfPresent(colour, forKey: .colour)
        try c.encodeIfPresent(icon, forKey: .icon)
    }

    /// Its icon as either app reads it: an emoji, or a symbol by name; nil
    /// for none, or for one this Eden doesn't know.
    public enum Icon: Equatable, Sendable {
        case emoji(String)
        case symbol(String)
    }

    public var iconShown: Icon? {
        guard let icon else { return nil }
        if icon.hasPrefix("emoji:"), icon.count > 6 { return .emoji(String(icon.dropFirst(6))) }
        if icon.hasPrefix("symbol:"), icon.count > 7 { return .symbol(String(icon.dropFirst(7))) }
        return nil
    }

    /// A folder always has a name.
    public static func name(_ typed: String) -> String {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "New Folder" : String(trimmed.prefix(200))
    }
}

/// pin-folders.json: each space's folders under its id, in order. Read
/// leniently: a folder that won't read is passed by and the others kept,
/// but the file is then not whole, and what it held not known. An empty
/// list is never written.
public enum PinFoldersFile {
    public static let name = "pin-folders.json"

    /// The file as read: each space's folders, and whether all of it read.
    public struct Read: Equatable, Sendable {
        public var bySpace: [UUID: [PinFolder]] = [:]
        /// Every space's list, and every folder in it, read.
        public var whole = true
    }

    /// Nil only for a file that isn't one at all, to be set aside rather
    /// than written over. A key that isn't a space's is a newer Eden's, and
    /// passed by.
    public static func decode(_ data: Data) -> Read? {
        guard let top = try? JSONDecoder().decode([String: LenientList].self, from: data) else { return nil }
        var out = Read()
        for (key, list) in top {
            guard let space = UUID(uuidString: key) else { continue }
            if !list.whole { out.whole = false }
            var seen = Set<UUID>()
            let folders = list.folders.filter { seen.insert($0.id).inserted }
            if !folders.isEmpty { out.bySpace[space] = folders }
        }
        return out
    }

    public static func encode(_ bySpace: [UUID: [PinFolder]]) throws -> Data {
        var out: [String: [PinFolder]] = [:]
        for (space, folders) in bySpace where !folders.isEmpty { out[space.uuidString] = folders }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(out)
    }

    /// A space's list, each folder that reads.
    private struct LenientList: Decodable {
        let folders: [PinFolder]
        let whole: Bool

        init(from decoder: Decoder) throws {
            guard var list = try? decoder.unkeyedContainer() else {
                folders = []
                whole = false
                return
            }
            var read: [PinFolder] = []
            var whole = true
            while !list.isAtEnd {
                if let folder = try? list.decode(PinFolder.self) {
                    read.append(folder)
                } else {
                    whole = false
                    // Past the one that won't read.
                    _ = try? list.decode(Skipped.self)
                }
            }
            folders = read
            self.whole = whole
        }
    }

    /// Anything, read to be passed by.
    private struct Skipped: Decodable {
        init(from decoder: Decoder) throws {}
    }
}

/// A space's pinned rows and folders as they are drawn, the same on every
/// device: at the top its rows and folders in their order, each folder where
/// its first row stands, holding all its rows; a row whose folder isn't
/// there is at the top. A folder with no row stands right after the folder
/// before it in `folders`, or first. The Mac's column lays out its tabs and
/// tab groups by the same rule (ColumnTree there), through `lay`.
public enum PinTree {
    /// A member at the top, or a folder holding its members.
    public enum Laid<Member, Folder> {
        case member(Member)
        case folder(Folder, [Member])
    }

    public enum Item: Equatable, Identifiable, Sendable {
        case row(PinDef)
        case folder(PinFolder, [PinDef])

        public var id: UUID {
            switch self {
            case .row(let def): return def.id
            case .folder(let folder, _): return folder.id
            }
        }
    }

    /// `rows`: the space's own rows (listed pins) in their order.
    public static func items(rows: [PinDef], folders: [PinFolder]) -> [Item] {
        lay(rows, folder: \.group, folders: folders, id: \.id, keepingEmpty: true).map { laid in
            switch laid {
            case .member(let row): return .row(row)
            case .folder(let folder, let rows): return .folder(folder, rows)
            }
        }
    }

    /// Any members in any folders, by that rule. Without `keepingEmpty`, a
    /// folder with no member isn't laid at all, as a tab group goes with its
    /// last tab.
    public static func lay<Member, Folder>(_ members: [Member], folder: (Member) -> UUID?, folders: [Folder],
                                           id: (Folder) -> UUID, keepingEmpty: Bool) -> [Laid<Member, Folder>] {
        let byID = Dictionary(folders.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        func home(_ member: Member) -> UUID? { folder(member).flatMap { byID[$0] == nil ? nil : $0 } }
        var held: [UUID: [Member]] = [:]
        for member in members { if let at = home(member) { held[at, default: []].append(member) } }
        var placed = Set<UUID>()
        var out: [Laid<Member, Folder>] = []
        var outIDs: [UUID?] = []
        for member in members {
            guard let at = home(member), let found = byID[at] else {
                out.append(.member(member))
                outIDs.append(nil)
                continue
            }
            if placed.insert(at).inserted {
                out.append(.folder(found, held[at] ?? []))
                outIDs.append(at)
            }
        }
        guard keepingEmpty else { return out }
        // Each empty folder noted under the folder before it, then put in as
        // the items are laid down again, rather than looked for in `out` one
        // by one: on the Mac, 750 folded folders with no tab in them took
        // 88 ms on every change to a pin that way.
        var after: [UUID?: [Folder]] = [:]
        var before: UUID?
        for each in folders {
            if placed.insert(id(each)).inserted { after[before, default: []].append(each) }
            before = id(each)
        }
        guard !after.isEmpty else { return out }
        var laid: [Laid<Member, Folder>] = []
        laid.reserveCapacity(out.count + after.values.reduce(0) { $0 + $1.count })
        // Right after the folder it follows, and those following it right
        // after it in turn; of two after the same one, the later first, as
        // inserting each there in turn had them.
        func layAfter(_ at: UUID?) {
            var next = after[at] ?? []
            while let each = next.popLast() {
                laid.append(.folder(each, []))
                next += after[id(each)] ?? []
            }
        }
        layAfter(nil)
        for (item, at) in zip(out, outIDs) {
            laid.append(item)
            if let at { layAfter(at) }
        }
        return laid
    }
}
