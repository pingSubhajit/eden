import EdenCore
import Foundation

// The iPad's column and the browser behind it: what a space's column holds,
// read off its pins and tabs, and what putting something down in another
// place of it does to them.

/// What a space's column holds, and what each id in it stands for.
struct ColumnHolding {
    fileprivate(set) var contents = ColumnContents()
    fileprivate(set) var tabs: [UUID: Tab] = [:]
    /// By their tab's id, as the column knows them.
    fileprivate(set) var pins: [UUID: ShownPin] = [:]
    fileprivate(set) var folders: [UUID: PinFolder] = [:]
    fileprivate(set) var groups: [UUID: DeviceTabs.Group] = [:]
    fileprivate(set) var devices: [String: DeviceTabs] = [:]
    fileprivate(set) var pages: [ColumnPlan.ID: DeviceTabs.Page] = [:]
}

/// Which of the other devices are opened in the column, and which of their
/// tab groups folded in it: this window's, and not kept.
struct ColumnDevices: Equatable {
    var opened: Set<String> = []
    var folded: Set<ColumnPlan.ID> = []
}

extension Browser {
    func columnHolding(in space: UUID, devices shown: ColumnDevices = ColumnDevices()) -> ColumnHolding {
        var out = ColumnHolding()
        // Whether a tab has a row of its own: it does alone, and as the
        // first of a split.
        func leads(_ tab: Tab) -> Bool {
            guard self.leads(tab) else { return false }
            if let split = split(of: tab) { out.contents.splits[tab.id] = split.tabs }
            return true
        }
        for place in pinPlaces(in: space) {
            switch place {
            case .pin(let pin):
                out.tabs[pin.tab.id] = pin.tab
                out.pins[pin.tab.id] = pin
                guard leads(pin.tab) else { continue }
                if pin.def.listed == true {
                    out.contents.kept.append(.row(pin.tab.id))
                    if pin.shared { out.contents.sharedRows += 1 }
                } else {
                    out.contents.squares.append(pin.tab.id)
                    if pin.shared { out.contents.sharedSquares += 1 }
                }
            case .folder(let folder, let rows):
                out.folders[folder.id] = folder
                for pin in rows {
                    out.tabs[pin.tab.id] = pin.tab
                    out.pins[pin.tab.id] = pin
                }
                out.contents.kept.append(.block(.init(id: folder.id, rows: rows.map(\.tab).filter(leads).map(\.id), folded: folder.folded)))
            }
        }
        for item in openItems(in: space) {
            switch item {
            case .member(let tab):
                out.tabs[tab.id] = tab
                if leads(tab) { out.contents.open.append(.row(tab.id)) }
            case .folder(let group, let tabs):
                out.groups[group.id] = group
                for tab in tabs { out.tabs[tab.id] = tab }
                out.contents.open.append(.block(.init(id: group.id, rows: tabs.filter(leads).map(\.id),
                                                      folded: foldedGroups.contains(group.id))))
            }
        }
        // A neighbouring space can belong to a different profile. Its
        // private tabs must never appear in the swipe preview.
        if profiles == nil || profiles?.current === self {
            for tab in privateTabs { out.tabs[tab.id] = tab }
            out.contents.privates = privateTabs.filter(leads).map(\.id)
        }
        out.contents.front = underDraft?.id ?? activeID
        if let front = out.contents.front, let split = splits.first(where: { $0.contains(front) }) { out.contents.front = split.left }
        for device in elsewhere {
            let sections = sections(of: device, in: space)
            guard !sections.isEmpty else { continue }
            // Counts and bulk actions belong to the same Space as the rows.
            var visible = device
            visible.tabs = []
            visible.groups = []
            var seen = Set<String>()
            out.contents.devices.append(.init(id: device.device, sections: sections.compactMap { section in
                let keys = section.pages.compactMap { page -> String? in
                    // Two of its tabs can be on one page. An Eden from
                    // before doesn't tell them apart, and one row will do.
                    let key = page.tabID?.uuidString ?? page.url
                    guard seen.insert(key).inserted else { return nil }
                    visible.tabs.append(page)
                    out.pages[.page(device.device, key)] = page
                    return key
                }
                guard !keys.isEmpty else { return nil }
                if let group = section.group { visible.groups?.append(group) }
                let folded = section.group.map { shown.folded.contains(.section(device.device, $0.id)) } ?? false
                return .init(group: section.group?.id, pages: keys, folded: folded)
            }, opened: shown.opened.contains(device.device)))
            visible.front = device.frontPage.flatMap { visible.tabs.firstIndex(of: $0) }
            out.devices[device.device] = visible
        }
        return out
    }

