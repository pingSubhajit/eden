import EdenCore
import Foundation

// Pages shown together on iPad, as on the Mac: two or three tabs side by
// side, one above the other, or both (TabSplit). They are one line of the
// column and one stop for the keys, and the page last touched is the one the
// address, the page menu and the keys are for.
//
// A split of open tabs is kept with the session. One pinned whole is kept by
// its pins (PinDef.pair and shape), on this device alone. What closes, moves,
// groups or pins a tab needn't think of its split: `settleSplits` makes the
// splits match the tabs before each save.

/// Where the page being typed goes once it has an address.
struct SplitPlace: Equatable {
    let page: Tab.ID
    let edge: TabSplit.Edge
}

extension Browser {
    /// Past three, a page is too narrow to read on an iPad.
    static let mostPages = 3
    /// Between two pages, and the least room each is given: a phone's
    /// width, and enough height to read in.
    static let splitGutter: CGFloat = 8
    static let leastPage = CGSize(width: 320, height: 240)

    func split(of tab: Tab) -> TabSplit? { splits.first { $0.contains(tab.id) } }

    /// The tab, and those shown with it, in their order.
    func pages(with tab: Tab) -> [Tab] {
        split(of: tab)?.tabs.compactMap { id in tabs.first { $0.id == id } } ?? [tab]
    }

    /// Whether it stands for itself among the others: alone, or as the first
    /// of a split, which has one place for all its pages.
    func leads(_ tab: Tab) -> Bool { split(of: tab).map { $0.left == tab.id } ?? true }

    /// The page a split's one place goes to: the one last touched.
    func lastPage(with tab: Tab) -> Tab {
        split(of: tab)?.focused.flatMap { id in tabs.first { $0.id == id } } ?? tab
    }

    /// What pinning or unpinning a tab takes, said wherever it is offered:
    /// with others beside it, all of them.
    func pinKind(_ tab: Tab) -> String { split(of: tab) == nil ? "Tab" : "Split View" }

    var activeSplit: TabSplit? { active.flatMap(split) }

    /// The tab in front, or on screen beside it.
    func isShown(_ tab: Tab) -> Bool {
        tab === active || (tab.isOnScreen && stageSplit(for: active)?.contains(tab.id) == true)
    }

    /// What is laid out with `tab` in front: its split, or the one a new
    /// page is about to make.
    func stageSplit(for tab: Tab?) -> TabSplit? {
        guard let tab else { return nil }
        guard tab === draft, let draftPlace, let page = tabs.first(where: { $0.id == draftPlace.page }) else { return split(of: tab) }
        return laid(TabSplit(tabs: [tab.id]), beside: page, on: draftPlace.edge)
    }

    // MARK: - what fits

    func fits(_ split: TabSplit) -> Bool {
        guard let splitRoom, split.tabs.count <= Self.mostPages else { return false }
        return split.fits(in: splitRoom, gutter: Self.splitGutter, least: Self.leastPage)
    }

    /// `coming` put on an edge of `page`, or of all the pages shown with it,
    /// where there is room for them.
    private func laid(_ coming: TabSplit, beside page: Tab, on edge: TabSplit.Edge, whole: Bool = false) -> TabSplit? {
        let base = split(of: page) ?? TabSplit(tabs: [page.id])
        guard base.tabs.allSatisfy({ !coming.contains($0) }) else { return nil }
        var made = base.renewed()
        if whole || coming.tabs.count > 1 {
            guard let both = TabSplit.combine(base, coming, on: edge) else { return nil }
            made = both
        } else if !made.insert(coming.left, beside: page.id, on: edge) {
            return nil
        }
        return fits(made) ? made : nil
    }

    /// Beside the page where there is room, or else under it.
    private func edge(for coming: TabSplit, beside page: Tab) -> TabSplit.Edge? {
        [.right, .bottom].first { laid(coming, beside: page, on: $0) != nil }
    }

    /// Whether the two could share the window: both on a page, and signed in
    /// as one another are. A private page is never beside an ordinary one.
    private func canJoin(_ tab: Tab, beside page: Tab) -> Bool {
        tab.owner == page.owner && tab.url != nil && page.url != nil
            && tabs.contains { $0 === tab } && tabs.contains { $0 === page }
    }

