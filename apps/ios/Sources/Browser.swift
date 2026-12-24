import EdenCore
import Foundation
import Observation
import UIKit
import WebKit

/// The tabs, which one is in front, and what they share: history, bookmarks,
/// settings, the spaces. One per profile; on iPad, every window shows the same
/// tabs.
@Observable
final class Browser {
    var homeAction: HomeAction?
    var phoneHistory: HistoryState?

    /// A push on the phone. On iPad it has a place in the column, but
    /// never a web address to send to another device or restore on launch.
    func showHistory(onPad: Bool = UIDevice.current.userInterfaceIdiom == .pad) {
        if !onPad {
            phoneHistory = HistoryState()
            return
        }
        if let open = spaceTabs.first(where: { $0.historyPage != nil }) {
            if let group = open.group { fold(group: group.id, false) }
            select(open)
            return
        }
        let page = makeTab(.space(spaceID))
        page.historyPage = HistoryState()
        insert(page, after: newNeighbour(for: page))
        select(page)
    }

    func openFromHistory(_ url: URL, state: HistoryState) {
        let source = active
        phoneHistory = nil
        let result = newTab(url: url, private: source?.isPrivate == true, after: source)
        result.returnToHistory = state
        result.historySource = source?.id
    }

    func returnToHistory(from tab: Tab, state: HistoryState) {
        guard active === tab else { return }
        let source = tabs.first { $0.id == tab.historySource && $0.owner == tab.owner }
        tab.returnToHistory = nil
        if UIDevice.current.userInterfaceIdiom == .pad {
            if let source, source.historyPage === state { select(source) }
            else { showHistory() }
        } else {
            if let source { select(source) }
            if tab.pin == nil, tab.group == nil { close(tab, remembered: false) }
            phoneHistory = state
        }
    }

    var privateLocked = false {
        didSet {
            if downloads.browser === self { downloads.measure() }
        }
    }
    /// What the window's own buttons take of its top, past the safe area's:
    /// an iPad's window has them in its corner while it doesn't fill the
    /// screen, over whatever is there. None in a full window, or on iPhone.
    var windowButtons: CGFloat = 0
    /// Whether a page that asks for the whole screen has the clock's room
    /// too. Only on iPhone: on an iPad pages are used to a browser's bar
    /// above them, so they ask without leaving the clock any room, and their
    /// own headers would be under it.
    var pagesReachClock = UIDevice.current.userInterfaceIdiom == .phone

    func protectPrivateTabs() {
        let choice = settings.phone
        guard choice.closePrivate || choice.lockPrivate else { return }
        // A private undo action can outlive its last tab.
        if toasts.current?.action?.identifier == "reopen-tab" { toasts.dismiss() }
        guard draft?.isPrivate == true || !privateTabs.isEmpty else { return }
        if choice.closePrivate {
            closeAll(private: true)
        } else {
            privateLocked = true
        }
    }

    /// Whether private tabs are to lock when Eden is left alone (IdleLock).
    /// Going Home only slides a window smaller than the screen aside and
    /// tells Eden nothing: it is still in front as far as it knows, so the
    /// lock that comes with the background doesn't. A full window has that.
    var locksWhenIdle: Bool {
        settings.phone.lockPrivate && !settings.phone.closePrivate && windowButtons > 0 && !privateLocked
            && (draft?.isPrivate == true || !privateTabs.isEmpty)
    }

    @ObservationIgnored private(set) lazy var idle = IdleLock { [weak self] in self?.protectPrivateTabs() }

    func openExternal(_ url: URL) {
        if settings.usesSpaces, let target = settings.phone.externalSpace,
           let owner = siblings.first(where: { $0.library.space(target) != nil }) {
            profiles?.open(owner.profile.id)
            owner.enter(target)
            owner.newTab(url: url)
            return
        }
        newTab(url: url)
    }

    /// Every tab of every space, and the private ones (Tab.owner).
    private(set) var tabs: [Tab] = []
    /// An address being composed needs its own owner and store, but no card,
    /// session entry or sync record. Only the current draft can become a tab.
    private(set) var draft: Tab?
    private var beforeDraft: UUID?
    /// Beside which page the draft goes, when it was asked for there.
    var draftPlace: SplitPlace?
    /// The tabs shown together, in every space and private (Splits.swift).
    var splits: [TabSplit] = []
    /// The room the window has for them; none on iPhone, or in a window as
    /// narrow, where only the page in front shows.
    var splitRoom: CGSize?
    /// How often one has been made or changed, for the pages to glide to
    /// their places then, and not as another tab comes to the front.
    var splitMoves = 0
    @ObservationIgnored weak var splitUndo: UndoManager?
    var frontForSync: UUID? { draft == nil ? activeID : beforeDraft }
    /// The page a new address is being typed over: where giving it up goes
    /// back to, if it is still open and still of the space in front.
    var underDraft: Tab? {
        guard draft != nil else { return nil }
        return tabs.first {
            $0.id == beforeDraft && !$0.putAway && ($0.isPrivate || $0.owner == .space(spaceID))
        }
    }

    /// The tab in front, of the space in front or private. Another in front
    /// ends picking on the one that was (Hiding.swift).
    private(set) var activeID: Tab.ID? {
        didSet {
            // A draft has no session entry. Record the visit only when we
            // leave it for a real page, after clearing the draft itself.
            let previous = beforeDraft ?? oldValue
            if let draft, draft.id != activeID {
                draft.close()
                self.draft = nil
                beforeDraft = nil
                draftPlace = nil
            }
            if draft == nil, oldValue != activeID {
                let now = Date()
                for tab in [tabs.first { $0.id == previous }, active] {
                    tab.map(pages(with:))?.forEach { $0.lastUsed = now }
                }
                if let index = splits.firstIndex(where: { split in activeID.map(split.contains) == true }) {
                    splits[index].focused = activeID
                }
            }
            if active?.putAway == true { active?.putAway = false }
            active?.wasClosed = false
            if let session = picking, session.tab != activeID { stopHiding() }
            if draft == nil, let active, case .space(let id) = active.owner { selections[id] = active.id }
        }
    }
    /// The tab groups folded in the iPad's column, on this device alone, as
    /// a folder of pins is (PinFolder.folded).
    private(set) var foldedGroups: Set<UUID> = []
    /// The space in front (Spaces.swift): the profile's home while spaces are off.
    private(set) var spaceID: UUID
    /// The tab each space had in front when it was left.
    @ObservationIgnored private var selections: [UUID: Tab.ID] = [:]
    /// The spaces (Spaces.swift).
    let library: SpaceLibrary
    weak var profiles: Profiles?
    var profile: Profile { profiles?.profile(library.profile.id) ?? library.profile }
    var siblings: [Browser] { profiles?.browsers ?? [self] }
    /// What every pin is (Pins.swift).
    let pins: PinStore
    /// The spaces' website stores (Spaces.swift).
    @ObservationIgnored let stores: WebsiteStores
    /// The passing messages (Toasts).
    @ObservationIgnored let toasts = Toasts()
    /// What pages have handed over to be kept (Downloads.swift).
    @ObservationIgnored let downloads: Downloads
    /// The pictures of its tabs' pages, which Clear History empties.
    @ObservationIgnored let pictures: CardPictures
    /// Its sites' icons, which Clear History empties too.
    @ObservationIgnored let icons: SiteIcons