    /// A space's loose tabs as the column has them, each group where its
    /// first tab is (PinTree).
    private func openItems(in space: UUID) -> [PinTree.Laid<Tab, DeviceTabs.Group>] {
        let loose = looseTabs(in: space)
        var seen = Set<UUID>()
        let groups = loose.compactMap(\.group).filter { seen.insert($0.id).inserted }
        return PinTree.lay(loose, folder: { $0.group?.id }, folders: groups, id: \.id, keepingEmpty: false)
    }

    /// Another device's pages in one of the spaces here, by the tab groups
    /// they are in there. A page of a space this device hasn't got, or from
    /// an Eden that doesn't say, is shown in the profile's home.
    func sections(of device: DeviceTabs, in space: UUID) -> [Elsewhere.Section] {
        guard settings.usesSpaces else { return Elsewhere.byGroup(device.tabs, groups: device.groups) }
        let known = Set(spaces.map(\.id))
        let pages = device.tabs.filter { page in
            page.space == space || (space == library.profile.home && page.space.map { !known.contains($0) } ?? true)
        }
        return Elsewhere.byGroup(pages, groups: device.groups)
    }

    /// The tabs of a room in the order the column has them, for the keys
    /// that count along it or step through it: a folded folder's too, since
    /// a number that skipped them would change as it folds.
    func columnTabs(in space: UUID) -> [Tab] {
        let pinned = pinPlaces(in: space).flatMap { place -> [Tab] in
            switch place {
            case .pin(let pin): [pin.tab]
            case .folder(_, let pins): pins.map(\.tab)
            }
        }
        let open = openItems(in: space).flatMap { item -> [Tab] in
            switch item {
            case .member(let tab): [tab]
            case .folder(_, let tabs): tabs
            }
        }
        return pinned + open
    }

    // MARK: - putting something down

    /// What was carried put down at `place` in `space`'s column: a tab
    /// pinned as it crosses the line, or let go of as it crosses back; a
    /// whole group become a folder, or a folder a group; and everything in
    /// the order the column then has. Read afresh, since a sync can change
    /// what is here while a finger holds something over it.
    func put(_ cargo: ColumnCargo, at place: ColumnPlace, in space: UUID) {
        let holding = columnHolding(in: space)
        guard let from = holding.contents.place(of: cargo), from != place else { return }
        if let block = place.block, holding.contents.block(block) == nil { return }
        var after = holding.contents.removing(cargo).putting(cargo, block: holding.contents.block(cargo.id), at: place)
        switch cargo {
        case .tab(let id):
            guard let tab = holding.tabs[id] else { return }
            if place.isKept, tab.pin == nil {
                guard canPin(tab) else { return }
                if case .square = place { pin(tab, listed: false) } else { pin(tab, in: place.block) }
            } else if !place.isKept, tab.pin != nil {
                unpin(holding.contents.pages(of: id).compactMap { holding.pins[$0] })
            }
        case .block(let id):
            if place.isKept, let group = holding.groups[id] {
                guard let folder = keepGroup(group, folded: foldedGroups.contains(id), in: space) else { return }
                let left = holding.contents.block(id)?.rows.filter { holding.tabs[$0]?.pin == nil } ?? []
                after = after.renaming(id, to: folder).leaving(left, at: from)
            } else if !place.isKept, let folder = holding.folders[id] {
                guard let group = openFolder(folder, in: space) else { return }
                after = after.renaming(id, to: group)
            }
        }
        settle(after, in: space)
    }

