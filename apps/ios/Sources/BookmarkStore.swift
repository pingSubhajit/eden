import EdenCore
import Foundation
import Observation

/// Your bookmarks on this iPhone or iPad, in a small file of their own: the
/// same tree of sites and folders the Mac keeps (EdenCore's Bookmark), so
/// the two sync through iCloud (Syncing). Pins are how pages are kept now
/// (#8): the list is no longer shown, but kept and synced as the backup it
/// is on the Mac, and brought in as pinned rows (Browser.bringBookmarks).
@Observable
final class BookmarkStore {
    /// The whole tree, as it is kept and as it syncs.
    private(set) var roots: [Bookmark] = []

    @ObservationIgnored private let file: URL

    /// `file` is where they're kept; tests hand one of their own.
    init(file: URL = Store.file("bookmarks.json")) {
        self.file = file
        load()
    }

    /// The tree as your devices now agree on it (Syncing).
    func adopt(_ tree: [Bookmark]) {
        guard tree != roots else { return }
        roots = tree
        write()
    }

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        guard let read = try? JSONDecoder().decode([Bookmark].self, from: data) else {
            // Set aside rather than written over, as on the Mac.
            Store.quarantine(file)
            return
        }
        roots = read
    }

    private func write() {
        let snapshot = roots
        Disk.write(file) { try? JSONEncoder().encode(snapshot) }
    }
}

/// Bookmarks are pins now (#8). The bookmarks this device hasn't brought in
/// yet come into the profile's home as pinned rows, those at the top in
/// a folder named Bookmarks and each folder's in a folder of its name
/// (EdenCore's BookmarkPins), each once: one brought before and unpinned
/// since doesn't come back.
extension Browser {
    var broughtBookmarks: Set<UUID> {
        get {
            if library.profile.isPersonal { return settings.broughtBookmarks }
            return Set((settings.store.stringArray(forKey: "bookmarks.brought.\(library.profile.id)") ?? []).compactMap(UUID.init))
        }
        set {
            if library.profile.isPersonal { settings.broughtBookmarks = newValue }
            else { settings.store.set(newValue.map(\.uuidString), forKey: "bookmarks.brought.\(library.profile.id)") }
        }
    }

    /// Local pages stay reachable even before the first cloud fetch.
    var pendingBookmarks: [Bookmark] {
        let brought = broughtBookmarks
        return BookmarkPins.sites(bookmarks.roots).filter { !brought.contains($0.id) }
    }

    /// The backup stays intact, just as it does after unpinning a row.
    func removePendingPage(_ url: URL) {
        let matching = pendingBookmarks.filter { $0.address.map(PinDef.page) == PinDef.page(url) }
        guard !matching.isEmpty else { return }
        broughtBookmarks.formUnion(matching.map(\.id))
    }

    /// A row has its bookmark's id even if it moved to another space.
    /// A deletion for that id also counts so an unpinned page stays gone.
    func bringBookmarks(entries: [String: SyncEntry] = [:]) {
        let pending = pendingBookmarks
        guard !pending.isEmpty else { return }
        var known = Set(pins.shared.map(\.id))
        for space in spaces { known.formUnion(pins.catalog.pins(of: space.id).map(\.id)) }
        for (key, entry) in entries where entry.v == nil && key.hasPrefix("pin:") {
            if let last = key.split(separator: ":").last, let id = UUID(uuidString: String(last)) {
                known.insert(id)
            }
        }
        // Older devices only sent the deletion of the one row that kept
        // a page. The backup can have more than one bookmark for that URL.
        known.formUnion(broughtBookmarks)
        let sites = BookmarkPins.sites(bookmarks.roots)
        let handled = Set(sites.filter { known.contains($0.id) }.compactMap { $0.address.map(PinDef.page) })
        let duplicates = pending.filter { site in
            guard let url = site.address else { return false }
            return handled.contains(PinDef.page(url))
        }
        let brought = broughtBookmarks.union(duplicates.map(\.id))
        let space = library.profile.home
        let made = BookmarkPins.bring(bookmarks.roots, brought: brought, own: pins.catalog.pins(of: space),
                                      folders: pins.folders(in: space), besides: pins.shared)
        let mark = Disk.mark()
        pins.adoptBrought(made, in: space)
        pinsChanged()
        pins.save()
        guard Disk.drain(since: mark) else { return }
        broughtBookmarks = made.brought
    }
}
