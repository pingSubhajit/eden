import EdenCore
import SwiftUI

/// iPad: the Mac's window, for a finger. The tabs are down a column at the
/// side, on the space's own colour, with the address at its head, and the
/// page is a card beside them. Put away, the column leaves the page the
/// whole screen, and a pill at its foot names the site and brings it back.
struct PadBrowser: View {
    let browser: Browser
    @State private var column = ColumnState()
    @State private var typing = Typing()
    @FocusState private var focused: Bool
    /// The field was raised by the address in the column, and stands there.
    @State private var overAddress = false
    @State private var sheet: BrowserSheet?
    @State private var tuck = BarTuck()
    /// How wide the column's edge is being pulled, until it is let go.
    @State private var pulled: CGFloat?
    @Environment(\.colorScheme) private var scheme

    /// As the Mac's: from the window's edges to the page's card, and how
    /// round it is.
    private static let cardGap: CGFloat = 8
    private static let cardRadius: CGFloat = 10
    /// Under the column's foot.
    private static let columnFoot: CGFloat = 4

    private var hidden: Bool { browser.settings.phone.columnHidden }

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
            chrome(insets: insets, width: width)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .ignoresSafeArea()
        }
        // The page's own fields bring the keyboard over it, as WebKit has
        // it. Nothing here moves for either keyboard but the field.
        .ignoresSafeArea(.keyboard)
        .overlay { front }
        .background(StatusBarStyle(style: statusBar))
        .modifier(TabRename(tab: $column.renaming))
        .pinQuestions($column.asking, browser: browser)
        .groupQuestions($column.askingGroup, browser: browser)
        .modifier(BrowserKeys(browser: browser, typing: typing, toggleColumn: { hide(!hidden) }) {
            browser.dropPeek()
            sheet = nil
            overAddress = false
        })
        .sheet(item: $sheet) { BrowserSheets(which: $0, browser: browser) }
        .onChange(of: typing.editing) { _, editing in
            focused = editing
            guard !editing else { return }
            overAddress = false
            // Given up before it had anywhere to go: back to the page it was
            // typed over.
            if browser.underDraft != nil, let draft = browser.draft { browser.close(draft) }
        }
        .onChange(of: focused) { _, now in
            if now { typing.focused() } else if typing.editing { typing.cancel() }
        }
        .onChange(of: browser.activeID) { tuck.untuck() }
        .onChange(of: shown?.url) { tuck.untuck() }
        .onChange(of: typing.editing || browser.picking != nil || !browser.settings.phone.collapseBar, initial: true) { _, busy in
            tuck.held = busy
        }
    }

    // MARK: - the window

    private func chrome(insets: EdgeInsets, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            PadGround(browser: browser, column: column)
            PadColumn(browser: browser, column: column, tab: shown, composing: composing, sheet: $sheet) {
                overAddress = true
                typing.start(over: browser.active)
            } newTab: {
                newTab(private: $0)
            } hide: {
                hide(true)
            }
            .frame(width: width)
            .padding(.top, insets.top)
            .padding(.bottom, Self.columnFoot)
            .offset(x: hidden ? -width - Self.cardGap : 0)
            // Still there, out of sight, so it comes back as it was left.
            .allowsHitTesting(!hidden)
            .accessibilityHidden(hidden)
            .environment(\.colorScheme, isPrivate ? .dark : scheme)

            page(insets: insets)
                .padding(hidden ? EdgeInsets()
                    : EdgeInsets(top: insets.top, leading: width, bottom: Self.cardGap, trailing: Self.cardGap))

            if hidden {
                PadPill(browser: browser, tab: shown, tuck: tuck, sheet: $sheet) {
                    hide(false)
                } type: {
                    typing.start(over: browser.active)
                } newTab: {
                    newTab(private: $0)
                }
                .padding(.bottom, insets.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .opacity(typing.editing || browser.picking != nil ? 0 : 1)
                .allowsHitTesting(!typing.editing && browser.picking == nil)
                .animation(Motion.quick, value: typing.editing)
                .transition(.offset(y: Metrics.bar * 2).combined(with: .opacity))
            } else {
                ColumnGrip(width: width) { pulled = $0 } done: {
                    if let pulled { browser.settings.phone.columnWidth = Double(pulled) }
                    pulled = nil
                } reset: {
                    withAnimation(Motion.glide) { browser.settings.phone.columnWidth = nil }
                }
                .padding(.top, insets.top)
                .environment(\.greys, isPrivate ? .plain : .on(SpaceWash(browser.space)))
                .environment(\.colorScheme, isPrivate ? .dark : scheme)
            }
        }
    }

    private var isPrivate: Bool { browser.active?.isPrivate == true }

    /// The page: a card beside the column, or without it the whole window,
    /// running up under the clock and down under the pill as on the iPhone.
    private func page(insets: EdgeInsets) -> some View {
        let tab = shown
        let shape = RoundedRectangle(cornerRadius: hidden ? 0 : Self.cardRadius, style: .continuous)
        let foot = Metrics.foot(safe: insets.bottom)
        // The column makes room for a window's own buttons itself. Without
        // it they are over the page.
        let top = insets.top + browser.windowButtons
        return TabContent(browser: browser, tab: tab, searching: typing.searching, type: hidden ? nil : {
            overAddress = false
            typing.start(over: browser.active)
        })
            .environment(\.pageTop, hidden ? top : 0)
            .environment(\.pageCovered, hidden && browser.picking == nil ? foot : 0)
            .environment(\.footNow, hidden ? foot : 0)
            .environment(\.barTuck, hidden ? tuck : nil)
            .safeAreaPadding(.top, hidden && (tab?.url == nil || tab?.failure != nil) ? top : 0)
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
                         address: CGRect(x: ColumnLook.gutter, y: ColumnLook.head, width: width - ColumnLook.gutter * 2,
                                         height: ColumnLook.address),
                         card: card)
                    .transition(transition)
            }
            ToastHost(browser.toasts, top: 10)
                .frame(width: card.width)
                .offset(x: card.minX)
        }
        .animation(.easeOut(duration: 0.12), value: typing.editing)
    }

    /// Out of the column's address as if that itself grew; over the page
    /// there almost at once, too soon to wait for.
    private var transition: AnyTransition {
        guard place == .address, !Motion.reduced else { return .opacity }
        return .scale(scale: 0.97, anchor: .topLeading).combined(with: .opacity)
    }

    private var place: PadField.Place {
        if hidden { return .page }
        return overAddress || browser.active?.url != nil ? .address : .page
    }

    // MARK: - what is done to it

    private func newTab(private isPrivate: Bool) {
        overAddress = false
        browser.newTab(private: isPrivate)
        typing.start(over: browser.active)
    }

    private func hide(_ away: Bool) {
        guard away != hidden else { return }
        tuck.untuck()
        withAnimation(Motion.land) { browser.settings.phone.columnHidden = away }
    }

    /// Over the column's ground, the appearance's own; over a page running
    /// up under the clock, what can be read on that page.
    private var statusBar: UIStatusBarStyle {
        guard sheet == nil else { return .default }
        guard hidden else { return isPrivate ? .lightContent : .default }
        guard let tab = shown else { return .default }
        guard tab.url != nil else { return tab.isPrivate ? .lightContent : .default }
        return tab.clockIsLight.map { $0 ? .darkContent : .lightContent } ?? .default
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

/// With the column away: over the page's foot, the way to bring it back,
/// Back, the site's name and the page's menu. Reading on down the page folds
/// it to the name, as on the iPhone.
private struct PadPill: View {
    let browser: Browser
    let tab: Tab?
    let tuck: BarTuck
    @Binding var sheet: BrowserSheet?
    let show: () -> Void
    let type: () -> Void
    let newTab: (_ private: Bool) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The address, open.
    private static let width: CGFloat = 300

    var body: some View {
        FoldingRow(animatableData: tuck.fold) { row(at: $0) }
            .tint(Palette.ink)
            .environment(\.colorScheme, barScheme)
            .chromeText()
    }

    private func row(at fold: CGFloat) -> some View {
        let name = fold > 0 ? AddressPill.foldedNameWidth(tab, at: typeSize) + Metrics.pillFoldedRoom : Self.width
        let height = Metrics.bar - (Metrics.bar - Metrics.barFolded) * fold
        return GlassEffectContainer(spacing: Metrics.barGap) {
            HStack(spacing: Metrics.barGap * (1 - fold)) {
                piece(fold, height: height) {
                    Button("Show Sidebar", systemImage: "sidebar.leading", action: show)
                        .accessibilityIdentifier("show-column")
                }
                piece(fold, height: height) { TravelButton(tab: tab, way: .back) }
                AddressPill(tab: tab, height: height, fold: fold) {
                    if fold > 0.5 { tuck.show() } else { type() }
                }
                .frame(width: Self.width + (name - Self.width) * fold)
                // Or VoiceOver goes on taking it to be as wide as the row
                // was open, and taps beside it.
                .accessibilityElement(children: .contain)
                .glassEffect(.regular, in: .capsule)
                piece(fold, height: height, end: .trailing) { BrowserMenu(browser: browser, tab: tab, sheet: $sheet, newTab: newTab) }
            }
        }
        .frame(height: Metrics.bar, alignment: .bottom)
        .padding(.bottom, Metrics.barLift - (Metrics.barLift - Metrics.barLiftFolded) * fold)
    }

    /// One of the round pieces, its glass running into the name's as the bar
    /// folds. Its button goes as its symbol does, so it takes no tap or
    /// VoiceOver focus unseen.
    private func piece(_ fold: CGFloat, height: CGFloat, end: Alignment = .leading, @ViewBuilder _ content: () -> some View) -> some View {
        ZStack {
            if fold < 0.5 {
                content()
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.medium))
                    .buttonStyle(.plain)
                    .frame(width: Metrics.bar, height: Metrics.bar)
                    .contentShape(Circle())
                    .scaleEffect(height / Metrics.bar)
                    .opacity(1 - fold * 2)
            }
        }
        .frame(width: height, height: height)
        .glassEffect(.regular.interactive(), in: .circle)
        // Whole all the way, taking less and less room, until it lies in
        // the pill's own round end.
        .frame(width: height * (1 - fold), alignment: end)
    }

    /// The page's own lightness, so its glass and words stand out from it.
    private var barScheme: ColorScheme {
        guard let tab else { return scheme }
        if tab.isPrivate { return .dark }
        guard tab.url != nil, tab.failure == nil, let light = tab.isLight else { return scheme }
        return light ? .light : .dark
    }
}
