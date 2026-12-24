import EdenCore
import Foundation
import Observation

// Pins on iPhone and iPad, as on the Mac: a tab kept at the head of its
// space, with its letter, its name and the page it was pinned at — its home.
// What makes a pin a pin is kept in the Mac's pins.json, by the same rules
// (PinsFile, PinLists): each space's own, and the profile’s shared ones, which
// every space shows first while spaces are on.
//
// Each space has its own tab for each pin it shows, wherever you took it: a
// shared pin opened in Work is Work's, with Work's sign-ins, and Personal's
// stays where it was. Closing a pin rests it — its page let go, back to its
// home when it is next shown, as on the Mac — and unpinning keeps the page,
// as an ordinary tab.
//
// A space's pinned rows can be kept in folders, as on the Mac, where they
// are its kept groups: one level deep, each row in at most one. They are
// kept beside pins.json, in pin-folders.json (PinFoldersFile), rather than
// in it: an Eden from before reads pins.json as nothing but lists of pins.

/// pins.json: what every pin is; and pin-folders.json, each space's folders.
@Observable
final class PinStore {
    // All browsers must write the same snapshot, even when a sync arrives
    // for a profile that isn't on screen.
    @Observable fileprivate final class Contents {
        var catalog = PinCatalog()
        var folders: [UUID: [PinFolder]] = [:]
    }

    private let contents: Contents
    private let profile: UUID
    @ObservationIgnored weak var library: SpaceLibrary?

    // Pin ids can also come from imported bookmarks. Only search and edit
    // rows in this profile, even if an import reused an id elsewhere.
    private func owns(_ space: UUID) -> Bool {
        library == nil || library?.space(space) != nil
    }

    var catalog: PinCatalog { contents.catalog }
    var folders: [UUID: [PinFolder]] { contents.folders }

    init(sharing pins: PinStore, profile: UUID) {
        self.profile = profile
        contents = pins.contents
        file = pins.file
        foldersFile = pins.foldersFile
        store = pins.store
        damaged = Backups.Recovery.pins.pending(profile, in: store)
    }

    func forgetProfile() {
        change { $0.sharedByProfile[profile] = nil }
    }

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let foldersFile: URL?
    @ObservationIgnored private let store: UserDefaults
    /// The file wouldn't read, or is gone though it was written: what it
    /// held isn't known, and must not be taken for nothing (Syncing).
    @ObservationIgnored private(set) var damaged = false
    /// Told when the pins change here — never when they came from another
    /// device (adopt) — so sync sends them.
    @ObservationIgnored var changed: (() -> Void)?

    static let keptKey = "pins.kept"
    static let foldersKeptKey = "pins.folders.kept"

    /// `file`: nil keeps nothing (tests). The folders are kept beside it.
    init(file: URL? = Store.file("pins.json"), store: UserDefaults = Store.settings) {
        profile = Space.personalProfileID
        contents = Contents()
        self.file = file
        foldersFile = file?.deletingLastPathComponent().appendingPathComponent(PinFoldersFile.name)
        self.store = store
        var catalog = PinCatalog()
        var folders: [UUID: [PinFolder]] = [:]
        func lost() { Backups.Recovery.pins.record(in: store) }
        if let file {
            let existed = FileManager.default.fileExists(atPath: file.path)
            if let read = Store.readRecovering(file, ifMissing: true, onRestore: lost, decode: { try? PinsFile.decode($0) }) {
                catalog = read
            } else if existed || store.bool(forKey: PinStore.keptKey) {
                lost()
            }
        }
        if let foldersFile {
            let existed = FileManager.default.fileExists(atPath: foldersFile.path)
            var partial: [UUID: [PinFolder]]?
            let complete = Store.readRecovering(foldersFile, ifMissing: true, onRestore: lost) { data -> [UUID: [PinFolder]]? in
                guard let read = PinFoldersFile.decode(data) else { return nil }
                if read.whole { return read.bySpace }
                // A damaged file may have some spaces intact. Keep them
                // when not even the backups have a complete list.
                if partial == nil { partial = read.bySpace }
                return nil
            }
            folders = complete ?? partial ?? [:]
            if complete == nil, existed || store.bool(forKey: PinStore.foldersKeptKey) {
                lost()
            }
            damaged = Backups.Recovery.pins.pending(profile, in: store)
        }
        contents.catalog = catalog
        contents.folders = folders
    }

