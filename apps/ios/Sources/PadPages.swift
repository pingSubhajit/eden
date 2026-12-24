import EdenCore
import SwiftUI

// The iPad's pages: one, a card beside the column or the whole window
// without it, or two or three of a split, each a card of its own (Splits.swift
// has what they are, TabSplit where they go). Drawn as panes by their place
// and not by their tab, so a page joined by another keeps its view, and goes
// on as it was.

/// Where each page stands in the window.
struct PadLayout {
    /// As the Mac's: from the window's edges to the page's card, and how
    /// round it is.
    static let gap: CGFloat = 8
    static let radius: CGFloat = 10

    struct Pane: Identifiable {
        let id: Int
        let tab: Tab?
        /// The page's view, in the window.
        let frame: CGRect
        /// How far down the view its card begins. The page itself runs up
        /// under the clock all the same, out of sight: it has that room at
        /// its own top either way, so nothing on it moves as the column
        /// comes and goes.
        var top: CGFloat = 0
        var corner = PadLayout.radius
        /// What it keeps clear of at its top.
        var pageTop: CGFloat = 0
        /// It reaches the window's foot, where the bar can lie over it.
        var atFoot = true
        /// From the window's foot to its own.
        var lift: CGFloat = 0

        var card: CGRect { CGRect(x: frame.minX, y: frame.minY + top, width: frame.width, height: max(0, frame.height - top)) }
    }

    /// The room a split has: the card beside the column, or the window
    /// below the clock.
    let room: CGRect
    let panes: [Pane]
    /// The split laid out, when there is one and room for it. Too narrow,
    /// only the page in front shows, and the rest come back with the room.
    let split: TabSplit?

    @MainActor
    init(browser: Browser, shown: Tab?, split: TabSplit?, hidden: Bool, column: CGFloat, size: CGSize, insets: EdgeInsets) {
        // The column makes room for a window's own buttons itself. Without
        // it they are over the page.
        let top = insets.top + (hidden ? browser.windowButtons : 0)
        let left = hidden ? Self.gap : column
        let room = CGRect(x: left, y: top, width: max(0, size.width - left - Self.gap), height: max(0, size.height - top - Self.gap))
        self.room = room
        if let split, split.fits(in: room.size, gutter: Browser.splitGutter, least: Browser.leastPage) {
            self.split = split
            let byID = Dictionary((browser.tabs + [browser.draft].compactMap(\.self)).map { ($0.id, $0) }) { first, _ in first }
            let frames = split.geometry(in: room.size, gutter: Browser.splitGutter, least: Browser.leastPage).pages
            panes = zip(split.tabs, frames).enumerated().map { index, page in
                let frame = page.1.offsetBy(dx: room.minX, dy: room.minY)
                let atTop = page.1.minY < 1, over = atTop ? room.minY : 0
                return Pane(id: index, tab: byID[page.0],
                            frame: CGRect(x: frame.minX, y: frame.minY - over, width: frame.width, height: frame.height + over),
                            top: over, pageTop: over, atFoot: frame.maxY > room.maxY - 1, lift: Self.gap)
            }
        } else {
            self.split = nil
            let frame = hidden ? CGRect(origin: .zero, size: size)
                : CGRect(x: column, y: 0, width: room.width, height: max(0, size.height - Self.gap))
            panes = [Pane(id: 0, tab: shown, frame: frame, top: hidden ? 0 : insets.top, corner: hidden ? 0 : Self.radius, pageTop: top)]
        }
    }
}

struct PadPages: View {
    let browser: Browser
    let typing: Typing
    let tuck: BarTuck
    let shown: Tab?
    let hidden: Bool
    /// The column is over the page, or a sheet is.
    let covered: Bool
    /// The empty page's own cards give way to those of the field over it.
    let coverStart: Bool
    let column: CGFloat
    let size: CGSize
    let insets: EdgeInsets
    let type: () -> Void
    /// The split as its divider is held, until it is let go.
    @State private var held: TabSplit?

    private var split: TabSplit? {
        let split = browser.stageSplit(for: shown)
        return held.flatMap { $0.id == split?.id && $0.tabs == split?.tabs ? $0 : nil } ?? split
    }

