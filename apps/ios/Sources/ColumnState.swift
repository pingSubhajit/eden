import EdenCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// What a row of the column is carried as inside Eden, beside the link
    /// any other app is given. Known only to this process, so it needs no
    /// place in Info.plist.
    static let columnCargo = UTType(filenameExtension: "eden-column-cargo", conformingTo: .data) ?? .data
}

/// What the iPad's window remembers of its column besides what the browser
/// does: what is carried over it, which devices are opened in it, the
/// questions its menus ask.
@Observable
final class ColumnState {
    /// Something over a space's column, and where it would land.
    struct Carry: Equatable {
        let cargo: ColumnCargo
        let space: UUID
        /// A link from a page or another app, which has no row yet.
        var isLink = false
        /// Nil while it is over none of the column: its own place kept.
        var place: ColumnPlace?
        // Keep the gap still while the pointer is over a device.
        var device: String?
    }

    private(set) var selected = Set<UUID>()
    private var anchor: UUID?
    var selecting: Bool { !selected.isEmpty }

    func finishSelecting() {
        selected = []
        anchor = nil
    }

    func selection(in browser: Browser) -> [Tab] {
        guard selecting else { return [] }
        return (browser.columnTabs(in: browser.spaceID) + browser.privateTabs)
            .filter { selected.contains($0.id) && $0.canSelectInColumn }
    }

    func pruneSelection(in browser: Browser) {
        let valid = selection(in: browser).map(\.id)
        selected.formIntersection(valid)
        if let anchor, !selected.contains(anchor) { self.anchor = nil }
    }

    /// Shift extends from the last deliberate pick, or from the active
    /// tab on the first click. Private and ordinary tabs never mix.
    func toggle(_ tab: Tab, in browser: Browser, range: Bool = false) {
        let row = (tab.isPrivate ? browser.privateTabs : browser.columnTabs(in: browser.spaceID))
            .filter(\.canSelectInColumn).map(\.id)
        guard let end = row.firstIndex(of: tab.id) else { return }
        selected.formIntersection(row)
        if range, let startID = anchor ?? browser.activeID, let start = row.firstIndex(of: startID) {
            anchor = startID
            selected = Set(row[min(start, end)...max(start, end)])
        } else if selected.remove(tab.id) == nil {
            selected.insert(tab.id)
            anchor = tab.id
        } else if anchor == tab.id {
            anchor = nil
        }
    }

    var confirmingPrivateClose = false

    func closeSelection(in browser: Browser) {
        let tabs = selection(in: browser)
        if tabs.first?.isPrivate == true, tabs.count == browser.privateTabs.count {
            confirmingPrivateClose = true
            return
        }
        finishSelecting()
        browser.closeWithUndo(tabs)
    }

    var devices = ColumnDevices()
    var showingSpaces = false
    /// Counts the times something in the column sent the reader to the page,
    /// the one already in front among them: a column over the page then goes
    /// (PadBrowser).
    private(set) var picks = 0
    func pick() {
        finishSelecting()
        picks += 1
    }
    private(set) var carry: Carry?
    /// How far the spaces' pages are swiped, counted in pages. Only the
    /// window's ground watches it.
    var swiped: CGFloat?
    var renaming: Tab?
    var asking: PinAsk?
    var deletingPins: [ShownPin]?
    var askingGroup: GroupAsk?

    /// Something of the column's is being carried, over the column or not:
    /// the page then shows where it can be split (SplitDropLayer).
    private(set) var dragging = false
    /// The edge of the pages it would go on, let go now.
    var edge: TabSplit.Edge?

    /// The tab carried, for a page to be split with it.
    func carriedTab(in browser: Browser) -> UUID? {
        guard dragging, let lifted, lifted.space == browser.spaceID, case .tab(let id) = lifted.cargo else { return nil }
        return id
    }

    /// What is being dragged, as it was when its drag began: carried once it
    /// comes over the column.
    @ObservationIgnored private var lifted: (cargo: ColumnCargo, space: UUID, pages: [Lifted])?
    /// Folded blocks opened by holding something over them, to be folded
    /// again if it goes somewhere else.
    @ObservationIgnored private var sprung: Set<UUID> = []
    @ObservationIgnored private var spring: (block: UUID, task: Task<Void, Never>)?
    /// How long over a folded block before it opens.
    private static let springs: Duration = .milliseconds(500)

    // MARK: - carrying

    /// A drag of a row has begun, or is going on, and is told of again: what
    /// it picked up is noted the once. Not from `item(page:)`, which SwiftUI
    /// asks for when it likes, just after a drop too, and then keeps for the
    /// row's next drag without asking again.
    func lift(_ cargo: ColumnCargo, from space: UUID, in browser: Browser) {
        guard !dragging || lifted?.cargo != cargo || lifted?.space != space else { return }
        lifted = (cargo, space, Self.pages(of: cargo, from: space, in: browser))
        dragging = true
    }