    private func carried(_ tab: Tab) -> TabSplit { split(of: tab) ?? TabSplit(tabs: [tab.id]) }

    func canOpenBeside(_ tab: Tab) -> Bool {
        guard let active, canJoin(tab, beside: active) else { return false }
        return edge(for: carried(tab), beside: active) != nil
    }

    /// Whether another page, not open yet, can go beside this one.
    func hasRoomBeside(_ page: Tab) -> Bool {
        page.url != nil && page !== draft && edge(for: TabSplit(tabs: [UUID()]), beside: page) != nil
    }

    /// The edges of the pages in front that would take a tab let go there.
    func dropEdges(for id: Tab.ID) -> Set<TabSplit.Edge> {
        guard let tab = tabs.first(where: { $0.id == id }), let active, canJoin(tab, beside: active) else { return [] }
        return Set(TabSplit.Edge.allCases.filter { laid(carried(tab), beside: active, on: $0, whole: true) != nil })
    }

    /// Where it would stand, in the room the pages share.
    func dropFrame(for id: Tab.ID, on edge: TabSplit.Edge, in size: CGSize) -> CGRect? {
        guard let tab = tabs.first(where: { $0.id == id }), let active,
              let made = laid(carried(tab), beside: active, on: edge, whole: true) else { return nil }
        let coming = carried(tab)
        return zip(made.tabs, made.geometry(in: size, gutter: Self.splitGutter, least: Self.leastPage).pages)
            .filter { coming.contains($0.0) }.map(\.1).reduce(nil) { $0?.union($1) ?? $1 }
    }

    // MARK: - opening together

    /// The tab, with any it is shown with, beside the page in front.
    @discardableResult
    func openBeside(_ tab: Tab) -> Bool {
        guard let active else { return false }
        return open(tab, beside: active)
    }

    @discardableResult
    func open(_ tab: Tab, beside page: Tab) -> Bool {
        guard canJoin(tab, beside: page), let edge = edge(for: carried(tab), beside: page) else { return false }
        return join(tab, beside: page, on: edge)
    }

    /// A tab let go on an edge of the pages in front.
    @discardableResult
    func drop(_ id: Tab.ID, on edge: TabSplit.Edge) -> Bool {
        guard let tab = tabs.first(where: { $0.id == id }), let active, canJoin(tab, beside: active) else { return false }
        return join(tab, beside: active, on: edge, whole: true)
    }

    @discardableResult
    private func join(_ tab: Tab, beside page: Tab, on edge: TabSplit.Edge, whole: Bool = false) -> Bool {
        guard let made = laid(carried(tab), beside: page, on: edge, whole: whole) else { return false }
        let base = pages(with: page), coming = pages(with: tab)
        undoable("Open in Split View", for: tab.owner) {
            lend(base + coming)
            // It goes to the page's place in the column, and into its group.
            var row = loose(tab.owner).map(\.id).filter { id in !coming.contains { $0.id == id } }
            if let last = row.lastIndex(where: { id in base.contains { $0.id == id } }) {
                row.insert(contentsOf: coming.map(\.id), at: last + 1)
                order(row, of: tab.owner)
            }
            for page in coming { page.group = base.first?.group }
            show(made, front: tab)
        }
        return true
    }

    /// Tabs picked in the column, shown together, whatever each was beside
    /// before: side by side where they fit, then one beside two, then one
    /// above the other.
    func openTogether(_ picked: [Tab]) {
        guard let made = together(picked), let first = picked.first else { return }
        undoable("Open in Split View", for: first.owner) {
            lend(picked)
            for index in splits.indices { picked.forEach { splits[index].remove($0.id) } }
            for page in picked { page.group = first.group }
            show(made, front: first)
        }
    }

    func canOpenTogether(_ picked: [Tab]) -> Bool { together(picked) != nil }

    private func together(_ picked: [Tab]) -> TabSplit? {
        guard let first = picked.first, picked.count > 1, picked.allSatisfy({ canJoin($0, beside: first) }) else { return nil }
        let ids = picked.map(\.id)
        return [TabSplit(tabs: ids), TabSplit(tabs: ids, lanes: [1, ids.count - 1]), TabSplit(tabs: ids, axis: .vertical)].first(where: fits)
    }