    @ObservationIgnored let history: History
    @ObservationIgnored let bookmarks: BookmarkStore
    @ObservationIgnored let settings: Settings
    /// What you have taken off each site (Hiding.swift).
    let curtain: Curtain
    /// Picking, while it is on (Hiding.swift).
    var picking: PickingSession?
    /// What a tap on that page offered, to hide, widen or let go.
    var offered: VeilMessage.Choice?
    /// A link held, its page shown in a preview over the one it is on
    /// (LinkPreview.swift).
    var peek: Peek?
    /// Carries what every page's picker says back (Hiding.swift).
    @ObservationIgnored let veilRelay = VeilRelay()
    @ObservationIgnored let mediaRelay = MediaRelay()
    @ObservationIgnored let useRelay = UseRelay()
    /// The script putting on what is kept, made once per change to it; empty
    /// when nothing is (Hiding.swift).
    @ObservationIgnored var keptStyle: String?
    /// Where Personal's tabs are kept between launches, each other space's
    /// beside it (SpaceSessionFile); nil keeps none.
    @ObservationIgnored private let sessionFile: URL?
    /// Each space's session as last written, so only one that changed is
    /// written again.
    @ObservationIgnored private var written: [UUID: Session] = [:]
    /// Pages closed here a moment ago, for your other devices to offer
    /// (Syncing). The local list lives longer and belongs to its space.
    @ObservationIgnored private(set) var recentlyClosed: [DeviceTabs.Closed] = []
    private(set) var closedHere: [UUID: [Session.Closed]] = [:]
    /// Recently Closed lists distinct pages. Keyboard undo needs individual
    /// closures, including two copies of the same page with different names.
    private var closedTabs: [UUID: [Session.Entry]] = [:]

    /// Told when the ordinary tabs change, so sync shows them on your other
    /// devices (Syncing).
    @ObservationIgnored var changed: (() -> Void)?
    @ObservationIgnored var selectionChanged: (() -> Void)?
    /// Sync through iCloud, once the app has made it.
    @ObservationIgnored var sync: Syncing?

    init(history: History, bookmarks: BookmarkStore, settings: Settings, curtain: Curtain = Curtain(),
         library: SpaceLibrary = SpaceLibrary(), pins: PinStore = PinStore(), stores: WebsiteStores = WebsiteStores(),
         downloads: Downloads = Downloads(), pictures: CardPictures = .shared, icons: SiteIcons = .shared,
         sessionFile: URL? = Store.file(SpaceSessionFile.name(for: Space.firstID, stem: "tabs"))) {
        self.history = history
        self.downloads = downloads
        self.pictures = pictures
        self.icons = icons
        self.bookmarks = bookmarks
        self.settings = settings
        self.curtain = curtain
        self.library = library
        self.pins = pins
        pins.library = library
        self.stores = stores
        self.sessionFile = sessionFile
        learnedSearches = LearnedSearches(folder: sessionFile?.deletingLastPathComponent(), profile: library.profile.id)
        let home = library.profile.home
        spaceID = home
        mediaRelay.browser = self
        useRelay.browser = self
        veilRelay.received = { [weak self] said, origin in self?.heard(said, from: origin) }
        downloads.browser = self
        // A deletion a crash cut short, finished before any of its tabs
        // could come back — and before the space to show is chosen.
        for (id, reason) in settings.deletingSpaces {
            let owner = library.all.first { $0.id == id }?.profileID ?? Space.personalProfileID
            if owner == library.profile.id { finishDeleting(id, reason) }
        }
        let asked = settings.selection(for: library.profile)
        if settings.usesSpaces, library.space(asked) != nil {
            spaceID = asked
        } else if asked != home {
            settings.select(home, for: library.profile)
        }
        restore()
        // With no page to show, start at New Tab without putting a blank card in the deck.
        if activeID == nil { newTab() }
        stores.sweep()
    }

    var active: Tab? { draft ?? tabs.first { $0.id == activeID } }
    /// Every space's tabs, the private ones left out.
    var ordinaryTabs: [Tab] { tabs.filter { !$0.isPrivate } }
    var privateTabs: [Tab] { tabs.filter(\.isPrivate) }

    // MARK: - opening and closing

    /// A new tab in the space in front, or private, at the end or right
    /// after `after` — and then in `after`'s space — going to `url` if there
    /// is one.
    @discardableResult
    func newTab(url: URL? = nil, private isPrivate: Bool = false, select: Bool = true, after: Tab? = nil) -> Tab {
        // Only a tab still here says where: one closed since, or of a space
        // deleted since, says nothing.
        let after = after.flatMap { opener in tabs.contains { $0 === opener } ? opener : nil }
        let owner: TabOwner = isPrivate ? .private : after.map(\.owner).flatMap { $0 == .private ? nil : $0 } ?? .space(spaceID)
        guard let url else {
            draftPlace = nil
            if let draft, draft.owner == owner {
                draft.group = nil
                return draft
            }
            if draft == nil { beforeDraft = activeID }
            draft?.close()
            let page = makeTab(owner)
            draft = page
            activeID = page.id
            // Cancel can still return to the pin through beforeDraft.
            // Leaving the space or relaunching should stay on New Tab.
            if owner == .space(spaceID), underDraft?.pin != nil { selections[spaceID] = nil }
            return page
        }
        let tab = makeTab(owner)
        if after?.owner == owner { tab.group = after?.group }
        insert(tab, after: after ?? (select ? newNeighbour(for: tab) : nil))
        tab.load(url)
        if select { activeID = tab.id }
        save()
        return tab
    }

    private func newNeighbour(for tab: Tab) -> Tab? {
        guard settings.phone.placement == .next else { return nil }
        let previous = frontForSync
        return tabs.first { $0.id == previous && $0.owner == tab.owner && $0.group?.id == tab.group?.id && $0.pin == nil }
    }

    func admitDestination(_ tab: Tab) {
        // A local page belongs in the deck even when it cannot be synced.
        guard draft === tab, tab.url != nil else { return }
        let neighbour = newNeighbour(for: tab)
        let place = draftPlace
        tabs.first { $0.id == beforeDraft }?.lastUsed = Date()
        tab.lastUsed = Date()
        draft = nil
        beforeDraft = nil
        draftPlace = nil
        if let group = tab.group { tab.group = members(of: group.id).first?.group }
        insert(tab, after: neighbour)
        activeID = tab.id
        if !fill(place, with: tab) { save() }
    }

    /// A tab in `space`, after its last one, behind the page in front: its
    /// address and title only, loaded once it is gone to, as a tab brought
    /// back from the last session is. Made in the space itself, so one with
    /// no tabs yet takes it as well as any (a page another device sent).
    @discardableResult
    func backgroundTab(url: URL, title: String, in space: UUID) -> Tab {
        let tab = makeTab(.space(space))
        insert(tab, after: tabs.last { $0.owner == .space(space) })
        tab.restore(url: url, title: title)
        save()
        return tab
    }

