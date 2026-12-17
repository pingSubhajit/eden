import EdenCore
import SwiftUI

// iPhone's tabs, as the iPhone's own app switcher shows apps: each tab a
// card of its page, its site's icon and name above it, in a deck you swipe
// through sideways — the one you were just on at the front, the rest
// stacked behind it to the left, the newer sliding away right as you go
// back. Swipe a card up to close it; tap it, or pull it down, and it grows
// back into its page (DeckDirector's zoom). Each space is a room of its
// own, wearing its colour only on its icon, and private a dark one; the
// room's pins sit above the deck, and beside the rooms a More menu holds
// what the deck does less often. iPad has its sidebar instead.

/// The overview, drawn over the browser.
struct TabOverview: View {
    let browser: Browser
    @Binding var showingPrivate: Bool
    /// The page's zoom into its card and out again (DeckDirector).
    let director: DeckDirector
    /// What is typed in the search field of the bar at the foot, which the
    /// browser draws: the cards shown are those it matches.
    let query: String
    /// A new tab in the room shown, to type in, as the bar's + makes one.
    let newTab: () -> Void
    /// A tab picked, or nil for Done: the browser goes back to it, from a
    /// card pulled down at the finger's speed (of the zoom's whole way per
    /// second, towards the deck).
    let leave: (Tab?, CGFloat) -> Void

    /// The card at the front of the deck.
    @State private var focus: Tab.ID?
    @State private var renaming: Tab?
    @State private var managingSpaces = false
    @State private var showingDevices = false
    @State private var showingSettings = false
    @State private var confirmingCloseAll = false
    /// The selected room's capsule, which slides from chip to chip.
    @Namespace private var roomSpace
    @State private var screen = CGSize(width: 402, height: 874)
    @Environment(\.colorScheme) private var colorScheme

    init(browser: Browser, showingPrivate: Binding<Bool>, director: DeckDirector, query: String,
         newTab: @escaping () -> Void, leave: @escaping (Tab?, CGFloat) -> Void) {
        self.browser = browser
        _showingPrivate = showingPrivate
        self.director = director
        self.query = query
        self.newTab = newTab
        self.leave = leave
        _focus = State(initialValue: browser.activeID)
    }

    /// A tab thrown away here, as much of it as the toast's Reopen brings
    /// back.
    private struct Thrown {
        let title: String
        let nickname: String?
        let url: URL
        let owner: TabOwner
        let after: Tab.ID?
    }

    /// What the search asks for, nothing when it is empty or only spaces.
    private var searchWords: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    /// The room's tabs, in their own order: each keeps its place, and the
    /// deck opens at the one in front, wherever it is.
    private var room: [Tab] { showingPrivate ? browser.privateTabs : browser.looseTabs }

    /// Those the search matches, by name or address; all of them unsearched.
    private var deck: [Tab] { browser.matchingTabs(query, private: showingPrivate) }

    private var hasPins: Bool { !showingPrivate && browser.hasPinPlaces }