    private func show(_ split: TabSplit, front: Tab) {
        for tab in tabs where split.contains(tab.id) { tab.putAway = false }
        splits.removeAll { !Set($0.tabs).isDisjoint(with: split.tabs) }
        // Said here too: a new page is in front already when it joins.
        var split = split
        split.focused = front.id
        splits.append(split)
        select(front)
    }

    /// A pin's page is lent to a split of open tabs: it goes there as it is,
    /// and the pin is back at its home, as Open as New Tab leaves it. A
    /// split pinned whole lends all its pages, still together.
    private func lend(_ pages: [Tab]) {
        let pinned = pages.flatMap(self.pages).filter { $0.pin != nil }
        guard let owner = pinned.first?.owner else { return }
        let lent = splits.filter { split in pinned.contains { split.contains($0.id) } }.map { $0.renewed() }
        for tab in pinned { tab.pin = nil }
        splits.removeAll { split in pinned.contains { split.contains($0.id) } }
        splits += lent
        reconcilePins(in: owner)
        settleSplits()
    }

    // MARK: - a new page beside this one

    /// An empty page beside the one in front, to type an address in. It
    /// joins the split once it has one; given up, nothing has changed.
    func splitWithNewPage() {
        guard let page = active, page !== draft, page.url != nil,
              let edge = edge(for: TabSplit(tabs: [UUID()]), beside: page) else { return }
        newTab(private: page.isPrivate)
        draftPlace = SplitPlace(page: page.id, edge: edge)
    }

    /// The page being typed has come to `tab`: beside the page it was asked
    /// for, wherever that is now. False when it can't be.
    @discardableResult
    func fill(_ place: SplitPlace?, with tab: Tab) -> Bool {
        guard let place, let page = tabs.first(where: { $0.id == place.page }), canJoin(tab, beside: page) else { return false }
        return join(tab, beside: page, on: place.edge)
    }

    // MARK: - the pages of a split

    /// The page touched, of those shown.
    func focusPage(_ tab: Tab) {
        guard tab !== active, picking == nil, activeSplit?.contains(tab.id) == true else { return }
        select(tab)
    }

    /// The next page of the split, or the one before.
    func stepPage(_ step: Int) {
        guard let active, let split = activeSplit, let index = split.tabs.firstIndex(of: active.id),
              split.tabs.indices.contains(index + step),
              let tab = tabs.first(where: { $0.id == split.tabs[index + step] }) else { return }
        focusPage(tab)
    }

    func swapPages(of split: TabSplit) {
        change(split, "Swap Pages") { $0?.reverse() }
    }

    /// A page changing places with the one `step` along.
    func movePage(_ tab: Tab, by step: Int) {
        guard let split = split(of: tab), let index = split.tabs.firstIndex(of: tab.id),
              split.tabs.indices.contains(index + step) else { return }
        change(split, "Move Page") { $0?.tabs.swapAt(index, index + step) }
    }

    func resize(_ split: TabSplit, as moved: TabSplit) {
        change(split, "Resize Split View") { $0 = moved }
    }

    func evenOut(_ split: TabSplit) {
        change(split, "Even Out") { $0?.makeEven() }
    }

    func separate(_ split: TabSplit) { change(split, "Separate Pages") { $0 = nil } }

    /// One page out of three; the other two stay together, and in front.
    func leaveSplit(_ tab: Tab) {
        guard let split = split(of: tab) else { return }
        change(split, "Remove from Split View", front: tab === active ? partner(of: tab) : nil) {
            if $0?.remove(tab.id) != true { $0 = nil }
        }
    }

    /// The page in front once this one goes.
    func partner(of tab: Tab) -> Tab? {
        split(of: tab)?.partner(of: tab.id).flatMap { id in tabs.first { $0.id == id } }
    }