    var body: some View {
        let layout = PadLayout(browser: browser, shown: shown, split: split, hidden: hidden, column: column, size: size, insets: insets)
        ZStack(alignment: .topLeading) {
            ForEach(layout.panes) { pane in
                page(pane, among: layout.split)
                    .frame(width: pane.frame.width, height: pane.frame.height)
                    .offset(x: pane.frame.minX, y: pane.frame.minY)
                    // Gone at once: its page is in another place by now, and
                    // an empty card would be left to fade.
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
            if let split = layout.split, browser.draftPlace == nil {
                seams(of: split, in: layout.room)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(Motion.land, value: browser.splitMoves)
        .onChange(of: browser.activeID) { before, now in
            // The keys go with the front, or they would go on scrolling the
            // page beside it.
            guard layout.split != nil, !typing.editing, let last = browser.tabs.first(where: { $0.id == before }), last.hasKeys,
                  let page = browser.tabs.first(where: { $0.id == now }), page.isOnScreen else { return }
            page.webView.becomeFirstResponder()
        }
    }

    private func page(_ pane: PadLayout.Pane, among split: TabSplit?) -> some View {
        let tab = pane.tab
        let shape = PageCard(top: pane.top, corner: pane.corner)
        let foot = hidden && pane.atFoot ? Metrics.foot(safe: insets.bottom) - pane.lift : 0
        let isFront = split != nil && tab === browser.active
        let isPicking = browser.picking.map { $0.tab == tab?.id } ?? false
        return TabContent(browser: browser, tab: tab, searching: coverStart && (split == nil || tab === browser.draft),
                          type: hidden ? nil : type)
            .environment(\.startPageInFront, !covered && !typing.editing)
            .environment(\.pageTop, pane.pageTop)
            .environment(\.pageCovered, browser.picking == nil ? foot : 0)
            .environment(\.footNow, foot)
            .environment(\.barTuck, foot > 0 ? tuck : nil)
            // In a card, inset the stack itself so the toolbar comes with it.
            .padding(.top, !hidden && tab?.historyPage != nil ? 12 : 0)
            .safeAreaPadding(.top, tab?.url == nil || tab?.failure != nil ? pane.pageTop : 0)
            // Below the page, never over what is to be tapped.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isPicking { HidingBar(browser: browser).padding(.bottom, hidden && pane.atFoot ? insets.bottom : 0) }
            }
            .clipShape(shape)
            .background { shape.fill(Palette.ground).shadow(color: .black.opacity(pane.corner > 0 ? 0.07 : 0), radius: 6, y: 1) }
            .overlay {
                shape.strokeBorder(isFront ? Palette.muted : Color.primary.opacity(pane.corner > 0 ? 0.08 : 0), lineWidth: isFront ? 2 : 1)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                if split != nil, let tab, tab !== browser.draft {
                    PageHandle(browser: browser, tab: tab, isFront: isFront).padding(.top, pane.top)
                }
            }
            // A web page says so itself (PageUse). This is for one that
            // didn't load, and for what isn't a page.
            .simultaneousGesture(TapGesture().onEnded { if let tab { browser.focusPage(tab) } }, isEnabled: split != nil)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(split == nil ? "" : "pane-\(pane.id)")
    }

    private func seams(of split: TabSplit, in room: CGRect) -> some View {
        let seams = split.geometry(in: room.size, gutter: Browser.splitGutter, least: Browser.leastPage).seams
        return ForEach(Array(seams.enumerated()), id: \.offset) { _, seam in
            SplitDivider(upright: seam.upright) { distance, base in
                let moved = base.moving(seam.seam, by: distance, in: room.size, gutter: Browser.splitGutter,
                                        least: Browser.leastPage, snap: held.map { $0 == even(seam.seam, base, room) } == true ? 20 : 15)
                if moved.isEven, held != moved.split { Feel.cross.play() }
                held = moved.split
            } start: {
                split
            } done: {
                if let held, let kept = browser.stageSplit(for: shown), held.tabs == kept.tabs { browser.resize(kept, as: held) }
                held = nil
            } cancel: {
                held = nil
            } reset: {
                browser.evenOut(split)
            }
            // Another split's divider is another one, or it would go on from
            // where this one was held.
            .id(split.id)
            .frame(width: seam.frame.width, height: seam.frame.height)
            .offset(x: room.minX + seam.frame.minX, y: room.minY + seam.frame.minY)
        }
    }

    /// The split with this divider in the middle: a hand has to go a little
    /// further to leave it than to come to it.
    private func even(_ seam: TabSplit.Seam, _ split: TabSplit, _ room: CGRect) -> TabSplit {
        split.moving(seam, by: 0, in: room.size, gutter: Browser.splitGutter, least: Browser.leastPage, snap: .infinity).split
    }
}

/// Between two pages, drawn as the column's edge is: a small mark to take
/// hold of. Two taps share the room evenly.
private struct SplitDivider: View {
    let upright: Bool
    let pull: (_ distance: CGFloat, _ from: TabSplit) -> Void
    let start: () -> TabSplit
    let done: () -> Void
    let cancel: () -> Void
    let reset: () -> Void
    @State private var from: TabSplit?
    /// A gesture taken away never ends, but this goes back by itself.
    @GestureState private var isHeld = false
    @State private var hovering = false
    @Environment(\.greys) private var greys

    /// Wider than the gap, for a finger.
    private static let reach: CGFloat = 8

    var body: some View {
        let length: CGFloat = from == nil ? 34 : 46
        Capsule()
            .fill(greys.muted)
            .frame(width: upright ? 4 : length, height: upright ? length : 4)
            .opacity(from != nil || hovering ? 0.8 : 0.4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle().inset(by: -Self.reach))
            .onHover { hovering = $0 }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .updating($isHeld) { _, isHeld, _ in isHeld = true }
                .onChanged { value in
                    let base = from ?? start()
                    if from == nil { from = base }
                    pull(upright ? value.translation.width : value.translation.height, base)
                }
                .onEnded { _ in
                    from = nil
                    done()
                })
            .onTapGesture(count: 2, perform: reset)
            .onChange(of: isHeld) { if !isHeld, from != nil { giveUp() } }
            .onDisappear { if from != nil { giveUp() } }
            .animation(Motion.quick, value: hovering)
            .animation(Motion.quick, value: from == nil)
            .accessibilityElement()
            .accessibilityLabel("Split View Divider")
            .accessibilityAdjustableAction { way in
                pull(way == .increment ? 40 : -40, start())
                done()
            }
            .accessibilityAction(named: "Even Out", reset)
            .accessibilityIdentifier("split-divider")
    }

    /// Never let go: the pages stay as they were.
    private func giveUp() {
        from = nil
        cancel()
    }
}

/// At the head of each page of a split: darker on the one in front, and what
/// can be done with the split when pressed. Always there, since a finger has
/// no way to hover for it.
private struct PageHandle: View {
    let browser: Browser
    let tab: Tab
    let isFront: Bool

