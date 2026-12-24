import EdenCore
import SwiftUI

/// iPad: the Mac's window, for a finger. The tabs are down a column at the
/// side, on the space's own colour, with the address at its head, and the
/// page is a card beside them. Put away, the column leaves the page the
/// whole screen, and a bar at its foot names the site. The bar's glass grows
/// into the column over the page, until a page is chosen, or it is kept
/// open beside it.
struct PadBrowser: View {
    let browser: Browser
    @State private var column = ColumnState()
    @Binding private var spaceEditor: SidebarEditor?
    @State private var typing = Typing(hasSidebar: true)
    @FocusState private var focused: Bool
    /// The field was raised by the address in the column, and stands there.
    @State private var overAddress = false
    @State private var sheet: BrowserSheet?
    @State private var tuck = BarTuck()
    /// How wide the column's edge is being pulled, until it is let go.
    @State private var pulled: CGFloat?
    /// Put away, the column is up over the page for now.
    @State private var over = false
    /// Where the glass is between the bar and the column (ColumnMorph).
    @State private var shape: ColumnShape
    @Environment(\.colorScheme) private var scheme

    init(browser: Browser, spaceEditor: Binding<SidebarEditor?>) {
        self.browser = browser
        _spaceEditor = spaceEditor
        _shape = State(initialValue: browser.settings.phone.columnHidden ? .away : .beside)
    }

    /// As the Mac's: from the window's edges to the page's card, and how
    /// round it is.
    private static let cardGap: CGFloat = 8
    private static let cardRadius: CGFloat = 10
    /// Under the column's foot.
    private static let columnFoot: CGFloat = 4

    private enum Standing { case beside, over, away }

    private var hidden: Bool { browser.settings.phone.columnHidden }
    private var standing: Standing { !hidden ? .beside : over ? .over : .away }

    /// The page in sight: the one a new address is typed over, until there
    /// is somewhere for it to go.
    private var shown: Tab? { typing.editing ? browser.underDraft ?? browser.active : browser.active }

    private var composing: Bool { typing.editing && browser.active?.url == nil }

    var body: some View {
        GeometryReader { window in
            let insets = window.safeAreaInsets
            let size = CGSize(width: window.size.width + insets.leading + insets.trailing,
                              height: window.size.height + insets.top + insets.bottom)
            let width = ColumnLook.width(pulled ?? browser.settings.phone.columnWidth.map { CGFloat($0) }, in: size.width)
            chrome(insets: insets, width: width, size: size)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .ignoresSafeArea()
        }
        // The page's own fields bring the keyboard over it, as WebKit has
        // it. Nothing here moves for either keyboard but the field.
        .ignoresSafeArea(.keyboard)
        .overlay { front }
        .background(StatusBarStyle(style: statusBar))
        .modifier(TabRename(tab: $column.renaming))
        .deletePinQuestion($column.deletingPin, browser: browser)
        .pinQuestions($column.asking, browser: browser)
        .groupQuestions($column.askingGroup, browser: browser)
        .modifier(BrowserKeys(browser: browser, typing: typing, sheet: $sheet, column: column,
                              sidebarSpace: { action in
                                  if standing == .away { stand(.over) }
                                  if action == .newSpace {
                                      withAnimation(Motion.glide) { spaceEditor = SidebarEditor(space: nil) }
                                  } else {
                                      column.showingSpaces = true
                                  }
                              }, editingSpace: spaceEditor != nil,
                              toggleColumn: { stand(hidden ? .beside : .away) }) {
            browser.dropPeek()
            sheet = nil
            overAddress = false
            if standing == .over { stand(.away) }
        })
        .sheet(item: $sheet) { BrowserSheets(which: $0, browser: browser) }
        .environment(\.sidebarEditor, $spaceEditor.animation(Motion.glide))
        .onChange(of: typing.sidebarAction) { _, action in
            guard let action else { return }
            typing.sidebarAction = nil
            switch action {
            case .toggle: stand(hidden ? .beside : .away)
            case .rename(let id):
                if let tab = browser.active, tab.id == id { column.renaming = tab }
            case .group(let id):
                if let tab = browser.active, tab.id == id { column.askingGroup = .new(holding: [tab]) }
            }
        }
        .onChange(of: spaceEditor?.id) {
            guard spaceEditor != nil else { return }
            sheet = nil
            typing.cancel()
            if standing == .away { stand(.over) }
        }
        .onChange(of: browser.settings.usesSpaces) { if !browser.settings.usesSpaces { closeSpaceEditor() } }
        .onChange(of: browser.switchableSpaces.map(\.id)) {
            if let space = spaceEditor?.space, !browser.switchableSpaces.contains(where: { $0.id == space.id }) { closeSpaceEditor() }
        }
        .onChange(of: typing.editing) { _, editing in
            focused = editing
            guard !editing else {
                // Typed over the page, with nothing in its way.
                if standing == .over, !overAddress { stand(.away) }
                return
            }
            overAddress = false
            if standing == .over, typing.went { stand(.away) }
            // Given up before it had anywhere to go: back to the page it was
            // typed over.
            if browser.underDraft != nil, let draft = browser.draft { browser.close(draft) }
        }
        .onChange(of: focused) { _, now in typing.focus(now) }
        .onChange(of: column.picks) { if standing == .over { stand(.away) } }
        .onChange(of: browser.activeID) { tuck.untuck() }
        .onChange(of: shown?.url) { tuck.untuck() }
        .onChange(of: typing.editing || browser.picking != nil || !browser.settings.phone.collapseBar, initial: true) { _, busy in
            tuck.held = busy
        }
    }