    /// What it holds is known again (Syncing).
    func recovered() {
        if damaged { Backups.Recovery.pins.finish(profile, in: store) }
        damaged = false
    }

    /// the profile’s shared pins.
    var shared: [PinDef] { catalog.shared(by: profile) }

    /// What a space's row shows: the shared pins first while they show,
    /// then its own.
    func row(in space: UUID, showingShared: Bool) -> [PinDef] {
        PinLists.row(own: catalog.pins(of: space), shared: shared, showing: showingShared)
    }

    /// One lookup table per field update, even when several spaces are open.
    func indexByID() -> [UUID: PinDef] {
        var index: [UUID: PinDef] = [:]
        for pin in shared { index[pin.id] = pin }
        for (space, pins) in catalog.bySpace where owns(space) {
            for pin in pins where index[pin.id] == nil { index[pin.id] = pin }
        }
        return index
    }

    /// A pin, wherever it is kept.
    func def(_ id: UUID) -> PinDef? {
        if let pin = shared.first(where: { $0.id == id }) { return pin }
        for (space, pins) in catalog.bySpace where owns(space) {
            if let pin = pins.first(where: { $0.id == id }) { return pin }
        }
        return nil
    }

    /// Whether `space` has the pin, shown or not: its own, or shared.
    func has(_ id: UUID, in space: UUID) -> Bool {
        catalog.pins(of: space).contains { $0.id == id } || shared.contains { $0.id == id }
    }

    func isShared(_ id: UUID) -> Bool { shared.contains { $0.id == id } }

    /// A new pin, last among the space's own.
    func add(_ def: PinDef, in space: UUID) {
        change { $0.bySpace[space, default: []].append(def) }
    }

    /// One pin as `edit` leaves it, wherever it is kept.
    func edit(_ id: UUID, _ edit: (inout PinDef) -> Void) {
        change { catalog in
            if let at = catalog.sharedByProfile[profile]?.firstIndex(where: { $0.id == id }) {
                edit(&catalog.sharedByProfile[profile]![at])
            }
            for space in catalog.bySpace.keys where owns(space) {
                if let at = catalog.bySpace[space]?.firstIndex(where: { $0.id == id }) { edit(&catalog.bySpace[space]![at]) }
            }
        }
    }

    /// These pins shown together as `split`, in this order, or no longer
    /// together. This device's own, as the Mac's is its own.
    func pair(_ ids: [UUID], as split: TabSplit?) {
        let mine = Set(ids)
        change { catalog in
            func paired(_ defs: [PinDef]) -> [PinDef] {
                let byID = Dictionary(defs.filter { mine.contains($0.id) }.map { ($0.id, $0) }) { first, _ in first }
                var row = ids.compactMap { byID[$0] }.makeIterator()
                return defs.map { def in
                    guard mine.contains(def.id), var next = row.next() else { return def }
                    next.pair = split?.id
                    next.shape = next.id == ids.first ? split?.shape : nil
                    return next
                }
            }
            for space in catalog.bySpace.keys where owns(space) { catalog.bySpace[space] = paired(catalog.pins(of: space)) }
            catalog.sharedByProfile[profile] = paired(catalog.shared(by: profile))
        }
    }

    var hasPairs: Bool {
        shared.contains { $0.pair != nil } || catalog.bySpace.contains { owns($0.key) && $0.value.contains { $0.pair != nil } }
    }

