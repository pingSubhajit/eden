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
    let browser: Browser
    @State private var typing = Typing()
    @FocusState private var focused: Bool
    @State private var showingTabs = false
    @State private var showingPrivate = false
    @State private var sheet: BrowserSheet?
    @State private var covered: CGFloat = 0
    /// What lies over the page's foot now, the keyboard included: what
    /// `covered` is told from, when it should be.
    @State private var footInset: CGFloat = 0
    /// What the status bar covers of the page running on up under it.
    @State private var top: CGFloat = 0
    /// Whether the controls are shrunk to the site's name, the page read.
    @State private var tuck = BarTuck()
    @Namespace private var glass
    /// The page's zoom into its card in the tab overview, and out again.
    @State private var director = DeckDirector()
    /// The page being photographed for the overview to open from it.
    @State private var opening = false
    /// The bar is the tab overview's: +, the search, Done. It turns as the
    /// page zooms, both ways, not once the zoom is over, so the two move
    /// together, as Safari's do.
    @State private var barShowsTabs = false
    /// How wide the bar has to be laid out in.
    @State private var barWidth: CGFloat = 362
    /// What is typed in the overview's search, and whether it has the keyboard.
    @State private var tabQuery = ""
    @FocusState private var searchingTabs: Bool
    /// The page menu, held up out of the pill.
    @State private var menuShown = false
    /// A pin being renamed, from the page menu.
    @State private var renaming: Tab?
    /// The find bar is up over the page: the bar steps aside for it.
    @State private var finding = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let tab = browser.active
        ZStack {
            TabContent(browser: browser, tab: tab)
                .environment(\.pageCovered, covered)
                .environment(\.pageTop, top)
                .environment(\.barTuck, tuck)
                .ignoresSafeArea(edges: .bottom)
            if typing.editing { suggestions }
        }
        // What the bar below covers of the page running on under it
        // (followFoot). The bar's room is as tall folded as open (see
        // `bar`), so the page keeps what the bar in full covers and isn't
        // laid out again as it folds, which left a strip unpainted and
        // stalled the bar as it went.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { now in
            footInset = now
            followFoot()
        }
        .onChange(of: finding) { followFoot() }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top = $0 }
        // The overview over the page, under the bar, which is the overview's
        // own while it shows.
        .overlay {
            if showingTabs {
                TabOverview(browser: browser, showingPrivate: $showingPrivate, director: director, query: tabQuery) {
                    leaveTabs(to: $0)
                }
                .transition(.opacity.combined(with: .scale(scale: 1.06)))
            }
        }
        // Picking things to hide takes the bar's place, the page scrolling
        // clear of it as of the bar, so nothing is out of a finger's reach.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if browser.picking != nil {
                HidingBar(browser: browser)
            } else {
                bar(tab)
            }
        }
        .overlay { pageMenu(tab) }
        .background(StatusBarStyle(style: statusBar(tab)))
        .sheet(item: $sheet) { which in
            BrowserSheets(which: which, browser: browser)
        }
        .pinRenaming($renaming, browser: browser)
        // The find bar comes with the keyboard and goes with it: asked
        // again as the keyboard comes, changes and goes.
        .onReceive(Self.keyboardMoves) { _ in followFinding() }
        // And while it is up, every so often: a hardware keyboard sends no
        // word as the find bar goes, and the bar mustn't stay away.
        .task(id: finding) {
            while finding, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                followFinding()
            }
        }
        .onChange(of: typing.editing) { _, editing in
            // Still focused, the keyboard is still up and footInset its
            // height: its going brings the geometry change that asks again.
            let keyboardUp = focused
            focused = editing
            if editing { menuShown = false }
            if !keyboardUp { followFoot() }
        }
        .onChange(of: focused) { _, now in
            if now { typing.focused() } else if typing.editing { typing.cancel() }
        }
        // Another tab, another page, typing or picking: the controls in
        // full, as Safari brings them back for each page, and kept so
        // while typing or picking whatever the page does.
        .onChange(of: browser.activeID) {
            tuck.untuck()
            menuShown = false
            followFinding()
        }
        .onChange(of: tab?.url) { tuck.untuck() }
        .onChange(of: typing.editing || browser.picking != nil || menuShown, initial: true) { _, busy in
            tuck.held = busy
            tuck.untuck()
        }
        // The menu put away, perhaps for the find bar: asked a moment later,
        // as the find bar comes, with or without a keyboard notice.
        .task(id: menuShown) {
            guard !menuShown else { return }
            try? await Task.sleep(for: .milliseconds(300))
            followFinding()
        }
        .onChange(of: showingTabs) { _, now in
            if now { menuShown = false }
            followFoot()
        }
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

    /// The page told what the bar covers of its foot: not the keyboard
    /// while typing, as the page is out of sight then and would only be laid
    /// out again twice for nothing; nor while the tab overview has the bar
    /// away, nor while the find bar has its place. Asked again as any of
    /// them ends, so the page is never left with the keyboard's height.
    private func followFoot() {
        guard !typing.editing, !showingTabs, !finding, covered != footInset else { return }
        covered = footInset
    }

    /// How far the bar is folded, 0 to 1: never while typing or over the
    /// tabs.
    private var fold: CGFloat { tuck.tucked && !typing.editing && !barShowsTabs ? 1 : 0 }

    /// The status bar over the page running up under it: dark writing on a
    /// light page, light on a dark one, as Safari's. As the phone has it
    /// over anything else: typing, a sheet, the tabs.
    private func statusBar(_ tab: Tab?) -> UIStatusBarStyle {
        // The tab overview: light over the private room's dark.
        if showingTabs { return showingPrivate ? .lightContent : .default }
        guard let tab, !typing.editing, sheet == nil else { return .default }
        // A private tab's start page is dark, whatever the phone's appearance.
        guard tab.url != nil else { return tab.isPrivate ? .lightContent : .default }
        // A page that never arrived is drawn on the system's own ground.
        guard tab.failure == nil, let light = tab.isLight else { return .default }
        return light ? .darkContent : .lightContent
    }

    private func bar(_ tab: Tab?) -> some View {
        let overview = barShowsTabs
        return GlassEffectContainer(spacing: Metrics.barGap) {
            if overview {
                overviewRow
            } else if typing.editing {
                editorRow
            } else {
                pageRow(tab)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metrics.gutter)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - Metrics.gutter * 2 } action: { barWidth = $0 }
        .padding(.bottom, Metrics.barLift - (Metrics.barLift - Metrics.barLiftFolded) * fold)
        // As tall as the bar in full however far it has folded: what the
        // page is told the bar covers (Metrics.foot) holds as it folds.
        .frame(height: Metrics.foot(safe: 0), alignment: .bottom)
        .tint(.primary)
        // Back, the pill and Tabs flow into +, the search and Done, and
        // back again, each piece of glass into the one in its place.
        .animation(Motion.glide, value: overview)
        .animation(Motion.settle, value: fold)
        .animation(Motion.glide, value: typing.editing)
        .animation(Motion.glide, value: tab?.url == nil)
        // The find bar has the foot of the screen while it is up.
        .opacity(finding ? 0 : 1)
        .allowsHitTesting(!finding)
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
        if barShowsTabs { return showingPrivate ? .dark : colorScheme }
        guard !typing.editing, let tab else { return colorScheme }
        if tab.isPrivate { return .dark }
        // A page that never arrived is drawn on the system's own ground,
        // whatever the page before it was.
        guard tab.url != nil, tab.failure == nil, let light = tab.isLight else { return colorScheme }
        return light ? .light : .dark
    }

    /// Back · the pill · Tabs, folding with the page (`fold`): the pill
    /// closes in on the site's name and grows shorter, while Back and Tabs
    /// fade, shrink and move out of its way. Laid out from the fold itself,
    /// so whatever moves it, every step between has its own layout.
    private func pageRow(_ tab: Tab?) -> some View {
        let f = fold
        let between = Metrics.bar + Metrics.barGap
        let folded = min(barWidth, AddressPill.foldedNameWidth(tab, at: typeSize) + Metrics.pillFoldedRoom)
        let inset = between + ((barWidth - folded) / 2 - between) * f
        return ZStack(alignment: .bottom) {
            AddressPill(tab: tab, height: Metrics.bar - (Metrics.bar - Metrics.barFolded) * f, fold: f) {
                if f > 0.5 { tuck.show() } else { typing.start(over: tab) }
            } hold: {
                openMenu()
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("address", in: glass)
            .padding(.horizontal, inset)
            // Gone, not only clear, once folded half way: a clear button
            // kept its glass, and its taps.
            if f < 0.5 {
                HStack(spacing: 0) {
                    BackButton(tab: tab)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .glassEffectID("navigation", in: glass)
                        .offset(x: -Metrics.foldSlide * f)
                    Spacer(minLength: 0)
                    tabsButton(tab)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .glassEffectID("tabs", in: glass)
                        .offset(x: Metrics.foldSlide * f)
                }
                .opacity(Double(1 - 2 * f))
                .scaleEffect(1 - 0.12 * f, anchor: .bottom)
            }
        }
        .frame(height: Metrics.bar, alignment: .bottom)
    }

    /// The tab overview's bar, in the same three pieces of glass: a new tab,
    /// the search through the cards (Return searches the web), and Done, or
    /// Cancel while searching.
    private var overviewRow: some View {
        HStack(spacing: Metrics.barGap) {
            Button {
                Feel.tick.play()
                browser.newTab(private: showingPrivate)
                leaveTabs(to: nil)
            } label: {
                Image(systemName: "plus")
                    .font(.title3.weight(.medium))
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

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(showingPrivate ? "Search private tabs" : "Search tabs", text: $tabQuery)
                    .focused($searchingTabs)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(searchTheWeb)
                    .accessibilityIdentifier("tabs-search")
                if !tabQuery.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { tabQuery = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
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
                Text(searchingTabs ? "Cancel" : "Done")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(searchingTabs ? "tabs-search-cancel" : "tabs-done")
            .accessibilityShowsLargeContentViewer()
            .frame(width: searchingTabs ? 92 : 80, height: Metrics.bar)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("tabs", in: glass)
        }
        .frame(height: Metrics.bar)
        .animation(Motion.glide, value: searchingTabs)
    }

    /// Return in the overview's search: what was typed, searched for or gone
    /// to, in a new tab of the room shown.
    private func searchTheWeb() {
        let typed = tabQuery.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        let tab = browser.newTab(private: showingPrivate)
        _ = browser.go(typed, in: tab)
        leaveTabs(to: nil)
    }

    /// The tabs: a tap shows them all; holding it opens or closes one.
    private func tabsButton(_ tab: Tab?) -> some View {
        Menu {
            Button("New Tab", systemImage: "plus.square.on.square") { browser.newTab() }
            Button("New Private Tab", systemImage: "eye.slash") { browser.newTab(private: true) }
            if let tab {
                Divider()
                Button("Close Tab", systemImage: "xmark", role: .destructive) { browser.close(tab) }
            }
        } label: {
            Label("Tabs", systemImage: "square.on.square")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.medium))
                .frame(width: Metrics.bar, height: Metrics.bar)
                .contentShape(Circle())
        } primaryAction: {
            Feel.tick.play()
            openTabs(tab)
        }
        .accessibilityIdentifier("tabs")
        .accessibilityLabel("Tabs")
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
                    .onTapGesture(perform: closeMenu)
                    // A finger setting off to scroll the page puts it away too.
                    .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in closeMenu() })
                    .accessibilityHidden(true)
                PageMenu(actions: PageActions(browser: browser, tab: tab) { sheet = $0 },
                         edit: { typing.start(over: tab) }, done: closeMenu, renaming: $renaming)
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
        guard browser.active != nil, !menuShown else { return }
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

    /// The page in front shrinks into its card, in the deck, as the rest come
    /// in round it (CardDeck); with no page to show, the overview simply
    /// comes in.
    private func openTabs(_ tab: Tab?) {
        guard !showingTabs, !opening else { return }
        opening = true
        showingPrivate = tab?.isPrivate ?? false
        Task { @MainActor in
            defer { opening = false }
            director.chrome = false
            tabQuery = ""
            if let tab, let picture = await tab.capture() {
                director.entry = (tab.id, picture)
                showingTabs = true
            } else {
                director.entry = nil
                withAnimation(Motion.settle) { showingTabs = true }
            }
            // The bar turns as the page shrinks.
            withAnimation(Motion.glide) { barShowsTabs = true }
        }
    }

    /// A card picked, or Done: its card grows back to the page, over the
    /// rest as they go (CardDeck). One with no card in sight in the room
    /// shown — a pin, a page never seen — fades in instead.
    private func leaveTabs(to picked: Tab?) {
        if let picked { browser.select(picked) }
        // The bar turns back as the card grows, not once it has.
        searchingTabs = false
        tabQuery = ""
        withAnimation(Motion.glide) { barShowsTabs = false }
        let room = showingPrivate ? browser.privateTabs : browser.looseTabs
        guard let target = browser.active, target.snapshot != nil, room.contains(where: { $0.id == target.id }),
              director.leave(to: target.id, done: { showingTabs = false })
        else {
            withAnimation(Motion.settle) { showingTabs = false }
            return
        }
    }

    /// Typing: the field over the keyboard, grown from the one at rest.
    private var editorRow: some View {
        HStack(spacing: Metrics.barGap) {
            AddressEditor(text: $typing.text, selection: $typing.selection, focus: $focused, height: Metrics.bar) {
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

    /// What the typing could mean, filling the screen above the field.
    private var suggestions: some View {
        ScrollView {
            SuggestionList(offers: typing.offers(in: browser)) { typing.pick($0, in: browser) }
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        // Under the field and the keyboard too, so no strip of the page
        // shows between them.
        .background(Color(.systemBackground).ignoresSafeArea())
        .transition(.handover)
    }
}

/// Whether the iPhone's controls are shrunk while the page is read, as its
/// scrolling says (PageView): on down it, shrunk; back up, in full.
@MainActor @Observable
final class BarTuck {
    private(set) var tucked = false
    /// Typing, picking things to hide, or the page menu up: the controls
    /// stay in full.
    var held = false
    /// Brought back by a tap on the bar: in full until a finger next takes
    /// the page, whatever a page still coasting on from the last one does.
    @ObservationIgnored private var shownByHand = false

    func scrolled(_ move: PageScroll) {
        let shrink = move == .down && !held && !shownByHand
        if shrink != tucked { tucked = shrink }
    }

    func untuck() {
        if tucked { tucked = false }
    }

    /// A tap on the folded bar.
    func show() {
        shownByHand = true
        untuck()
    }

    /// A finger has taken the page: its scrolling says again.
    func touched() {
        shownByHand = false
    }
}

/// Back, a round piece of glass on its own; held, every page behind.
/// Forward is in the page menu, beside Back again there.
private struct BackButton: View {
    let tab: Tab?

    var body: some View {
        Menu {
            ForEach(tab?.backList ?? [], id: \.self) { page in
                Button(page.label) { tab?.go(to: page) }
            }
        } label: {
            Label("Back", systemImage: "chevron.backward")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.medium))
                .frame(width: Metrics.bar, height: Metrics.bar)
                .contentShape(Circle())
        } primaryAction: {
            Feel.tick.play()
            tab?.goBack()
        }
        .disabled(!(tab?.canGoBack ?? false))
        .accessibilityIdentifier("back")
    }
}

/// The sheet the menu opened, each opening its page in the tab in front.
struct BrowserSheets: View {
    let which: BrowserSheet
    let browser: Browser

    var body: some View {
        switch which {
        case .bookmarks: BookmarksSheet(browser: browser, open: open)
        case .history: HistorySheet(browser: browser, open: open)
        case .settings: SettingsSheet(settings: browser.settings, browser: browser)
        case .hidden:
            if let tab = browser.active { HiddenSheet(browser: browser, tab: tab, curtain: browser.curtain) }
        }
    }

    private func open(_ url: URL) {
        if let tab = browser.active { tab.load(url) } else { browser.newTab(url: url) }
    }
}