    private func closeSpaceEditor() {
        withAnimation(Motion.glide) { spaceEditor = nil }
    }

    // MARK: - the window

    private func chrome(insets: EdgeInsets, width: CGFloat, size: CGSize) -> some View {
        let stage = ColumnStage(window: size, bottom: insets.bottom, column: width)
        let columnScheme: ColorScheme = isPrivate ? .dark : scheme
        return ZStack(alignment: .topLeading) {
            PadGround(browser: browser, column: column)
            page(insets: insets)
                .padding(hidden ? EdgeInsets()
                    : EdgeInsets(top: 0, leading: width, bottom: Self.cardGap, trailing: Self.cardGap))
                .accessibilityHidden(standing == .over)
            backdrop
                .opacity(standing == .over ? 1 : 0)
                .allowsHitTesting(standing == .over)
                .accessibilityHidden(standing != .over)
            PadBar(browser: browser, tab: shown, tuck: tuck, shape: shape, stage: stage, isBar: standing == .away,
                   columnScheme: columnScheme, sheet: $sheet) {
                stand(.over)
            } type: {
                typing.start(over: browser.active)
            } newTab: {
                newTab(private: $0)
            }
            .opacity(standing == .away && (typing.editing || browser.picking != nil) ? 0 : 1)
            .allowsHitTesting(standing == .away && !typing.editing && browser.picking == nil)
            .accessibilityHidden(standing != .away || typing.editing || browser.picking != nil)
            .animation(Motion.quick, value: typing.editing)

            Group {
                PadGround(browser: browser, column: column)
                    .onColumnGlass(shape, stage: stage, as: .ground)
                    .allowsHitTesting(false)
                PadColumn(browser: browser, column: column, tab: shown, composing: composing, over: hidden,
                          visible: standing != .away, sheet: $sheet) {
                    overAddress = true
                    typing.start(over: browser.active)
                } newTab: {
                    newTab(private: $0)
                } keep: {
                    stand(.beside)
                } hide: {
                    stand(.away)
                }
                .frame(width: width)
                .padding(.top, insets.top)
                .padding(.bottom, Self.columnFoot)
                // Keep the tab list mounted so Cancel returns to the same scroll position.
                .offset(x: spaceEditor == nil || Motion.reduced ? 0 : -width)
                .opacity(spaceEditor == nil || !Motion.reduced ? 1 : 0)
                .accessibilityHidden(spaceEditor != nil)
                .allowsHitTesting(spaceEditor == nil)
                .overlay {
                    if let editor = spaceEditor {
                        SpaceForm(browser: browser, editing: editor.space, sidebarTop: insets.top,
                                  closeSidebarEditor: closeSpaceEditor) {}
                            .id(editor.id)
                            .transition(Motion.reduced ? .opacity : .move(edge: .trailing))
                    }
                }
                .clipped()
                .onColumnGlass(shape, stage: stage, as: .rows)
                // Still there, out of sight, so it comes back as it was left.
                .allowsHitTesting(standing != .away)
                // Over the page it isn't marked modal: VoiceOver would then
                // miss the notices and the way out, which are beside it. The
                // page and the bar behind are hidden one by one instead.
                .accessibilityHidden(standing == .away)
                .accessibilityAction(.escape) {
                    if spaceEditor != nil { closeSpaceEditor() }
                    else if standing == .over { stand(.away) }
                }
            }
            .environment(\.colorScheme, columnScheme)

            if standing == .beside {
                ColumnGrip(width: width) { pulled = $0 } done: {
                    if let pulled { browser.settings.phone.columnWidth = Double(pulled) }
                    pulled = nil
                } reset: {
                    withAnimation(Motion.glide) { browser.settings.phone.columnWidth = nil }
                }
                .padding(.top, insets.top)
                .environment(\.greys, .on(SpaceWash(browser.space), isPrivate: isPrivate))
                .environment(\.colorScheme, columnScheme)
                .transition(.opacity)
            }
        }
    }