    /// A pin gone, wherever it was kept.
    func remove(_ id: UUID) {
        change { catalog in
            catalog.sharedByProfile[profile]?.removeAll { $0.id == id }
            for space in catalog.bySpace.keys where owns(space) { catalog.bySpace[space]?.removeAll { $0.id == id } }
        }
    }

    /// One of a space's own shown by every space from now on (PinLists.share).
    func share(_ id: UUID, from space: UUID) {
        change { catalog in
            let moved = PinLists.share(id, own: catalog.pins(of: space), shared: catalog.shared(by: profile))
            catalog.bySpace[space] = moved.own
            catalog.sharedByProfile[profile] = moved.shared
        }
    }

    /// A shared one kept by `space` alone (PinLists.keep).
    func keep(_ id: UUID, in space: UUID) {
        change { catalog in
            let moved = PinLists.keep(id, own: catalog.pins(of: space), shared: catalog.shared(by: profile))
            catalog.bySpace[space] = moved.own
            catalog.sharedByProfile[profile] = moved.shared
        }
    }

    /// A row's pins in a new order: each list keeps its own, in the row's.
    func reorder(_ row: [UUID], in space: UUID) {
        change { catalog in
            let place = Dictionary(row.enumerated().map { ($1, $0) }) { first, _ in first }
            func ordered(_ defs: [PinDef]) -> [PinDef] {
                defs.enumerated().sorted { (place[$0.element.id] ?? Int.max, $0.offset) < (place[$1.element.id] ?? Int.max, $1.offset) }
                    .map(\.element)
            }
            catalog.bySpace[space] = ordered(catalog.pins(of: space))
            catalog.sharedByProfile[profile] = ordered(catalog.shared(by: profile))
        }
    }

    /// A deleted space's own pins gone with it, and its folders; the shared
    /// ones stay.
    func forget(space: UUID) {
        change { $0.bySpace[space] = nil }
        changeFolders { $0[space] = nil }
    }

    /// The pins as another device left them (Syncing): each of `spaces`
    /// given its list, and the profile its shared one; not told back as a
    /// change of this device's.
    func adopt(_ bySpace: [UUID: [PinDef]], in spaces: [UUID], shared: [PinDef]) {
        change(told: false) { catalog in
            for space in spaces { catalog.bySpace[space] = bySpace[space] }
            catalog.sharedByProfile[profile] = shared
        }
    }

    // MARK: - folders

    /// A space's folders of pinned rows, in order.
    func folders(in space: UUID) -> [PinFolder] { folders[space] ?? [] }

    /// A space's pinned rows and folders as they are drawn (PinTree).
    func tree(in space: UUID) -> [PinTree.Item] {
        PinTree.items(rows: catalog.pins(of: space).filter { $0.listed == true }, folders: folders(in: space))
    }

    /// The folders as another device left them (Syncing), each of `spaces`
    /// given its list; before the pins, so the rows find theirs. Not told
    /// back as a change of this device's.
    func adoptFolders(_ bySpace: [UUID: [PinFolder]], in spaces: [UUID]) {
        changeFolders(told: false) { folders in
            for space in spaces { folders[space] = bySpace[space] }
        }
    }

    /// A folder named anew.
    func renameFolder(_ id: UUID, to name: String) {
        changeFolders { folders in
            for space in folders.keys where owns(space) {
                if let at = folders[space]?.firstIndex(where: { $0.id == id }) { folders[space]?[at].name = PinFolder.name(name) }
            }
        }
    }

    /// A folder folded, or opened: this device's own, never told to sync.
    func foldFolder(_ id: UUID, _ folded: Bool) {
        changeFolders(told: false) { folders in
            for space in folders.keys where owns(space) {
                if let at = folders[space]?.firstIndex(where: { $0.id == id }) { folders[space]?[at].folded = folded }
            }
        }
    }

    /// A folder in another colour, by name.
    func colourFolder(_ id: UUID, _ colour: String?) {
        changeFolders { folders in
            for space in folders.keys where owns(space) {
                if let at = folders[space]?.firstIndex(where: { $0.id == id }) { folders[space]?[at].colour = colour }
            }
        }
    }