    /// A split changed, as it is now: a menu can be up while another page is
    /// touched. Nothing if its pages aren't laid out as they were.
    private func change(_ split: TabSplit, _ name: String, front: Tab? = nil, _ edit: (inout TabSplit?) -> Void) {
        guard let now = splits.first(where: { $0.id == split.id && $0.tabs == split.tabs && $0.lanes == split.lanes }),
              let owner = tabs.first(where: { $0.id == now.left })?.owner else { return }
        var next: TabSplit? = now
        edit(&next)
        next = next.map { TabSplit(id: now.id, tabs: $0.tabs, shape: $0.shape, focused: now.focused) }
        guard next != now else { return }
        undoable(name, for: owner) {
            replace(now, with: next)
            if let front { select(front) }
        }
    }

    /// A split written where it is kept: with the open tabs, or with its
    /// pins, from which it is read again with the page last touched here.
    /// None in its place, its pages are tabs of their own again.
    private func replace(_ split: TabSplit, with next: TabSplit?) {
        func pinned(_ split: TabSplit) -> [UUID] {
            split.tabs.compactMap { id in tabs.first { $0.id == id }?.pin }
        }
        pins.pair(pinned(split), as: nil)
        splits.removeAll { $0 == split }
        guard let next else { return }
        let ids = pinned(next)
        if ids.count == next.tabs.count { pins.pair(ids, as: next) }
        splits.append(next)
    }

    // MARK: - undo

    /// How one owner's tabs stand, as far as a change to a split goes.
    private struct SplitScene {
        /// The splits of open tabs, by their tabs, and those pinned whole,
        /// by their pins, whose tabs can be others later. Which page had the
        /// keys is kept apart: moving between them undoes nothing.
        var open: [UUID: TabSplit] = [:]
        var pinned: [UUID: TabSplit] = [:]
        var touched: Set<Tab.ID>
        var places: [Tab.ID: Place] = [:]
        var row: [Tab.ID]
        var front: Tab.ID?

        struct Place {
            var group: DeviceTabs.Group?
            var pin: UUID?

            /// A group renamed since is the same place.
            func isSame(as other: Place) -> Bool { group?.id == other.group?.id && pin == other.pin }
        }
    }

    /// A change, or its undoing: from one scene to the other. What it did is
    /// read from the two, never told apart by who asked for it, so only what
    /// did change is put back.
    private struct SplitStep {
        let name: String
        let owner: TabOwner
        let from: SplitScene
        let to: SplitScene

        var open: [UUID] { Set(from.open.keys).union(to.open.keys).filter { from.open[$0] != to.open[$0] } }
        var pinned: [UUID] { Set(from.pinned.keys).union(to.pinned.keys).filter { from.pinned[$0] != to.pinned[$0] } }
        /// The tabs it put in or took out of a group or a pin.
        var placed: [Tab.ID] { from.places.filter { id, place in to.places[id].map { !$0.isSame(as: place) } ?? false }.map(\.key) }
        var back: SplitStep { SplitStep(name: name, owner: owner, from: to, to: from) }
    }

    private func scene(of owner: TabOwner) -> SplitScene {
        let mine = Dictionary(tabs.filter { $0.owner == owner }.map { ($0.id, $0) }) { first, _ in first }
        var scene = SplitScene(touched: lastTouched, row: loose(owner).map(\.id), front: activeID)
        scene.places = mine.mapValues { .init(group: $0.group, pin: $0.pin) }
        for split in splits {
            let pages = split.tabs.compactMap { mine[$0] }, pins = pages.compactMap(\.pin)
            guard pages.count == split.tabs.count else { continue }
            if pins.isEmpty { scene.open[split.id] = TabSplit(id: split.id, tabs: split.tabs, shape: split.shape) }
            else if pins.count == pages.count { scene.pinned[split.id] = TabSplit(id: split.id, tabs: pins, shape: split.shape) }
        }
        return scene
    }

    /// Done with the window's own undo, so ⌘Z and the system's gestures take
    /// it back, in turn with what is typed on the pages.
    private func undoable(_ name: String, for owner: TabOwner, _ change: () -> Void) {
        let before = scene(of: owner)
        change()
        splitMoves += 1
        settleAndSave()
        remember(SplitStep(name: name, owner: owner, from: scene(of: owner), to: before))
    }

    private func remember(_ step: SplitStep) {
        guard let splitUndo, !step.open.isEmpty || !step.pinned.isEmpty else { return }
        splitUndo.registerUndo(withTarget: self) { browser in
            MainActor.assumeIsolated { browser.take(step) }
        }
        splitUndo.setActionName(step.name)
    }