    /// The page under a column that is over it: dimmed, and a tap on it, or
    /// Escape, puts the column away.
    private var backdrop: some View {
        Button { stand(.away) } label: {
            Color.black.opacity(scheme == .dark ? 0.36 : 0.16).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(standing == .over && spaceEditor == nil ? .cancelAction : nil)
        .accessibilityLabel("Close Sidebar")
        .accessibilityIdentifier("close-column")
    }

    private var isPrivate: Bool { browser.active?.isPrivate == true }

    /// The page: a card beside the column, or without it the whole window,
    /// running up under the clock and down under the bar as on the iPhone.
    /// The card starts below the clock, but the page itself is under it all
    /// the same, out of sight: it has the clock's room at its own top either
    /// way, so nothing on it moves as the one becomes the other.
    private func page(insets: EdgeInsets) -> some View {
        let tab = shown
        let shape = PageCard(top: hidden ? 0 : insets.top, corner: hidden ? 0 : Self.cardRadius)
        let foot = Metrics.foot(safe: insets.bottom)
        // The column makes room for a window's own buttons itself. Without
        // it they are over the page.
        let top = insets.top + (hidden ? browser.windowButtons : 0)
        // When typing over an empty page the dialog owns the cards.
        // Don't leave a second set visible behind it.
        let coverStart = typing.searching || (composing && place == .page && !isPrivate)
        return TabContent(browser: browser, tab: tab, searching: coverStart, type: hidden ? nil : {
            overAddress = false
            typing.start(over: browser.active)
        })
            .environment(\.startPageInFront, standing != .over && sheet == nil && !typing.editing)
            .environment(\.pageTop, top)
            .environment(\.pageCovered, hidden && browser.picking == nil ? foot : 0)
            .environment(\.footNow, hidden ? foot : 0)
            .environment(\.barTuck, hidden ? tuck : nil)
            // In a card, inset the stack itself so the toolbar comes with it.
            .padding(.top, standing == .beside && tab?.historyPage != nil ? 12 : 0)
            .safeAreaPadding(.top, tab?.url == nil || tab?.failure != nil ? top : 0)
            // Below the page, never over what is to be tapped.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if browser.picking != nil { HidingBar(browser: browser).padding(.bottom, hidden ? insets.bottom : 0) }
            }
            .clipShape(shape)
            .background { shape.fill(Palette.ground).shadow(color: .black.opacity(hidden ? 0 : 0.07), radius: 6, y: 1) }
            .overlay { shape.strokeBorder(Color.primary.opacity(hidden ? 0 : 0.08), lineWidth: 1).allowsHitTesting(false) }
    }