    /// The pins and the loose tabs in the order `contents` has them.
    private func settle(_ contents: ColumnContents, in space: UUID) {
        let byID = Dictionary(spaceTabs(in: space).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func pinned(_ row: UUID) -> [UUID] { contents.pages(of: row).compactMap { byID[$0]?.pin } }
        var rows: [PinStore.Filed] = []
        var folders: [UUID] = []
        for item in contents.kept {
            switch item {
            case .row(let id):
                rows += pinned(id).map { .init(pin: $0, folder: nil) }
            case .block(let block):
                folders.append(block.id)
                rows += block.rows.flatMap(pinned).map { .init(pin: $0, folder: block.id) }
            }
        }
        pins.arrange(squares: contents.squares.flatMap(pinned), rows: rows, folders: folders, in: space)

        let groups = Dictionary(looseTabs(in: space).compactMap(\.group).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var open: [(tab: Tab.ID, group: DeviceTabs.Group?)] = []
        for item in contents.open {
            switch item {
            case .row(let id): open += contents.pages(of: id).map { ($0, nil) }
            case .block(let block): open += block.rows.flatMap(contents.pages).map { ($0, groups[block.id]) }
            }
        }
        arrange(open.filter { byID[$0.tab]?.pin == nil && byID[$0.tab] != nil }, in: space)
    }

    /// A tab group kept: a folder of its name and colour, its tabs pinned in
    /// it. One with no page to pin stays open, in no group.
    private func keepGroup(_ group: DeviceTabs.Group, folded: Bool, in space: UUID) -> UUID? {
        let members = looseTabs(in: space).filter { $0.group?.id == group.id }
        guard members.contains(where: canPin) else { return nil }
        let folder = PinFolder(name: PinFolder.name(group.name), folded: folded, colour: group.colour)
        pins.addFolder(folder, in: space)
        // Pinned, it is in no tab group; without a page to pin, neither. All
        // of them first, or a split would come apart half way.
        for tab in members { tab.group = nil }
        for tab in members { pin(tab, in: folder.id) }
        return folder.id
    }

    /// A folder let go of: a tab group of its name and colour, its pins
    /// ordinary tabs in it.
    private func openFolder(_ folder: PinFolder, in space: UUID) -> UUID? {
        let members = shownPins(in: space).filter { $0.def.group == folder.id && $0.def.listed == true && !$0.shared }
        guard !members.isEmpty else { return nil }
        let group = DeviceTabs.Group(id: UUID(), name: folder.name, colour: folder.colour)
        unpin(members)
        for pin in members { pin.tab.group = group }
        pins.deleteFolder(folder.id)
        if folder.folded { fold(group: group.id, true) }
        return group.id
    }

    /// A link carried in from a page or another app, put down as a tab of
    /// its own: open, or pinned where it was dropped. Behind the page in
    /// front, as a link opened from here is.
    func put(_ url: URL, at place: ColumnPlace, in space: UUID) {
        guard let page = Continuity.page(url) else { return }
        let tab = backgroundTab(url: page, title: "", in: space)
        put(.tab(tab.id), at: place, in: space)
    }

    /// The line's Clear: the open tabs closed, the groups and everything
    /// pinned staying.
    func clearOpenTabs(in space: UUID) {
        closeWithUndo(looseTabs(in: space).filter { $0.group == nil })
    }

    func foldBlock(_ id: UUID, _ folded: Bool) {
        if pins.folders.values.contains(where: { $0.contains { $0.id == id } }) {
            pins.foldFolder(id, folded)
        } else {
            fold(group: id, folded)
        }
    }
}

private extension ColumnContents {
    /// A block that became another kind of block, under its new id.
    func renaming(_ id: UUID, to new: UUID) -> ColumnContents {
        func renamed(_ items: [Item]) -> [Item] {
            items.map { item in
                guard case .block(let block) = item, block.id == id else { return item }
                return .block(Block(id: new, rows: block.rows, folded: block.folded))
            }
        }
        var out = self
        out.kept = renamed(kept)
        out.open = renamed(open)
        return out
    }

    /// The rows a group kept as a folder left behind, with no page to pin:
    /// open still, where the group stood.
    func leaving(_ rows: [UUID], at place: ColumnPlace) -> ColumnContents {
        rows.reversed().reduce(self) { $0.removing(.tab($1)).putting(.tab($1), at: place) }
    }
}