    var body: some View {
        let cards = deck
        VStack(spacing: 0) {
            // The controls come in as the page shrinks, after it has begun,
            // so the eye stays on it, and go as early as it grows back.
            ComesWithDeck(director: director) { header }
                .chromeText()
            if cards.isEmpty {
                // Not while the deck is on its way: a new tab then would
                // be left behind it.
                emptyRoom.frame(maxHeight: .infinity)
                    .allowsHitTesting(director.resting)
            } else {
                DeckView(items: items(cards), front: focus, director: director,
                         open: { id, velocity in
                             if let tab = cards.first(where: { $0.id == id }) { leave(tab, velocity) }
                         },
                         menu: { id in
                             guard let tab = cards.first(where: { $0.id == id }) else { return [] }
                             return browser.tabActions(tab, rename: { renaming = tab }, closeTab: { close(tab) })
                         },
                         close: { id in if let tab = cards.first(where: { $0.id == id }) { close(tab) } })
                    // A room of its own: another room's deck starts at its front.
                    .id(showingPrivate ? "private" : browser.spaceID.uuidString)
            }
            // The pins at the foot, by the thumb, over the bar; scrolling
            // once they would take more than a third of the screen.
            if hasPins {
                ComesWithDeck(director: director) {
                    PinTiles(browser: browser, container: "tabs", size: .foot, most: screen.height * 0.3) {
                        leave(browser.active, 0)
                    }
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.vertical, 10)
                }
                .chromeText()
            }
        }
        // The deck's own grey, the same in every room; the private room is
        // told it is dark below, and so takes the dark grey whatever the
        // phone's appearance.
        .background {
            Palette.deck
                .ignoresSafeArea()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
                .animation(Motion.glide, value: showingPrivate)
        }
        .environment(\.colorScheme, showingPrivate ? .dark : colorScheme)
        .modifier(TabRename(tab: $renaming))
        .sheet(isPresented: $managingSpaces) { SpacesSheet(browser: browser) }
        .sheet(isPresented: $showingSettings) { SettingsSheet(settings: browser.settings, browser: browser) }
        .sheet(isPresented: $showingDevices) {
            DevicesSheet(browser: browser) {
                showingDevices = false
                leave(nil, 0)
            }
        }
        // Once the deck is at rest: not under a finger lifting the page, which
        // may yet go back to it.
        .task(id: "\(showingPrivate ? "private" : browser.spaceID.uuidString) \(director.resting)") {
            guard director.resting else { return }
            let cards = room
            let front = cards.firstIndex { $0.id == browser.activeID } ?? cards.count - 1
            CardPictures.shared.want(cards.indices.sorted { abs($0 - front) < abs($1 - front) }.map { cards[$0] })
        }
        .onDisappear { CardPictures.shared.stop() }
        // The space changed from elsewhere, as by turning spaces off in
        // Settings: the deck opens at the tab in front there.
        .onChange(of: browser.spaceID) { focus = browser.activeID }
    }

    // MARK: - the room's head

    /// The rooms, to switch between, and the More menu: the room says
    /// itself, so there is no title over it, and no count.
    private var header: some View {
        HStack(spacing: Metrics.barGap) {
            rooms
            Spacer(minLength: 0)
            more
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 6)
        .tint(.primary)
    }

    /// What the deck does less often than walking and closing: what was
    /// closed a moment ago, your other devices' tabs, closing the room's
    /// every tab, and Settings.
    private var more: some View {
        Menu {
            if !showingPrivate {
                let closed = recentlyClosed
                // An empty submenu would be left out of the menu; shown off,
                // it keeps its place.
                if closed.isEmpty {
                    Button("Recently Closed", systemImage: "clock.arrow.circlepath") {}
                        .disabled(true)
                } else {
                    Menu("Recently Closed", systemImage: "clock.arrow.circlepath") {
                        ForEach(Array(closed.enumerated()), id: \.offset) { _, page in
                            Button(Self.name(page.title, URL(string: page.url)) ?? page.url) { bringBack(page) }
                        }
                    }
                }
                Button("Tabs on Other Devices", systemImage: "laptopcomputer.and.iphone") { showingDevices = true }
                    .disabled(!browser.elsewhere.contains(where: \.hasTabs))
                    .accessibilityIdentifier("other-devices")
            }
            // Not while a search narrows the deck: it would close more than
            // the cards in sight.
            Button("Close All Tabs", systemImage: "xmark.square", role: .destructive) { confirmingCloseAll = true }
                .disabled(room.isEmpty || !searchWords.isEmpty)
                .accessibilityIdentifier("close-all-tabs")
            Divider()
            Button("Settings", systemImage: "gear") { showingSettings = true }
                .accessibilityIdentifier("tabs-settings")
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: Self.moreSize, height: Self.moreSize)
                .contentShape(Circle())
        }
        .glassEffect(.regular.interactive(), in: .circle)
        // Asked from the button it was chosen from, pointing at it.
        .confirmationDialog(closeAllTitle, isPresented: $confirmingCloseAll, titleVisibility: .visible) {
            Button(room.count == 1 ? "Close Tab" : "Close \(room.count) Tabs", role: .destructive) { closeAll() }
                .accessibilityIdentifier("close-all-confirm")
        } message: {
            if showingPrivate {
                Text("Private tabs can't be reopened.")
            } else if hasPins {
                Text("Pinned tabs stay.")
            }
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("tabs-more")
        .accessibilityShowsLargeContentViewer { Label("More", systemImage: "ellipsis") }
    }

    /// The More button: a little smaller than the bar's, as the head is
    /// lighter than the foot.
    private static let moreSize: CGFloat = 40

    /// The last twelve pages closed here, excluding pages already open.
    private var recentlyClosed: [DeviceTabs.Closed] {
        var seen = Set(room.compactMap { $0.url.map(History.identity(for:)) })
        return (browser.closedHere[browser.spaceID] ?? []).reversed().filter { page in
            guard page.space == browser.spaceID, let url = URL(string: page.url) else { return false }
            return seen.insert(History.identity(for: url)).inserted
        }
    }

    /// What a page is called: its title, else its address made readable;
    /// nil with neither.
    private static func name(_ title: String, _ url: URL?) -> String? {
        title.isEmpty ? url.map(Address.pretty) : title
    }

    private var closeAllTitle: String {
        switch (room.count == 1, showingPrivate) {
        case (true, false): "Close this tab?"
        case (true, true): "Close this private tab?"
        case (false, false): "Close all \(room.count) tabs?"
        case (false, true): "Close all \(room.count) private tabs?"
        }
    }

    // MARK: - closing, and bringing back

    /// Closed, it offers itself back for a moment: Reopen on the toast.
    private func close(_ tab: Tab) {
        let ids = deck.map(\.id)
        if let url = tab.url, let at = ids.firstIndex(of: tab.id) {
            let thrown = Thrown(title: Self.name(tab.displayTitle, url) ?? url.absoluteString,
                                nickname: tab.nickname, url: url,
                                owner: tab.owner, after: at > 0 ? ids[at - 1] : nil)
            browser.announce(tab.isPrivate ? "Private tab closed" : "Closed “\(thrown.title)”", symbol: "xmark",
                             action: Toast.Action("Reopen", identifier: Self.reopenID) { reopen(thrown) },
                             key: Browser.reopenKey(url, owner: tab.owner))
        }
        withAnimation(Motion.closeUp) { browser.close(tab) }
        Feel.tick.play()
    }

    /// Every tab in the room gone, its pins kept, and the browser back on
    /// whichever is in front after, as when the last card is thrown: a pin
    /// of the space, else an empty tab; from the private room, the space's.
    private func closeAll() {
        Feel.tick.play()
        browser.closeAll(private: showingPrivate)
        leave(nil, 0)
    }

    /// A page from Recently Closed, back in the deck at the front.
    private func bringBack(_ page: DeviceTabs.Closed) {
        guard let url = URL(string: page.url) else { return }
        Feel.tick.play()
        // The toast's Reopen for this same page would bring it back a second
        // time; one for another page, a private one perhaps, stays.
        if let key = Browser.reopenKey(url, owner: .space(browser.spaceID)), browser.toasts.current?.key == key {
            browser.toasts.dismiss()
        }
        withAnimation(Motion.closeUp) {
            let nickname = browser.consumeClosedTab(url, in: browser.spaceID)
            let back = browser.newTab(url: url, select: false)
            back.nickname = nickname
            browser.tabChanged(back)
            focus = back.id
        }
    }

    private static let reopenID = "reopen-tab"

    private func reopen(_ thrown: Thrown) {
        withAnimation(Motion.closeUp) {
            guard let back = browser.reopenCard(thrown.url, owner: thrown.owner, after: thrown.after) else { return }
            back.nickname = thrown.nickname
            browser.tabChanged(back)
            showingPrivate = back.isPrivate
            focus = back.id
        }
    }

    // MARK: - nothing here yet

    private var emptyRoom: some View {
        VStack(spacing: 16) {
            // A space's icon wears its colour, as everywhere it is shown;
            // private, and a space with none, are grey.
            let tint = browser.settings.usesSpaces && !showingPrivate ? browser.space.tint : nil
            Image(systemName: showingPrivate ? "eye.slash" : browser.space.symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(tint ?? Palette.muted)
                .frame(width: 84, height: 84)
                .glassEffect(.regular, in: .circle)
            VStack(spacing: 6) {
                Text(showingPrivate ? "Nothing private open" : "Nothing open here").font(.title3.weight(.semibold))
                Text(showingPrivate
                     ? "A private tab keeps no history and its own cookies, gone when it closes."
                     : "Every tab you open in this room gathers here.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            // As the bar's +: a new tab with the field up to type in.
            CapsuleButton(action: newTab) {
                Label(showingPrivate ? "New Private Tab" : "New Tab", systemImage: "plus")
            }
            .accessibilityIdentifier("empty-new-tab")
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - the cards

    /// What each card shows (DeckItem): the page as it last showed, or what
    /// stands in for it.
    private func items(_ cards: [Tab]) -> [DeckItem] {
        cards.map { tab in
            let icon = SiteIcons.shared.icon(for: tab.url)
            let title = Self.name(tab.displayTitle, tab.url) ?? "New Tab"
            let accent = icon.flatMap(SiteIcons.shared.accent(of:)).map(UIColor.init)
            return DeckItem(id: tab.id, title: title, icon: icon, picture: tab.snapshot, accent: accent,
                            letter: tab.url.map { String(Address.pretty($0).prefix(1)).uppercased() },
                            isPrivate: tab.isPrivate, isLoading: tab.isLoading,
                            band: tab.url == nil ? nil : tab.behindClock)
        }
    }

    /// Tap to enter a space, hold any chip to manage spaces.
    private var rooms: some View {
        HStack(spacing: 4) {
            if browser.settings.usesSpaces {
                ForEach(browser.spaces) { space in
                    let on = !showingPrivate && space.id == browser.spaceID
                    chip(space.name, symbol: space.symbol, tint: space.tint, on: on, named: on,
                         id: on ? "space-switcher" : "room-\(space.id.uuidString)",
                         label: on ? "Space: \(space.name)" : space.name) {
                        showingPrivate = false
                        browser.enter(space.id)
                        focus = browser.activeID
                    }
                    .contextMenu {
                        Button("Manage Spaces…", systemImage: "square.grid.2x2") { managingSpaces = true }
                    }
                }
            } else {
                chip("Tabs", symbol: "square.on.square", tint: nil, on: !showingPrivate, named: true, id: "room-tabs") {
                    showingPrivate = false
                    focus = browser.activeID
                }
            }
            chip("Private", symbol: "eye.slash", tint: nil, on: showingPrivate,
                 named: !browser.settings.usesSpaces || showingPrivate, id: "room-private") {
                showingPrivate = true
                focus = room.last?.id
            }
        }
        .padding(2)
        .glassEffect(.regular, in: .capsule)
    }

    /// A room to pick. The one shown is lit in the grey of a selection,
    /// never a colour: a space's colour is on its icon alone, which says
    /// which space it is. The lit capsule is one, sliding to the room
    /// picked, so the eye follows it there.
    private func chip(_ title: String, symbol: String, tint: Color?, on: Bool, named: Bool, id: String,
                      label: String? = nil, pick: @escaping () -> Void) -> some View {
        Button {
            Feel.tick.play()
            withAnimation(Motion.glide) { pick() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint ?? (on ? Palette.ink : Palette.muted))
                if named { Text(title).lineLimit(1) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(on ? Palette.ink : Palette.muted)
            .padding(.horizontal, named ? 14 : 12)
            .frame(height: Self.chipHeight)
            .background {
                if on {
                    Capsule().fill(Palette.selection)
                        .matchedGeometryEffect(id: "selected-room", in: roomSpace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
        // Capped with the rest of the deck's head: held, it shows large.
        .accessibilityShowsLargeContentViewer { Label(label ?? title, systemImage: symbol) }
    }

    /// A room's chip, as tall as the More button beside it less the room
    /// row's own padding.
    private static let chipHeight: CGFloat = 36
}

// MARK: - the deck

/// What a card shows, worked out where SwiftUI watches it, so a site's icon
/// or a page's picture arriving reaches the deck: its name and icon, the
/// page as it last showed, and, until there is a picture, what stands in
/// for it — the icon's colour and the site's letter.
private struct DeckItem: Equatable {
    let id: Tab.ID
    let title: String
    let icon: UIImage?
    let picture: UIImage?
    let accent: UIColor?
    /// The site's first letter; nil for a tab with no page.
    let letter: String?
    let isPrivate: Bool
    /// Its page is on its way: a turning ring in place of its icon.
    let isLoading: Bool
    /// The colour behind the clock over its page, which its picture doesn't
    /// have: its page pulled out of it grows with it.
    let band: UIColor?
}

/// The deck, as UIKit draws it (CardDeck): SwiftUI hands it the cards and
/// the one to bring to the front, and is told which was opened or thrown.
private struct DeckView: UIViewRepresentable {
    let items: [DeckItem]
    let front: Tab.ID?
    let director: DeckDirector
    /// A card picked: tapped, or pulled down at a speed (DeckDirector's).
    let open: (Tab.ID, CGFloat) -> Void
    let menu: (Tab.ID) -> [TabAction]
    let close: (Tab.ID) -> Void

    func makeUIView(context: Context) -> CardDeck {
        let deck = CardDeck()
        // The cards' names are chrome, and grow no further than the bar's.
        deck.maximumContentSizeCategory = UIContentSizeCategory(ChromeType.cap)
        return deck
    }

    func updateUIView(_ deck: CardDeck, context: Context) {
        deck.open = open
        deck.menu = menu
        deck.close = close
        deck.director = director
        // Its cards first, so the zoom it is handed at once finds the
        // page's card there to lend the page to.
        deck.show(items, front: front)
        director.stage = deck
    }

    /// Taken away under a finger pulling a card (the room emptied, another
    /// space): the zoom goes back to the deck rather than wait for a pull
    /// that can't end.
    static func dismantleUIView(_ deck: CardDeck, coordinator: ()) {
        // No longer the deck the zoom is drawn on, even if something holds it
        // a moment longer.
        if deck.director?.stage === deck { deck.director?.stage = nil }
        deck.director?.dropped()
    }
}

/// The cards, as the iPhone's app switcher moves its apps: a scroll view is
/// the motion — it follows the finger, carries on as it is let go and slows
/// as a scroll does, stops under a touch, gives at either end — and every
/// frame each card is put where its distance from the front says, on one
/// smooth curve: the newer slide on to the right, the next lying over the
/// front card's edge; the older gather in to the left, a sliver of each
/// showing; and the front card moves exactly with the finger. A card swiped
/// up is thrown away, the rest closing up as it goes; one pulled down opens.
///
/// The page zooms into its card as the overview opens, and a card back out
/// to the page as it closes, as part of the same placing, from wherever the
/// zoom is (DeckDirector), a finger moving it or a spring: the card goes
/// between the whole screen and its place, in its own place among the
/// others, its corners easing from the screen's to a card's, its shadow and
/// every name coming in as it settles. The rest come with it as through a
/// camera stepping back from the page: each scaled round where the page's
/// card is going, the further from it a moment later, so they settle one
/// after another; the newer kept clear of the page while it fills the
/// screen.
private final class CardDeck: UIView, UIScrollViewDelegate, DeckStage {
    var open: (Tab.ID, CGFloat) -> Void = { _, _ in }
    var menu: (Tab.ID) -> [TabAction] = { _ in [] }
    var close: (Tab.ID) -> Void = { _ in }
    weak var director: DeckDirector?
    /// Where the page's zoom is, as the director last said: at rest on the
    /// deck until it says otherwise.
    private var zoom = DeckZoom(progress: 1, resting: true)

    private let scroll = DeckScroll()
    private var items: [DeckItem] = []
    private var cards: [Tab.ID: CardView] = [:]
    /// The card last asked to be at the front.
    private var asked: Tab.ID?
    /// One to put at the front once the deck has a size to do it in.
    private var pending: Tab.ID?
    /// The card lent the page's picture for the zoom.
    private var lentTo: Tab.ID?
    /// Where the deck stood, in cards, as the finger took it.
    private var dragStart: CGFloat = 0
    /// The finger is walking the deck, or it is still moving on from one
    /// let go: each card coming to the front is felt. Not as the deck is
    /// moved for it, closing up or bringing a card forward.
    private var walking = false
    /// Let go standing still between two cards: the deck glides on to one
    /// after the finger has gone, and is still being walked until it lands.
    private var gliding = false
    /// The card felt last at the front while walking.
    private var felt = 0

    private var width: CGFloat = 0
    private var height: CGFloat = 0
    private var margin: CGFloat = 0
    private var top: CGFloat = 0
    /// How far a finger goes to move the deck on by a card: as far as the
    /// front card goes to make way for the next, so it stays under the
    /// finger across the whole card, as in iOS.
    private var step: CGFloat { width * 0.875 }

    /// Room above a card for its site's icon and name.
    static let label: CGFloat = 30
    /// From one card to the next, the curve grows by this much.
    private static let ratio: CGFloat = 3.24
    /// The camera: each card a step further from the page's own sets off
    /// this much of the way later, and none later than `lagMost`.
    private static let lagStep: CGFloat = 0.07
    private static let lagMost: CGFloat = 0.24

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceHorizontal = true
        scroll.alwaysBounceVertical = false
        // Slowing as the app switcher does: a flick carries on by about a
        // card, a hard fling by two or three (measured against it).
        scroll.decelerationRate = UIScrollView.DecelerationRate(rawValue: 0.988)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.clipsToBounds = false
        scroll.delaysContentTouches = false
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let screen = window?.windowScene?.screen.bounds.size ?? CGSize(width: 402, height: 874)
        let aspect = screen.width / max(1, screen.height)
        let tall = max(120, bounds.height - Self.label - 24)
        width = min(bounds.width * 0.68, tall * aspect)
        height = width / aspect
        margin = (bounds.width - width) / 2
        top = max(Self.label, (bounds.height - height - Self.label) / 2 + Self.label)
        scroll.frame = bounds
        resize()
        if let pending, let at = index(of: pending) {
            scroll.contentOffset.x = CGFloat(at) * step
            self.pending = nil
        }
        place()
    }

    private func resize() {
        scroll.contentSize = CGSize(width: bounds.width + CGFloat(max(0, items.count - 1)) * step, height: bounds.height)
    }

    private func index(of id: Tab.ID) -> Int? { items.firstIndex { $0.id == id } }

    /// The card nearest the front.
    private var frontIndex: Int {
        guard step > 0, !items.isEmpty else { return 0 }
        return min(items.count - 1, max(0, Int((scroll.contentOffset.x / step).rounded())))
    }

    /// The cards as they are now, and the one to bring to the front.
    func show(_ new: [DeckItem], front wanted: Tab.ID?) {
        let before = items.map(\.id)
        let standing = before.indices.contains(frontIndex) ? before[frontIndex] : nil
        items = new
        for item in new {
            let card = cards[item.id] ?? made(item.id)
            card.show(item)
        }
        for (id, card) in cards where !card.leaving && !new.contains(where: { $0.id == id }) {
            card.removeFromSuperview()
            cards[id] = nil
        }
        lendPicture()
        // The card pulled down gone under the finger: the pull can't end.
        if let hero = zoom.hero, !zoom.resting, !new.contains(where: { $0.id == hero }) { director?.dropped() }
        let changed = before != new.map(\.id)
        // Newer over older: each card over the one before.
        if changed { for item in new { if let card = cards[item.id] { scroll.bringSubviewToFront(card) } } }
        guard step > 0 else {
            // One asked for that isn't among these (a tab of the space just
            // left), the newest instead, as the deck opens anywhere else.
            pending = wanted.flatMap { id in new.contains { $0.id == id } ? id : nil } ?? new.last?.id
            asked = wanted
            return
        }
        if changed {
            // The card that was at the front stays there; the rest close up
            // round it, or make room: at once while the page is on its way,
            // whose own motion places every card each frame.
            movedForThem()
            let at = standing.flatMap(index(of:)) ?? min(frontIndex, new.count - 1)
            let closeUp = {
                self.resize()
                self.scroll.contentOffset.x = CGFloat(max(0, at)) * self.step
                self.place()
            }
            if zoom.resting {
                UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                               options: [.allowUserInteraction, .beginFromCurrentState], animations: closeUp)
            } else {
                closeUp()
            }
        } else {
            place()
        }
        if let wanted, wanted != asked, let at = index(of: wanted), at != frontIndex {
            movedForThem()
            scroll.setContentOffset(CGPoint(x: CGFloat(at) * step, y: 0), animated: true)
        }
        asked = wanted
    }

    /// The deck about to be moved for the person, not by them: the cards
    /// passing are felt as nothing, and a glide this cuts short is over.
    private func movedForThem() {
        walking = false
        gliding = false
    }

    private func made(_ id: Tab.ID) -> CardView {
        let card = CardView(id: id)
        card.open = { [weak self] in self?.open(id, 0) }
        card.actions = { [weak self] in self?.menu(id) ?? [] }
        card.thrown = { [weak self] in self?.close(id) }
        card.gone = { [weak self] in self?.cards[id] = nil }
        card.pull = { [weak self] pull in self?.pulled(id, pull) }
        // Tapped only with the deck at rest and still; pulled or thrown
        // with it at rest, a touch stopping it as it slides.
        card.canTap = { [weak self] in
            guard let self else { return false }
            return !scroll.isDragging && !scroll.isDecelerating && zoom.resting
        }
        card.canMove = { [weak self] in self?.zoom.resting ?? false }
        cards[id] = card
        scroll.addSubview(card)
        return card
    }

    /// Every card where its distance from the front puts it, and, while
    /// the page zooms, where the camera following it has got to.
    private func place() {
        guard step > 0 else { return }
        let offset = scroll.contentOffset.x
        let stands = offset / step
        let base = width * 0.39
        let progress = zoom.progress
        let hero = zoom.hero.flatMap(index(of:))
        let anchor = hero ?? frontIndex
        let screen = screenPage()
        func rest(_ index: Int) -> CGRect {
            CGRect(x: offset + margin + base * (pow(Self.ratio, CGFloat(index) - stands) - 1), y: top,
                   width: width, height: height)
        }
        let anchorRest = rest(anchor)
        var frames = [CGRect?](repeating: nil, count: items.count)
        for index in items.indices {
            let away = CGFloat(index) - stands
            // Off the right edge, or wholly under the cards in front.
            guard (away >= -3.2 && away <= 1.75) || index == hero else { continue }
            var page = rest(index)
            // The camera follows the page's card; with none to grow, the
            // deck only fades (DeckFade).
            if hero != nil, progress != 1 {
                let steps = CGFloat(abs(index - anchor))
                let lag = min(Self.lagMost, Self.lagStep * steps)
                // The page's own card follows the zoom exactly, a little past
                // its place too; the rest only from their moment to theirs.
                let along = index == anchor ? progress : min(1, max(0, (progress - lag) / (1 - lag)))
                page = Self.camera(page, anchor: anchorRest, screen: screen, along: along)
                if index > anchor {
                    // The newer, which lie over the page's card at rest, kept
                    // clear of the page while it fills the screen, their
                    // shadow too.
                    let start = Self.camera(rest(index), anchor: anchorRest, screen: screen, along: 0)
                    page.origin.x += max(0, screen.maxX + CardView.shadowReach - start.minX) * (1 - along)
                }
            }
            frames[index] = CGRect(x: page.minX, y: page.minY - Self.label, width: page.width,
                                   height: page.height + Self.label)
        }
        let labels = DeckDirector.chrome(progress)
        let clockShare = window.map { $0.safeAreaInsets.top / max(1, $0.bounds.height) } ?? 0
        for (index, item) in items.enumerated() {
            guard let card = cards[item.id], !card.leaving else { continue }
            guard let frame = frames[index] else {
                if !card.isHidden { card.isHidden = true }
                continue
            }
            if card.isHidden { card.isHidden = false }
            if card.bounds.size != frame.size { card.bounds.size = frame.size }
            card.center = CGPoint(x: frame.midX, y: frame.midY)
            let away = CGFloat(index) - stands
            // Only the card in the middle is named, as in iOS: its name
            // all there within a quarter of a card of the middle, gone by
            // three quarters, whichever way it goes.
            card.naming = min(1, max(0, 1 - (abs(away) - 0.25) / 0.5))
            card.labels = labels
            let zooming = index == hero
            let shrunk = min(1, max(0, progress))
            card.corner = zooming ? screenCorner + (CardView.corner - screenCorner) * shrunk : CardView.corner
            card.shade = zooming ? shrunk : 1
            // The colour behind the clock goes into the card with the page,
            // gone a quarter of the way.
            if zooming, let band = zoom.band {
                card.band(band, share: clockShare, shown: max(0, 1 - progress * 4))
            } else {
                card.band(nil, share: 0, shown: 0)
            }
            // Its name stops short of the next card's icon.
            let next = frames.indices.contains(index + 1) ? frames[index + 1] : nil
            card.titleRoom = next.map { $0.minX - frame.minX - CardView.titleStart - 8 } ?? .greatestFiniteMagnitude
        }
    }

    /// `page`, a card's picture where it rests, seen through the camera that
    /// follows the page's card (`anchor`, where it rests) from the whole
    /// `screen` in: `along` nought, the page's card fills the screen and the
    /// rest sit round it at that size; one, everything where it rests.
    private static func camera(_ page: CGRect, anchor: CGRect, screen: CGRect, along q: CGFloat) -> CGRect {
        guard anchor.width > 1 else { return page }
        let start = screen.width / anchor.width
        let scale = start + (1 - start) * q
        let x = screen.minX + (anchor.minX - screen.minX) * q
        let y = screen.minY + (anchor.minY - screen.minY) * q
        return CGRect(x: x + (page.minX - anchor.minX) * scale, y: y + (page.minY - anchor.minY) * scale,
                      width: page.width * scale, height: page.height * scale)
    }

    /// The whole screen, where the page fills it, in the deck's own space.
    private func screenPage() -> CGRect {
        guard let window else {
            return CGRect(x: scroll.contentOffset.x, y: 0, width: bounds.width, height: bounds.height)
        }
        return scroll.convert(window.bounds, from: window)
    }

    /// The screen's own corners: rounded on an iPhone with no home button.
    private var screenCorner: CGFloat { (window?.safeAreaInsets.bottom ?? 0) > 0 ? Radius.screen : 0 }

    // MARK: the zoom (DeckStage)

    func zoomMoved(_ zoom: DeckZoom) {
        self.zoom = zoom
        lendPicture()
        // Still, and not walked, while the page is on its way: a walk under
        // way ends. Its other touches stay on: a card pulled down is in it,
        // and taking them would end the pull without a word to the card.
        if zoom.resting == scroll.frozen {
            // Frozen first: ending a walk under way may set off a glide,
            // which then finds it frozen.
            scroll.frozen = !zoom.resting
            if !zoom.resting {
                scroll.setContentOffset(scroll.contentOffset, animated: false)
                movedForThem()
            } else if step > 0 {
                // Back at rest after a pull that caught it sliding: on a
                // card, not left between two.
                let at = (scroll.contentOffset.x / step).rounded()
                if abs(scroll.contentOffset.x - at * step) > 0.5 {
                    scroll.setContentOffset(CGPoint(x: at * step, y: 0), animated: true)
                }
            }
        }
        place()
    }

    /// The page's card lent the page as it showed, for as long as the zoom
    /// is on its way: once that card is there, as the zoom may come first.
    private func lendPicture() {
        let lend = zoom.picture == nil ? nil : zoom.hero
        guard lend != lentTo else { return }
        if let lentTo { cards[lentTo]?.lend(nil) }
        lentTo = nil
        if let lend, let card = cards[lend] {
            card.lend(zoom.picture)
            lentTo = lend
        }
    }

    func shows(_ tab: Tab.ID) -> Bool {
        guard step > 0, let card = cards[tab], !card.isHidden, !card.leaving else { return false }
        // On the screen, not only placed: a card a little way off it is
        // placed, and hidden only further on.
        return scroll.convert(card.frame, to: self).intersects(bounds)
    }

    func chose(_ tab: Tab.ID, velocity: CGFloat) -> Bool {
        guard items.contains(where: { $0.id == tab }) else { return false }
        open(tab, velocity)
        return true
    }

    /// A card pulled down: its page grows out of it under the finger, and
    /// let go, comes the rest of the way or goes back into it.
    private func pulled(_ id: Tab.ID, _ pull: CardView.Pull) {
        guard let director else { return }
        switch pull {
        case .began:
            director.grab(id, band: items.first { $0.id == id }?.band)
        case .moved(let down):
            director.follow(DeckDirector.pulled(down))
        case .ended(let speed):
            director.release(velocity: -speed / Metrics.liftTravel)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { place() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        place()
        // A tick for each card passing the middle, as a dial's notches.
        guard walking, frontIndex != felt else { return }
        felt = frontIndex
        Feel.tick.play()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dragStart = step > 0 ? scrollView.contentOffset.x / step : 0
        walking = true
        gliding = false
        felt = frontIndex
        Feel.tick.prepare()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate, !gliding { walking = false }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { walking = false }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        walking = false
        gliding = false
    }

    /// Let go: on to wherever the scroll would slow to, settled on a card.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        let last = CGFloat(max(0, items.count - 1))
        let now = scrollView.contentOffset.x / step
        let moved = now - dragStart
        var card = (target.pointee.x / step).rounded()
        // Which way it is going: the way it was flung, unless that is back
        // against the drag and too slow to mean it (a finger's wobble as it
        // lifts), when the drag's own way.
        var way: CGFloat = abs(velocity.x) > 0.2 ? (velocity.x > 0 ? 1 : -1) : 0
        if abs(moved) >= 0.25, way != 0, way != (moved > 0 ? 1 : -1), abs(velocity.x) < 0.8 { way = moved > 0 ? 1 : -1 }
        // Going one way, it settles on a card that way, never back behind
        // the finger; a drag of a quarter of a card or more goes on at least
        // to the next.
        if way > 0 { card = max(card, now.rounded(.up)) }
        if way < 0 { card = min(card, now.rounded(.down)) }
        if way == 0, abs(moved) >= 0.25 { card = moved > 0 ? max(card, dragStart.rounded() + 1) : min(card, dragStart.rounded() - 1) }
        card = min(last, max(0, card))
        target.pointee.x = card * step
        // Let go standing still, UIKit wouldn't move to it: glide there.
        if velocity.x == 0, abs(scrollView.contentOffset.x - card * step) > 0.5 {
            gliding = true
            // Not if the deck was frozen meanwhile, the page on its way.
            DispatchQueue.main.async { [weak self] in
                guard let self, gliding, !scroll.frozen else { return }
                scrollView.setContentOffset(CGPoint(x: card * step, y: 0), animated: true)
            }
        }
    }
}

/// The deck's scroll: it takes only a sideways drag, leaving up and down to
/// the card under the finger, and none while `frozen`, the page on its way
/// into a card or out of one; one under way then ends.
private final class DeckScroll: UIScrollView {
    var frozen = false {
        didSet { if frozen != oldValue { panGestureRecognizer.isEnabled = !frozen } }
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === panGestureRecognizer else { return super.gestureRecognizerShouldBegin(recognizer) }
        guard !frozen else { return false }
        let travel = panGestureRecognizer.translation(in: self), speed = panGestureRecognizer.velocity(in: self)
        let sideways = travel == .zero ? abs(speed.x) >= abs(speed.y) : abs(travel.x) >= abs(travel.y)
        return sideways && super.gestureRecognizerShouldBegin(recognizer)
    }
}

/// One card: its site's icon and name above the page as it last showed. A
/// tap opens it, and so does pulling it down, its page growing out of it
/// under the finger (the deck's zoom); a swipe up throws it, from the speed
/// it is let go at, and one let go too soon settles back.
private final class CardView: UIView, UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate {
    var actions: () -> [TabAction] = { [] }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard canTap(), !leaving, holder.bounds.contains(location) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: self?.actions().map(\.element) ?? [])
        }
    }

    /// A finger pulling the card down: how far down it has come, in points,
    /// and the speed it lets go at, in points a second, down.
    enum Pull {
        case began
        case moved(CGFloat)
        case ended(CGFloat)
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configuration: UIContextMenuConfiguration,
                                highlightPreviewForItemWithIdentifier identifier: NSCopying) -> UITargetedPreview? {
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: picture.bounds, cornerRadius: corner)
        return UITargetedPreview(view: picture, parameters: parameters)
    }

    let id: Tab.ID
    var open: () -> Void = {}
    /// Thrown: the deck closes its tab and closes up, as it flies.
    var thrown: () -> Void = {}
    /// Out of sight: the deck lets it go.
    var gone: () -> Void = {}
    /// Pulled down: the deck's zoom follows the finger back to the page.
    var pull: (Pull) -> Void = { _ in }
    /// Whether it may be tapped now: the deck at rest and still. A touch
    /// that stops the deck sliding is only that, as in iOS.
    var canTap: () -> Bool = { true }
    /// Whether it may be pulled or thrown now: the deck at rest, not the
    /// page on its way into a card or out of one.
    var canMove: () -> Bool = { true }
    /// On its way out: kept until it is out of sight, placed no more.
    private(set) var leaving = false
    /// How much of its name shows, by how near the middle it is.
    var naming: CGFloat = 1 {
        didSet { if naming != oldValue { label() } }
    }
    /// How much of its icon and name show, as the zoom brings them in.
    var labels: CGFloat = 1 {
        didSet { if labels != oldValue { label() } }
    }
    /// Its page's corners: the screen's as it zooms, a card's at rest.
    var corner: CGFloat = CardView.corner {
        didSet {
            guard corner != oldValue else { return }
            picture.layer.cornerRadius = corner
            setNeedsLayout()
        }
    }
    /// How much of its shadow and edge show: none on the whole screen.
    var shade: CGFloat = 1 {
        didSet { if shade != oldValue { restyle() } }
    }
    /// How far its name may run before the next card's icon.
    var titleRoom: CGFloat = .greatestFiniteMagnitude {
        didSet { if titleRoom != oldValue { setNeedsLayout() } }
    }
    /// Its own picture, and one lent it for the zoom: the page as drawn,
    /// sharp on the whole screen.
    private var own: UIImage?
    private var lent: UIImage?
    private let fade = CAGradientLayer()
    /// The colour behind the clock, over the top of the page as it grows out
    /// of the card or goes into it.
    private let band = UIView()
    private var bandShare: CGFloat = 0
    /// What the finger on it is doing: throwing it up, pulling it down, or
    /// nothing (a pull the deck wasn't ready for); and where a pull set off.
    private enum Way {
        case throwing, pulling, ignored
    }
    private var way = Way.ignored
    private var pullFrom: CGFloat = 0
    /// Where a pull last moved, and when: a finger that has stopped before
    /// it lifts has no speed, whatever the last moves said.
    private var pulledTo: CGFloat = 0
    private var pulledAt: CFTimeInterval = 0

    private let icon = UIImageView()
    private let ring = LoadingRing.RingView()
    private let title = UILabel()
    private let holder = UIView()
    private let picture = UIImageView()
    /// What stands in for a page not yet photographed: its icon's colour,
    /// washed down the card, and the icon large, or the site's letter.
    private let standIn = UIView()
    private let wash = CAGradientLayer()
    private let bigIcon = UIImageView()
    private let letter = UILabel()
    private var settling: UIViewPropertyAnimator?
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))

    static let corner = Radius.card
    /// The site's icon, and where its name starts after it.
    static let iconSize: CGFloat = 18
    static let titleStart: CGFloat = iconSize + 6
    /// Its shadow: light on the light ground, where a heavy one reads as
    /// dirt, and stronger on the dark, where a light one wouldn't show.
    private static let shadowLight: CGFloat = 0.16
    private static let shadowDark: CGFloat = 0.40
    private static let shadowRadius: CGFloat = 16
    private static let shadowDrop: CGFloat = 6
    /// How far past its edge its shadow shows.
    static let shadowReach: CGFloat = shadowRadius + shadowDrop
    /// How much of the faint grey its edge is drawn in.
    private static let edge: CGFloat = 0.35
    /// Thrown up past this much of its height, it goes when let go.
    private static let throwLine: CGFloat = 0.2
    private var shadowFor: CGRect = .zero

    /// The page's place within the card: from the card's own size, so it is
    /// right as soon as the deck has sized it, before its parts are laid out.
    var page: CGRect {
        CGRect(x: 0, y: CardDeck.label, width: bounds.width, height: max(0, bounds.height - CardDeck.label))
    }

    init(id: Tab.ID) {
        self.id = id
        super.init(frame: .zero)
        holder.addInteraction(UIContextMenuInteraction(delegate: self))
        icon.contentMode = .scaleAspectFit
        icon.layer.cornerRadius = Radius.smallIcon
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        icon.tintColor = UIColor(Tokens.Palette.muted)
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        ring.isHidden = true
        title.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13, weight: .semibold))
        // Following Dynamic Type as far as the deck's cap (DeckView).
        title.adjustsFontForContentSizeCategory = true
        title.textColor = UIColor(Tokens.Palette.ink)
        // Its end fades rather than stopping hard, where room runs out.
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        // A shadow drawn from its outline, once, not blurred every frame.
        holder.layer.shadowColor = UIColor.black.cgColor
        holder.layer.shadowRadius = Self.shadowRadius
        holder.layer.shadowOffset = CGSize(width: 0, height: Self.shadowDrop)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = Self.corner
        picture.layer.cornerCurve = .continuous
        // A faint edge, so a white page holds its shape on a light ground
        // and a dark one on the dark.
        picture.layer.borderWidth = 0.5
        restyle()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (card: CardView, _) in card.restyle() }
        standIn.backgroundColor = .systemBackground
        standIn.layer.addSublayer(wash)
        bigIcon.contentMode = .scaleAspectFit
        bigIcon.layer.cornerRadius = 15
        bigIcon.layer.cornerCurve = .continuous
        bigIcon.clipsToBounds = true
        let bold = UIFont.systemFont(ofSize: 48, weight: .bold)
        letter.font = bold.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 48) } ?? bold
        letter.textColor = UIColor.white.withAlphaComponent(0.9)
        letter.textAlignment = .center
        standIn.addSubview(bigIcon)
        standIn.addSubview(letter)
        picture.addSubview(standIn)
        band.isHidden = true
        band.isUserInteractionEnabled = false
        picture.addSubview(band)
        addSubview(icon)
        addSubview(ring)
        addSubview(title)
        addSubview(holder)
        holder.addSubview(picture)
        tap.delegate = self
        pan.delegate = self
        addGestureRecognizer(tap)
        addGestureRecognizer(pan)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "tab-card"
    }

    /// The card is the accessibility element. Read the current actions
    /// when asked, including devices and spaces added since it was drawn.
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            actions().flatMap { item in
                let choices = item.choices.isEmpty ? [item] : item.choices
                return choices.map { choice in
                    let name = item.choices.isEmpty ? item.title : "\(item.title) \(choice.title)"
                    return UIAccessibilityCustomAction(name: name) { [weak self] _ in
                        guard let self, canMove(), !leaving else { return false }
                        choice.perform()
                        return true
                    }
                }
            }
        }
        set { super.accessibilityCustomActions = newValue }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let mark = CGRect(x: 0, y: (CardDeck.label - Self.iconSize) / 2, width: Self.iconSize, height: Self.iconSize)
        icon.frame = mark
        ring.frame = CGRect(x: mark.midX - Metrics.ring / 2, y: mark.midY - Metrics.ring / 2,
                            width: Metrics.ring, height: Metrics.ring)
        let room = max(0, min(bounds.width - Self.titleStart, titleRoom))
        title.frame = CGRect(x: Self.titleStart, y: 0, width: room, height: CardDeck.label)
        let long = title.intrinsicContentSize.width > room + 0.5
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if long, room > 30 {
            title.lineBreakMode = .byClipping
            fade.frame = title.bounds
            fade.locations = [0, NSNumber(value: Double((room - 28) / room)), 1]
            if title.layer.mask !== fade { title.layer.mask = fade }
        } else {
            title.lineBreakMode = .byTruncatingTail
            if title.layer.mask != nil { title.layer.mask = nil }
        }
        let page = CGRect(x: 0, y: CardDeck.label, width: bounds.width, height: max(0, bounds.height - CardDeck.label))
        if holder.frame != page {
            holder.frame = page
            picture.frame = holder.bounds
            standIn.frame = picture.bounds
            wash.frame = standIn.bounds
            bigIcon.frame = CGRect(x: (page.width - 64) / 2, y: (page.height - 64) / 2, width: 64, height: 64)
            letter.frame = standIn.bounds
        }
        let bandFrame = CGRect(x: 0, y: 0, width: picture.bounds.width, height: picture.bounds.height * bandShare)
        if band.frame != bandFrame { band.frame = bandFrame }
        let shadow = CGRect(origin: CGPoint(x: corner, y: 0), size: page.size)
        if shadow != shadowFor {
            shadowFor = shadow
            holder.layer.shadowPath = UIBezierPath(roundedRect: holder.bounds, cornerRadius: corner).cgPath
        }
        CATransaction.commit()
    }

    /// The colour behind the clock over the top `share` of its page, as much
    /// as `shown` of it; nil for none.
    func band(_ colour: UIColor?, share: CGFloat, shown: CGFloat) {
        let hidden = colour == nil || shown <= 0
        if band.isHidden != hidden { band.isHidden = hidden }
        guard !hidden else { return }
        if band.backgroundColor != colour { band.backgroundColor = colour }
        if band.alpha != shown { band.alpha = shown }
        if bandShare != share {
            bandShare = share
            setNeedsLayout()
        }
    }

    /// A picture lent for the zoom, in place of its own, or nil for its own.
    func lend(_ shown: UIImage?) {
        lent = shown
        let image = lent ?? own
        if picture.image !== image { picture.image = image }
        standIn.isHidden = image != nil
    }

    /// Its edge and shadow for the look it is drawn in, as much as `shade`
    /// says: a shadow that shows on the dark ground is a heavy one on the
    /// light.
    private func restyle() {
        let edge = UIColor(Tokens.Palette.faint).withAlphaComponent(Self.edge * shade)
        picture.layer.borderColor = edge.resolvedColor(with: traitCollection).cgColor
        let strength = traitCollection.userInterfaceStyle == .dark ? Self.shadowDark : Self.shadowLight
        holder.layer.shadowOpacity = Float(strength * shade)
    }

    private func label() {
        let icons = labels
        if icon.alpha != icons { icon.alpha = icons }
        if ring.alpha != icons { ring.alpha = icons }
        let named = naming * labels
        if title.alpha != named { title.alpha = named }
    }

    func show(_ item: DeckItem) {
        own = item.picture
        let image = lent ?? own
        if picture.image !== image { picture.image = image }
        standIn.isHidden = image != nil
        if item.picture == nil {
            let colour = item.accent ?? .systemGray
            wash.colors = [colour.withAlphaComponent(0.5).cgColor, colour.withAlphaComponent(0.12).cgColor]
            bigIcon.image = item.icon
            bigIcon.isHidden = item.icon == nil
            letter.text = item.icon == nil ? (item.letter ?? "") : nil
        }
        let mark = item.icon ?? UIImage(systemName: item.isPrivate ? "eye.slash" : "globe")
        if icon.image !== mark {
            icon.image = mark
            icon.contentMode = item.icon == nil ? .center : .scaleAspectFit
        }
        // Loading, the ring turns where its icon was.
        icon.isHidden = item.isLoading
        ring.isHidden = !item.isLoading
        if title.text != item.title { title.text = item.title }
        accessibilityLabel = item.title
        accessibilityValue = item.isLoading ? "Loading" : nil
    }

    @objc private func tapped() {
        guard !leaving else { return }
        open()
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // A touch that stops the deck sliding is only that, as in iOS.
        recognizer === tap ? canTap() : true
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pan else { return super.gestureRecognizerShouldBegin(recognizer) }
        let travel = pan.translation(in: self), speed = pan.velocity(in: self)
        return travel == .zero ? abs(speed.y) > abs(speed.x) : abs(travel.y) > abs(travel.x)
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let travel = pan.translation(in: superview).y, speed = pan.velocity(in: superview).y
        if pan.state == .began {
            // Down opens it, up throws it: whichever way the finger set off.
            let down = travel == 0 ? speed > 0 : travel > 0
            way = !canMove() || leaving ? .ignored : down ? .pulling : .throwing
            pullFrom = travel
        }
        switch way {
        case .pulling: pulling(pan.state, down: travel - pullFrom, speed: speed)
        case .throwing: throwing(pan.state, travel: travel, speed: speed)
        case .ignored: break
        }
    }

    private func pulling(_ state: UIGestureRecognizer.State, down: CGFloat, speed: CGFloat) {
        if down != pulledTo || state == .began {
            pulledTo = down
            pulledAt = CACurrentMediaTime()
        }
        switch state {
        case .began:
            pull(.began)
            pull(.moved(down))
        case .changed:
            pull(.moved(down))
        case .ended:
            pull(.ended(CACurrentMediaTime() - pulledAt > Tokens.Motion.still ? 0 : speed))
        case .cancelled, .failed:
            pull(.ended(0))
        default:
            break
        }
    }

    private func throwing(_ state: UIGestureRecognizer.State, travel: CGFloat, speed: CGFloat) {
        switch state {
        case .began, .changed:
            if state == .began {
                Feel.tick.prepare()
                Feel.cross.prepare()
            }
            settling?.stopAnimation(true)
            settling = nil
            let was = transform.ty
            // Up follows the finger; down gives only a little.
            let lift = travel < 0 ? travel : 60 * (1 - 1 / (travel / 120 + 1))
            transform = CGAffineTransform(translationX: 0, y: lift)
            alpha = fading(lift)
            // Felt where letting go would throw it, and where it wouldn't.
            if state == .changed, past(was) != past(lift) { Feel.cross.play() }
        case .ended, .cancelled:
            let lift = transform.ty
            // Not once the page is on its way, a second finger having set it
            // off: the card settles back instead.
            if state == .ended, canMove(), past(lift) || (speed < -700 && lift < 0) {
                leaving = true
                let away = -(window?.bounds.height ?? 900) - bounds.height
                let flight = UIViewPropertyAnimator(duration: 0.42, timingParameters: UISpringTimingParameters(
                    dampingRatio: 1, initialVelocity: CGVector(dx: 0, dy: away != lift ? speed / (away - lift) : 0)))
                flight.addAnimations { self.transform = CGAffineTransform(translationX: 0, y: away) }
                // Gone about as far up as the fade says, not drawn out over
                // the whole flight off the screen.
                UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                    self.alpha = 0
                }
                flight.addCompletion { _ in
                    self.removeFromSuperview()
                    self.gone()
                }
                flight.startAnimation()
                // The rest close up now, as it flies, not once it has gone.
                thrown()
            } else {
                let back = UIViewPropertyAnimator(duration: 0.45, timingParameters: UISpringTimingParameters(
                    dampingRatio: 1, initialVelocity: CGVector(dx: 0, dy: lift != 0 ? speed / -lift : 0)))
                back.addAnimations {
                    self.transform = .identity
                    self.alpha = 1
                }
                back.startAnimation()
                settling = back
            }
        default:
            break
        }
    }

    /// Lifted this far, whether letting go throws it.
    private func past(_ lift: CGFloat) -> Bool { lift < -bounds.height * Self.throwLine }

    /// How much of it shows lifted this far: fading as it rises, gone a
    /// little beyond its own height.
    private func fading(_ lift: CGFloat) -> CGFloat {
        max(0, 1 + min(0, lift) / (max(1, page.height) * 1.4))
    }
}