    /// Over everything: what is being typed, moving clear of the keyboard as
    /// nothing else does, and the notices, at the head of the page.
    private var front: some View {
        GeometryReader { room in
            let width = ColumnLook.width(browser.settings.phone.columnWidth.map { CGFloat($0) }, in: room.size.width)
            let left = hidden ? 0 : width
            // The page's own height, the keyboard over it or not.
            let card = CGRect(x: left, y: 0, width: room.size.width - left - (hidden ? 0 : Self.cardGap),
                              height: room.size.height + room.safeAreaInsets.bottom - (hidden ? 0 : Self.cardGap))
            if typing.editing {
                PadField(browser: browser, typing: typing, focus: $focused, place: place,
                         address: CGRect(x: ColumnLook.gutter + (hidden ? ColumnStage.margin : 0), y: ColumnLook.head,
                                         width: width - ColumnLook.gutter * 2, height: ColumnLook.address),
                         card: card)
                    .transition(transition)
            }
            ToastHost(browser.toasts, top: 10)
                .frame(width: card.width)
                .offset(x: card.minX)
        }
        // Typing keeps VoiceOver from all that is behind. Marked here rather
        // than on the field, so it still reaches a notice beside it.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(typing.editing ? .isModal : [])
        .animation(.easeOut(duration: 0.12), value: typing.editing)
    }

    /// Out of the column's address as if that itself grew; over the page
    /// there almost at once, too soon to wait for.
    private var transition: AnyTransition {
        guard place == .address, !Motion.reduced else { return .opacity }
        return .scale(scale: 0.97, anchor: .topLeading).combined(with: .opacity)
    }

    private var place: PadField.Place {
        if hidden { return standing == .over && overAddress ? .address : .page }
        return overAddress || browser.active?.url != nil ? .address : .page
    }

    // MARK: - what is done to it

    private func newTab(private isPrivate: Bool) {
        overAddress = false
        if standing == .over { stand(.away) }
        browser.newTab(private: isPrivate)
        typing.start(over: browser.active)
    }

    /// Beside the page and over it, the column is where it is: only the page
    /// moves, and the glass goes. From the bar and back to it, the glass
    /// goes the whole way (ColumnMorph): to the side first and then up, and
    /// down first and then back.
    private func stand(_ now: Standing) {
        let was = standing
        guard now != was else { return }
        if now == .away { closeSpaceEditor() }
        tuck.untuck()
        withAnimation(Motion.land) {
            browser.settings.phone.columnHidden = now != .beside
            over = now == .over
            shape.beside = now == .beside ? 1 : 0
        }
        guard was == .away || now == .away else { return }
        let opens = was == .away
        withAnimation(Motion.columnSlide(opening: opens)) { shape.across = opens ? 1 : 0 }
        withAnimation(Motion.columnGrow(opening: opens)) { shape.up = opens ? 1 : 0 }
    }

    /// Over the column's ground, the appearance's own; over a page running
    /// up under the clock, what can be read on that page. The clock is on the
    /// column over the page too, where the system left to itself would go by
    /// the page behind them.
    private var statusBar: UIStatusBarStyle {
        guard sheet == nil else { return .default }
        if shown?.historyPage != nil { return scheme == .dark ? .lightContent : .darkContent }
        if standing == .over { return isPrivate || scheme == .dark ? .lightContent : .darkContent }
        guard standing == .away else { return isPrivate ? .lightContent : .default }
        guard let tab = shown else { return .default }
        guard tab.url != nil else { return tab.isPrivate ? .lightContent : .default }
        return tab.clockIsLight.map { $0 ? .darkContent : .lightContent } ?? .default
    }
}