    /// A folder with nothing in it yet, last in its space. It stands where
    /// its first row does (PinTree), once it has one.
    func addFolder(_ folder: PinFolder, in space: UUID) {
        changeFolders { $0[space, default: []].append(folder) }
    }

    /// A row of the column's kept area as a drag leaves it: its pin, and the
    /// folder it is in.
    struct Filed: Equatable {
        let pin: UUID
        let folder: UUID?
    }

    /// A space's pins as a drag in the iPad's column leaves them: its squares
    /// and its rows, each list in its order, and the folders in theirs. The
    /// shared pins keep to their own list, among themselves, and to no
    /// folder. A pin not named, one with nowhere to go, stays after them.
    func arrange(squares: [UUID], rows: [Filed], folders order: [UUID], in space: UUID) {
        let place = Dictionary((squares + rows.map(\.pin)).enumerated().map { ($1, $0) }) { first, _ in first }
        let listed = Dictionary(rows.map { ($0.pin, $0) }) { first, _ in first }
        func laid(_ defs: [PinDef], filed: Bool) -> [PinDef] {
            defs.enumerated()
                .sorted { (place[$0.element.id] ?? Int.max, $0.offset) < (place[$1.element.id] ?? Int.max, $1.offset) }
                .map { _, def in
                    guard place[def.id] != nil else { return def }
                    var def = def
                    let row = listed[def.id]
                    def.listed = row == nil ? nil : true
                    if filed { def.group = row?.folder }
                    return def
                }
        }
        change { catalog in
            catalog.bySpace[space] = laid(catalog.pins(of: space), filed: true)
            catalog.sharedByProfile[profile] = laid(catalog.shared(by: profile), filed: false)
        }
        let stands = Dictionary(order.enumerated().map { ($1, $0) }) { first, _ in first }
        changeFolders { folders in
            folders[space] = folders[space]?.enumerated()
                .sorted { (stands[$0.element.id] ?? Int.max, $0.offset) < (stands[$1.element.id] ?? Int.max, $1.offset) }
                .map(\.element)
        }
    }

    /// A folder gone, its rows kept where they stood, in no folder.
    func deleteFolder(_ id: UUID) {
        guard let space = folders.first(where: { owns($0.key) && $0.value.contains { $0.id == id } })?.key else { return }
        change { catalog in
            catalog.bySpace[space] = catalog.pins(of: space).map { def in
                var def = def
                if def.group == id { def.group = nil }
                return def
            }
        }
        changeFolders { $0[space]?.removeAll { $0.id == id } }
    }

    /// A row of `space` into a folder, or out of one (nil). A folder stands
    /// where its first row is (PinTree), so a row into a folder with no rows
    /// yet stays where it is, the folder coming to it: a new folder made from
    /// a row stands in its place. Into a folder with rows, it goes after
    /// them; out of one, right after the rows it leaves. Nothing for a
    /// folder no longer there, as when another device deleted it meanwhile.
    func file(_ id: UUID, into folder: UUID?, in space: UUID) {
        var own = catalog.pins(of: space)
        let here = Set(folders(in: space).map(\.id))
        guard let at = own.firstIndex(where: { $0.id == id }), own[at].listed == true else { return }
        if let folder, !here.contains(folder) { return }
        let from = own[at].group.flatMap { here.contains($0) ? $0 : nil }
        guard from != folder else { return }
        var row = own.remove(at: at)
        row.group = folder
        // After the last row of the folder it goes into, or of the one it
        // leaves; where it stood when there are none.
        let after = folder ?? from
        if let last = after.flatMap({ group in own.lastIndex { $0.listed == true && $0.group == group } }) {
            own.insert(row, at: last + 1)
        } else {
            own.insert(row, at: at)
        }
        change { $0.bySpace[space] = own }
    }