    /// What the step changed put back, if it is all still as the step left
    /// it: a page closed, pinned or put in a group since stays so.
    private func take(_ step: SplitStep) {
        let now = scene(of: step.owner), open = step.open, placed = Set(step.placed), front = step.to.front
        guard canTake(step, from: now) else { return }
        for tab in tabs where placed.contains(tab.id) {
            guard let place = step.to.places[tab.id] else { continue }
            if let pin = place.pin, tab.pin == nil { give(pin, to: tab) } else { tab.pin = place.pin }
            restoreGroup(place.group, to: tab)
        }
        let last = lastTouched
        // A pinned split whose pages come out of their pins, or go back,
        // is read from the pins again below.
        splits.removeAll { open.contains($0.id) || !placed.isDisjoint(with: $0.tabs) }
        splits += open.compactMap { id in
            step.to.open[id].map { TabSplit(id: id, tabs: $0.tabs, shape: $0.shape, focused: $0.tabs.first(where: last.contains)) }
        }
        for id in step.pinned {
            if let split = step.from.pinned[id] { pins.pair(split.tabs, as: nil) }
            if let split = step.to.pinned[id] { pins.pair(split.tabs, as: split) }
        }
        reconcilePins(in: step.owner)
        if let row = row(of: step, from: now.row) { order(row, of: step.owner) }
        splitMoves += 1
        // Another page gone to since is where they are now.
        if front != step.from.front, activeID == step.from.front, let tab = tabs.first(where: { $0.id == front }) { select(tab) }
        settleSplits()
        // Pages that were apart till now come back to the one they had.
        for index in splits.indices where splits[index].focused == nil {
            splits[index].focused = splits[index].tabs.first(where: step.to.touched.contains)
        }
        settleAndSave()
        remember(step.back)
    }

    private func canTake(_ step: SplitStep, from now: SplitScene) -> Bool {
        if case .space(let space) = step.owner, library.space(space) == nil { return false }
        let open = step.open, pinned = step.pinned, placed = Set(step.placed)
        guard open.allSatisfy({ now.open[$0] == step.from.open[$0] }), pinned.allSatisfy({ now.pinned[$0] == step.from.pinned[$0] })
        else { return false }
        for id in placed {
            guard let place = now.places[id], let left = step.from.places[id], place.isSame(as: left) else { return false }
            if let pin = step.to.places[id]?.pin, place.pin == nil, untouchedTab(for: pin, of: step.owner) == nil { return false }
        }
        // Its pages would have to be together still, and with no others.
        let apart = Set(now.open.values.filter { !open.contains($0.id) }.flatMap(\.tabs))
        let awake = Set(tabs.filter { !$0.putAway }.map(\.id))
        for split in open.compactMap({ step.to.open[$0] }) {
            let places = split.tabs.compactMap { placed.contains($0) ? step.to.places[$0] : now.places[$0] }
            guard places.count == split.tabs.count, places.allSatisfy({ $0.pin == nil && $0.group?.id == places[0].group?.id }),
                  apart.isDisjoint(with: split.tabs), awake.isSuperset(of: split.tabs) else { return false }
        }
        for split in pinned.compactMap({ step.to.pinned[$0] }) {
            // Kept by another space alone since, they are no longer this one's.
            guard case .space(let space) = step.owner, split.tabs.allSatisfy({ pins.has($0, in: space) }) else { return false }
            let defs = split.tabs.compactMap(pins.def)
            guard defs.count == split.tabs.count, let first = defs.first,
                  defs.allSatisfy({ ($0.pair == nil || $0.pair == split.id) && $0.listed == first.listed && $0.group == first.group
                      && pins.isShared($0.id) == pins.isShared(first.id) })
            else { return false }
        }
        return true
    }