/// The page's card in the room it is given: from `top` down, the rest of it
/// out of sight.
private struct PageCard: InsettableShape {
    var top: CGFloat
    var corner: CGFloat
    var inset: CGFloat = 0

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, corner) }
        set { (top, corner) = (newValue.first, newValue.second) }
    }

    nonisolated func path(in room: CGRect) -> Path {
        let card = CGRect(x: room.minX, y: room.minY + top, width: room.width, height: max(0, room.height - top))
            .insetBy(dx: inset, dy: inset)
        return Path(roundedRect: card, cornerRadius: max(0, corner - inset), style: .continuous)
    }

    nonisolated func inset(by amount: CGFloat) -> PageCard {
        PageCard(top: top, corner: corner, inset: inset + amount)
    }
}

/// The column's edge, pulled to make it wider or narrower: a small mark to
/// take hold of, clearer under the pointer. Two taps put it back.
private struct ColumnGrip: View {
    let width: CGFloat
    let pull: (CGFloat) -> Void
    let done: () -> Void
    let reset: () -> Void
    /// How wide it was when it was taken hold of.
    @State private var from: CGFloat?
    @State private var hovering = false
    @Environment(\.greys) private var greys

    /// Between the rows' ends and the page.
    private static let room: CGFloat = 14

    var body: some View {
        Capsule()
            .fill(greys.muted)
            .frame(width: 4, height: from == nil ? 34 : 46)
            .opacity(from != nil || hovering ? 0.8 : 0.28)
            .frame(width: Self.room)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    let start = from ?? width
                    if from == nil { from = start }
                    pull(start + value.translation.width)
                }
                .onEnded { _ in
                    from = nil
                    done()
                })
            .onTapGesture(count: 2, perform: reset)
            .animation(Motion.quick, value: hovering)
            .animation(Motion.quick, value: from == nil)
            .offset(x: width - Self.room / 2 - 3)
            .accessibilityElement()
            .accessibilityLabel("Sidebar Width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { way in
                pull(width + (way == .increment ? 20 : -20))
                done()
            }
    }
}

