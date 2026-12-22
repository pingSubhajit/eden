import EdenCore
import Foundation

/// A layout can travel between Macs. Only links within it need identifiers.
/// A profile's home is a place in its list, never a file or a website store
/// that the Mac reading it could be asked to open.
struct LayoutArchive: Codable {
    private let version: Int
    private let profiles: [SavedProfile]

    private struct SavedProfile: Codable {
        let name: String
        let home: Int
        let shared: [PinDef]
        let spaces: [SavedSpace]
    }

    private struct SavedSpace: Codable {
        let name: String
        let colour: Int
        let gradient: SpaceGradient?
        let strength: SpaceStrength?
        let icon: String
        let sharesSignIns: Bool
        let pins: [PinDef]
        let kept: [TabGroup]
        let row: Row
    }

    /// Separate from Session.Entry so adding something to the local session
    /// never sends it to iCloud. A pin gets its home and letter from pins.json.
    private struct Page: Codable {
        let url: String
        let title: String
        let name: String?
        let pinID: UUID?
        let groupID: UUID?
        let muted: Bool
        let foreignTitle: Bool?
    }

    private struct Row: Codable {
        var tabs: [Page] = []
        var groups: [TabGroup] = []
        var active = -1
        var splits: [Session.Split] = []
    }

    var summary: String {
        let spaces = profiles.flatMap(\.spaces)
        let pins = profiles.reduce(0) { $0 + $1.shared.count } + spaces.reduce(0) { $0 + $1.pins.count }
        let tabs = spaces.reduce(0) { $0 + $1.row.tabs.filter { $0.pinID == nil }.count }
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)" + (n == 1 ? "" : "s") }
        return [count(profiles.count, "profile"), count(spaces.count, "space"),
                count(pins, "pin"), count(tabs, "tab")].joined(separator: ", ")
    }

    private enum Failure: LocalizedError {
        case invalid, local, write

        var errorDescription: String? {
            switch self {
            case .invalid: "Eden couldn’t read this layout."
            case .local: "Eden couldn’t read the current layout. Nothing was restored."
            case .write: "Eden couldn’t finish saving the layout. Some recovered profiles may be incomplete."
            }
        }
    }

    // MARK: - The files committed when the copy was taken

    static func capture(files: [String: Data]) throws -> LayoutArchive {
        guard ["profiles.json", "spaces.json", "session.json", "windows.json", "pins.json",
               KeptGroupsFile.name, LegacyPinFolders.name].contains(where: { files[$0] != nil })
        else { throw Failure.invalid }
        let decoder = JSONDecoder()
        var people = try files["profiles.json"].map { try decoder.decode([Profile].self, from: $0) } ?? []
        if !people.contains(where: \.isPersonal) { people.insert(.personal, at: 0) }
        let saved = try files["spaces.json"].map(SpacesFile.decode) ?? []
        guard Set(people.map(\.id)).count == people.count, Set(saved.map(\.id)).count == saved.count,
              saved.allSatisfy({ !$0.isFirst || $0.profileID == Profile.personalID }) else { throw Failure.invalid }
        let spaces = SpacesFile.spaces(from: saved, orderKept: true, home: { _ in nil })
        let byProfile = Dictionary(grouping: spaces, by: \.profileID)
        guard byProfile.count == people.count else { throw Failure.invalid }

        let catalog = try files["pins.json"].map(PinsFile.decode)
        let groups = try keptGroups(files)
        let rows = try sessions(files, spaces: spaces)
        let profiles = try people.map { profile -> SavedProfile in
            guard let mine = byProfile[profile.id], let home = mine.firstIndex(where: { $0.id == profile.home })
            else { throw Failure.invalid }
            let shared = (catalog?.shared(by: profile.id) ?? []).filter { web($0.home) }
            let sharedIDs = Set(shared.map(\.id))
            let layouts = mine.map { space -> SavedSpace in
                let sessions = rows[space.id] ?? []
                let kept = (groups.bySpace[space.id] ?? []).filter { !$0.isLive }
                let known = Set(kept.map(\.id))
                var pins = catalog?.pins(of: space.id) ?? []
                // Before pins.json, a space's pins lived in its session.
                if catalog == nil, let first = sessions.first {
                    pins = first.tabs.compactMap { entry in
                        guard let letter = entry.pin, web(entry.url) else { return nil }
                        return PinDef(id: entry.pinID ?? UUID(), letter: letter, home: entry.home ?? entry.url,
                                      title: entry.title, name: entry.name, listed: entry.listed)
                    }
                }
                pins = LegacyPinFolders.refiled(pins, into: groups.moved[space.id] ?? [:])
                    .filter { web($0.home) && !sharedIDs.contains($0.id) }
                for i in pins.indices where pins[i].group.map(known.contains) != true { pins[i].group = nil }
                let row = gather(sessions, own: pins, shared: shared)
                return SavedSpace(name: space.name, colour: space.tintIndex ?? 0,
                                  gradient: space.gradient, strength: space.strength, icon: space.symbol,
                                  sharesSignIns: space.id == profile.home || space.sharesSignIns == true,
                                  pins: pins, kept: kept, row: row)
            }
            return SavedProfile(name: profile.name, home: home, shared: shared, spaces: layouts)
        }
        return try LayoutArchive(profiles: profiles)
    }

    private static func keptGroups(_ files: [String: Data]) throws -> KeptGroupsFile.Read {
        let current = files[KeptGroupsFile.name]
        guard let data = current ?? files[LegacyPinFolders.name] else { return .init() }
        // The migration readers re-encode each list with JSONSerialization,
        // which requires a container at the top level.
        guard let top = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              top.allSatisfy({ UUID(uuidString: $0.key) == nil || $0.value is [Any] }) else { throw Failure.invalid }
        if current != nil {
            guard let read = KeptGroupsFile.decode(data), read.whole else { throw Failure.invalid }
            return read
        }
        guard let read = LegacyPinFolders.decode(data) else { throw Failure.invalid }
        return read
    }

    /// The oldest window of each profile owns its session files. Unless
    /// first overall it also appears in windows.json with those same rows.
    /// Fold the other windows into each space in order. Two ordinary tabs
    /// at one address are still two tabs.
    private static func sessions(_ files: [String: Data], spaces: [Space]) throws -> [UUID: [Session.Shape]] {
        let decoder = JSONDecoder()
        var rows: [UUID: [Session.Shape]] = [:]
        var owner: [UUID: UUID] = [:]
        for space in spaces {
            owner[space.id] = space.profileID
            if let data = files[SpaceSessionFile.name(for: space.id, stem: "session")] {
                rows[space.id] = [try decoder.decode(Session.Shape.self, from: data)]
            }
        }
        if let data = files["windows.json"] {
            // WindowRecord deliberately falls back to no rows on a failed
            // decode. A recovery copy must report the failure instead.
            struct Window: Decodable {
                let space: UUID
                let rows: [String: Session.Shape]
            }
            var seen = Set<UUID>()
            for window in try decoder.decode([Window].self, from: data) {
                guard let profile = owner[window.space] else { continue }
                let first = seen.insert(profile).inserted
                for (key, row) in window.rows {
                    guard let id = UUID(uuidString: key), owner[id] == profile else { continue }
                    if !first || rows[id] == nil { rows[id, default: []].append(row) }
                }
            }
        }
        return rows
    }

    private static func gather(_ sessions: [Session.Shape], own: [PinDef], shared: [PinDef]) -> Row {
        var row = Row()
        let pins = shared + own
        var remaining = Set(pins.map(\.id))
        var seenGroups = Set<UUID>()
        for session in sessions {
            var groups: [UUID: UUID] = [:]
            for group in session.groups ?? [] where groups[group.id] == nil {
                // A group belongs to one window, even when another has a
                // copy of it. Keep the two sets of tabs apart.
                var copy = group
                if !seenGroups.insert(group.id).inserted { copy.id = UUID() }
                groups[group.id] = copy.id
                row.groups.append(copy)
            }
            var places: [Int: Int] = [:]
            for (index, entry) in session.tabs.enumerated() {
                guard web(entry.url) else { continue }
                var pin: UUID?
                if let letter = entry.pin {
                    let id = entry.pinID ?? pins.first {
                        $0.letter == letter && $0.home == (entry.home ?? entry.url) && remaining.contains($0.id)
                    }?.id
                    guard let id, remaining.remove(id) != nil else { continue }
                    pin = id
                }
                places[index] = row.tabs.count
                let group = pin == nil ? entry.groupID.flatMap { groups[$0] } : nil
                row.tabs.append(Page(url: entry.url, title: entry.title, name: entry.name, pinID: pin,
                                     groupID: group, muted: entry.muted, foreignTitle: entry.foreignTitle))
            }
            if row.active < 0, let active = places[session.active] { row.active = active }
            for split in session.splits {
                guard (2...TabSplit.most).contains(split.tabs.count) else { continue }
                let kept = split.tabs.indices.filter { places[split.tabs[$0]] != nil }
                let members = kept.compactMap { places[split.tabs[$0]] }
                guard members.count >= 2 else { continue }
                // Pinned layouts travel on the pins themselves. For other
                // splits remove excluded pages just as closing them would.
                guard members.allSatisfy({ row.tabs[$0].pinID == nil }) else { continue }
                let ids = split.tabs.map { _ in UUID() }
                var layout = TabSplit(tabs: ids, axis: split.axis, sizes: split.sizes,
                                      lanes: split.lanes, across: split.across)
                for i in ids.indices where !kept.contains(i) { layout.remove(ids[i]) }
                row.splits.append(Session.Split(tabs: members, axis: layout.axis, sizes: layout.sizes,
                                                focused: split.focused.flatMap { places[$0] },
                                                lanes: layout.isFlat ? nil : layout.lanes,
                                                across: layout.isFlat ? nil : layout.across))
            }
        }
        let used = Set(row.tabs.compactMap(\.groupID))
        row.groups.removeAll { !used.contains($0.id) }
        return row
    }

    // MARK: - Reading a copy

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(Int.self, forKey: .version) == 1 else { throw Failure.invalid }
        try self.init(profiles: values.decode([SavedProfile].self, forKey: .profiles))
    }

    /// Both ways in check the entire layout before anyone can restore it.
    private init(profiles: [SavedProfile]) throws {
        // Each profile rewrites the shared lists and each space creates a
        // file. Bound that work even for a small copy full of empty spaces.
        guard (1...128).contains(profiles.count), profiles.reduce(0, { $0 + $1.spaces.count }) <= 2048
        else { throw Failure.invalid }
        for profile in profiles {
            guard profile.spaces.indices.contains(profile.home), profile.spaces[profile.home].sharesSignIns,
                  !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.invalid }
            var shared = Set<UUID>()
            for pin in profile.shared {
                guard shared.insert(pin.id).inserted, Self.web(pin.home), pin.group == nil else { throw Failure.invalid }
            }
            for space in profile.spaces {
                let kept = Set(space.kept.map(\.id))
                guard kept.count == space.kept.count, SpaceAppearance.colours.indices.contains(space.colour),
                      SpaceAppearance.icons.contains(space.icon) else { throw Failure.invalid }
                var pins = Set<UUID>()
                for pin in space.pins {
                    guard !shared.contains(pin.id), pins.insert(pin.id).inserted, Self.web(pin.home),
                          pin.group.map({ kept.contains($0) && pin.listed == true }) ?? true else { throw Failure.invalid }
                }
                try Self.validate(space.row, pins: pins, shared: shared)
            }
        }
        version = 1
        self.profiles = profiles
    }

    private static func validate(_ row: Row, pins: Set<UUID>, shared: Set<UUID>) throws {
        let groups = Set(row.groups.map(\.id))
        guard groups.count == row.groups.count, row.active == -1 || row.tabs.indices.contains(row.active)
        else { throw Failure.invalid }
        var used = Set<UUID>()
        for page in row.tabs {
            guard web(page.url), page.groupID.map(groups.contains) ?? true else { throw Failure.invalid }
            if let pin = page.pinID {
                guard pins.contains(pin) || shared.contains(pin), used.insert(pin).inserted, page.groupID == nil
                else { throw Failure.invalid }
            }
        }
        var paired = Set<Int>()
        for split in row.splits {
            guard (2...TabSplit.most).contains(split.tabs.count), let first = split.tabs.first,
                  row.tabs.indices.contains(first), split.sizes.count == (split.lanes?.count ?? split.tabs.count),
                  split.sizes.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 1 }),
                  abs(split.sizes.reduce(0, +) - 1) < 0.000001,
                  split.focused.map(split.tabs.contains) ?? true else { throw Failure.invalid }
            if let lanes = split.lanes {
                guard (2...split.tabs.count).contains(lanes.count), lanes.allSatisfy({ (1...TabSplit.most).contains($0) }),
                      lanes.reduce(0, +) == split.tabs.count, let across = split.across, across.count == split.tabs.count,
                      across.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 1 }) else { throw Failure.invalid }
                var start = 0
                for count in lanes {
                    let end = start + count
                    guard abs(across[start..<end].reduce(0, +) - 1) < 0.000001 else { throw Failure.invalid }
                    start = end
                }
            } else if split.across != nil { throw Failure.invalid }
            for (offset, place) in split.tabs.enumerated() {
                guard place == first + offset, row.tabs.indices.contains(place), paired.insert(place).inserted,
                      row.tabs[place].pinID == nil, row.tabs[place].groupID == row.tabs[first].groupID
                else { throw Failure.invalid }
            }
        }
    }

    private static let secrets: Set<String> = [
        "password", "passwd", "token", "access_token", "id_token", "refresh_token", "auth_token",
        "code", "api_key", "apikey", "client_secret", "session", "session_id", "sessionid",
        "signature", "x-amz-signature", "x-goog-signature", "authorization", "auth"
    ]

    /// Skip the whole page when a link carries sign-in details. Its title
    /// may be the address too.
    private static func web(_ text: String) -> Bool {
        guard let parts = URLComponents(string: text, encodingInvalidCharacters: false),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty, parts.percentEncodedUser == nil, parts.percentEncodedPassword == nil,
              parts.url != nil else { return false }
        for encoded in [parts.percentEncodedQuery, parts.percentEncodedFragment].compactMap({ $0 }) {
            guard let field = encoded.removingPercentEncoding else { return false }
            for item in field.split(whereSeparator: { "&?;#".contains($0) }) {
                if let equal = item.firstIndex(of: "="), secrets.contains(item[..<equal].lowercased()) { return false }
            }
        }
        return true
    }

    // MARK: - Restore

    @MainActor
    func restore() throws -> [Profile] {
        // The shared files will be extended. Don't let a damaged local
        // list read as empty and replace it with just the recovered one.
        Disk.drain()
        try Self.checkLocalFiles()
        try Self.checkedWrite { Pins.load() }
        var made: [Profile] = []
        for profile in profiles {
            let shared = Self.copyPins(profile.shared, groups: [:])
            var spaces: [Space] = []
            var pins: [UUID: [PinDef]] = [:]
            var groups: [UUID: [TabGroup]] = [:]
            var sessions: [UUID: Session.Shape] = [:]
            for saved in profile.spaces {
                let space = Space(id: UUID(), name: saved.name, colour: saved.colour, icon: saved.icon,
                                  sharesSignIns: saved.sharesSignIns, gradient: saved.gradient, strength: saved.strength)
                spaces.append(space)
                let kept = Self.copyGroups(saved.kept)
                groups[space.id] = kept.groups
                let own = Self.copyPins(saved.pins, groups: kept.ids)
                pins[space.id] = own.pins
                sessions[space.id] = Self.session(saved.row, pins: own.byOldID, shared: shared.byOldID)
            }

            // Land the rows under their new names first. A failed session
            // write needn't leave a profile pointing at half a layout.
            do {
                try Self.checkedWrite {
                    for (id, row) in sessions { Session.write(space: id, row) }
                }
            } catch {
                for id in sessions.keys { Session.erase(space: id) }
                throw error
            }
            var added: Profile?
            try Self.checkedWrite {
                let new = Profiles.shared.add(named: "Recovered " + profile.name, home: spaces[profile.home])
                added = new
            }
            guard let new = added else { throw Failure.write }
            for i in spaces.indices { spaces[i].profile = new.id }
            try Self.checkedWrite {
                if spaces.count > 1 { Spaces.write(spaces, profile: new.id) }
                Pins.adopt(pins, in: spaces.map(\.id), shared: shared.pins, profile: new.id, groups: groups)
            }
            made.append(new)
        }
        return made
    }

    private static func copyGroups(_ groups: [TabGroup]) -> (groups: [TabGroup], ids: [UUID: UUID]) {
        var ids: [UUID: UUID] = [:]
        let copies = groups.map { group in
            var copy = group
            copy.id = UUID()
            ids[group.id] = copy.id
            return copy
        }
        return (copies, ids)
    }

    private static func copyPins(_ pins: [PinDef], groups: [UUID: UUID]) -> (pins: [PinDef], byOldID: [UUID: PinDef]) {
        var byOldID: [UUID: PinDef] = [:]
        var pairs: [UUID: UUID] = [:]
        let copies = pins.map { pin in
            var copy = pin
            copy.id = UUID()
            if let pair = pin.pair {
                let fresh = pairs[pair] ?? UUID()
                pairs[pair] = fresh
                copy.pair = fresh
            }
            copy.group = pin.group.flatMap { groups[$0] }
            byOldID[pin.id] = copy
            return copy
        }
        return (copies, byOldID)
    }

    private static func session(_ row: Row, pins: [UUID: PinDef], shared: [UUID: PinDef]) -> Session.Shape {
        let groups = copyGroups(row.groups)
        let tabs = row.tabs.map { page in
            let pin = page.pinID.flatMap { pins[$0] ?? shared[$0] }
            return Session.Entry(url: page.url, title: page.title, pin: pin?.letter, name: page.name,
                                 home: pin?.home, groupID: page.groupID.flatMap { groups.ids[$0] }, pinID: pin?.id,
                                 listed: pin?.listed, muted: page.muted, foreignTitle: page.foreignTitle)
        }
        return Session.Shape(tabs: tabs, active: row.active, groups: groups.groups, splits: row.splits)
    }

    @MainActor
    private static func checkLocalFiles() throws {
        func read(_ name: String) throws -> Data? {
            let url = Store.file(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return try Data(contentsOf: url)
        }
        do {
            if let data = try read("profiles.json") {
                let profiles = try JSONDecoder().decode([Profile].self, from: data)
                guard profiles == Profiles.shared.list else { throw Failure.local }
            }
            if let data = try read("spaces.json") {
                let spaces = try SpacesFile.decode(data)
                guard Set(spaces.map(\.id)).count == spaces.count,
                      spaces.allSatisfy({ !$0.isFirst || $0.profileID == Profile.personalID }) else { throw Failure.local }
            }
            if let data = try read("pins.json") { _ = try PinsFile.decode(data) }
            for name in [KeptGroupsFile.name, LegacyPinFolders.name] {
                if let data = try read(name) {
                    _ = try keptGroups([name: data])
                    break
                }
            }
        } catch {
            throw Failure.local
        }
    }

    @MainActor
    private static func checkedWrite(_ write: () -> Void) throws {
        let mark = Disk.mark()
        let files = Disk.recording(write)
        guard Disk.drain(since: mark, only: files) else { throw Failure.write }
    }
}
