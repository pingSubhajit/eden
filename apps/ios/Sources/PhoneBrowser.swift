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
    /// How far the bar has folded to the site's name, the page read.
    @State private var tuck = BarTuck()
    /// Walking to the next tab or the one before with a sideways swipe on the
    /// bar.
    @State private var walk = Walk()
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
    /// How long the keyboard's last move took: the next takes as long, and
    /// the field moves with it on its own curve.
    @State private var keyboardTime: TimeInterval = 0.25
    /// The address field's software keyboard is coming up, up, or on its
    /// way down.
    @State private var fieldKeyboardUp = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let tab = browser.active
        ZStack {
            TabContent(browser: browser, tab: tab)
                // Under the veil while typing: VoiceOver stays with the field.
                .accessibilityHidden(veiled)
                .environment(\.pageCovered, covered)
                .environment(\.pageTop, top)
                .environment(\.barTuck, tuck)
                .ignoresSafeArea(edges: .bottom)
                // Hidden, not moved, while its picture is walked: the live
                // page stays where it is, at its size.
                .opacity(walk.walking ? 0 : 1)
            if walk.walking { WalkStage(walk: walk, browser: browser, top: top) }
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
            // Another tab in front, not by the walk: its pictures go.
            walk.abandon()
        }
        .onChange(of: tab?.url) { last, now in
            tuck.untuck()
            // A place on the start page tapped while typing: the typing was
            // for going somewhere, and it has gone.
            if last == nil, now != nil, typing.editing { typing.cancel() }
        }
        .onChange(of: typing.editing || browser.picking != nil || menuShown, initial: true) { _, busy in
            tuck.held = busy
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

    /// The page is under the veil: typing over a page, or over a start page
    /// once something is typed.
    private var veiled: Bool {
        typing.editing && (browser.active?.url != nil || !typing.text.isEmpty)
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
        guard !typing.editing, !showingTabs, !finding, !fieldKeyboardUp, covered != footInset else { return }
        covered = footInset
    }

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
        // Otherwise the colour behind the clock, or the page's own.
        guard tab.failure == nil, let light = tab.clockIsLight ?? tab.isLight else { return .default }
        return light ? .darkContent : .lightContent
    }

    private func bar(_ tab: Tab?) -> some View {
        let overview = barShowsTabs
        return GlassEffectContainer(spacing: Metrics.barGap) {
            if overview {
                overviewRow.padding(.bottom, Metrics.barLift)
            } else if typing.editing {
                let offers = typing.offers(in: browser)
                VStack(spacing: Metrics.barGap) {
                    if !offers.isEmpty {
                        SuggestionCard(offers: offers) {
                            typing.filling($0) != nil
                        } pick: {
                            typing.pick($0, in: browser)
                        } fill: {
                            typing.fill($0)
                        }
                        .transition(.scale(scale: 0.98, anchor: .bottom).combined(with: .opacity))
                    }
                    editorRow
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
                PageRow(tab: tab, tuck: tuck, walk: walk, browser: browser, width: barWidth, glass: glass) {
                    // Not while a walk lands, which would type over the tab
                    // it is leaving.
                    if !walk.walking { typing.start(over: tab) }
                } menu: {
                    openMenu()
                } lift: {
                    openTabs(tab)
                } tabs: {
                    tabsButton(tab)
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
        .tint(.primary)
        // Back, the pill and Tabs flow into +, the search and Done, and
        // back again, each piece of glass into the one in its place.
        .animation(Motion.glide, value: overview)
        // The pill becomes the field, and the field the pill, on the
        // keyboard's curve and in its time, so the two travel as one.
        .animation(Motion.keyboard(duration: keyboardTime), value: typing.editing)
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

    /// The tab overview's bar, in the same three pieces of glass: a new tab,
    /// the search through the cards (Return searches the web), and Done, or
    /// Cancel while searching.
    private var overviewRow: some View {
        HStack(spacing: Metrics.barGap) {
            Button {
                Feel.tick.play()
                // A new tab is to be typed in: the field and the keyboard up
                // at once.
                let tab = browser.newTab(private: showingPrivate)
                leaveTabs(to: nil)
                typing.start(over: tab)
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
            Button("New Tab", systemImage: "plus.square.on.square") {
                typing.start(over: browser.newTab())
            }
            Button("New Private Tab", systemImage: "eye.slash") {
                typing.start(over: browser.newTab(private: true))
            }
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
                    .putAway(closeMenu)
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

    /// The page in front shrinks into its card, in the deck, as the rest come
    /// in round it (CardDeck); with no page to show, the overview simply
    /// comes in.
    private func openTabs(_ tab: Tab?) {
        // Not while a walk lands: the page in front is about to change.
        guard !showingTabs, !opening, !walk.walking else { return }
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
}

/// How far the iPhone's bar has folded while the page is read, 0 open to 1
/// the site's name alone: moved by the page's scrolling itself (PageView),
/// a little at a time, and settling to the nearer end when the page stops.
@MainActor @Observable
final class BarTuck {
    private(set) var fold: CGFloat = 0 {
        didSet { if fold != oldValue { foldMoved?(fold, animating) } }
    }
    /// Told each time the fold moves, and whether it settles on its spring
    /// or follows the page: the blur under the bar (PageHost) follows it.
    /// Told the fold as it is at once, too.
    @ObservationIgnored var foldMoved: ((CGFloat, Bool) -> Void)? {
        didSet { foldMoved?(fold, false) }
    }
    @ObservationIgnored private var animating = false
    /// Typing, picking things to hide, or the page menu up: the bar stays
    /// open.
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

/// Back · the pill · Tabs, folding with the page (`BarTuck.fold`): the pill
/// closes in on the site's name and grows shorter, while Back and Tabs fade,
/// shrink and move out of its way. Laid out from the fold itself, which the
/// page's scrolling moves a little at a time, so every step between is
/// drawn. A finger swiping sideways on it walks to the next tab or the one before
/// (Walk); swiping up, it lifts the tabs.
private struct PageRow<Tabs: View>: View {
    let tab: Tab?
    let tuck: BarTuck
    let walk: Walk
    let browser: Browser
    /// The bar's width, between the gutters.
    let width: CGFloat
    let glass: Namespace.ID
    let edit: () -> Void
    let menu: () -> Void
    let lift: () -> Void
    @ViewBuilder let tabs: () -> Tabs
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Which way the finger on the bar set off; nil until it has.
    @State private var way: Way?
    /// How far the finger had come when its way was decided: a walk follows
    /// from there, so the page doesn't jump the slop at its first frame.
    @State private var setOffAt: CGFloat = 0
    /// Whether a finger is dragging on the bar: false again however the drag
    /// ends, even taken away by a menu or a sheet, which never says so to
    /// `onEnded`.
    @GestureState private var dragging = false
    /// How far the bar has risen with a finger swiping up, and whether the
    /// finger is past where letting go opens the tabs.
    @State private var risen: CGFloat = 0
    @State private var pastCommit = false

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
        let f = tuck.fold
        let between = Metrics.bar + Metrics.barGap
        let folded = min(width, AddressPill.foldedNameWidth(tab, at: typeSize) + Metrics.pillFoldedRoom)
        let inset = between + ((width - folded) / 2 - between) * f
        let heading = walk.heading
        ZStack(alignment: .bottom) {
            // Folded, the bar is small: a tap anywhere about it opens it
            // again, and a hold opens it with the page menu.
            if f > 0.5 {
                Color.clear
                    .contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: Tokens.Motion.hold, perform: menu)
                    .onTapGesture { tuck.show() }
                    .accessibilityHidden(true)
            }
            AddressPill(tab: tab, height: Metrics.bar - (Metrics.bar - Metrics.barFolded) * f, fold: f,
                        heading: heading, steps: steps) {
                if f > 0.5 { tuck.show() } else { edit() }
            } hold: {
                menu()
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("address", in: glass)
            .padding(.horizontal, inset)
            .animation(Motion.quick, value: heading)
            // Gone, not only clear, once folded half way: a clear button
            // kept its glass, and its taps.
            if f < 0.5 {
                HStack(spacing: 0) {
                    BackButton(tab: tab)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .glassEffectID("navigation", in: glass)
                        .offset(x: -Metrics.foldSlide * f)
                    Spacer(minLength: 0)
                    tabs()
                        .glassEffect(.regular.interactive(), in: .circle)
                        .glassEffectID("tabs", in: glass)
                        .offset(x: Metrics.foldSlide * f)
                }
                .opacity(Double(1 - 2 * f))
                .scaleEffect(1 - 0.12 * f, anchor: .bottom)
            }
        }
        .frame(height: Metrics.bar, alignment: .bottom)
        .padding(.bottom, Metrics.barLift - (Metrics.barLift - Metrics.barLiftFolded) * f)
        .offset(y: -risen)
        // Beside the pill's own tap and hold, beginning only past their own
        // slop: one gesture for the whole bar, its way decided by the
        // finger's first points.
        .simultaneousGesture(drag)
        .onChange(of: dragging) { _, now in
            // Ended without `onEnded`: the touch taken away mid-drag.
            if !now, way != nil { abandonDrag() }
        }
        // Taken away itself mid-drag (typing, the tabs): neither of those
        // comes then.
        .onDisappear { if way != nil { abandonDrag() } }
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
                case .lift: rise(-moved.height)
                case .neither, nil: break
                }
            }
            .onEnded { value in
                switch way {
                case .walk: walk.end(speed: value.velocity.width, width: screen)
                case .lift: lifted(-value.translation.height, speed: -value.velocity.height)
                case .neither, nil: break
                }
                way = nil
            }
    }

    /// The drag taken away before it ended: a walk springs back, the bar
    /// settles.
    private func abandonDrag() {
        if way == .walk { walk.cancel() }
        withAnimation(Motion.settle) { risen = 0 }
        pastCommit = false
        way = nil
    }

    /// One gesture, one way: whichever the finger set off in. Sideways
    /// walks, the bar opening first if it was folded; up lifts the tabs;
    /// down does nothing.
    private func setOff(_ moved: CGSize) -> Way {
        // Not with the page menu up, or typing: a finger that held for the
        // menu and moves on is the menu's, not a walk's or the tabs'.
        guard !tuck.held else { return .neither }
        if abs(moved.width) > abs(moved.height) {
            guard walk.begin(in: browser) else { return .neither }
            tuck.untuck()
            return .walk
        }
        guard moved.height < 0 else { return .neither }
        Feel.cross.prepare()
        return .lift
    }

    /// The bar rising a little with a finger swiping up, giving less the
    /// further it goes, and felt as it passes where letting go opens the
    /// tabs.
    private func rise(_ up: CGFloat) {
        let past = up > Metrics.liftTravel * Metrics.liftCommit
        if past != pastCommit {
            Feel.cross.play()
            pastCommit = past
        }
        risen = Metrics.liftRise * (1 - exp(-max(0, up) / Metrics.liftRiseScale))
    }

    /// Let go: the tabs come up if the finger was still going up fast, or,
    /// at rest, had come far enough; the bar settles back either way.
    private func lifted(_ up: CGFloat, speed: CGFloat) {
        let opens = (speed > Metrics.liftFlick && up > Metrics.liftFloor)
            || (speed >= -Metrics.liftFlick && up > Metrics.liftTravel * Metrics.liftCommit)
        withAnimation(Motion.settle) { risen = 0 }
        pastCommit = false
        if opens { lift() }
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

extension View {
    /// Something over the page put away by a tap on it, or by a finger
    /// setting off to scroll the page beneath: the page menu's backdrop, the
    /// veil while typing.
    func putAway(_ action: @escaping () -> Void) -> some View {
        onTapGesture(perform: action)
            .simultaneousGesture(DragGesture(minimumDistance: Metrics.barSlop).onChanged { _ in action() })
    }
}