/// The glass that is the bar at the page's foot with the column away: the
/// way to bring it back, Back, the site's name and the page's menu. Reading
/// on down the page folds it to the name, as on the iPhone. Opened, the
/// name's glass goes on to be the column's (ColumnMorph), and the rest runs
/// into it.
private struct PadBar: View {
    let browser: Browser
    let tab: Tab?
    let tuck: BarTuck
    let shape: ColumnShape
    let stage: ColumnStage
    /// The bar, and not the column or on its way to it.
    let isBar: Bool
    let columnScheme: ColorScheme
    @Binding var sheet: BrowserSheet?
    let show: () -> Void
    let type: () -> Void
    let newTab: (_ private: Bool) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        var stage = stage
        stage.name = AddressPill.foldedNameWidth(tab, at: typeSize) + Metrics.pillFoldedRoom
        return ColumnSteps(shape: shape) { shape in
            FoldingRow(animatableData: tuck.fold) { fold in
                Group {
                    if Motion.reduced {
                        row(.away, fold: fold, stage: stage).opacity(1 - shape.up)
                        row(shape.settled, fold: fold, stage: stage).opacity(shape.up)
                    } else {
                        row(shape, fold: fold, stage: stage)
                    }
                }
            }
        }
        .tint(Palette.ink)
        .environment(\.colorScheme, isBar ? barScheme : columnScheme)
        .chromeText()
    }

    @ViewBuilder private func row(_ shape: ColumnShape, fold: CGFloat, stage: ColumnStage) -> some View {
        // Beside the page the column has no glass.
        if shape.beside < 1 {
            let glass = stage.glass(shape, fold: fold), address = stage.address(fold), shown = shape.barShown
            GlassEffectContainer(spacing: Metrics.barGap) {
                ZStack(alignment: .topLeading) {
                    if shown > 0 {
                        pieces(shown, fold: fold, address: address, glass: glass)
                    }
                    ZStack(alignment: .bottom) {
                        Color.clear
                        if shown > 0 {
                            AddressPill(tab: tab, height: address.height, fold: fold) {
                                if fold > 0.5 { tuck.show() } else { type() }
                            }
                            .frame(width: address.width)
                            // Or VoiceOver goes on taking it to be as wide as
                            // the row was open, and taps beside it.
                            .accessibilityElement(children: .contain)
                            .modifier(Leaving(shown: shown))
                        }
                    }
                    .frame(width: glass.width, height: glass.height)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: stage.corner(shape, fold: fold), style: .continuous))
                    .offset(x: glass.minX, y: glass.minY)
                }
                .frame(width: stage.window.width, height: stage.window.height, alignment: .topLeading)
            }
        }
    }

    /// The round pieces either side of the address. As it goes they run into
    /// the near end of its glass, wherever that has got to.
    private func pieces(_ shown: CGFloat, fold: CGFloat, address: CGRect, glass: CGRect) -> some View {
        let height = address.height, room = height * (1 - fold), gap = ColumnStage.gap(fold)
        let first = address.minX - (room + gap) * 2
        func from(_ end: CGFloat, to x: CGFloat, _ shown: CGFloat) -> CGFloat { end + (x - end) * shown }
        // The trailing pair waits for the address to have its place, or it would
        // cross the words in it.
        let late = max(0, shown * 2 - 1)
        return ZStack(alignment: .topLeading) {
            piece(fold, height: height, shown: shown) {
                Button(action: show) {
                    // All of the glass takes the tap, not the symbol alone.
                    Label("Show Sidebar", systemImage: "sidebar.leading")
                        .labelStyle(.iconOnly)
                        .frame(width: Metrics.bar, height: Metrics.bar)
                        .contentShape(Circle())
                }
                .accessibilityIdentifier("show-column")
            }
            // Or once the bar has been hidden from VoiceOver and is back, it
            // takes this to reach over the address, and taps there.
            .accessibilityElement(children: .contain)
            .offset(x: from(glass.minX, to: first, shown))
            piece(fold, height: height, shown: shown) { TravelButton(tab: tab, way: .back) }
                .offset(x: from(glass.minX, to: first + room + gap, shown))
            // Its slot shrinks toward its far side, so it runs into the
            // address's round end from there.
            let end = address.maxX + gap + room - height
            piece(fold, height: height, shown: late) {
                BarNewTab(isPrivate: tab?.isPrivate == true, open: newTab)
            }
            .offset(x: from(glass.maxX - height, to: end, late))
            piece(fold, height: height, shown: late) {
                BrowserMenu(browser: browser, tab: tab, sheet: $sheet, newTab: newTab)
            }
            .offset(x: from(glass.maxX - height, to: end + room + gap, late))
        }
        .offset(y: address.minY)
    }

    /// One of the round pieces, its glass running into the name's as the bar
    /// folds. Its button goes as its symbol does, so it takes no tap or
    /// VoiceOver focus unseen.
    private func piece(_ fold: CGFloat, height: CGFloat, shown: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        ZStack {
            if fold < 0.5 {
                content()
                    .font(.title3.weight(.medium))
                    .buttonStyle(.plain)
                    .scaleEffect(height / Metrics.bar)
                    .opacity(1 - fold * 2)
                    .modifier(Leaving(shown: shown))
            }
        }
        .frame(width: height, height: height)
        .glassEffect(.regular.interactive(), in: .circle)
        // Smaller the further into the address's glass it is, where it would
        // show through as a second piece.
        .scaleEffect(max(0.01, shown))
    }

    /// The bar's words and symbols going out of focus as its glass leaves.
    private struct Leaving: ViewModifier {
        let shown: CGFloat

        func body(content: Content) -> some View {
            content.blur(radius: (1 - shown) * 8).opacity(shown)
        }
    }

    /// The page's own lightness, so its glass and words stand out from it.
    private var barScheme: ColorScheme {
        guard let tab else { return scheme }
        if tab.isPrivate { return .dark }
        guard tab.url != nil, tab.failure == nil, let light = tab.isLight else { return scheme }
        return light ? .light : .dark
    }
}
