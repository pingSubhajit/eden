import Combine
import EdenCore
import SwiftUI
import UIKit
import WebKit

/// iPhone: the page takes the screen, and three pieces of glass float over
/// its foot, within the thumb's reach: Back, the pill that names the site,
/// and Tabs. Everything about the page starts at the pill: a tap types over
/// it, a hold opens the page menu. Reading on down the page folds the bar to
/// the site's name; looking back up, or a tap on it, brings it back.
struct PhoneBrowser: View {
    @State private var startTarget: StartTarget?
    let browser: Browser
    @State private var typing = Typing()
    @FocusState private var focused: Bool
    @State private var showingPrivate = false
    @State private var sheet: BrowserSheet?
    @State private var covered: CGFloat = 0
    /// What lies over the page's foot now, the keyboard included: what
    /// `covered` is told from, when it should be.
    @State private var footInset: CGFloat = 0
    /// What the status bar covers of the page running on up under it.
    @State private var top: CGFloat = 0
    /// How far the bar has folded to the site's name, the page read.
    @State private var tuck = BarTuck()
    /// Walking to the next tab or the one before with a sideways swipe on the
    /// bar.
    @State private var walk = Walk()
    @Namespace private var glass
    /// The page's zoom into its card in the tab overview, and out again:
    /// whether the overview shows, and how far it has come.
    @State private var director = DeckDirector()
    /// How wide the bar has to be laid out in.
    @State private var barWidth: CGFloat = 362
    /// What is typed in the overview's search, and whether it has the keyboard.
    @State private var tabQuery = ""
    @FocusState private var searchingTabs: Bool
    /// The page menu, held up out of the pill.
    @State private var menuShown = false
    @State private var showingSpaces = false
    /// A question a pin asks, from the page menu: its name, a new folder.
    @State private var asking: PinAsk?
    /// The find bar is up over the page: the bar steps aside for it.
    @State private var finding = false
    /// How long the keyboard's last move took: the next takes as long, and
    /// the field moves with it on its own curve.
    @State private var keyboardTime: TimeInterval = 0.25
    /// The address field's software keyboard is coming up, up, or on its
    /// way down.
    @State private var fieldKeyboardUp = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var browser = browser
        NavigationStack {
            browsing
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $browser.phoneHistory) { state in
                    HistoryPage(browser: browser, state: state, phone: true)
                        .navigationTitle("History")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar(.visible, for: .navigationBar)
                }
        }
        // Measure at the shared bar. Inside the stack the page can see
        // just the home indicator, leaving the last tiles under the bar.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { now in
            footInset = now
            followFoot()
        }
        // Picking things to hide takes the bar's place, the page scrolling
        // clear of it as of the bar, so nothing is out of a finger's reach.
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if browser.picking != nil && browser.phoneHistory == nil {
                HidingBar(browser: browser)
            } else {
                bar(browser.active)
            }
        }
        .overlay(alignment: .bottom) {
            ToastHost(browser.toasts, top: 0)
                .padding(.bottom, Metrics.bar + 16)
        }
        .overlay { pageMenu(browser.active) }
        // The clock belongs to the whole stack, even while History covers the page.
        .background(StatusBarStyle(style: statusBar(browser.active)))
    }

    @ViewBuilder private var browsing: some View {
        let tab = browser.active
        let fronts = browser.elsewhere.compactMap { device in
            (device.frontPage ?? device.tabs.first).flatMap { RemotePicture($0, browser: browser) }
        }
        ZStack {
            TabContent(browser: browser, tab: tab, searching: typing.searching) { target in
                guard showTabs(tab) else { return }
                typing.cancel()
                startTarget = target
                director.arrive()
            }
                // Wait for the deck to leave before exposing the buttons
                // beneath it to touches or VoiceOver.
                .allowsHitTesting(!director.shown)
                .accessibilityHidden(veiled || director.shown)
                .environment(\.startPageInFront, !director.shown && !veiled && sheet == nil && !menuShown)
                .environment(\.pageCovered, covered)
                // On Cancel the suggestions go before the keyboard. Move
                // straight to the resting bar instead of stopping halfway.
                .environment(\.footNow, typing.editing ? footInset : covered)
                .environment(\.pageTop, top)
                .environment(\.barTuck, tuck)
                .safeAreaPadding(.top, tab?.url == nil || tab?.failure != nil ? top : 0)
                .modifier(WalkStage(walk: walk, browser: browser, top: top, covered: covered,
                                    width: barWidth + Metrics.gutter * 2))
                // Apply the insets outside the transform. A translated
                // web view no longer touches the screen edges.
                .ignoresSafeArea(edges: [.top, .bottom])
            if let arrival = walk.arrival, arrival.tab === tab, tab?.url == arrival.url, tab?.failure == nil {
                WalkArrival(arrival: arrival, walk: walk, top: top, covered: covered)
                    .id(arrival.id)
            }
            // Typing: the page stays, under a veil, a tap on which puts the
            // typing away. Not a new tab's start page before anything is
            // typed: it is where to go from there, and stays to be read and
            // tapped.
            if veiled {
                Palette.veil
                    .ignoresSafeArea()
                    .putAway { typing.cancel() }
                    .accessibilityHidden(true)
                    .transition(.opacity.animation(Motion.keyboard(duration: keyboardTime)))
                    // Over the page as it fades out, not dropped behind it.
                    .zIndex(1)
            }
        }
        .modifier(BrowserKeys(browser: browser, typing: typing, sheet: $sheet,
                              deckPrivate: director.shown ? showingPrivate : nil) {
            browser.dropPeek()
            menuShown = false
            sheet = nil
            if director.shown { leaveTabs(to: nil) }
        })
        .sheet(isPresented: $showingSpaces) { SpacesSheet(browser: browser) }
        .onChange(of: finding) { followFoot() }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top = $0 }
        // The overview over the page, under the bar, which is the overview's
        // own while it shows.
        .overlay {
            if director.shown {
                DeckFade(director: director) {
                    TabOverview(browser: browser, showingPrivate: $showingPrivate, director: director, query: tabQuery,
                                target: startTarget, newTab: newTabFromDeck) {
                        leaveTabs(to: $0, velocity: $1)
                    }
                }
            }
        }
        .sheet(item: $sheet) { which in
            BrowserSheets(which: which, browser: browser)
        }
        .pinQuestions($asking, browser: browser)
        // The find bar comes with the keyboard and goes with it: asked
        // again as the keyboard comes, changes and goes.
        .onReceive(Self.keyboardMoves) { note in
            followFinding()
            // How long the keyboard takes, for the field to move with it.
            if let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double,
               duration > 0, duration != keyboardTime {
                keyboardTime = duration
            }
            // Whether the address field's keyboard is up: what lies over the
            // page's foot is its height then, which the page isn't told. A
            // page's own field's keyboard is the page's to be told of.
            switch note.name {
            case UIResponder.keyboardWillShowNotification:
                // Set either way: a hide cut short by a page's own field
                // sends no did-hide, and would leave this true.
                fieldKeyboardUp = typing.editing
                followFoot()
            case UIResponder.keyboardDidHideNotification:
                fieldKeyboardUp = false
                followFoot()
            default: break
            }
        }
        .task(id: fronts) {
            await CardPictures.shared.fronts.prepare(fronts)
        }
        // And while it is up, every so often: a hardware keyboard sends no
        // word as the find bar goes, and the bar mustn't stay away.
        .task(id: finding) {
            while finding, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                followFinding()
            }
        }
        .onChange(of: typing.editing) { _, editing in
            // Still focused, the address field's keyboard is still up: its
            // going asks again (keyboardDidHide).
            let wasFocused = focused
            focused = editing
            if editing { menuShown = false }
            if !wasFocused { followFoot() }
        }
        .onChange(of: focused) { _, now in typing.focus(now) }
        // Another tab, another page, typing or picking: the controls in
        // full, as Safari brings them back for each page, and kept so
        // while typing or picking whatever the page does.
        .onChange(of: browser.activeID) {
            tuck.untuck()
            menuShown = false
            followFinding()
            // Another tab in front, not by the walk: its pictures go.
            walk.abandon()
        }
        .onChange(of: tab?.url) { last, now in
            tuck.untuck()
            // A place on the start page tapped while typing: the typing was
            // for going somewhere, and it has gone.
            if last == nil, now != nil, typing.editing { typing.cancel() }
        }
        .onChange(of: holdsBar, initial: true) { _, busy in
            tuck.held = busy
        }
        // The menu put away, perhaps for the find bar: asked a moment later,
        // as the find bar comes, with or without a keyboard notice.
        .task(id: menuShown) {
            guard !menuShown else { return }
            try? await Task.sleep(for: .milliseconds(300))
            followFinding()
        }
        .onChange(of: director.shown) { _, now in
            if now { menuShown = false }
            followFoot()
        }
        // A file begun from a page read far down: the bar opens, for its
        // ring round Tabs to show.
        .onChange(of: browser.downloads.busy) { _, busy in
            if busy { tuck.untuck() }
        }
    }

    /// The bar stays open, whatever the page does: typing, picking things
    /// to hide, the page menu up, or the page on its way into the tabs or
    /// out, the bar turning into theirs piece for piece.
    private var holdsBar: Bool {
        !browser.settings.phone.collapseBar || typing.editing || browser.picking != nil || menuShown || director.shown
    }

    /// The page is under the veil: typing over a page, or over a start page
    /// once something is typed.
    private var veiled: Bool {
        typing.editing && (browser.active?.url != nil || typing.searching)
    }

    /// Any word of the keyboard coming, changing or going: made once, not
    /// on every pass through `body`.
    private static let keyboardMoves: AnyPublisher<Notification, Never> = {
        let center = NotificationCenter.default
        return Publishers.MergeMany([UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
                                     UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification,
                                     UIResponder.keyboardDidChangeFrameNotification].map { center.publisher(for: $0) })
            .eraseToAnyPublisher()
    }()

    /// The page told what the bar covers of its foot, the keyboard too when
    /// the page's own field raised it. Not while typing in the address field,
    /// nor while its keyboard goes down after, as the page stays still under
    /// the veil; not while the find bar or the tab overview has the bar
    /// away. Asked again as each of those ends, so the page is never left
    /// with a keyboard's height that has gone.
    private func followFoot() {
        guard !typing.editing, !director.shown, !finding, !fieldKeyboardUp, covered != footInset else { return }
        covered = footInset
    }

    /// The status bar over the page running up under it: dark writing on a
    /// light page, light on a dark one, as Safari's. As the phone has it
    /// over anything else: typing, a sheet, the tabs.
    private func statusBar(_ tab: Tab?) -> UIStatusBarStyle {
        if browser.phoneHistory != nil { return colorScheme == .dark ? .lightContent : .darkContent }
        // The tab overview, once it is more than half way: light over the
        // private room's dark.
        if director.clockOnDeck { return showingPrivate ? .lightContent : .default }
        guard let tab, !typing.editing, sheet == nil else { return .default }
        // A private tab's start page is dark, whatever the phone's appearance.
        guard tab.url != nil else { return tab.isPrivate ? .lightContent : .default }
        // On the colour behind the clock; none over a page that never
        // arrived, drawn on the system's own ground.
        guard let light = tab.clockIsLight else { return .default }
        return light ? .darkContent : .lightContent
    }

    private func bar(_ tab: Tab?) -> some View {
        GlassEffectContainer(spacing: Metrics.barGap) {
            // The deck at rest has its own; on the way there and back, the
            // page's turns into it piece by piece, looking the same at
            // either end, so the one gives way to the other unseen.
            // A card pulled down while searching keeps the search and its
            // keyboard until the pull lets go.
            if let history = browser.phoneHistory {
                PhoneHistoryBar(state: history, glass: glass)
                    .padding(.bottom, Metrics.barLift)
            } else if director.resting || (searchingTabs && director.phase == .following) {
                overviewRow.padding(.bottom, Metrics.barLift)
            } else if typing.editing {
                let offers = typing.offers(in: browser)
                VStack(spacing: Metrics.barGap) {
                    if !offers.isEmpty {
                        SuggestionCard(browser: browser, typing: typing, offers: offers) {
                            typing.filling($0) != nil
                        } pick: {
                            typing.pick($0, in: browser)
                        } fill: {
                            typing.fill($0)
                        }
                        .transition(.scale(scale: 0.98, anchor: .bottom).combined(with: .opacity))
                    }
                    editorRow(offers)
                }
                .padding(.bottom, Metrics.barLift)
                // A tap between the card and the field is the typing's, not
                // the veil's beneath.
                .contentShape(Rectangle())
                .animation(Motion.settle, value: offers.isEmpty)
                // The keyboard's escape puts the typing away, wherever in it
                // VoiceOver is.
                .accessibilityElement(children: .contain)
                .accessibilityAction(.escape) { typing.cancel() }
            } else {
                // Its own view, the only one to draw again as the page moves
                // the fold, or a finger the walk.
                PageRow(tab: tab, tuck: tuck, walk: walk, browser: browser, director: director,
                        deckPrivate: showingPrivate, deckQuery: tabQuery, width: barWidth, glass: glass,
                        scheme: barScheme) {
                    // Not while a walk lands, which would type over the tab
                    // it is leaving, nor as a lift let go on the pill ends,
                    // which is the finger lifting, not a tap.
                    if !walk.walking, !director.shown { typing.start(over: tab) }
                } typeIn: {
                    typing.start(over: $0)
                } menu: {
                    openMenu()
                } lift: {
                    showTabs(tab)
                } tabs: {
                    HStack(spacing: 0) {
                        BarNewTab(isPrivate: tab?.isPrivate == true) { isPrivate in
                            typing.start(over: browser.newTab(private: isPrivate))
                        }
                        tabsButton(tab)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metrics.gutter)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - Metrics.gutter * 2 } action: { barWidth = $0 }
        // As tall as the bar in full however far it has folded: what the
        // page is told the bar covers (Metrics.foot) holds as it folds.
        // Typing, as tall as the suggestions over the field: the page isn't
        // told then.
        .frame(height: typing.editing ? nil : Metrics.foot(safe: 0), alignment: .bottom)
        .tint(Palette.ink)
        // The pill becomes the field, and the field the pill, on the
        // keyboard's curve and in its time, so the two travel as one.
        .animation(Motion.keyboard(duration: keyboardTime), value: typing.editing)
        .animation(Motion.glide, value: tab?.url == nil)
        .animation(Motion.land, value: browser.phoneHistory != nil)
        // The find bar has the foot of the screen while it is up.
        .opacity(finding && browser.phoneHistory == nil ? 0 : 1)
        .allowsHitTesting(!finding || browser.phoneHistory != nil)
        .animation(Motion.quick, value: finding)
        .environment(\.colorScheme, barScheme(tab))
        // Three pieces side by side in a fixed height: past the cap they
        // would run into each other.
        .chromeText()
    }

    /// How the bar's glass and words are drawn. A private tab's dark,
    /// whatever the phone's appearance, so which kind of tab is in front
    /// shows at a glance. Over a page, the page's own lightness, so a white
    /// page in dark mode doesn't put white words on glass gone white over
    /// it. Typing and over the tabs, the phone's own.
    private func barScheme(_ tab: Tab?) -> ColorScheme {
        if browser.phoneHistory != nil { return colorScheme }
        if director.deckSide { return showingPrivate ? .dark : colorScheme }
        guard !typing.editing, let tab else { return colorScheme }
        if tab.isPrivate { return .dark }
        // A page that never arrived is drawn on the system's own ground,
        // whatever the page before it was.
        guard tab.url != nil, tab.failure == nil, let light = tab.isLight else { return colorScheme }
        return light ? .light : .dark
    }

    /// The tab overview's bar, in the same three pieces of glass: a new tab,
    /// the search through the cards (Return searches the web), and Done, or
    /// Cancel while searching.
    private var overviewRow: some View {
        HStack(spacing: Metrics.barGap) {
            Button(action: newTabFromDeck) {
                DeckFoot.plus
                    .frame(width: Metrics.bar, height: Metrics.bar)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showingPrivate ? "New Private Tab" : "New Tab")
            .accessibilityIdentifier("new-tab")
            // Capped with the bar (ChromeType): held, it shows large, as the
            // system's own bars do. Not on Back or Tabs, whose hold opens
            // their menus.
            .accessibilityShowsLargeContentViewer {
                Label(showingPrivate ? "New Private Tab" : "New Tab", systemImage: "plus")
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("navigation", in: glass)

            HStack(spacing: DeckFoot.searchGap) {
                DeckFoot.magnifier
                TextField(text: $tabQuery, prompt: DeckFoot.prompt(private: showingPrivate)) {
                    Text(DeckFoot.searchName(private: showingPrivate))
                }
                    .focused($searchingTabs)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(searchTheWeb)
                    .accessibilityIdentifier("tabs-search")
                if !tabQuery.isEmpty {
                    ClearButton { tabQuery = "" }
                }
            }
            .padding(.horizontal, DeckFoot.searchEdge)
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.bar)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("address", in: glass)

            Button {
                if searchingTabs {
                    tabQuery = ""
                    searchingTabs = false
                } else {
                    leaveTabs(to: nil)
                }
            } label: {
                DeckFoot.done(searchingTabs ? "Cancel" : "Done")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(searchingTabs ? "tabs-search-cancel" : "tabs-done")
            .accessibilityShowsLargeContentViewer()
            .frame(width: searchingTabs ? DeckFoot.cancelWidth : DeckFoot.doneWidth, height: Metrics.bar)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("tabs", in: glass)
        }
        .frame(height: Metrics.bar)
        .animation(Motion.glide, value: searchingTabs)
    }

    /// Return opens the first matching card, or searches in a fresh tab.
    private func searchTheWeb() {
        let typed = tabQuery.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        if let match = browser.matchingTabs(typed, private: showingPrivate).first {
            leaveTabs(to: match)
            return
        }
        if !showingPrivate, let offer = browser.remoteMatches(typed).first {
            browser.open(offer)
            leaveTabs(to: nil)
            return
        }
        if !showingPrivate, let pin = DeckPins(browser.pinPlaces).matching(typed).first {
            leaveTabs(to: pin.tab)
            return
        }
        let tab = browser.newTab(private: showingPrivate)
        _ = browser.go(typed, in: tab)
        leaveTabs(to: nil)
    }

    /// The deck's +, and its empty room's New Tab: a new tab in the room
    /// shown, to be typed in, the field and the keyboard up at once.
    private func newTabFromDeck() {
        let group = director.groupID.flatMap { browser.members(of: $0).first?.group }
        let tab = browser.newTab(private: showingPrivate)
        if let group, !showingPrivate { tab.group = group }
        leaveTabs(to: nil)
        typing.start(over: tab)
    }

    /// The tabs: a tap shows them all; holding it opens or closes one.
    private func tabsButton(_ tab: Tab?) -> some View {
        Menu {
            Button("New Tab", systemImage: "plus.square.on.square") {
                typing.start(over: browser.newTab())
            }
            Button("New Private Tab", systemImage: "eye.slash") {
                typing.start(over: browser.newTab(private: true))
            }
            if browser.settings.usesSpaces {
                Divider()
                Button(browser.space.name, systemImage: browser.space.symbol) { showingSpaces = true }
            }
            if let profiles = browser.profiles, profiles.several {
                Menu(browser.profile.name, systemImage: "person.crop.circle") {
                    ForEach(profiles.list) { profile in
                        Button(profile.name) { profiles.open(profile.id) }
                    }
                }
            }
            if let tab {
                Divider()
                Button("Close Tab", systemImage: "xmark", role: .destructive) { browser.closeWithUndo(tab) }
            }
        } label: {
            Label("Tabs", systemImage: "square.on.square")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.medium))
                .frame(width: Metrics.bar, height: Metrics.bar)
                // Files coming, filling a ring round it.
                .overlay { DownloadRing(downloads: browser.downloads) }
                .contentShape(Circle())
        } primaryAction: {
            openTabs(tab)
        }
        .accessibilityIdentifier("tabs")
        .accessibilityLabel("Tabs")
        // In tenths, so the bar isn't drawn again for every piece that comes.
        .accessibilityValue(browser.downloads.tenths.map { "Downloading, \($0 * 10) percent" } ?? "")
    }

    // MARK: - the page menu

    /// The page menu over everything, its foot clear of the bar; a tap
    /// anywhere else puts it away.
    private func pageMenu(_ tab: Tab?) -> some View {
        ZStack(alignment: .bottom) {
            if menuShown, let tab {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .putAway(closeMenu)
                    .accessibilityHidden(true)
                PageMenu(actions: PageActions(browser: browser, tab: tab) { sheet = $0 },
                         edit: { typing.start(over: tab) }, done: closeMenu, asking: $asking)
                    .padding(.bottom, Metrics.menuAbove)
                    .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape, closeMenu)
                    .environment(\.colorScheme, tab.isPrivate ? .dark : colorScheme)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(Motion.settle, value: menuShown)
    }

    /// The pill held: the page menu, felt as it opens; a folded bar opens
    /// with it.
    private func openMenu() {
        guard browser.active != nil, !menuShown, !director.shown else { return }
        // A finger that set off a walk and then held still meant the hold.
        walk.cancel()
        Feel.nudge.play()
        tuck.untuck()
        menuShown = true
    }

    private func closeMenu() {
        menuShown = false
    }

    /// Whether the find bar is up, asked again as the keyboard it comes with
    /// comes and goes.
    private func followFinding() {
        let now = browser.active?.isFinding ?? false
        if finding != now { finding = now }
    }

    // MARK: - the tab overview, zoomed into and out of

    /// A tap on Tabs: the page shrinks into its card, in the deck, as the
    /// rest come in round it, as a swipe up on the pill let go would.
    private func openTabs(_ tab: Tab?) {
        guard showTabs(tab) else { return }
        director.arrive()
    }

    /// The overview over the page at the very start of its zoom, the page's
    /// card lent the page as it shows this moment (Tab.now), for a finger
    /// or a tap to bring it on. With no page to show, or none with a card
    /// in the room (a shortcut square), the overview fades in. False
    /// while a walk lands, the page in front about to change.
    private func showTabs(_ tab: Tab?) -> Bool {
        guard !director.shown, !walk.walking else { return false }
        menuShown = false
        tuck.untuck()
        startTarget = nil
        showingPrivate = tab?.isPrivate ?? false
        tabQuery = ""
        let room = showingPrivate ? browser.privateTabs : browser.spaceTabs
        let carded = tab.map { tab in
            guard room.contains(where: { $0.id == tab.id }) else { return false }
            guard let pin = browser.pinDef(of: tab) else { return true }
            return pin.listed == true
        } ?? false
        director.begin(hero: tab?.id, picture: carded ? tab?.now() : nil, band: tab?.behindClock)
        return true
    }

    /// A card picked, or Done: its card grows back to the page, over the
    /// rest as they go (CardDeck), from where a finger pulling it down left
    /// it, at its `velocity`. One with no card in sight in the room shown,
    /// or with no picture on it — a pin, a page never seen — fades in
    /// instead.
    private func leaveTabs(to picked: Tab?, velocity: CGFloat = 0) {
        if browser.toasts.current?.action?.identifier == "reopen-tab" { browser.toasts.dismiss() }
        if let picked { browser.select(picked) }
        searchingTabs = false
        tabQuery = ""
        let room = showingPrivate ? browser.privateTabs : browser.spaceTabs
        let target = browser.active
        let grows = target.map { target in target.snapshot != nil && room.contains { $0.id == target.id } } ?? false
        director.leave(to: target, grows: grows, velocity: velocity)
    }

    /// Typing: the field over the keyboard, grown from the one at rest.
    private func editorRow(_ offers: [Suggestion]) -> some View {
        HStack(spacing: Metrics.barGap) {
            AddressEditor(browser: browser, offers: offers, typing: typing, focus: $focused,
                          height: Metrics.bar, isPrivate: browser.active?.isPrivate == true) {
                typing.submit(in: browser)
            }
            .glassEffect(.regular, in: .capsule)
            .glassEffectID("address", in: glass)
            Button { typing.cancel() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: Metrics.bar, height: Metrics.bar)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("tabs", in: glass)
            .accessibilityLabel("Cancel")
            .accessibilityIdentifier("cancel")
            .accessibilityShowsLargeContentViewer { Label("Cancel", systemImage: "xmark") }
        }
    }
}

/// The calendar inherits Back's glass. Search takes the address capsule
/// and the room left by the tab controls.
private struct PhoneHistoryBar: View {
    let state: HistoryState
    let glass: Namespace.ID
    @FocusState private var searching: Bool
    @State private var calendarShown = false

    var body: some View {
        HStack(spacing: Metrics.barGap) {
            Button {
                searching = false
                calendarShown = true
            } label: {
                Image(systemName: "calendar")
                    .font(.title3)
                    .frame(width: Metrics.bar, height: Metrics.bar)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Jump to date")
            .accessibilityIdentifier("history-calendar")
            .glassEffect(.regular.interactive(), in: .circle)
            .glassEffectID("navigation", in: glass)
            .historyCalendar(state: state, shown: $calendarShown) { state.input.send(.jump($0)) }

            HStack(spacing: DeckFoot.searchGap) {
                DeckFoot.magnifier
                TextField("Search History", text: Binding(
                    get: { state.query }, set: { state.input.send(.search($0)) }
                ))
                .focused($searching)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { searching = false }
                .accessibilityIdentifier("history-search")
                if !state.query.isEmpty {
                    ClearButton { state.input.send(.search("")) }
                }
            }
            .padding(.horizontal, DeckFoot.searchEdge)
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.bar)
            .contentShape(Capsule())
            .onTapGesture { searching = true }
            .glassEffect(.regular, in: .capsule)
            .glassEffectID("address", in: glass)
        }
        .foregroundStyle(Palette.ink)
        .onReceive(state.endEditing) { searching = false }
    }
}

/// How far the iPhone's bar has folded while the page is read, 0 open to 1
/// the site's name alone: moved by the page's scrolling itself (PageView),
/// a little at a time, and settling to the nearer end when the page stops.
@MainActor @Observable
final class BarTuck {
    private(set) var fold: CGFloat = 0 {
        didSet { if fold != oldValue { hosts.allObjects.forEach { $0.folded(fold, animated: animating) } } }
    }
    /// The pages the bar lies over: one, or those of a split along its foot.
    /// The blur under the bar goes with the fold, whether it settles on its
    /// spring or follows the page.
    @ObservationIgnored private let hosts = NSHashTable<PageHost>.weakObjects()

    /// Told of the fold each time it moves, and as it is now.
    func tell(_ host: PageHost) {
        hosts.add(host)
        host.folded(fold, animated: false)
    }
    @ObservationIgnored private var animating = false
    /// Typing, picking things to hide, the page menu up, or the tabs on
    /// their way: the bar stays open.
    var held = false {
        didSet { if held { untuck() } }
    }
    /// Opened by a tap on the bar: open until a finger next takes the page,
    /// whatever a page still coasting on from the last one does.
    @ObservationIgnored private var shownByHand = false

    /// The page moved on by `step` points (back up, less than nought): the
    /// bar folds as far, Metrics.foldTravel of it all the way.
    func follow(_ step: CGFloat) {
        guard !held, !shownByHand else { return }
        let next = min(1, max(0, fold + step / Metrics.foldTravel))
        if next != fold { fold = next }
    }

    /// The page has stopped: the bar settles to whichever end is nearer.
    func rest() {
        guard !held, !shownByHand else { return }
        let end: CGFloat = fold > 0.5 ? 1 : 0
        guard end != fold else { return }
        settle(to: end)
    }

    private func settle(to end: CGFloat) {
        animating = true
        withAnimation(Motion.settle) { fold = end }
        animating = false
    }

    /// Open, on the settle spring: a new page, the page's top.
    func untuck() {
        guard fold != 0 else { return }
        settle(to: 0)
    }

    /// A tap on the folded bar.
    func show() {
        shownByHand = true
        untuck()
    }

    /// A finger has taken the page: its scrolling moves the bar again.
    func touched() {
        shownByHand = false
    }
}

/// The deck's bar's pieces: drawn the same at rest (PhoneBrowser's
/// overviewRow) and as the page's bar turns into them (PageRow), so the one
/// gives way to the other unseen.
enum DeckFoot {
    /// Done, and Cancel while searching, wider than the round Tabs they
    /// stand in for.
    static let doneWidth: CGFloat = 80
    static let cancelWidth: CGFloat = 92
    /// Inside the search: between the glass and the words, and from its
    /// edge.
    static let searchGap: CGFloat = 8
    static let searchEdge: CGFloat = 16
    /// How much each of the page's pieces shrinks as it gives way to the
    /// deck's, and each of the deck's grows as it comes in.
    static let shrink: CGFloat = 0.08

    static var plus: some View {
        Image(systemName: "plus").font(.title3.weight(.medium))
    }

    static var magnifier: some View {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
    }

    static func searchName(private isPrivate: Bool) -> String {
        isPrivate ? "Search private tabs" : "Search tabs"
    }

    /// What the empty search asks for: the field's own placeholder, and, as
    /// the pill turns into the search, the same words in the same grey.
    static func prompt(private isPrivate: Bool) -> Text {
        Text(searchName(private: isPrivate))
    }

    static func promptShown(private isPrivate: Bool) -> some View {
        prompt(private: isPrivate).foregroundStyle(Color(uiColor: .placeholderText))
    }

    static func done(_ word: String) -> some View {
        Text(word).font(.body.weight(.semibold)).lineLimit(1)
    }
}

/// Each button travels to the centre of the rounded end beside it.
/// A very long address can grow over the buttons instead of pulling
/// them out towards the edges of the screen.
struct BarFold {
    let height: CGFloat
    let inset: CGFloat
    let offset: CGFloat
    let ink: CGFloat

    init(width: CGFloat, nameWidth: CGFloat, fold: CGFloat) {
        let full = Metrics.bar + Metrics.barGap
        let end = max(0, (width - nameWidth - Metrics.pillFoldedRoom) / 2)
        height = Metrics.bar + (Metrics.barFolded - Metrics.bar) * fold
        inset = full + (end - full) * fold
        // The outside edge follows the end of the pill inwards. Even
        // when the site name fills the bar, the centre never moves out.
        offset = max(end * fold, (Metrics.bar - height) / 2)
        // The buttons give up their taps at halfway. Their glass keeps
        // closing over the pill after the symbols have gone.
        ink = min(1, max(0, (0.5 - fold) * 3))
    }
}

/// Horizontal motion only changes the transforms on the existing row.
/// Folding changes layout, so it has its own animation.
struct FoldingRow<Content: View>: View, Animatable {
    var animatableData: CGFloat
    let content: (CGFloat) -> Content

    var body: some View { content(min(1, max(0, animatableData))) }
}

@MainActor
struct AddressSlide {
    let walk: Walk?
    let target: Tab?
    let direction: CGFloat
    let reach: CGFloat

    init(walk: Walk? = nil, width: CGFloat = 0) {
        self.walk = walk
        direction = walk?.direction ?? 0
        target = direction < 0 ? walk?.next : walk?.previous
        reach = width + Metrics.walkGap
    }

    nonisolated static func progress(_ fraction: CGFloat) -> CGFloat {
        let t = min(1, abs(fraction))
        return t * t * (3 - 2 * t)
    }

    func changes(_ tab: Tab?) -> Bool {
        guard direction != 0 else { return false }
        return tab?.url?.host() != target?.url?.host() || tab?.url?.scheme != target?.url?.scheme
            || tab?.isLoading != target?.isLoading || Address.label(for: tab) != Address.label(for: target)
    }
}

/// Back · the pill · New Tab and Tabs, folding with the page (`BarTuck.fold`): the pill
/// closes in on the site's name as Back and Tabs fold into its ends.
/// The page's scrolling draws every step in between. Swiping sideways
/// walks to the next tab or the one before (Walk). Swiping up lifts
/// the page into the deck, point for point
/// (DeckDirector). As the page goes into its card, and back, each piece
/// turns into the deck's in its place, by how far the zoom has come: Back
/// into +, the pill into the search, the tab controls into Done.
private struct PageRow<Tabs: View>: View {
    let tab: Tab?
    let tuck: BarTuck
    let walk: Walk
    let browser: Browser
    let director: DeckDirector
    /// The deck shows the private room, and what is typed in its search:
    /// the search the pill turns into says so.
    let deckPrivate: Bool
    let deckQuery: String
    /// The bar's width, between the gutters.
    let width: CGFloat
    let glass: Namespace.ID
    let scheme: (Tab?) -> ColorScheme
    @Namespace private var incomingGlass
    let edit: () -> Void
    /// A new tab, from walking on past the last, to type in.
    let typeIn: (Tab) -> Void
    let menu: () -> Void
    /// The finger set off up: the overview over the page, for it to lift;
    /// false where it can't come now.
    let lift: () -> Bool
    @ViewBuilder let tabs: () -> Tabs
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Which way the finger on the bar set off; nil until it has.
    @State private var way: Way?
    /// How far the finger had come sideways when its way was decided: a
    /// walk follows from there, so the page doesn't jump the slop at its
    /// first frame. A lift counts from where the finger landed, as a short
    /// quick swipe needs every point of it.
    @State private var setOffAt: CGFloat = 0
    /// Whether a finger is dragging on the bar: false again however the drag
    /// ends, even taken away by a menu or a sheet, which never says so to
    /// `onEnded`.
    @GestureState private var dragging = false
    /// How far up a lift last moved, and when: a finger that has stopped
    /// before it lifts has no speed, whatever the last moves said.
    @State private var liftedTo: CGFloat = 0
    @State private var liftedAt: CFTimeInterval = 0

    /// Sideways, up, or neither (down, or sideways with nowhere to walk).
    private enum Way {
        case walk, lift, neither
    }

    /// The screen's width, which a walk crosses.
    private var screen: CGFloat { width + Metrics.gutter * 2 }

    /// Walking for whoever can't swipe the bar: the tabs either side, where
    /// there are any.
    private var steps: [AddressPill.Step] {
        [(1, "Next Tab"), (-1, "Previous Tab")].compactMap { step, name in
            walk.canStep(step, in: browser) ? AddressPill.Step(name: name) { walk.step(step, in: browser) } : nil
        }
    }

    var body: some View {
        FoldingRow(animatableData: tuck.fold) { fold in
            let slide = AddressSlide(walk: walk, width: screen)
            let destination = slide.target == nil && tab?.isPrivate == true ? ColorScheme.dark : scheme(slide.target)
            let blend = slide.direction != 0 && destination != scheme(tab)
            return row(at: fold, slide: slide, glass: glass, back: tab)
                .modifier(SlideMotion(slide: blend ? slide : nil))
                .overlay {
                    // A colour scheme is discrete. Blend the two glass
                    // treatments instead of switching at a threshold.
                    if blend {
                        GlassEffectContainer(spacing: Metrics.barGap) {
                            row(at: fold, slide: slide, glass: incomingGlass, back: slide.target)
                        }
                        .environment(\.colorScheme, destination)
                        .modifier(SlideMotion(slide: slide, incoming: true))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
        }
        // Over the tabs, on their way or a card pulled down, not to be
        // touched: what shows and what a touch would do differ until the
        // deck's own bar takes over. Still to the finger lifting it, whose
        // drag that would end.
        .allowsHitTesting(director.phase == .page || way == .lift)
        // Beside the pill's own tap and hold, beginning only past their own
        // slop: one gesture for the whole bar, its way decided by the
        // finger's first points.
        .simultaneousGesture(drag)
        .onChange(of: dragging) { _, now in
            // Ended without `onEnded`: the touch taken away mid-drag.
            if !now, way != nil { abandonDrag() }
        }
        // Taken away itself mid-drag (typing): neither of those comes then.
        .onDisappear { if way != nil { abandonDrag() } }
    }

    private func row(at f: CGFloat, slide: AddressSlide, glass: Namespace.ID, back: Tab?) -> some View {
        // How far the page has gone into the deck: the deck's pieces in
        // place of its own from half way.
        let m = min(1, max(0, director.progress))
        let nameWidth = f > 0 ? AddressPill.foldedNameWidth(tab, at: typeSize) : 0
        let bar = BarFold(width: width, nameWidth: nameWidth, fold: f)
        // New Tab and Tabs share one capsule. It becomes Done in the deck
        // and folds down to one round end as the address closes.
        let tabsWidth = 2 * Metrics.bar + (DeckFoot.doneWidth - 2 * Metrics.bar) * m
        let extra = (tabsWidth - Metrics.bar) * (1 - f)
        return ZStack(alignment: .bottom) {
            // Folded, the bar is small: a tap anywhere about it opens it
            // again, and a hold opens it with the page menu.
            if f > 0.5 {
                Color.clear
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: Tokens.Motion.hold, perform: menu)
                    .onTapGesture { tuck.show() }
                    .accessibilityHidden(true)
            }
            AddressPill(tab: tab, height: bar.height, fold: f,
                        slide: slide, steps: steps) {
                if f > 0.5 { tuck.show() } else { edit() }
            } hold: {
                menu()
            }
            .modifier(Handover(progress: m, leaving: true, shrink: DeckFoot.shrink))
            .overlay(alignment: .leading) {
                if m > 0 { search.modifier(Handover(progress: m, leaving: false, shrink: DeckFoot.shrink)) }
            }
            .glassEffect(.regular, in: .capsule)
            .glassEffectID("address", in: glass)
            .padding(.leading, bar.inset)
            .padding(.trailing, bar.inset + extra)
            // Keep the glass moving, but remove each menu when its
            // symbol disappears so it cannot take a tap or VoiceOver focus.
            HStack(spacing: 0) {
                ZStack {
                    if f < 0.5 {
                        // Its tap goes back only on the page, not under a second
                        // finger while the page goes into the deck.
                        TravelButton(tab: back, way: .back, acts: director.phase == .page)
                            .modifier(Handover(progress: m, leaving: true, shrink: DeckFoot.shrink))
                            .overlay {
                                if m > 0 {
                                    DeckFoot.plus
                                        .modifier(Handover(progress: m, leaving: false, shrink: DeckFoot.shrink))
                                        .accessibilityHidden(true)
                                }
                            }
                            .scaleEffect(bar.height / Metrics.bar)
                            .opacity(bar.ink)
                    }
                }
                .frame(width: bar.height, height: bar.height)
                .glassEffect(.regular, in: .circle)
                .glassEffectID("navigation", in: glass)
                .offset(x: bar.offset)
                Spacer(minLength: 0)
                ZStack {
                    if f < 0.5 {
                        tabs()
                            .modifier(Handover(progress: m, leaving: true, shrink: DeckFoot.shrink))
                            .frame(width: tabsWidth)
                            .overlay {
                                if m > 0 {
                                    DeckFoot.done("Done")
                                        .modifier(Handover(progress: m, leaving: false, shrink: DeckFoot.shrink))
                                        .accessibilityHidden(true)
                                }
                            }
                            .scaleEffect(bar.height / Metrics.bar)
                            .opacity(bar.ink)
                    }
                }
                .frame(width: bar.height + extra, height: bar.height)
                .glassEffect(.regular, in: .capsule)
                .glassEffectID("tabs", in: glass)
                .offset(x: -bar.offset)
            }
            .allowsHitTesting(f < 0.5)
            .accessibilityHidden(f >= 0.5)
        }
        .frame(height: Metrics.bar, alignment: .bottom)
        .padding(.bottom, Metrics.barLift - (Metrics.barLift - Metrics.barLiftFolded) * f)
    }

    /// The deck's search, as the pill turns into it: what it shows empty,
    /// for the room the deck shows.
    private var search: some View {
        HStack(spacing: DeckFoot.searchGap) {
            DeckFoot.magnifier
            if deckQuery.isEmpty {
                DeckFoot.promptShown(private: deckPrivate)
            } else {
                Text(deckQuery)
            }
        }
        .padding(.horizontal, DeckFoot.searchEdge)
        .lineLimit(1)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: Metrics.barSlop, coordinateSpace: .global)
            .updating($dragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                let moved = value.translation
                if way == nil {
                    way = setOff(moved)
                    setOffAt = moved.width
                }
                switch way {
                case .walk: walk.move(moved.width - setOffAt, width: screen)
                case .lift:
                    if -moved.height != liftedTo {
                        liftedTo = -moved.height
                        liftedAt = CACurrentMediaTime()
                    }
                    director.follow(DeckDirector.lifted(-moved.height))
                case .neither, nil: break
                }
            }
            .onEnded { value in
                switch way {
                case .walk: walk.end(speed: value.velocity.width, width: screen, opened: typeIn)
                case .lift:
                    let still = CACurrentMediaTime() - liftedAt > Tokens.Motion.still
                    director.release(velocity: still ? 0 : -value.velocity.height / Metrics.liftTravel)
                case .neither, nil: break
                }
                way = nil
            }
    }

    /// The drag taken away before it ended: a walk springs back, a lift
    /// lands wherever it was nearer.
    private func abandonDrag() {
        switch way {
        case .walk: walk.cancel()
        case .lift: director.release(velocity: 0)
        case .neither, nil: break
        }
        way = nil
    }

    /// One gesture, one way: whichever the finger set off in. Sideways
    /// walks, the bar opening first if it was folded; up lifts the page into
    /// the deck; down does nothing.
    private func setOff(_ moved: CGSize) -> Way {
        // Not with the page menu up, or typing: a finger that held for the
        // menu and moves on is the menu's, not a walk's or the tabs'.
        guard !tuck.held else { return .neither }
        if abs(moved.width) > abs(moved.height) {
            guard walk.begin(in: browser) else { return .neither }
            tuck.untuck()
            return .walk
        }
        guard moved.height < 0, lift() else { return .neither }
        return .lift
    }
}

/// Back, or Forward: held, every page that way. On the iPhone Back is a
/// round piece of glass on its own, and Forward is in the page menu, beside
/// Back again there.
struct TravelButton: View {
    enum Way { case back, forward }

    let tab: Tab?
    let way: Way
    var size = CGSize(width: Metrics.bar, height: Metrics.bar)
    var acts = true

    var body: some View {
        let back = way == .back
        Menu {
            ForEach((back ? tab?.backList : tab?.forwardList) ?? [], id: \.self) { page in
                Button(page.label) { tab?.go(to: page) }
            }
        } label: {
            Label(back ? "Back" : "Forward", systemImage: back ? "chevron.backward" : "chevron.forward")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.medium))
                .frame(width: size.width, height: size.height)
                .contentShape(Circle())
        } primaryAction: {
            guard acts else { return }
            Feel.tick.play()
            if back { tab?.goBack() } else { tab?.goForward() }
        }
        .disabled(!((back ? tab?.canGoBack : tab?.canGoForward) ?? false))
        .accessibilityIdentifier(back ? "back" : "forward")
    }
}

/// The sheet the menu opened, each opening its page in the tab in front.
struct BrowserSheets: View {
    let which: BrowserSheet
    let browser: Browser

    var body: some View {
        switch which {
        case .spaces: SpacesSheet(browser: browser)
        case .newSpace: SpaceForm(browser: browser, editing: nil) {}
        case .downloads: DownloadsSheet(downloads: browser.downloads)
        case .section(let page): SettingsSheet(settings: browser.settings, browser: browser, page: page)
        case .detail(let setting): SettingsSheet(settings: browser.settings, browser: browser, detail: setting)
        case .settings: SettingsSheet(settings: browser.settings, browser: browser)
        case .hidden:
            if let tab = browser.active { HiddenSheet(browser: browser, tab: tab, curtain: browser.curtain) }
        }
    }
}

extension View {
    /// Something over the page put away by a tap on it, or by a finger
    /// setting off to scroll the page beneath: the page menu's backdrop, the
    /// veil while typing.
    func putAway(_ action: @escaping () -> Void) -> some View {
        onTapGesture(perform: action)
            .simultaneousGesture(DragGesture(minimumDistance: Metrics.barSlop).onChanged { _ in action() })
    }
}