    /// Restore the whole batch before saving. Only the selected page needs
    /// a web view now. The others keep their reading position until opened.
    func addRemotePages(_ pages: [DeviceTabs.Page], from device: String, group: DeviceTabs.Group?, selectFirst: Bool) {
        // Open All Here can reuse a closed slot in this space. Never
        // activate a page under another space’s sign-in in the background.
        var closed: [String: Tab] = [:]
        if !selectFirst {
            for tab in looseTabs where tab.putAway {
                if let url = tab.url { closed[History.identity(for: url)] = tab }
            }
        }
        var added: [Tab] = []
        var first: Tab?
        for page in pages {
            guard let url = Continuity.page(page.address) else { continue }
            let tab: Tab
            if let resting = closed.removeValue(forKey: History.identity(for: url)) {
                tab = resting
                tab.putAway = false
            } else {
                tab = makeTab(.space(spaceID))
                tab.group = group
                added.append(tab)
            }
            tab.restore(url: url, title: page.title)
            tab.arrival = Tab.Arrival(page: url, scroll: page.scroll, reading: page.reading == true, from: device)
            if first == nil { first = tab }
        }
        guard let first else { return }
        tabs.append(contentsOf: added)
        if selectFirst { activeID = first.id }
        save()
    }

    /// A window a page opened (Tab's createWebViewWith): a tab right after the
    /// page's own, in front, made with WebKit's configuration. The page loads
    /// what it asked for itself; `request` only names it until then.
    func adopt(configuration: WKWebViewConfiguration, request: URLRequest, from opener: Tab) -> Tab? {
        // Never for a page closed since, or of a space deleted since.
        guard tabs.contains(where: { $0 === opener }) else { return nil }
        let tab = Tab(owner: opener.owner, configuration: configuration, sharing: opener.privateHiding)
        tab.opening(request.url, from: opener)
        tab.group = opener.group
        insert(tab, after: opener)
        // In front if its opener's space — or private — is; a page of a
        // space out of sight opens it there, to be found on going back.
        if opener.owner == active?.owner {
            activeID = tab.id
        } else if case .space(let id) = opener.owner {
            selections[id] = tab.id
        }
        save()
        return tab
    }

    /// A tab of `owner`, made with its store; its page made once it is shown.
    private func makeTab(_ owner: TabOwner) -> Tab {
        let tab = Tab(owner: owner, configuration: Tab.configuration(store: store(for: owner)))
        tab.browser = self
        return tab
    }