    /// The open tabs in the order the step gives back, `now` being the one it
    /// starts from. Nil when one has been moved since: that order is newer
    /// than the split, and is kept. Those opened since follow the tab they
    /// stand after.
    private func row(of step: SplitStep, from now: [Tab.ID]) -> [Tab.ID]? {
        let left = Set(step.from.row), still = Set(now), back = Set(step.to.row)
        guard step.from.row.filter(still.contains) == now.filter(left.contains) else { return nil }
        let row = loose(step.owner).map(\.id), here = Set(row)
        var line = step.to.row.filter(here.contains)
        for (index, id) in row.enumerated() where !back.contains(id) {
            let after = index > 0 ? line.firstIndex(of: row[index - 1]).map { $0 + 1 } : nil
            line.insert(id, at: after ?? line.startIndex)
        }
        return line
    }

    /// The pages closed are open again, under other ids: back as they were
    /// shown, if those left still stand as the closing left them.
    func rejoin(_ split: TabSplit, as ids: [Tab.ID: Tab.ID]) {
        var back = split
        for (old, new) in ids { back.replace(old, with: new) }
        let pages = back.tabs.compactMap { id in tabs.first { $0.id == id } }
        var left: TabSplit? = split
        for id in ids.keys where left?.remove(id) == false { left = nil }
        let now = pages.compactMap(self.split)
        guard let lead = pages.first, pages.count == back.tabs.count,
              pages.allSatisfy({ $0.pin == nil && $0.owner == lead.owner && $0.group?.id == lead.group?.id }),
              now.allSatisfy({ $0.tabs == left?.tabs && $0.shape == left?.shape }), now.isEmpty == (left == nil) else { return }
        splits.removeAll { !Set($0.tabs).isDisjoint(with: back.tabs) }
        splits.append(back)
        settleAndSave()
    }

    // MARK: - kept true to the tabs

    private func loose(_ owner: TabOwner) -> [Tab] { tabs.filter { $0.owner == owner && $0.pin == nil } }

    /// The splits made to match the tabs: a page gone, pinned, put away or
    /// moved to another group leaves its split, one left alone is a tab, and
    /// a split's tabs stand together in their order. Those pinned whole are
    /// read afresh from their pins.
    func settleSplits() {
        // Asked at every save, and mostly there are none.
        guard !splits.isEmpty || pins.hasPairs else { return }
        let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // One pinned in every space is a split in each, under one id. Unpinned
        // it is a split of its own in each, to be changed and undone alone.
        let pinned = pinnedSplits()
        var ids = Set(pinned.map(\.id))
        // A tab is in one split: the last it was put in.
        let last = Dictionary(splits.indices.flatMap { index in splits[index].tabs.map { ($0, index) } }) { _, last in last }
        let open = splits.indices.compactMap { index -> TabSplit? in
            var split = splits[index]
            let pages = split.tabs.compactMap { byID[$0] }.filter { $0.pin == nil && !$0.putAway && last[$0.id] == index }
            guard let lead = pages.first else { return nil }
            let kept = Set(pages.filter { $0.owner == lead.owner && $0.group?.id == lead.group?.id }.map(\.id))
            for id in split.tabs where !kept.contains(id) { split.remove(id) }
            guard split.tabs.count > 1 else { return nil }
            return ids.insert(split.id).inserted ? split : split.renewed()
        }
        var next = open + pinned
        // The page in front is the one to come back to, however it got there.
        if let front = activeID, let index = next.firstIndex(where: { $0.contains(front) }) { next[index].focused = front }
        if next != splits {
            if !splits.isEmpty { splitMoves += 1 }
            splits = next
        }
        guard !open.isEmpty else { return }
        let owners = Set(open.compactMap { byID[$0.left]?.owner })
        let together = Dictionary(open.flatMap { split in split.tabs.map { ($0, split.tabs) } }) { first, _ in first }
        var rows: [TabOwner: [Tab.ID]] = [:], placed = Set<Tab.ID>()
        for tab in tabs where tab.pin == nil && owners.contains(tab.owner) {
            for id in together[tab.id] ?? [tab.id] where placed.insert(id).inserted { rows[tab.owner, default: []].append(id) }
        }
        for (owner, row) in rows { order(row, of: owner) }
    }

    /// Of each split, the page the keys were last on.
    private var lastTouched: Set<Tab.ID> { Set(splits.compactMap(\.focused)) }