    /// Bookmarks brought in (BookmarkPins.bring): the folder first, so the
    /// rows find it.
    func adoptBrought(_ made: BookmarkPins.Brought, in space: UUID) {
        changeFolders { $0[space] = made.folders }
        change { $0.bySpace[space] = made.own }
    }

    /// Both files written as they are, changed or not: for sync to know
    /// they are on disk (Disk.drain(since:)).
    func save() {
        savePins()
        saveFolders()
    }

    private func savePins() {
        guard let file else { return }
        let written = catalog
        Disk.write(file) { try? PinsFile.encode(written) }
        store.set(true, forKey: PinStore.keptKey)
    }

    private func saveFolders() {
        guard let foldersFile else { return }
        let written = folders
        Disk.write(foldersFile) { try? PinFoldersFile.encode(written) }
        store.set(true, forKey: PinStore.foldersKeptKey)
    }

    private func changeFolders(told: Bool = true, _ edit: (inout [UUID: [PinFolder]]) -> Void) {
        var next = folders
        edit(&next)
        for (space, list) in next where list.isEmpty { next[space] = nil }
        guard next != folders else { return }
        contents.folders = next
        saveFolders()
        if told { changed?() }
    }

    private func change(told: Bool = true, _ edit: (inout PinCatalog) -> Void) {
        var next = catalog
        edit(&next)
        for (space, defs) in next.bySpace where defs.isEmpty { next.bySpace[space] = nil }
        for (profile, defs) in next.sharedByProfile where defs.isEmpty { next.sharedByProfile[profile] = nil }
        guard next != catalog else { return }
        contents.catalog = next
        savePins()
        if told { changed?() }
    }
}

extension PinDef {
    /// What it is called: the name given it, else its page's title, else
    /// its site.
    var label: String {
        if let name, !name.isEmpty { return name }
        if !title.isEmpty { return title }
        return URL(string: home).flatMap { $0.host().map(Address.withoutWWW) } ?? home
    }

    var homeURL: URL? { URL(string: home) }
}

/// A pin as one space shows it: what it is, and that space's tab for it.
struct ShownPin: Identifiable {
    let def: PinDef
    let tab: Tab
    let shared: Bool
    var id: UUID { def.id }
    /// Off its home page, somewhere it was taken since.
    var wandered: Bool { !Browser.samePage(def.homeURL, tab.url) }
}

extension Browser {
    /// The space in front's pins, in their order, each with its tab.
    var shownPins: [ShownPin] { shownPins(in: spaceID) }

    func shownPins(in space: UUID) -> [ShownPin] {
        // Each pin's tab by the pin, found once: a space can hold hundreds.
        var mine: [UUID: Tab] = [:]
        for tab in tabs where tab.owner == .space(space) {
            if let id = tab.pin, mine[id] == nil { mine[id] = tab }
        }
        let shared = Set(pins.shared.map(\.id))
        return pins.row(in: space, showingShared: settings.usesSpaces).compactMap { def in
            mine[def.id].map { ShownPin(def: def, tab: $0, shared: shared.contains(def.id)) }
        }
    }

    /// The pin a tab is, with those it is shown with. None for a tab that
    /// is no pin.
    func shownPins(with tab: Tab) -> [ShownPin] {
        pages(with: tab).compactMap { tab in
            pinDef(of: tab).map { ShownPin(def: $0, tab: tab, shared: pins.isShared($0.id)) }
        }
    }

    /// The pins asked about, and no others. A sync or a reopen can change one
    /// while confirmation is up: then nothing is deleted.
    /// Leave each attached until reconciliation discards its resting tab.
    func deleteClosedPins(_ asked: [ShownPin]) {
        let shown = Dictionary(shownPins.map { ($0.id, $0) }) { first, _ in first }
        guard asked.allSatisfy({ pin in
            guard let now = shown[pin.id] else { return false }
            return now.tab === pin.tab && now.def == pin.def && now.shared == pin.shared && isClosed(now.tab)
        }) else { return }
        for pin in asked {
            if let home = pin.def.homeURL { removePendingPage(home) }
            pins.remove(pin.id)
        }
        pinsChanged()
    }