    /// What a row gives a drag: its page's address for anywhere, and that it
    /// is a row of this column for the column itself. On iPad other apps are
    /// given the address as words: given a link, iPadOS opens it in a new
    /// window at the screen's edge, just where a tab is let go to split the
    /// page.
    static func item(page: URL?) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .columnCargo, visibility: .ownProcess) { done in
            done(Data(), nil)
            return nil
        }
        if let page {
            let splits = DeviceTabs.Kind.here == .ipad
            provider.registerObject(page as NSURL, visibility: splits ? .ownProcess : .all)
            if splits { provider.registerObject(page.absoluteString as NSString, visibility: .all) }
        }
        return provider
    }

    /// Whether what is let go of is what was picked up: a sync can put a tab
    /// with others meanwhile, or another pin in a folder, or take them away,
    /// and they aren't to be pinned or unpinned with it unasked.
    func isAsLifted(in browser: Browser) -> Bool {
        lifted.map { Self.pages(of: $0.cargo, from: $0.space, in: browser) == $0.pages } ?? true
    }

    /// A page picked up, and the pin it was then.
    private struct Lifted: Equatable {
        let id: UUID
        let pin: UUID?
        let shared: Bool
    }

    private static func pages(of cargo: ColumnCargo, from space: UUID, in browser: Browser) -> [Lifted] {
        let pages: [Tab]
        switch cargo {
        case .tab(let id):
            pages = browser.tabs.first { $0.id == id }.map(browser.pages(with:)) ?? []
        case .block(let id):
            let holding = browser.columnHolding(in: space)
            let rows = holding.contents.block(id)?.rows ?? []
            pages = rows.flatMap(holding.contents.pages).compactMap { holding.tabs[$0] }
        }
        return pages.map { .init(id: $0.id, pin: $0.pin, shared: $0.pin.map(browser.pins.isShared) ?? false) }
    }

    /// Something has come over the column of `space`: a row of its own, or a
    /// link. A row of another space's isn't taken: it would need another
    /// sign-in (Move to Space).
    func enter(_ space: UUID, isLink: Bool) -> Bool {
        if isLink {
            if carry?.isLink != true { carry = Carry(cargo: .tab(UUID()), space: space, isLink: true) }
            return true
        }
        guard let lifted, lifted.space == space else { return false }
        if carry?.cargo != lifted.cargo { carry = Carry(cargo: lifted.cargo, space: space) }
        return true
    }

    func aim(at place: ColumnPlace?, device: String? = nil, in browser: Browser) {
        guard carry != nil, carry?.place != place || carry?.device != device else { return }
        if place != nil || device != nil { Feel.cross.play() }
        carry?.place = place
        carry?.device = device
        waitOver(device == nil ? place?.block : nil, in: browser)
    }

    /// It has left the column, still carried. A link has no place here to
    /// go back to, nor a row to say when its drag ends: the blocks it opened
    /// are folded now.
    func leave(in browser: Browser) {
        waitOver(nil, in: browser)
        guard carry?.isLink == true else {
            carry?.place = nil
            carry?.device = nil
            return
        }
        foldSprung(keeping: nil, in: browser)
        carry = nil
    }

    /// Put down, or given up.
    func end(in browser: Browser, keeping block: UUID? = nil) {
        spring?.task.cancel()
        spring = nil
        foldSprung(keeping: block, in: browser)
        lifted = nil
        carry = nil
        dragging = false
        edge = nil
    }

    private func foldSprung(keeping block: UUID?, in browser: Browser) {
        for id in sprung where id != block { browser.foldBlock(id, true) }
        sprung = []
    }

    /// Held over a folded block, it opens to show where the row would go.
    private func waitOver(_ block: UUID?, in browser: Browser) {
        guard spring?.block != block else { return }
        spring?.task.cancel()
        spring = nil
        guard let block, browser.isFolded(block) else { return }
        spring = (block, Task { [weak self] in
            try? await Task.sleep(for: Self.springs)
            guard !Task.isCancelled, let self, carry?.place?.block == block else { return }
            sprung.insert(block)
            browser.foldBlock(block, false)
        })
    }
}

extension Browser {
    func isFolded(_ block: UUID) -> Bool {
        foldedGroups.contains(block) || pins.folders.values.contains { $0.contains { $0.id == block && $0.folded } }
    }
}

extension Tab {
    var canSelectInColumn: Bool { !putAway && !(pin != nil && restsAtHome && !isBuilt) }
}