    private func insert(_ tab: Tab, after: Tab?) {
        tab.browser = self
        if let after, let index = tabs.firstIndex(where: { $0.id == after.id }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
    }

    /// A space's loose tabs in this order, each in the group beside it: what
    /// a drag in the iPad's column leaves.
    func arrange(_ rows: [(tab: Tab.ID, group: DeviceTabs.Group?)], in space: UUID) {
        guard order(rows.map(\.tab), of: .space(space)) else { return }
        for row in rows {
            if let tab = tabs.first(where: { $0.id == row.tab }), tab.group != row.group { tab.group = row.group }
        }
        save()
    }

    /// One owner's loose tabs in this order. Each takes one of the places
    /// they already have among every space's tabs, so nobody else's move.
    /// False, and nothing done, when these aren't all of them.
    @discardableResult
    func order(_ ids: [Tab.ID], of owner: TabOwner) -> Bool {
        let slots = tabs.indices.filter { tabs[$0].owner == owner && tabs[$0].pin == nil }
        let byID = Dictionary(slots.map { (tabs[$0].id, tabs[$0]) }, uniquingKeysWith: { first, _ in first })
        let row = ids.compactMap { byID[$0] }
        guard row.count == slots.count, Set(ids).count == ids.count, ids.count == slots.count else { return false }
        guard slots.map({ tabs[$0].id }) != ids else { return true }
        var next = tabs
        for (slot, tab) in zip(slots, row) { next[slot] = tab }
        tabs = next
        return true
    }

    /// A tab group folded to its heading, or opened again.
    func fold(group id: UUID, _ folded: Bool) {
        if folded { foldedGroups.insert(id) } else { foldedGroups.remove(id) }
        save(selectionOnly: true)
    }

    /// What was typed in the address field, opened in `tab` — or in a new tab
    /// when there is none. False when it can't go anywhere.
    @discardableResult
    func go(_ typed: String, in tab: Tab?) -> Bool {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let url = destination(for: text) else { return false }
        if let tab {
            tab.load(url)
            activeID = tab.id
            save()
        } else {
            newTab(url: url)
        }
        return true
    }

    /// Where typed text goes: an address, a site's shortcut, or a search.
    func destination(for typed: String) -> URL? {
        Address.destination(for: typed, engine: settings.searchTemplate, keywords: settings.keywords)
    }

    /// A tab in front: its space with it, if it is another's.
    func select(_ tab: Tab) {
        guard tabs.contains(where: { $0.id == tab.id }) else { return }
        if case .space(let id) = tab.owner, id != spaceID { enter(id) }
        activeID = tab.id
        save(selectionOnly: true)
    }

    /// How often the tab already in front has been chosen again. The iPad's
    /// column scrolls back to it then, as nothing else has changed.
    private(set) var frontPicks = 0

    /// A tab chosen by whoever is browsing, from where its row may be out of
    /// sight. What Eden selects by itself goes through `select`, and never
    /// moves the column when that tab was in front already.
    func pick(_ tab: Tab) {
        let before = activeID
        select(tab)
        if before == tab.id, activeID == before { frontPicks += 1 }
    }

    /// When the current page goes away, never wake a closed group member.
    func selectLastOpenTab() {
        if let next = looseTabs.last(where: { !$0.putAway }) { select(next) }
        else { newTab(); save() }
    }

    /// Single-page closes keep a group member in its slot. Replace the
    /// live page so WebKit, its delegates and any preview can let go.
    func putAwayIfGrouped(_ tab: Tab) -> Tab? {
        guard let group = tab.group, !tab.putAway, !tab.isPrivate, tab.pin == nil,
              let url = Self.kept(tab.url), let index = tabs.firstIndex(where: { $0 === tab }) else { return nil }
        if peek?.opener === tab { dropPeek() }
        if picking?.tab == tab.id { stopHiding() }
        let partner = partner(of: tab)
        let resting = makeTab(tab.owner)
        resting.restore(url: url, title: tab.title)
        resting.nickname = tab.nickname
        resting.group = group
        resting.putAway = true
        if let image = tab.snapshot { resting.adopt(snapshot: image) }
        tabs[index] = resting
        tab.close()
        if activeID == tab.id {
            if let partner { select(partner) } else { selectLastOpenTab() }
        } else {
            save()
        }
        return resting
    }

    /// An address kept on this device, in the session, at rest in a tab group
    /// and to reopen a closed tab: a web page's, or one of the Field Guide's.
    /// What other devices may be sent is narrower, and is `Continuity.page`
    /// alone.
    private static func kept(_ address: URL?) -> URL? {
        Continuity.page(address) ?? address.flatMap { FieldGuide(url: $0) == nil ? nil : $0 }
    }

    /// Reopen under the same sign-in, even if another space is in front
    /// by the time the offer is taken. A private address lives only in the
    /// action, never in the session or the text of the notice.
    func closeWithUndo(_ tab: Tab) {
        if putAwayIfGrouped(tab) != nil { return }
        closeWithUndo([tab])
    }

    /// One notice for a group of closures. Keep only the values needed to
    /// reopen them, never the web views or their private data stores. The
    /// iPad's History has no address, so only its notice can bring it back.
    func closeWithUndo(_ targets: [Tab], remotely: Bool = false) {
        let here = targets.filter { $0.browser === self }
        guard let first = here.first else { return }
        let together = splits.filter { split in here.contains { split.contains($0.id) } }
        let pages = here.map { tab in
            (id: tab.id, owner: tab.owner, pin: tab.pin, title: tab.title, nickname: tab.nickname, group: tab.group,
             url: Self.kept(tab.url), history: tab.historyPage)
        }
        rest(here.filter { $0.pin != nil })
        for tab in here where tab.pin == nil { close(tab) }
        guard pages.count > 1 || pages[0].url != nil || pages[0].history != nil else { return }
        let message: String
        if remotely { message = "Closed from another device" }
        else if pages.count > 1 { message = "Closed \(pages.count) tabs" }
        else { message = first.isPrivate ? "Private tab closed" : "Tab closed" }
        let key = pages.count == 1 ? pages[0].url.flatMap { Self.reopenKey($0, owner: first.owner) } : nil
        announce(message, action: Toast.Action("Reopen", identifier: "reopen-tab") { [weak self] in
            guard let self else { return }
            var last: Tab?
            var ids: [Tab.ID: Tab.ID] = [:]
            for (id, owner, pin, title, nickname, group, url, history) in pages {
                let back: Tab
                switch owner {
                case .private:
                    back = newTab(url: url, private: true, select: false)
                case .space(let space):
                    guard library.space(space) != nil, space == spaceID || settings.usesSpaces else { continue }
                    // A space has one History. Opened again since, it stands,
                    // behind any page that does come back.
                    if history != nil, let open = tabs.first(where: { $0.owner == owner && $0.historyPage != nil }) {
                        last = last ?? open
                        continue
                    }
                    if let url, let pin, let resting = tabs.first(where: {
                        $0.owner == owner && $0.pin == pin && ($0.restsAtHome || $0.wasClosed)
                    }) {
                        resting.restsAtHome = false
                        resting.wasClosed = false
                        resting.load(url)
                        back = resting
                    } else if let url {
                        back = backgroundTab(url: url, title: title, in: space)
                    } else {
                        back = makeTab(owner)
                        back.historyPage = history
                        insert(back, after: nil)
                    }
                }
                if case .space(let space) = owner, pin == nil, let url {
                    consumeClosedTab(url, in: space)
                }
                restoreGroup(group, to: back)
                back.nickname = nickname
                ids[id] = back.id
                last = back
            }
            for split in together { rejoin(split, as: ids) }
            if let last { select(last) }
        }, key: key)
    }

    /// Consume one closure whichever way it was reopened. The next press
    /// of Shift-Command-T should go one tab further back.
    @discardableResult
    private func consumeClosedTab(_ url: URL, in space: UUID) -> Session.Entry? {
        guard let index = closedTabs[space]?.lastIndex(where: { $0.url == url.absoluteString }) else { return nil }
        return closedTabs[space]?.remove(at: index)
    }

    func reopenRecent(_ url: URL) -> Tab {
        // Recently Closed and the notice can offer the same page. Take
        // that offer only once, leaving a notice for another page alone.
        if let key = Self.reopenKey(url, owner: .space(spaceID)), toasts.current?.key == key {
            toasts.dismiss()
        }
        let page = closedHere[spaceID]?.last { $0.url == url.absoluteString }
        let entry = consumeClosedTab(url, in: spaceID)
        let back = newTab(url: url, select: false)
        back.nickname = page?.nickname ?? entry?.nickname
        restoreGroup(page?.group ?? entry?.group, to: back)
        tabChanged(back)
        return back
    }

    var canReopenClosedTab: Bool { closedTabs[spaceID]?.last != nil }

    func reopenClosedTab() {
        guard let entry = closedTabs[spaceID]?.last, let url = URL(string: entry.url) else { return }
        closedTabs[spaceID]?.removeLast()
        let tab = backgroundTab(url: url, title: entry.title, in: spaceID)
        restoreGroup(entry.group, to: tab)
        tab.nickname = entry.nickname
        select(tab)
    }

    /// The preceding card can move or disappear while the notice is up.
    /// It gives the new card its place, never its sign-in.
    func reopenCard(_ url: URL, owner: TabOwner, after id: Tab.ID?) -> Tab? {
        let changesSpace = owner != .private && owner != .space(spaceID)
        if case .space(let space) = owner {
            guard library.space(space) != nil, space == spaceID || settings.usesSpaces else { return nil }
            enter(space)
            guard spaceID == space else { return nil }
        }
        if case .space(let space) = owner { consumeClosedTab(url, in: space) }
        let after = tabs.first { $0.id == id && $0.owner == owner }
        let tab = newTab(url: url, private: owner == .private, select: false, after: after)
        if changesSpace { select(tab) }
        return tab
    }

    static func reopenKey(_ url: URL, owner: TabOwner) -> String? {
        guard case .space(let space) = owner else { return nil }
        return "reopen:\(space.uuidString):" + History.identity(for: url)
    }

    /// The tab gone, and if it was in front, the one beside it of the same
    /// space — or private — in front instead: the next, else the one before.
    /// The last private one gone goes back to the space in front; the space's
    /// last gone leaves an empty one, never none. Not `remembered`, it isn't
    /// among the recently closed: it never showed a page.
    func close(_ tab: Tab, remembered: Bool = true) {
        if tab === draft {
            if let last = underDraft {
                select(last)
            } else {
                selectLastOpenTab()
            }
            return
        }
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        if peek?.opener === tab { dropPeek() }
        if picking?.tab == tab.id { stopHiding() }
        if tab.pin != nil { return rest([tab]) }
        if remembered, case .space(let space) = tab.owner, let url = Self.kept(tab.url) {
            let now = Date().timeIntervalSince1970
            let entry = Session.Entry(url: url.absoluteString, title: tab.title, closedAt: Date(timeIntervalSince1970: now), nickname: tab.nickname, group: tab.group)
            closedTabs[space] = Array(((closedTabs[space] ?? []) + [entry]).suffix(12))
            // Recently Closed is shown among other devices' pages, and like
            // them holds only the web's.
            if let url = Continuity.page(url) { listClosed(tab, at: url, in: space, now: now) }
        }
        let wasActive = tab.id == activeID
        let partner = partner(of: tab)
        tabs.remove(at: index)
        tab.close()
        if wasActive, let partner {
            activeID = partner.id
        } else if wasActive {
            // A pin can still have a live page from an earlier visit.
            // Picking it here would save it as the choice for next launch.
            let open = { (other: Tab) in !other.putAway && other.pin == nil }
            let kin = { (other: Tab) in other.owner == tab.owner && open(other) }
            if let next = tabs[index...].first(where: kin) ?? tabs.last(where: kin) {
                activeID = next.id
            } else if tab.isPrivate {
                // The page left for the private ones, whatever it is, else
                // another open tab.
                activeID = selections[spaceID].flatMap { id in spaceTabs.first { $0.id == id && !$0.putAway } }?.id
                    ?? spaceTabs.last(where: open)?.id
            } else {
                activeID = nil
            }
        }
        if activeID == nil { newTab() }
        save()
    }

    /// A web page just closed, in Recently Closed here and offered to your
    /// other devices.
    private func listClosed(_ tab: Tab, at url: URL, in space: UUID, now: Double) {
        let page = DeviceTabs.Closed(url: url.absoluteString, title: tab.title, space: space, at: now)
        let picture = tab.closingPicture(for: url)
        if library.profile.isPersonal { sync?.keepClosed(page, store: tab.storeID, image: picture?.cgImage) }
        recentlyClosed = DeviceTabs.recent(recentlyClosed + [page], now: now)
        var previous = closedHere[space] ?? []
        let identity = History.identity(for: url)
        previous.removeAll { URL(string: $0.url).map(History.identity(for:)) == identity }
        let local = Session.Closed(url: page.url, title: page.title, space: space, at: now,
                                   nickname: tab.nickname, group: tab.group)
        closedHere[space] = Array((previous + [local]).suffix(12))
    }

    /// A tab a page opened for a file alone, which became a download:
    /// nothing to show, so it goes, never to be reopened, and the page that
    /// offered the file is in front again if it is still open.
    func closeEmptied(_ tab: Tab, returningTo opener: Tab) {
        let wasActive = tab.id == activeID
        close(tab, remembered: false)
        if wasActive, opener.browser === self { select(opener) }
    }

    // MARK: - a link held (LinkPreview.swift)

    /// What is previewed: the page, in a tab of its own not yet among the
    /// tabs, and the tab whose link it was.
    struct Peek: Identifiable {
        let id = UUID()
        let tab: Tab
        let url: URL
        let opener: Tab
    }

    /// A link held on `opener`'s page: its page, live, in a preview over it,
    /// drawn with the opener's store so it is signed in as the page is, and
    /// felt as a hold that opens something.
    func peek(_ url: URL, from opener: Tab) {
        guard peek == nil, picking == nil, tabs.contains(where: { $0 === opener }) else { return }
        let tab = Tab(owner: opener.owner, configuration: Tab.configuration(store: opener.store),
                      sharing: opener.privateHiding)
        tab.browser = self
        tab.peeking = true
        tab.load(url)
        opener.unselect()
        Feel.nudge.play()
        peek = Peek(tab: tab, url: url, opener: opener)
    }

    /// The preview tapped, or Open: the link in the tab it was held on, as a
    /// tap on it would have gone.
    func openPeek() {
        guard let peek else { return }
        dropPeek()
        guard tabs.contains(where: { $0 === peek.opener }) else { return }
        peek.opener.load(peek.url)
        select(peek.opener)
    }

    /// Open in New Tab: the preview kept as it is, scrolled where it was
    /// left, a tab behind the one it was held on, as a link's own Open in
    /// New Tab does.
    func keepPeek(inSplit: Bool = false) {
        guard let peek else { return }
        self.peek = nil
        peek.opener.unselect()
        let tab = peek.tab
        guard tabs.contains(where: { $0 === peek.opener }) else { return tab.close() }
        tab.group = peek.opener.group
        insert(tab, after: peek.opener)
        tab.keepPreview()
        if tab.previewIsFile { tab.load(peek.url) }
        save()
        if inSplit { open(tab, beside: peek.opener) }
    }

    /// The preview put away, its page let go once it has faded.
    func dropPeek() {
        guard let peek else { return }
        self.peek = nil
        peek.opener.unselect()
        if peek.tab.isPrivate { downloads.forget(privateTab: peek.tab.id) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Tokens.Motion.quick * 3))
            peek.tab.close()
        }
    }

    /// The space in front's tabs gone — its pins stay — or all the private
    /// ones.
    func closeAll(private isPrivate: Bool) {
        for tab in (isPrivate ? privateTabs : looseTabs) { close(tab) }
        if isPrivate, let draft, draft.isPrivate { close(draft) }
    }

    func expireInactiveTabs(now: Date = Date()) {
        guard let cutoff = settings.phone.lifetime.cutoff(from: now), !downloads.busy else { return }
        // Keep the chosen page of every space, including the one behind a draft.
        // With each, those shown with it.
        let chosen = Set(selections.values.flatMap { id in splits.first { $0.contains(id) }?.tabs ?? [id] })
        for tab in tabs where !tab.isPrivate && tab.pin == nil && tab.group == nil &&
            !chosen.contains(tab.id) && tab !== active && tab.mediaMuted == nil &&
            !tab.isLoading && tab.lastUsed < cutoff {
            close(tab)
        }
    }

    let learnedSearches: LearnedSearches

    func clearHistory(since cutoff: Date?) {
        learnedSearches.forget(since: cutoff)
        if let cutoff {
            history.forget(since: cutoff)
        } else {
            history.forget()
        }
        let start = cutoff ?? Date.distantPast
        recentlyClosed.removeAll { $0.at >= start.timeIntervalSince1970 }
        for space in spaces {
            closedHere[space.id]?.removeAll { $0.at >= start.timeIntervalSince1970 }
            closedTabs[space.id]?.removeAll { ($0.closedAt ?? .distantFuture) >= start }
        }
        toasts.dismiss()
        icons.forgetAll()
        pictures.forgetAll()
        // A session also holds Recently Closed. Save the cleared lists
        // before wiping backups so that save cannot copy the old lists back.
        save()
        if let cutoff { Backups.wipe(since: cutoff) } else { Backups.wipe() }
        Disk.sweep()
    }

    // MARK: - spaces (Spaces.swift)

    /// Another space in front, with the tab that was in front there when it
    /// was left — or an empty one, for a space with none.
    func enter(_ id: UUID) {
        guard library.space(id) != nil, id == library.profile.home || settings.usesSpaces else { return }
        let leavingPrivate = active?.isPrivate == true
        guard id != spaceID || leavingPrivate else { return }
        spaceID = id
        settings.select(id, for: library.profile)
        let row = spaceTabs
        if let kept = selections[id], row.contains(where: { $0.id == kept }) {
            activeID = kept
        } else if let last = row.last(where: { $0.pin == nil && !$0.putAway }) {
            activeID = last.id
        } else {
            newTab()
        }
        save()
    }

    /// A space, its tabs, and its own cookies and sign-ins, gone: the same
    /// whether deleted here or on another device. The profile's home stays.
    func deleteSpace(_ id: UUID, _ going: Backups.Going = .byYou) {
        guard id != library.profile.home, library.space(id) != nil else { return }
        // Written down before anything goes, so a launch after a crash
        // finishes the job (init).
        if let peek, peek.tab.owner == .space(id) {
            self.peek = nil
            peek.tab.close()
        }
        settings.deletingSpaces[id] = going
        if spaceID == id { enter(library.profile.home) }
        if let session = picking, tabs.first(where: { $0.id == session.tab })?.owner == .space(id) { stopHiding() }
        for tab in tabs where tab.owner == .space(id) { tab.close() }
        tabs.removeAll { $0.owner == .space(id) }
        selections[id] = nil
        finishDeleting(id, going)
        save()
    }

    /// What a deleted space kept, gone, whichever step it had reached: its
    /// store (its own, never Personal's), its file, its pins, and itself.
    /// Crossed off only once all that is known to be on disk; otherwise the
    /// next launch does it again.
    private func finishDeleting(_ id: UUID, _ going: Backups.Going) {
        if settings.phone.externalSpace == id { settings.phone.externalSpace = nil }
        guard id != library.profile.home else {
            settings.deletingSpaces[id] = nil
            return
        }
        if let gone = library.space(id), case .space = gone.storeKey(profileHome: library.profile.home) {
            stores.erase(id)
        }
        let mark = Disk.mark()
        forgetSession(of: id, going)
        pins.forget(space: id)
        library.remove(id)
        // Written as they now are, changed or not: a write that failed
        // before, with nothing changed since, is tried again.
        pins.save()
        library.save()
        let landed = Disk.drain(since: mark)
        let gone = sessionFile(of: id).map { !FileManager.default.fileExists(atPath: $0.path) } ?? true
        if landed && gone { settings.deletingSpaces[id] = nil }
    }

    /// Called after the profile has been detached from sync.
    func retireProfile(_ ids: [UUID]) {
        guard !library.profile.isPersonal else { return }
        peek?.tab.close()
        peek = nil
        draft?.close()
        activeID = nil
        for tab in tabs { tab.close() }
        tabs.removeAll()
        splits.removeAll()
        for id in ids {
            if let space = library.space(id), case .space = space.storeKey(profileHome: library.profile.home) {
                stores.erase(id)
            }
            if settings.phone.externalSpace == id { settings.phone.externalSpace = nil }
            forgetSession(of: id, .byYou)
            pins.forget(space: id)
        }
        stores.erase(library.profile.id)
        pins.forgetProfile()
        library.adopt([])
        pins.save()
        learnedSearches.forget(since: nil)
        history.retire()
    }

    // MARK: - pins (Pins.swift)

    /// The tab's page pinned in its space, the tab kept as it is: last among
    /// its pins, a row unless asked for a square. A row is how a page is
    /// kept, as the Mac's ⌘D keeps it. Shown with others, all of them,
    /// together still.
    func pin(_ tab: Tab, listed: Bool = true, in folder: UUID? = nil) {
        guard canPin(tab), case .space(let space) = tab.owner else { return }
        // A folder can disappear during a drag. Never leave a loose pin
        // behind when the intended destination has gone.
        if let folder {
            guard listed, pins.folders(in: space).contains(where: { $0.id == folder }) else { return }
        }
        let split = split(of: tab), pages = pages(with: tab)
        let lent = lentPins(for: pages) ?? [:]
        for tab in pages {
            guard let url = tab.url else { continue }
            if let pin = lent[tab.id] {
                give(pin, to: tab)
                pins.edit(pin) {
                    $0.listed = listed ? true : nil
                    $0.group = folder
                }
                continue
            }
            let def = PinDef(id: UUID(), letter: PinDef.letter(for: url), home: url.absoluteString, title: tab.title,
                             name: tab.nickname, listed: listed ? true : nil, group: folder)
            pins.add(def, in: space)
            tab.group = nil
            tab.pin = def.id
        }
        if let split { pins.pair(pages.compactMap(\.pin), as: split) }
        save()
    }

    /// Not a pin any more, anywhere it was — every space, for a shared one —
    /// the page kept in front as an ordinary tab. A split's are all
    /// named by whoever asks: a sync can change which they are meanwhile.
    /// None are unpinned if one is another pin by then, or every space's.
    func unpin(_ asked: [ShownPin]) {
        guard !asked.isEmpty, asked.allSatisfy({ $0.tab.browser === self && $0.tab.pin == $0.id && pins.isShared($0.id) == $0.shared })
        else { return }
        for pin in asked {
            if let home = pins.def(pin.id)?.homeURL { removePendingPage(home) }
            pin.tab.pin = nil
            pins.remove(pin.id)
        }
        pinsChanged()
    }

    /// Pins closed: their pages let go, the pins kept, back at their homes
    /// when next shown, as on the Mac. In front, a page still open beside it
    /// takes its place, or the last tab, or an empty one: never one closed
    /// before it, or closing them in turn would go round for ever.
    private func rest(_ pages: [Tab]) {
        guard !pages.isEmpty else { return }
        let front = pages.first { $0.id == activeID }
        let beside = front.map { [partner(of: $0)].compactMap(\.self) + self.pages(with: $0) } ?? []
        let partner = beside.first { page in !page.restsAtHome && !page.wasClosed && !pages.contains { $0 === page } }
        for tab in pages {
            guard let id = tab.pin, let index = tabs.firstIndex(where: { $0 === tab }) else { continue }
            if peek?.opener === tab { dropPeek() }
            if picking?.tab == tab.id { stopHiding() }
            let resting = makeTab(tab.owner)
            resting.pin = id
            let home = pins.def(id)?.homeURL
            if let url = home ?? tab.url {
                resting.restore(url: url, title: tab.title)
                resting.restsAtHome = Browser.samePage(url, home)
            }
            resting.wasClosed = true
            tabs[index] = resting
            tab.close()
        }
        if let partner { select(partner) }
        else if front != nil { selectLastOpenTab() }
        else { save() }
    }

    /// The space's tab for a pin, if nobody has been to it since it was put
    /// there: only something to come back to.
    func untouchedTab(for pin: UUID, of owner: TabOwner) -> Tab? {
        tabs.first { $0.owner == owner && $0.pin == pin && $0.restsAtHome && !$0.isBuilt && $0.id != activeID }
    }

    /// `tab` as the pin, in place of the one untouched.
    func give(_ pin: UUID, to tab: Tab) {
        if let resting = untouchedTab(for: pin, of: tab.owner) {
            tabs.removeAll { $0 === resting }
            resting.close()
        }
        tab.group = nil
        tab.pin = pin
    }

    /// Back to the page it was pinned at.
    func goHome(_ tab: Tab) {
        guard let home = pinDef(of: tab)?.homeURL, !Browser.samePage(home, tab.url) else { return }
        tab.load(home)
    }

    /// The page it is on, its home from now on.
    func setHome(_ tab: Tab) {
        guard let id = tab.pin, let url = tab.url, Continuity.page(url) != nil else { return }
        pins.edit(id) { $0.home = url.absoluteString }
    }

    /// Open as New Tab: a pin taken somewhere else gives that page to an
    /// ordinary tab and is back at its home, fresh; one at its home opens
    /// its page in a new tab.
    func openAsNewTab(_ tab: Tab) {
        guard let id = tab.pin, let def = pins.def(id), let home = def.homeURL else { return }
        guard !Browser.samePage(home, tab.url) else {
            newTab(url: home)
            return
        }
        tab.pin = nil
        reconcilePins(in: tab.owner)
        save()
    }

    /// A row of the column, or a square, with those it is shown with.
    func setListed(_ tab: Tab, _ listed: Bool) {
        eachPin(with: tab) { id in
            pins.edit(id) { pin in
                pin.listed = listed ? true : nil
                // A square is in no folder.
                if !listed { pin.group = nil }
            }
        }
    }

    /// Done to a pin, or to every one of a split pinned whole, whose order
    /// and layout it keeps.
    func eachPin(with tab: Tab, _ change: (UUID) -> Void) {
        let ids = pages(with: tab).compactMap(\.pin)
        ids.forEach(change)
        if let split = split(of: tab), ids.count == split.tabs.count { pins.pair(ids, as: split) }
        settleSplits()
    }

    /// Its name or letter, as `edit` leaves them.
    func editPin(_ tab: Tab, _ edit: (inout PinDef) -> Void) {
        guard let id = tab.pin else { return }
        pins.edit(id, edit)
    }

    /// Shown by every space from now on, each with a tab of its own for it.
    func showEverywhere(_ tab: Tab) {
        guard tab.pin != nil, case .space(let space) = tab.owner else { return }
        eachPin(with: tab) { pins.share($0, from: space) }
        pinsChanged()
    }

    /// A shared pin kept by this space alone: the others' tabs for it are
    /// let go — or kept, as ordinary tabs, if they were taken elsewhere.
    func keepHere(_ tab: Tab) {
        guard tab.pin != nil, case .space(let space) = tab.owner else { return }
        eachPin(with: tab) { pins.keep($0, in: space) }
        pinsChanged()
    }

    /// The space in front's pins in a new order.
    func movePins(_ order: [UUID]) {
        pins.reorder(order, in: spaceID)
    }

    /// The pins changed — here or on another device: every space's tabs
    /// made to match them.
    /// Pins given up for others of the same page (SyncItems.handedOver):
    /// each one's tab carries on as the pin it became, page, history and
    /// all, wherever it had gone, unless that one has a tab of its own in
    /// the space already. Before the pins are matched to their tabs.
    func pinsMerged(_ merged: [UUID: UUID]) {
        guard !merged.isEmpty else { return }
        for tab in tabs {
            guard let id = tab.pin, let became = merged[id],
                  !tabs.contains(where: { $0.owner == tab.owner && $0.pin == became }) else { continue }
            tab.pin = became
        }
    }

    func pinsChanged() {
        for space in spaces { reconcilePins(in: .space(space.id)) }
        save()
    }

    private func reconcilePins(in space: UUID) { reconcilePins(in: .space(space)) }

    /// A space's tabs made to match its pins: a tab for each it shows, made
    /// only once shown; a tab whose pin it no longer has an ordinary tab
    /// again — let go instead if it was only resting, out of sight.
    func reconcilePins(in owner: TabOwner) {
        guard case .space(let space) = owner else { return }
        var seen = Set<UUID>()
        var letGo: [Tab] = []
        for tab in tabs where tab.owner == owner {
            guard let id = tab.pin else { continue }
            guard pins.has(id, in: space), seen.insert(id).inserted else {
                tab.pin = nil
                if tab.restsAtHome && !tab.isBuilt && tab.id != activeID { letGo.append(tab) }
                continue
            }
        }
        if !letGo.isEmpty {
            let gone = Set(letGo.map(\.id))
            tabs.removeAll { gone.contains($0.id) }
            letGo.forEach { $0.close() }
        }
        for def in pins.row(in: space, showingShared: settings.usesSpaces) where !seen.contains(def.id) {
            guard let home = def.homeURL else { continue }
            let tab = makeTab(owner)
            tab.pin = def.id
            tab.restore(url: home, title: def.title)
            tab.restsAtHome = true
            insert(tab, after: nil)
        }
    }

    /// A toast at the top (Toasts), read out by VoiceOver: `look` what it
    /// tells, done or gone wrong; `symbol` before a note; `action` the one
    /// thing it offers; `key` what it is about, for another view to tell, and
    /// one said again with the same key changes the toast already showing.
    func announce(_ line: String, look: Toast.Look = .note, symbol: String? = nil, action: Toast.Action? = nil,
                  key: String? = nil) {
        toasts.show(Toast(line, look: look, symbol: symbol, action: action, key: key))
    }

    /// The tab's page as its article, or back to the page. "Nothing to read"
    /// is said only about the page still in front.
    func toggleReading(_ tab: Tab) {
        Task {
            guard await tab.toggleReading(twins: settings.readsTwins) == .nothing, activeID == tab.id else { return }
            announce("Nothing to read on this page")
        }
    }

    /// A file can be the first address. Keep a private download's owner
    /// until it closes. An ordinary download belongs to the browser.
    func returnToStart(_ tab: Tab) {
        if tab.url == nil, !tab.isPrivate, tab.pin == nil, tab.id == activeID,
           let index = tabs.firstIndex(where: { $0 === tab }) {
            tabs.remove(at: index)
            draft = tab
            beforeDraft = looseTabs.last(where: { !$0.putAway })?.id
            selections[spaceID] = beforeDraft
            settleSplits()
        }
    }

    /// A page arrived somewhere new: written down, for the next launch.
    func tabChanged(_ tab: Tab) {
        if !tab.isPrivate { save() }
    }

    // MARK: - the sessions

    /// What is written for a space: its tabs' addresses and titles and which
    /// one was in front. A private tab is never written anywhere.
    nonisolated struct Session: Codable, Equatable, Sendable {
        nonisolated struct Entry: Codable, Equatable, Sendable {
            var url: String
            var title: String
            /// The pin it is (Pins.swift); nil for an ordinary tab, and in
            /// every file from before pins.
            var pinID: UUID?
            var lastUsed: Date?
            var closedAt: Date?
            var putAway: Bool?
            var nickname: String?
            var group: DeviceTabs.Group?
        }
        var tabs: [Entry]
        var active: Int?
        /// Pins have a stable identity. An old position alone could be
        /// the last pin Eden used to pick when no open tab was left.
        var activePin: UUID?

        var selectedIndex: Int? {
            if let activePin { return tabs.firstIndex { $0.pinID == activePin } }
            guard let active else { return nil }
            if active == tabs.lastIndex(where: { $0.putAway != true }),
               tabs.allSatisfy({ $0.pinID != nil || $0.putAway == true }) { return nil }
            return active
        }

        /// The menu keeps distinct pages longer than keyboard undo keeps
        /// individual closures. Preserve the old on-disk fields as well.
        nonisolated struct Closed: Codable, Equatable, Sendable {
            var url: String
            var title: String
            var space: UUID?
            var at: Double
            var nickname: String?
            var group: DeviceTabs.Group?
        }

        var closed: [Closed]?
        var closedTabs: [Entry]?
        /// Its tab groups folded in the iPad's column.
        var folded: [UUID]?

        /// Tabs shown together, by their places in `tabs`. One pinned whole
        /// is kept by its pins.
        nonisolated struct Split: Codable, Equatable, Sendable {
            var tabs: [Int]
            var shape: PinDef.SplitShape?
            var focused: Int?

            init(tabs: [Int], shape: PinDef.SplitShape?, focused: Int?) {
                self.tabs = tabs
                self.shape = shape
                self.focused = focused
            }

            /// One that can't be read is dropped, or laid out evenly, and
            /// never costs the tabs written beside it.
            init(from decoder: Decoder) throws {
                let values = try? decoder.container(keyedBy: CodingKeys.self)
                tabs = (try? values?.decode([Int].self, forKey: .tabs)) ?? []
                shape = try? values?.decode(PinDef.SplitShape.self, forKey: .shape)
                focused = try? values?.decode(Int.self, forKey: .focused)
            }
        }

        var splits: [Split]?
    }

    /// The space in front's session.
    var session: Session { session(of: spaceID) }

    func session(of space: UUID) -> Session { session(of: space, from: tabs.filter { $0.owner == .space(space) }) }

    /// `row`: the space's tabs, in their order.
    private func session(of space: UUID, from row: [Tab]) -> Session {
        let kept = row.filter { Self.kept($0.url) != nil }
        let entries = kept.compactMap { tab in
            tab.url.map { Session.Entry(url: $0.absoluteString, title: tab.title, pinID: tab.pin, lastUsed: tab.lastUsed,
                                        putAway: tab.putAway ? true : nil, nickname: tab.nickname, group: tab.group) }
        }
        let front = selections[space].flatMap { id in kept.firstIndex { $0.id == id } }
        let pin = front.flatMap { kept[$0].pin }
        // Only those still here: a group gone is never folded again.
        var seen = Set<UUID>()
        let folded = kept.compactMap(\.group?.id).filter { foldedGroups.contains($0) && seen.insert($0).inserted }
        return Session(tabs: entries, active: pin == nil ? front : nil, activePin: pin,
                       closed: closedHere[space], closedTabs: closedTabs[space],
                       folded: folded.isEmpty ? nil : folded, splits: written(splits, among: kept))
    }

    private func written(_ splits: [TabSplit], among row: [Tab]) -> [Session.Split]? {
        guard !splits.isEmpty else { return nil }
        let places = Dictionary(row.enumerated().map { ($1.id, $0) }) { first, _ in first }
        let entries = splits.compactMap { split -> Session.Split? in
            var split = split
            for id in split.tabs where places[id].map({ row[$0].pin != nil }) ?? true { split.remove(id) }
            guard split.tabs.count > 1 else { return nil }
            return Session.Split(tabs: split.tabs.compactMap { places[$0] }, shape: split.shape, focused: split.focused.flatMap { places[$0] })
        }
        return entries.isEmpty ? nil : entries
    }

    /// Where a space's tabs are kept: Personal's in the file there always
    /// was, each other's beside it.
    private func sessionFile(of space: UUID) -> URL? {
        sessionFile.map { $0.deletingLastPathComponent().appendingPathComponent(SpaceSessionFile.name(for: space, stem: "tabs")) }
    }

    /// Every space whose tabs changed, written.
    private func save(selectionOnly: Bool = false) {
        settleSplits()
        if selectionOnly, let selectionChanged { selectionChanged() }
        else { changed?() }
        guard sessionFile != nil else { return }
        // Each space's tabs found in one pass, not one per space.
        var rows: [UUID: [Tab]] = [:]
        for tab in tabs { if case .space(let id) = tab.owner { rows[id, default: []].append(tab) } }
        for space in spaces {
            let snapshot = session(of: space.id, from: rows[space.id] ?? [])
            guard written[space.id] != snapshot, let file = sessionFile(of: space.id) else { continue }
            written[space.id] = snapshot
            Disk.write(file) { try? JSONEncoder().encode(snapshot) }
        }
    }

    func settleAndSave() { save() }

    /// Every space's tabs written again, whether or not they changed since
    /// they were last: for what must be known to be on disk now
    /// (SyncItems.answer), a write that failed included.
    func saveAgain() {
        written.removeAll()
        save()
    }

    /// A deleted space's file gone, and any write of it still waiting with it.
    private func forgetSession(of space: UUID, _ going: Backups.Going) {
        closedHere[space] = nil
        closedTabs[space] = nil
        written[space] = nil
        if let file = sessionFile(of: space) { Disk.removeSession(file, going) }
    }

    /// Every space's tabs as they were left, each page made only once shown.
    private func restore() {
        for space in spaces {
            restore(space.id)
            reconcilePins(in: space.id)
        }
        settleSplits()
        activeID = selections[spaceID]
    }

    private func restore(_ space: UUID) {
        guard let file = sessionFile(of: space),
              let read = Store.readRecovering(file, decode: { try? JSONDecoder().decode(Session.self, from: $0) })
        else { return }
        if let closed = read.closed {
            closedHere[space] = Array(closed.filter { $0.space == space }.suffix(12))
        }
        if let stack = read.closedTabs {
            closedTabs[space] = Array(stack.filter { Self.kept(URL(string: $0.url)) != nil }.suffix(12))
        } else {
            closedTabs[space] = closedHere[space]?.map {
                Session.Entry(url: $0.url, title: $0.title, nickname: $0.nickname, group: $0.group)
            }
        }
        foldedGroups.formUnion(read.folded ?? [])
        let owner = TabOwner.space(space)
        let selected = read.selectedIndex
        var ids: [Int: Tab.ID] = [:]
        for (index, entry) in read.tabs.enumerated() {
            guard var url = URL(string: entry.url) else { continue }
            let tab = makeTab(owner)
            // A pin still the space's, back at its home, as on the Mac.
            if let id = entry.pinID, pins.has(id, in: space),
               !tabs.contains(where: { $0.owner == owner && $0.pin == id }) {
                tab.pin = id
                let home = pins.def(id)?.homeURL
                if let home { url = home }
                tab.restsAtHome = Browser.samePage(url, home)
            }
            tab.lastUsed = entry.lastUsed ?? Date()
            tab.nickname = entry.nickname
            if tab.pin == nil { tab.group = entry.group }
            tab.putAway = tab.group != nil && entry.putAway == true
            tab.restore(url: url, title: entry.title)
            insert(tab, after: nil)
            ids[index] = tab.id
            // The one in front by its place among what was written, before
            // anything that no longer reads was dropped.
            if index == selected, !tab.putAway { selections[space] = tab.id }
        }
        var claimed = Set<Tab.ID>()
        for split in read.splits ?? [] {
            let tabs = split.tabs.compactMap { ids[$0] }
            guard Set(tabs).count == split.tabs.count, (2...Self.mostPages).contains(tabs.count),
                  claimed.isDisjoint(with: tabs) else { continue }
            claimed.formUnion(tabs)
            splits.append(TabSplit(tabs: tabs, shape: split.shape, focused: split.focused.flatMap { ids[$0] }))
        }
        // Only wake a pin if it was in front. With no saved selection,
        // use the last open tab, as when switching spaces.
        if selections[space] == nil {
            selections[space] = tabs.last { $0.owner == owner && $0.pin == nil && !$0.putAway }?.id
        }
        // Compare the next save to the file we read, so an old automatic
        // selection is cleared even when nothing else changes.
        written[space] = read
    }

    /// Everything asked to be written, written now: the app is going to the
    /// background and may not come back.
    func flush() {
        save()
        history.flush()
        Disk.drain()
    }

    // MARK: - the blocker

    /// The blocker switched on or off for every page already open.
    func applyBlocking() {
        Shield.shared.enabled = settings.blocks
        Shield.shared.apply()
    }
}