    private func pinnedSplits() -> [TabSplit] {
        guard pins.hasPairs else { return [] }
        var held: [TabOwner: [UUID: Tab]] = [:]
        for tab in tabs { if let pin = tab.pin, held[tab.owner]?[pin] == nil { held[tab.owner, default: [:]][pin] = tab } }
        let last = lastTouched, shared = Set(pins.shared.map(\.id))
        return spaces.flatMap { space in
            var order: [UUID] = [], members: [UUID: [(def: PinDef, tab: Tab)]] = [:]
            for def in pins.row(in: space.id, showingShared: settings.usesSpaces) {
                guard let pair = def.pair, let tab = held[.space(space.id)]?[def.id] else { continue }
                if members[pair] == nil { order.append(pair) }
                members[pair, default: []].append((def, tab))
            }
            return order.compactMap { pair -> TabSplit? in
                // Sync can move one of them away: it is a pin of its own till
                // they are together again.
                guard let pages = members[pair], pages.count > 1, pages.count <= TabSplit.most, let first = pages.first,
                      pages.allSatisfy({ $0.def.listed == first.def.listed && $0.def.group == first.def.group
                          && shared.contains($0.def.id) == shared.contains(first.def.id) })
                else { return nil }
                let ids = pages.map(\.tab.id)
                return TabSplit(id: pair, tabs: ids, shape: pages.lazy.compactMap(\.def.shape).first, focused: ids.first(where: last.contains))
            }
        }
    }

    // MARK: - what the menus offer

    /// Everything that can be done to the split a tab is in, or the way to
    /// begin one with it. Nothing where one page is all there is room for.
    func splitAction(for tab: Tab) -> TabAction? {
        guard splitRoom != nil else { return nil }
        if split(of: tab) != nil { return TabAction("Split View", "rectangle.split.2x1", choices: splitActions(for: tab)) }
        guard canOpenBeside(tab) else { return nil }
        return TabAction(activeSplit == nil ? "Open in Split View" : "Add to Split View", "rectangle.split.2x1") { self.openBeside(tab) }
    }

    func splitActions(for tab: Tab) -> [TabAction] {
        guard let split = split(of: tab), let index = split.tabs.firstIndex(of: tab.id) else { return [] }
        // Closed or unpinned, it is these, whatever comes beside them while
        // the menu is up.
        let several = split.tabs.count > 2, pages = pages(with: tab), pins = shownPins(with: tab)
        var list: [TabAction] = []
        if hasRoomBeside(tab) {
            list.append(TabAction("Add Page…", "plus") {
                self.select(tab)
                self.splitWithNewPage()
            })
        }
        if several {
            for step in [-1, 1] where split.tabs.indices.contains(index + step) {
                let edge = split.edge(from: index, by: step)
                list.append(TabAction(edge.moves, edge.arrow) { self.movePage(tab, by: step) })
            }
        } else {
            list.append(TabAction("Swap Pages", split.isRow ? "arrow.left.arrow.right" : "arrow.up.arrow.down") { self.swapPages(of: split) })
        }
        var even = split
        even.makeEven()
        if even != split { list.append(TabAction("Even Out", "equal") { self.evenOut(split) }) }
        if several { list.append(TabAction("Remove from Split View", "rectangle.portrait.and.arrow.right") { self.leaveSplit(tab) }) }
        list.append(TabAction("Separate Pages", "rectangle.split.2x1.slash") { self.separate(split) })
        if canPin(tab) {
            list.append(TabAction("Pin Split View", "pin") { self.pin(tab) })
        } else if tab.pin != nil {
            list.append(TabAction("Unpin Split View", "pin.slash") { self.unpin(pins) })
        }
        list.append(TabAction(several ? "Close All Pages" : "Close Both Pages", "xmark", destructive: true) {
            self.closeWithUndo(pages)
        })
        return list
    }
}

private extension TabSplit.Edge {
    var moves: String {
        switch self {
        case .left: "Move Left"
        case .right: "Move Right"
        case .top: "Move Up"
        case .bottom: "Move Down"
        }
    }

    var arrow: String {
        switch self {
        case .left: "arrow.left"
        case .right: "arrow.right"
        case .top: "arrow.up"
        case .bottom: "arrow.down"
        }
    }
}