// MARK: - your other devices

/// Your other devices' pages: what you were just reading on one, and each
/// device's tabs as cards.
private struct DevicesSheet: View {
    let browser: Browser
    let opened: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let offer = Elsewhere.continuing(from: browser.elsewhere, now: Date().timeIntervalSince1970,
                                                        frontHere: nil) {
                        ContinueCard(offer: offer) {
                            browser.open(offer)
                            opened()
                        }
                    }
                    ForEach(browser.elsewhere.filter(\.hasTabs), id: \.device) { device in
                        VStack(alignment: .leading, spacing: 10) {
                            Label(device.name, systemImage: device.kind.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(Array(grouped(device, in: browser).enumerated()), id: \.offset) { _, group in
                                if let title = group.title {
                                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                }
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2),
                                          spacing: 10) {
                                    ForEach(Array(group.pages.enumerated()), id: \.offset) { _, page in
                                        ElsewhereCard(page: page, openHere: browser.isOpenHere(page)) {
                                            browser.open(Elsewhere.Offer(device: device, page: page))
                                            opened()
                                        }
                                        .contextMenu { CloseElsewhere(browser: browser, device: device, page: page) }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Tabs on Other Devices")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// The page you were just on, on another device: from there, as far as you
/// had read it.
private struct ContinueCard: View {
    let offer: Elsewhere.Offer
    let open: () -> Void

    var body: some View {
        let icon = SiteIcons.shared.icon(for: offer.page.address)
        Button(action: open) {
            HStack(spacing: 14) {
                Group {
                    if let icon {
                        Image(uiImage: icon).resizable().interpolation(.high).scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Image(systemName: offer.kind.symbol).font(.title2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Label("Continue from \(offer.deviceName)", systemImage: offer.kind.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(offer.page.shownTitle).font(.subheadline.weight(.semibold)).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let read = offer.page.scroll, read > 0.02 {
                        ProgressView(value: min(1, read))
                            .tint(icon.flatMap(SiteIcons.shared.accent(of:)) ?? Palette.ink)
                            .accessibilityLabel("Read \(Int(read * 100)) percent")
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.forward").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
        .accessibilityIdentifier("continue-card")
    }
}

/// One of another device's pages: its site's icon on a wash of its colour,
/// and its name.
private struct ElsewhereCard: View {
    let page: DeviceTabs.Page
    let openHere: Bool
    let open: () -> Void

    var body: some View {
        let icon = SiteIcons.shared.icon(for: page.address)
        let accent = icon.flatMap(SiteIcons.shared.accent(of:))
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Group {
                        if let icon {
                            Image(uiImage: icon).resizable().interpolation(.high).scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        } else {
                            Image(systemName: "globe").foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 24, height: 24)
                    Spacer(minLength: 0)
                    if openHere {
                        Text("Open").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Text(page.shownTitle).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(page.address?.host().map(Address.withoutWWW) ?? page.url)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background {
                LinearGradient(colors: [(accent ?? .gray).opacity(0.35), (accent ?? .gray).opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(openHere ? "Switches to it here" : "Opens it here")
        .accessibilityIdentifier("other-tab")
    }
}
