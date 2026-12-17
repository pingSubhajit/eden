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
/// yet come into Personal's first space as pinned rows, those at the top in
/// a folder named Bookmarks and each folder's in a folder of its name
/// (EdenCore's BookmarkPins), each once: one brought before and unpinned
/// since doesn't come back.
///
/// Where a Mac syncs with this device it brings them itself, every device's
/// (PinShelf.bringBookmarks there), and its pins come here by sync. This
/// device then only notes the list as brought, so that a page the Mac
/// brought and you unpinned isn't brought back from here. Without a Mac,
/// this device brings them; two that do bring the same rows, by the same
/// ids, into the same folders, which sync keeps once. Two such devices still
/// each remember on their own what they brought, so a page unpinned on one
/// can come back from the other if it brings them later (the Mac's own
/// rule has the same limit).
extension Browser {
    /// `macBrings`: a Mac syncs with this device and brings them there.
    /// Noted as brought only once the pins are on disk, so a write that
    /// failed is tried again at the next launch, which brings nothing twice.
    func bringBookmarks(macBrings: Bool) {
        let brought = settings.broughtBookmarks
        let sites = BookmarkPins.sites(bookmarks.roots)
        guard sites.contains(where: { !brought.contains($0.id) }) else { return }
        guard !macBrings else {
            settings.broughtBookmarks = brought.union(sites.map(\.id))
            return
        }
        let space = Space.firstID
        let made = BookmarkPins.bring(bookmarks.roots, brought: brought, own: pins.catalog.pins(of: space),
                                      folders: pins.folders(in: space), besides: pins.shared)
        let mark = Disk.mark()
        pins.adoptBrought(made, in: space)
        pinsChanged()
        pins.save()
        guard Disk.drain(since: mark) else { return }
        settings.broughtBookmarks = made.brought
    }
}
