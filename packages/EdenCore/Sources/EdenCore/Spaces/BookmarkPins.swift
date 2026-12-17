import Foundation

// Bookmarks became pins (#6 on the Mac, #8 on iPhone and iPad): the pages
// you kept are pinned rows. On iPhone and iPad, a bookmark at the top of the
// list comes into a folder named Bookmarks, and each folder of the list
// becomes a folder of its own name, the pages of its own folders in it, in
// order: folders of pinned rows are one level deep. The Mac brings its own
// (PinShelf.bringBookmarks there), with those at the top at the top of its
// rows; these rules are the device's that brings them where no Mac does.
//
// Each bookmark is brought once, recorded by its id whether it became a
// row or not, so a page you unpin doesn't come back, and a page pinned
// already in the space, a square, a row or one every space shows, isn't
// pinned twice. A row takes its bookmark's id, as the Mac's do, and a folder
// its folder's, the Bookmarks folder one id everywhere: two devices that
// bring the same bookmarks make the same rows and folders, which sync keeps
// once.

public enum BookmarkPins {
    /// The folder the bookmarks at the top come into: the same id on every
    /// device.
    public static let folderID = UUID(uuidString: "00000000-0000-0000-0000-0000000000B0") ?? UUID()
    public static let folderName = "Bookmarks"

    /// A row with the bookmark's id is its own record. If another row
    /// already kept the page, or the row was removed, remember that this
    /// bookmark was handled too. Each record only ever gets added. Older
    /// builds carry these unknown keys, and no device owns their deletion.
    public static func record(_ brought: Set<UUID>, in items: inout [String: String]) {
        for id in brought where items[SyncItems.bookmarkKey(id)] != nil && items[SyncItems.pinTitle(id)] == nil {
            items["brought:" + id.uuidString] = "true"
        }
    }

    public static func recorded(in items: [String: String]) -> Set<UUID> {
        Set(items.compactMap { key, value in
            guard key.hasPrefix("brought:"), value == "true" else { return nil }
            return UUID(uuidString: String(key.dropFirst("brought:".count)))
        })
    }

    /// What a bring leaves: the space's own pins and folders, and every
    /// bookmark brought so far.
    public struct Brought: Equatable, Sendable {
        public var own: [PinDef]
        public var folders: [PinFolder]
        public var brought: Set<UUID>
    }

    /// The bookmarks in `roots` not yet brought, as pinned rows at the end
    /// of `own`, each in its folder, which is made (folded) if any row comes
    /// into it and it isn't there. `besides`: the pins every space shows,
    /// whose pages aren't pinned again.
    public static func bring(_ roots: [Bookmark], brought: Set<UUID>, own: [PinDef], folders: [PinFolder],
                             besides: [PinDef]) -> Brought {
        var out = Brought(own: own, folders: folders, brought: brought)
        var pages = Set((own + besides).compactMap { URL(string: $0.home).map(PinDef.page) })
        var ids = Set(own.map(\.id) + besides.map(\.id) + folders.map(\.id))
        // Each page with the folder it goes into: a folder of the list by
        // its own id and name, the top's into Bookmarks.
        let placed: [(site: Bookmark, folder: PinFolder)] = roots.flatMap { node -> [(site: Bookmark, folder: PinFolder)] in
            guard node.isFolder else { return [(node, PinFolder(id: folderID, name: folderName, folded: true))] }
            let folder = PinFolder(id: node.id, name: PinFolder.name(node.title), folded: true)
            return sites(node.children ?? []).map { ($0, folder) }
        }
        for (site, folder) in placed where out.brought.insert(site.id).inserted {
            guard let made = row(for: site, id: ids.contains(site.id) ? UUID() : site.id, in: folder.id),
                  let page = URL(string: made.home).map(PinDef.page), pages.insert(page).inserted
            else { continue }
            ids.insert(made.id)
            out.own.append(made)
            if !out.folders.contains(where: { $0.id == folder.id }) {
                out.folders.append(folder)
                ids.insert(folder.id)
            }
        }
        return out
    }

    /// Every site in a tree, in order, folders opened.
    public static func sites(_ nodes: [Bookmark]) -> [Bookmark] {
        nodes.flatMap { $0.isFolder ? sites($0.children ?? []) : [$0] }
    }

    /// A pinned row for a bookmark, in `folder`, named as the bookmark was,
    /// its letter its site's first. Nil for an address a pin on every device
    /// can hold: only a web page (a Mac's file bookmark is no page on an
    /// iPhone).
    static func row(for site: Bookmark, id: UUID, in folder: UUID) -> PinDef? {
        guard let url = site.address, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let name = site.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return PinDef(id: id, letter: PinDef.letter(for: url), home: url.absoluteString,
                      title: name.isEmpty ? Address.pretty(url) : name, name: name.isEmpty ? nil : name,
                      listed: true, group: folder)
    }
}