    var body: some View {
        Menu {
            TabActionItems(actions: browser.splitActions(for: tab))
            if tab.pin == nil {
                Button("Close Page", systemImage: "xmark", role: .destructive) { browser.closeWithUndo(tab) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isFront ? Palette.ink : Palette.muted)
                .frame(width: 40, height: 16)
                .glassEffect(.regular, in: .capsule)
                .frame(width: 60, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page Options, \(tab.displayTitle)")
        .accessibilityAddTraits(isFront ? .isSelected : [])
        .accessibilityIdentifier("page-options")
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

// MARK: - a tab let go on a page

/// Over the pages while a tab is carried out of the column: let go by an
/// edge, it is shown there beside them. Only then, or it would take what is
/// meant for the pages.
struct SplitDropLayer: View {
    let browser: Browser
    let column: ColumnState
    let room: CGRect

    var body: some View {
        if let id = column.carriedTab(in: browser) {
            let edges = browser.dropEdges(for: id)
            if !edges.isEmpty {
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(Rectangle())
                    if let edge = column.edge, let frame = browser.dropFrame(for: id, on: edge, in: room.size) {
                        let shape = RoundedRectangle(cornerRadius: PadLayout.radius, style: .continuous)
                        shape.fill(.thinMaterial)
                            .overlay { shape.fill(Palette.ink.opacity(0.08)) }
                            .overlay { shape.strokeBorder(Palette.muted, lineWidth: 2) }
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            .transition(.opacity)
                    }
                }
                .frame(width: room.width, height: room.height)
                .animation(Motion.quick, value: column.edge)
                .onDrop(of: [.columnCargo], delegate: PageDrop(browser: browser, column: column, id: id, edges: edges, size: room.size))
                .offset(x: room.minX, y: room.minY)
                .accessibilityHidden(true)
            }
        }
    }
}

private struct PageDrop: DropDelegate {
    let browser: Browser
    let column: ColumnState
    let id: UUID
    let edges: Set<TabSplit.Edge>
    let size: CGSize

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let edge = SplitDrop.edge(at: info.location, in: size, shown: column.edge, allowed: edges)
        if edge != column.edge {
            if edge != nil { Feel.cross.play() }
            column.edge = edge
        }
        return DropProposal(operation: edge == nil ? .cancel : .move)
    }

    func dropExited(info: DropInfo) { column.edge = nil }

    func performDrop(info: DropInfo) -> Bool {
        let edge = SplitDrop.edge(at: info.location, in: size, shown: column.edge, allowed: edges)
        let isAsLifted = column.isAsLifted(in: browser)
        column.end(in: browser)
        guard isAsLifted, let edge, browser.drop(id, on: edge) else { return false }
        column.pick()
        return true
    }
}