    /// A pin's page at rest, with nothing on it to lose.
    func isClosed(_ tab: Tab) -> Bool { tab.restsAtHome && !tab.isBuilt && tab.id != activeID }

    /// Whether the space in front has anything to show among its pins: a
    /// pin with its tab, or a folder, an empty one too, so it can still be
    /// deleted. Asked without laying them out.
    var hasPinPlaces: Bool {
        !pins.folders(in: spaceID).isEmpty || !shownPins.isEmpty
    }

    /// Whether a pin can go into a folder: a row of its space's own, not one
    /// every space shows.
    func canFile(_ tab: Tab) -> Bool {
        guard let def = pinDef(of: tab), def.listed == true, case .space(let space) = tab.owner else { return false }
        return pins.catalog.pins(of: space).contains { $0.id == def.id } && !pins.isShared(def.id)
    }

    /// A new folder holding the row, where the row stood.
    func newFolder(holding tab: Tab, named name: String) {
        guard canFile(tab), case .space(let space) = tab.owner else { return }
        let folder = PinFolder(name: PinFolder.name(name))
        pins.addFolder(folder, in: space)
        file(tab, into: folder.id)
    }

    /// The row into a folder of its space, or out of the one it is in (nil).
    func file(_ tab: Tab, into folder: UUID?) {
        guard canFile(tab), case .space(let space) = tab.owner else { return }
        eachPin(with: tab) { pins.file($0, into: folder, in: space) }
    }

    func renameFolder(_ id: UUID, to name: String) {
        pins.renameFolder(id, to: name)
    }

    /// A folder gone, its pins staying pinned where it stood.
    func deleteFolder(_ id: UUID) {
        pins.deleteFolder(id)
    }

    /// The space in front's tabs that aren't pins.
    var looseTabs: [Tab] { looseTabs(in: spaceID) }

    func looseTabs(in space: UUID) -> [Tab] { spaceTabs(in: space).filter { $0.pin == nil } }

    /// The pin a tab is, if it is one.
    func pinDef(of tab: Tab) -> PinDef? { tab.pin.flatMap(pins.def) }

    /// The same page, give or take a trailing slash.
    static func samePage(_ one: URL?, _ other: URL?) -> Bool { PinDef.samePage(one, other) }

    /// Whether a tab's page can be pinned: an ordinary tab, on a web page.
    /// Shown with others, all of them can or none.
    func canPin(_ tab: Tab) -> Bool {
        let pages = pages(with: tab)
        return pages.allSatisfy { !$0.isPrivate && $0.pin == nil && Continuity.page($0.url) != nil } && lentPins(for: pages) != nil
    }

    /// The pins a split's pages have already, each lent its page and at rest
    /// since (Splits.swift): pinned whole, the split takes them back. Nil
    /// when a page is there twice, or its pin is in use or every space's:
    /// two pins of one page become one when they sync, and the split would
    /// lose a page.
    func lentPins(for pages: [Tab]) -> [Tab.ID: UUID]? {
        guard pages.count > 1, let owner = pages.first?.owner, case .space(let space) = owner else { return [:] }
        let homes = Dictionary(grouping: pins.row(in: space, showingShared: true)) { $0.homeURL.map(PinDef.page) }
        var seen = Set<String>(), lent: [Tab.ID: UUID] = [:]
        for tab in pages {
            guard let page = tab.url.map(PinDef.page), seen.insert(page).inserted else { return nil }
            guard let pins = homes[page] else { continue }
            // Whether it is shown with others is asked of the splits: a pin
            // whose partner was deleted elsewhere still says it has one.
            guard pins.count == 1, let pin = pins.first, !self.pins.isShared(pin.id),
                  let resting = untouchedTab(for: pin.id, of: owner), split(of: resting) == nil else { return nil }
            lent[tab.id] = pin.id
        }
        return lent
    }
}
