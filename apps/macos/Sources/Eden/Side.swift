import EdenCore
import SwiftUI

/// The column's and the side panel's widths while an edge of theirs is held,
/// for the page beside them: it follows the pointer from here, and the
/// settings are written once, when the edge is let go. Each window has its
/// own, so only the window being pulled moves until then.
final class HeldEdges: ObservableObject {
    @Published var side: CGFloat?
    @Published var panel: CGFloat?
}

/// The tabs, down either side of the window.
///
/// The grey on the tab you picked, there at once, the pinned squares, the
/// cross that appears under the pointer. The traffic lights keep their
/// corner; the column starts under them and the page takes the whole height
/// beside it.
struct SideBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    private var sidebarScheme: ColorScheme {
        guard let editor = browser.spaceEditor else { return scheme }
        if let forced = editor.scheme { return forced }
        // The window can still be using Eden's override until Save.
        if prefs.look == .system { return scheme }
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .dark : .light
    }
    @ObservedObject var spotify = SpotifyPlayer.shared
    @State private var tabPlayerHeight: CGFloat?
    @ObservedObject private var defaultOffer = DefaultBrowserOffer.shared

    /// The app can mirror playback in a tab. Let the tab own the controls
    /// even while its song details load or the app catches up after a pause.
    var showsSeparateDesktopPlayer: Bool {
        guard prefs.spotifyEnabled, spotify.showsRow else { return false }
        guard let tab = browser.player else { return true }
        return !SpotifyTab.accepts(tab)
    }

    /// On the window's ground, beside the page's card (see CardEdge): the
    /// ground's colour and no edge of its own, the card's edge being the line.
    var onFrame = false
    /// A hairline on the glass reads as a white border beside a dark page.
    static func edgeLine(onFrame: Bool, onGlass: Bool) -> Bool { !onFrame && !onGlass }

    /// The greys for that ground, handed down to every row, pin and door.
    private var greys: Greys {
        if !browser.columnGround { return .glass(frame: onFrame, increasedContrast: contrast == .increased) }
        let wash = browser.wash
        guard wash.look != nil else { return onFrame ? .frame : .white }
        return wash.strength == .bold ? .bold : onFrame ? .tintedFrame : .tintedWhite
    }


    @State private var landing = false
    /// The width the column had when the edge was picked up.
    @State private var grabbed: CGFloat?
    /// The width while the edge is held. The setting is written once, when
    /// it is let go: written on every step, each one was a write to the
    /// settings and a change heard by every window and all that is in it.
    @State private var live: CGFloat?
    /// The width while the edge is held, nil once it is let go, for the page
    /// beside the column to follow (see HeldEdges).
    var onDrag: (CGFloat?) -> Void = { _ in }
    @State private var onEdge = false

    /// A tab carried over the squares, and the place opened among them for
    /// it (see PinDrop).
    @State private var crossing: PinDrop.Crossing?
    /// Where the grid and the rows are, for taking a point from one to the
    /// other.
    @State private var frames = ColumnFrames()
    /// Whether this space's rows fit under the pins without scrolling: set
    /// only when the answer changes, from the room under the pins and what
    /// the rows add up to, which are kept where changing them draws nothing.
    @State private var fits = true
    @State private var room = Room()
    /// Which of your other devices' groups are open (DeviceGroups): folded
    /// until opened, and as left while the window is open.
    @State private var elsewhereOpened: Set<String> = []
    /// Your other devices' tab groups folded in this window's column.
    @State private var elsewhereFolded: Set<DeviceTabGroupID> = []
    /// The group a tab is being carried out of, or the group being carried,
    /// drawn over the others so it passes above them.
    @State private var carryingGroup: UUID?
    /// A row or a group is in hand: the New Tab row, which takes nothing
    /// carried, neither lights nor answers under it (newTab).
    @State private var lifting = false
    /// Where a tab, a pair or a group carried out of its own run would land
    /// if let go now (ColumnCarry): the rows there part for it, above the
    /// line or under it, and letting go puts it there.
    @State private var carry: ColumnCarry?
    /// A folded group a carried tab has rested on, and which it opened to
    /// be placed in: folded again if the tab goes elsewhere.
    @State private var sprung: UUID?
    /// The folded group a carried tab is resting on, before it opens.
    @State private var springing: (group: UUID, work: DispatchWorkItem)?
    @State private var gapFrame = RowGapFrame()
    /// A tab or a group just let go into a gap, settling from the hand into
    /// its place.
    @State private var settling: RowLanding?
    /// The tab or group in hand: built wherever it goes, so the carry
    /// isn't let go of as it leaves what is in sight (ColumnSight).
    @State private var inHand: SideItemID?
    /// What the column's scroll shows, for the lines built (InSight). Held,
    /// not watched: a scroll moves only what is built.
    @State private var inSight = RowsInSight()
    /// Whether another device has tabs open, for their groups above the
    /// line (devices(in:)). Only that, not sync's every change.
    @ObservedObject private var elsewherePresence = Sync.shared.presence
    private final class Room {
        var height: CGFloat = .infinity
        var needed: CGFloat = 0
        /// The rows' own height, as last laid out.
        var drawn: CGFloat = 0
    }

    /// A tab's line: taller with roomier tabs turned on.
    private var rowHeight: CGFloat { prefs.sideRow }
    /// The column's width: the setting, or where the edge is while it is held.
    private var width: CGFloat { live ?? prefs.columnWidth }
    static let gap: CGFloat = 2
    private static let pinGap: CGFloat = 4

    private var onRight: Bool { prefs.sidePosition == .right }
    /// What sits above the pins: the lights' band, the three doors in it,
    /// and the address bar under them.
    private var top: CGFloat { Metrics.columnTop }
    private var innerEdge: Alignment { onRight ? .leading : .trailing }

    /// The window's buttons' corner: gone in full screen, where macOS takes
    /// them away, and back, forward and reload move up to the edge (idea 184).
    private var lights: CGFloat {
        browser.fullScreen ? 0 : max(0, min(Metrics.sideLights, width - 20 - Metrics.helmDoors))
    }

    var body: some View {
        // The column at rest, laid out once for all that reads it here.
        let rest = layout(carrying: nil)
        let spotifyHere = showsSeparateDesktopPlayer
        return ZStack(alignment: .top) {
            // Not under the card for a new space: it isn't made of views that
            // would take the click first.
            DragStrip(below: browser.spaceEditor != nil ? .greatestFiniteMagnitude : rowsEnd(rest), onDoubleClick: browser.newTab,
                      menu: columnMenu)

            // The band the lights sit in is the window's title bar: the
            // window is dragged by it and a double-click fills the screen
            // with it, everywhere but over the three doors, which take their
            // own clicks. The lights are the title bar's own and answer first.
            HStack(spacing: 0) {
                DragStrip()
                    .frame(width: 10 + lights)
                // Back, forward and reload's, as tall as they are: above
                // and below them the band is still title bar.
                DragStrip(reserved: Metrics.helm, band: 30)
                    .frame(width: Metrics.helm)
                DragStrip()
            }
            .frame(height: Metrics.strip)

            VStack(alignment: .leading, spacing: 0) {
                // The traffic lights' corner, with back, forward and reload
                // sitting right of them.
                HStack(spacing: 0) {
                    Color.clear.frame(width: lights)
                    Helm(browser: browser)
                    Spacer(minLength: 0)
                }
                .frame(height: Metrics.strip)

                // The spaces side by side, as pages: two fingers sideways move
                // the one on screen and the next one together, the next one
                // coming in as this one goes, with nothing between them.
                pages(rest)

                Spacer(minLength: 0)
                if defaultOffer.visible, !browser.welcoming, browser.active?.shy != true,
                   !browser.folded || browser.peeking {
                    DefaultBrowserCard {
                        Links.becomeDefault { worked in
                            if !worked { browser.announce("macOS didn’t change the default browser", look: .problem) }
                        }
                    }
                    .modifier(DefaultBrowserClose())
                    .onAppear { defaultOffer.appeared() }
                    .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 10)
            // Clear of the foot, which sits over the sidebar's bottom edge,
            // and of both players above it.
            .padding(.bottom, footHeight
                     + (browser.player == nil ? 0 : (tabPlayerHeight ?? rowHeight) + SideBar.playerGap)
                     + (spotifyHere ? SpotifyRow.height(prefs: prefs) + SideBar.playerGap : 0))

            // The music player's Close badge reaches into the resize strip.
            // Give it first claim on clicks where the two overlap.
            edge.frame(maxWidth: .infinity, alignment: innerEdge)

            VStack(spacing: 0) {
                Spacer()
                if let tab = browser.player {
                    PlayerRow(browser: browser, prefs: prefs, tab: tab, spotify: spotify)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { tabPlayerHeight = $0 }
                        .padding(.horizontal, 10)
                        .padding(.bottom, SideBar.playerGap)
                        .transition(.opacity)
                }
                if spotifyHere {
                    SpotifyRow(prefs: prefs, player: spotify)
                        .padding(.horizontal, 10)
                        .padding(.bottom, SideBar.playerGap)
                        .transition(.opacity)
                }
                foot
            }
        }
        .environment(\.greys, greys)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        // Gone while the edge is held (hidden, or the pane changed), the
        // gesture never ends: let go of the held width, or the page stays
        // laid out at it until the next pull.
        .onDisappear {
            guard live != nil else { return }
            live = nil
            grabbed = nil
            onDrag(nil)
        }
        // Rows on their way to or from another space stay in the column.
        .clipped()
        .onAppear { SpaceSwipe.shared.start(for: browser) }
        .background {
            ZStack {
                if browser.columnGlass {
                    GlassGround(browser: browser, frosted: true)
                } else if browser.columnGround {
                    onFrame ? Palette.frame : Palette.ground
                    WindowWash(browser: browser, onFrame: onFrame)
                }
                if landing { greys.hover }
                if prefs.splitView {
                    SplitDropZone(browser: browser, tab: nil, kind: .strip)
                }
            }
        }
        .overlay(alignment: innerEdge) {
            if Self.edgeLine(onFrame: onFrame, onGlass: !browser.columnGround) {
                Rectangle().fill(Palette.hairline).frame(width: 1)
            }
        }
        // The grip can straddle the column boundary, outside the clip above.
        .overlay(alignment: innerEdge) {
            EdgeGrip(lit: onEdge || grabbed != nil)
                .offset(x: onFrame ? 0 : onRight ? -4 : 4)
                .frame(width: 9)
        }
        .environment(\.colorScheme, sidebarScheme)
        .onDrop(of: [.url, .text], isTargeted: $landing) { providers in
            browser.take(providers)
        }
        .animation(Motion.quick, value: landing)
        .animation(Motion.quick, value: browser.player?.id)
        .animation(Motion.quick, value: spotifyHere)
        .animation(Motion.quick, value: prefs.spotifyRowStyle)
        .animation(Motion.glide, value: browser.activeID)
        .animation(Motion.glide, value: browser.editingTab)
        .animation(Motion.settle, value: browser.tabs.map(\.id))
        // Your other devices' pages come and go the same way: the whole
        // column settles round them, not only their group.
        .animation(Motion.settle, value: elsewherePresence.counts)
        .animation(Motion.settle, value: browser.pinnedCount)
        // The last square made the first row changes nothing in the row's
        // order; only how many of each there are.
        .animation(Motion.settle, value: browser.listedPins.count)
    }

    /// The column's edge: pull it to make the column wider or narrower,
    /// double-click it to put it back. The whole edge takes the pointer; on
    /// it, a small pill shows in the middle (see Grip) so the edge says it
    /// can be taken before it is. Edge to edge, the pill sits on the page's
    /// hairline; as cards, in the gap before the page.
    private var edge: some View {
        Color.clear
            .frame(width: 9)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { over in
                onEdge = over
                if over { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if grabbed == nil { grabbed = prefs.columnWidth }
                        let delta = onRight ? -value.translation.width : value.translation.width
                        let wanted = (grabbed ?? prefs.columnWidth) + delta
                        live = min(Metrics.sideMax, max(Metrics.sideMin, wanted))
                        onDrag(live)
                    }
                    .onEnded { _ in
                        if let live { prefs.sideWidth = live }
                        live = nil
                        grabbed = nil
                        onDrag(nil)
                    }
            )
            .modifier(OneClick(double: true) {
                withAnimation(Motion.settle) { prefs.sideWidth = Metrics.side }
            })
            .animation(Motion.quick, value: onEdge)
    }

    // MARK: - the spaces, as pages

    /// Where the space on screen sits among them: one past the last while
    /// the card for a new one is up.
    private var spaceAt: Int {
        browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
    }

    private func pages(_ rest: ColumnLayout<Tab>) -> some View {
        let width = self.width
        let swipe = browser.spaceSwipeSide
        let offset = browser.spaceSwipeOffset
        let at = spaceAt
        let incoming = swipe < 0 && browser.drawsPage(after: at)
        let creating = incoming && at + 1 == browser.spaces.count
        return ZStack(alignment: .topLeading) {
            // The address stays still between tabs. Only a full editor
            // takes its place, travelling with the rest of the column.
            if let editor = browser.spaceEditor {
                SpaceEditorView(browser: browser, editor: editor)
                    .frame(width: width)
                    .modifier(SwipeShift(offset: offset))
                    .transition(.move(edge: .trailing))
            } else {
                VStack(spacing: 0) {
                    AddressBar(browser: browser, prefs: prefs)
                        .padding(.horizontal, 10)
                        .padding(.bottom, Metrics.barGap)
                        .modifier(SwipeShift(offset: offset, moving: creating))
                    page(at, rest: rest)
                        .modifier(SwipeShift(offset: offset))
                }
                .transition(.move(edge: .leading))
            }
            if swipe > 0, at > 0 {
                neighbour(at - 1, rest: rest)
                    .modifier(SwipeShift(offset: offset, by: -width))
            }
            if incoming {
                neighbour(at + 1, rest: rest)
                    .modifier(SwipeShift(offset: offset, by: width))
            }
        }
        // A trackpad swipe already moved the pages. Its final handoff
        // disables animations, so only a menu or button starts this slide.
        .animation(Motion.reduced ? nil : SpaceSwipe.travel, value: browser.spaceEditor != nil)
        // The pages are the column's whole width, each with its own margin.
        .padding(.horizontal, -10)
        // The room there is, and never more: another space's rows, drawn
        // whole while they pass, run on past the foot rather than making the
        // column taller than the window. With no minimum, a long space coming
        // in made it so, and the column, centred, lost its top and its foot
        // until the swipe was done (#1024).
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func neighbour(_ index: Int, rest: ColumnLayout<Tab>) -> some View {
        if index == browser.spaces.count {
            SpaceEditorView(browser: browser, editor: nil)
                .frame(width: width)
        } else {
            VStack(spacing: 0) {
                if browser.spaceEditor != nil {
                    AddressBar(browser: browser, prefs: prefs)
                        .padding(.horizontal, 10)
                        .padding(.bottom, Metrics.barGap)
                } else {
                    Color.clear.frame(height: Metrics.bar + Metrics.barGap)
                }
                page(index, rest: rest)
            }
        }
    }

    /// One space's rows, live or as they were left.
    @ViewBuilder
    private func page(_ index: Int, rest: ColumnLayout<Tab>) -> some View {
        Group {
            if browser.spaces[index].id == browser.spaceID {
                VStack(alignment: .leading, spacing: 0) {
                    if !browser.squarePins.isEmpty || ghostSquare != nil {
                        pinned
                            .padding(.bottom, 10)
                            // A square carried down over the rows passes
                            // over them, not under.
                            .zIndex(carriedPin ? 1 : 0)
                    }
                    // A row too long for the window scrolls between the pins
                    // and the foot, rather than running under the lights at one
                    // end and the foot at the other. While it fits it stays a
                    // plain stack, and the space under it is still the
                    // window's to be dragged by. Inside the page: the swipe
                    // between spaces moves the page, scroll and all.
                    //
                    // One or the other, from the room measured beside what
                    // the rows add up to, rather than both kept for
                    // ViewThatFits to choose between: the one it didn't show
                    // was built again on every change of layout in the one it
                    // did, every row of it each time the pointer crossed a
                    // row (Bench "hoversweep": 22 rows a crossing, not 2).
                    let needed = rowsHeight(rest)
                    ScrollViewReader { proxy in
                        // Without scroll indicators: the tab column stays quiet
                        // and distraction-free, matching other vertical-tab browsers.
                        // The wheel and the trackpad still scroll smoothly.
                        ScrollView(.vertical, showsIndicators: false) {
                            rows(rest).onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                room.drawn = $0
                                refit()
                            }
                            // What the scroll shows, for the lines built
                            // round it (InSight).
                            .onGeometryChange(for: RowsInSight.Viewport.self, of: { [space = browser.spaceID] proxy in
                                .init(rect: proxy.bounds(of: .scrollView) ?? .zero, space: space)
                            }) { [inSight] view in inSight.saw(view) }
                        }
                        // While the rows fit: still, and only as tall as they
                        // are, the room under them the window's to be dragged
                        // by. The same scroll view either way, so rows that
                        // grow past the room (a group opened) are moved, not
                        // built again, and keep their animation and place.
                        .scrollDisabled(fits)
                        // The rows round the tab in front built for it, on
                        // their own and at once (RowsInSight.front).
                        .onChange(of: frontRow, initial: true) { _, id in inSight.follow(id) }
                        .fixedSize(horizontal: false, vertical: fits)
                        // The tab you go to is the tab you see — ⌘1–⌘9,
                        // ⇧⌘], a link opening beside the one on screen.
                        .onChange(of: browser.activeID) { showFront(proxy) }
                        // Chosen again while in front, it is brought back
                        // into sight the same way. In sight, it stays put.
                        .onChange(of: browser.frontPicks) { showFront(proxy) }
                        // The heading, not the whole group, needs to fit.
                        // Wait for its place in the new layout before moving.
                        .onChange(of: browser.editingGroupID, initial: true) { _, id in
                            guard let id else { return }
                            DispatchQueue.main.async {
                                guard browser.editingGroupID == id, browser.namingGroup else { return }
                                withAnimation(Store.testing ? nil : Motion.glide) {
                                    proxy.scrollTo(SideItemID.group(id))
                                }
                            }
                        }
                        // A turn of the run loop later: the folded column
                        // comes out mid-animation, and asked at once,
                        // before the rows had their height, the scroll
                        // could be dropped and the tab you were on left out
                        // of sight.
                        .onAppear {
                            guard let id = browser.activeID else { return }
                            DispatchQueue.main.async {
                                guard browser.editingGroupID == nil else { return }
                                proxy.scrollTo(browser.activeSplit?.left ?? id, anchor: .center)
                            }
                        }
                    }
                    // The whole room under the pins, and never more, to be
                    // measured: a minimum of nothing, so a plain stack taller
                    // than the room runs on past its foot rather than making
                    // the room as tall as itself. With no minimum, the room
                    // measured was whatever the rows asked for once they ran
                    // past the window, so a sum a few points short (two for
                    // every folded group) kept the plain stack for good; and
                    // the column, as tall as its rows, stood centred over the
                    // window where nothing holds it at the top — folded away
                    // and out over the page — its top out of reach, with
                    // nothing to scroll it back by (idea 443). A window
                    // changing size, or a tab opened or closed, builds
                    // nothing until the rows stop fitting or start: what the
                    // rows add up to decides at once, what they measure a
                    // frame later, the larger of the two winning.
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        room.height = $0
                        inSight.measured(room: $0)
                        refit()
                    }
                    .onChange(of: needed, initial: true) { _, needed in
                        room.needed = needed
                        refit()
                    }
                }
                // The grid and the rows measured in one space, for a tab
                // carried from one to the other (see PinDrop).
                .coordinateSpace(name: "column")
                .animation(Motion.settle, value: crossing)
            } else {
                preview(browser.parked[browser.spaces[index].id] ?? Parked(tabs: [], active: nil),
                        space: browser.spaces[index].id)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: width, alignment: .topLeading)
    }

    private func refit() {
        let now = max(room.needed, room.drawn) <= room.height
        if Store.testing { SideBar.measured = ["room": room.height, "needed": room.needed, "drawn": room.drawn, "fits": now ? 1 : 0] }
        if fits != now { fits = now }
    }

    /// What the column last measured, for the bench (`columnscroll`). Test runs only.
    @MainActor static var measured: [String: CGFloat] = [:]
    /// The kept area's lines as last drawn with kept groups, for the bench
    /// (`pinfolder`): kind, depth, title, folded. Test runs only.
    @MainActor static var drawnPinLines: [[Any]] = []
    /// The carry under way, where the rows part for it, as last drawn: for
    /// the tests that pin down how a carry looks before it is let go
    /// (RowCarryTests). Test runs only.
    @MainActor static var shownGap: ColumnCarry?
    /// Where the line was laid out (ColumnLayout) and where it was drawn,
    /// in the rows' space, for the tests that hold the two together.
    /// Test runs only.
    @MainActor static var lineLaid: CGFloat?
    @MainActor static var lineDrawn: CGFloat?

    /// Another space's rows, laid out and drawn by the same code as this
    /// one's (ColumnLayout, `column`) so the two read as one column while
    /// they pass — and nothing to press until it is the one on screen.
    private func preview(_ row: Parked, space: UUID) -> some View {
        let pins = row.tabs.filter { $0.pin != nil && !$0.listed && stands($0, in: row) }
        let cells = pinCells(pins.count)
        return VStack(alignment: .leading, spacing: 0) {
            if !pins.isEmpty {
                VStack(spacing: 0) {
                    PinGrid(cells: cells) {
                        ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                            PinSquare(browser: browser, prefs: prefs, tab: tab, live: tab.id == row.active, width: cells[index].width, height: cells[index].height,
                                      interactive: false, parked: row)
                        }
                    }
                }
                .padding(.bottom, 10)
            }
            // From its top, which is all of it that shows while it passes:
            // as much as the window could show, its room being its own, not
            // the space on screen's, whose squares may take more of it.
            column(parkedLayout(row, space: space),
                   drawn: Drawn(tabs: row.tabs, splits: row.splits, active: row.active, live: false), space: space,
                   sight: ColumnSight(bands: [ColumnSight.top(room: browser.window?.frame.height ?? inSight.room)]))
        }
        .allowsHitTesting(false)
    }

    private func stands(_ tab: Tab, in row: Parked) -> Bool {
        !prefs.splitView || !row.splits.contains { $0.left != tab.id && $0.contains(tab.id) }
    }

    /// Another space's column under its squares, laid out as it was left:
    /// its rows in their kept groups, its tabs and its groups, each folded
    /// group showing only the tab in front, if it is one of its own.
    private func parkedLayout(_ row: Parked, space: UUID) -> ColumnLayout<Tab> {
        let listed = row.tabs.filter { $0.pin != nil && $0.listed && stands($0, in: row) }
        let groups = Pins.groups(space)
        let kept = browser.keptItems(listed, space: space).map { item -> SideItem in
            guard case .group(let group, let members) = item, group.collapsed else { return item }
            let front = prefs.splitView ? row.active.flatMap { id in row.splits.first { $0.contains(id) }?.left } : nil
            return .group(group, members.filter { $0.id == (front ?? row.active) })
        }
        let open = row.drawnItems(groupsOn: prefs.usesTabGroups, splitView: prefs.splitView).map { item -> SideItem in
            switch item {
            case .tab(let tab): .tab(tab)
            case .group(let drawn): .group(drawn.group, drawn.tabs)
            }
        }
        let devices = devices(in: space)
        let squares = row.tabs.filter { $0.pin != nil && !$0.listed }.count
        let shape = ColumnLayout<Tab>.Shape(
            kept: kept,
            keptHead: Self.head(of: kept),
            open: open,
            devices: devices.map { device in
                (device.device, deviceLines(device, in: space), elsewhereOpened.contains(device.device))
            },
            line: showsLine(kept: squares + listed.count + groups.count + devices.count),
            newTabOnTop: newTabOnTop)
        let splits = row.splits
        return ColumnLayout(shape, metrics: metrics, width: width - 20, id: \.id, lines: { lines(of: $0, splits: splits) })
    }

    /// Where the rows stop and the window's own drag area starts. Added up
    /// from what was drawn rather than measured: a measurement would arrive a
    /// frame late, and for one frame the whole column would drag the window.
    private func rowsEnd(_ rest: ColumnLayout<Tab>) -> CGFloat {
        let pins = browser.squarePins.count
        let pinBlock = pins == 0 ? 0 : (pinCells(pins).map(\.maxY).max() ?? 0) + 10
        return top + pinBlock + rowsHeight(rest)
    }

    /// The column under the squares as laid out at rest, the New Tab row
    /// with it, and a few points to spare: what decides whether it scrolls.
    /// At rest, so a gap opened mid-carry never turns the scroll on or off
    /// under the hand.
    private func rowsHeight(_ rest: ColumnLayout<Tab>) -> CGFloat {
        rest.height + 8
    }

    @ViewBuilder
    private func rowItem(
        _ tab: Tab,
        tabs: [Tab],
        splits: [TabSplit],
        activeID: Tab.ID?,
        interactive: Bool,
        close: @escaping () -> Void
    ) -> some View {
        let pair = prefs.splitView ? splits.first(where: { $0.left == tab.id }) : nil
        let pages = pair.map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? []
        if let pair, pages.count >= 2 {
            SplitTabItem(browser: browser, prefs: prefs, pages: pages,
                         height: rowHeight,
                         live: activeID.map { pair.contains($0) } ?? false,
                         focusedID: activeID,
                         interactive: interactive)
                .frame(maxWidth: .infinity)
        } else {
            SideRow(browser: browser, prefs: prefs, tab: tab,
                    live: tab.id == activeID, close: close,
                    interactive: interactive)
        }
    }

    /// How many lines a tab stands as: a pair two, or as many as it holds
    /// (see SplitTabItem), anything else one.
    private func lines(of tab: Tab, splits: [TabSplit]) -> Int {
        guard prefs.splitView, let pair = splits.first(where: { $0.left == tab.id }), pair.left != pair.right else { return 1 }
        return pair.tabs.count
    }

    // MARK: - the pinned squares

    private var pinnedTabs: [Tab] { browser.squarePins }
    private var looseTabs: [Tab] {
        browser.displayedTabs.filter { $0.pin == nil && (!prefs.usesTabGroups || browser.group(of: $0) == nil) }
    }

    /// Whether any tab is in no group, for Clear: asked on every drawing of
    /// the column, so it stops at the first, and knows the groups by a set
    /// rather than looking each tab's up among them all (Browser.group(of:)).
    private var hasLooseTabs: Bool {
        let groups = prefs.usesTabGroups ? Set(browser.tabGroups.map(\.id)) : []
        return browser.displayedTabs.contains { tab in
            tab.pin == nil && !(tab.groupID.map(groups.contains) ?? false)
        }
    }

    /// The one line between what is kept and what comes and goes (#6), with
    /// the pinned rows on: under the pins, square or row, their folders and
    /// your other devices' groups, over the New Tab row when new tabs go to
    /// the top and over your tabs and groups, Clear on it for the tabs in no
    /// group under it. Whenever something is kept above it, whatever is
    /// under it, so it doesn't come and go as the last tab closes; and no
    /// line until the first pin or device (idea 444).
    private func showsLine(kept: Int) -> Bool {
        kept > 0
    }

    /// What stands above the line in this space: its pins, square or row,
    /// the folders the rows are kept in, and your other devices' groups.
    /// Not your own groups: they are among your tabs, under it.
    private var keptCount: Int {
        browser.squarePins.count + browser.listedPins.count + devicesHere.count + browser.keptGroups.count
    }

    private var devicesHere: [DeviceTabs] { devices(in: browser.spaceID) }

    /// The lines another device's pages in a space take in its group, its
    /// tab groups' headings among them (DeviceRows.lines(of:folded:)).
    private func deviceLines(_ device: DeviceTabs, in space: UUID) -> Int {
        DeviceRows.lines(of: browser.sections(of: device, in: space)) { group in
            elsewhereFolded.contains(DeviceTabGroupID(device: device.device, group: group))
        }
    }

    /// Your other devices with tabs open in a space, a group each under its
    /// pins (DeviceGroups). The column is drawn again whenever how many tabs
    /// they have in each space changes (ElsewherePresence); the groups watch
    /// the rest, their titles, themselves.
    private func devices(in space: UUID) -> [DeviceTabs] {
        guard elsewherePresence.hasTabs else { return [] }
        return Sync.shared.devicesWithTabs.filter { !browser.pages($0.tabs, in: space).isEmpty }
    }

    /// How many squares go in each row: at most four — fewer only when the
    /// column is too narrow for four of the classic width — and as even as
    /// they go, the fuller rows first. Five are three and two, seven four
    /// and three, nine three, three and three, ten four, three and three.
    /// Up to three stay the one row of three places they always were, with
    /// a place or two empty rather than a lonely button the column's width.
    static func pinRows(_ count: Int, most: Int) -> [Int] {
        guard count > 0 else { return [] }
        let most = max(1, most)
        let rows = (count + most - 1) / most
        let base = count / rows
        let extra = count % rows
        return (0..<rows).map { $0 < extra ? base + 1 : base }
    }

    /// Where each square goes, in the order of the row. Each row splits the
    /// column's width between its own squares — the row fills edge to edge,
    /// not each cell on its own — and every row is as tall as the narrowest
    /// cell allows, never taller than the classic square: past that a cell
    /// turns into a wide, short button rather than a bigger icon.
    private func pinCells(_ count: Int) -> [CGRect] {
        let room = width - 20
        let gap = SideBar.pinGap
        let fits = Int((room + gap) / (prefs.pinSquare + gap))
        let rows = SideBar.pinRows(count, most: min(4, max(1, fits)))
        // A row of fewer than three keeps three places.
        let slots = rows.map { rows.count == 1 ? max($0, min(3, fits)) : $0 }
        let widths = slots.map { max(20, (room - CGFloat($0 - 1) * gap) / CGFloat($0)) }
        let height = min(prefs.pinSquare, widths.min() ?? prefs.pinSquare)
        var cells: [CGRect] = []
        for (row, n) in rows.enumerated() {
            for col in 0..<n {
                cells.append(CGRect(x: CGFloat(col) * (widths[row] + gap),
                                    y: CGFloat(row) * (height + gap),
                                    width: widths[row], height: height))
            }
        }
        return cells
    }

    /// The grid itself: fixed-size cells, left-aligned, so a half-empty last
    /// row holds its ground rather than stretching to fill it.
    private var pinned: some View {
        let tabs = pinnedTabs
        // A tab carried over the grid: one cell more, and the one it
        // would take left open for it.
        let ghost = ghostSquare
        let all = pinCells(tabs.count + (ghost == nil ? 0 : 1))
        let cells = ghost.map { open in all.indices.filter { $0 != open }.map { all[$0] } } ?? all
        let placed = cells + (ghost.map { [all[$0]] } ?? [])
        // Measured in the grid's own space, not the square's: a square that
        // has just been moved to a new cell would otherwise report the drag
        // from where it now is, the target would jump back, and the square
        // would shuttle between two cells for as long as the finger stayed.
        return VStack(spacing: 0) { PinGrid(cells: placed) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                PinSquare(
                    browser: browser,
                    prefs: prefs,
                    tab: tab,
                    live: tab.id == browser.liveID,
                    width: cells[index].width,
                    height: cells[index].height
                )
                // The hand's travel is the square's own, as a row's is
                // (Carried): a move redraws the one square being carried,
                // not the column (idea 31).
                .modifier(PinCarried(index: index, cells: cells,
                                     cross: { squareOverRows(tab, $0) },
                                     land: { squareLand(tab, $0) },
                                     keep: { let order = browser.pinOrder; return { browser.putBack(order) } },
                                     back: PressBack(browser: browser, pin: tab)) { browser.moveDisplayedTab(tab, to: $0) })
            }
            if let ghost, let tab = crossingTab {
                PinGhost(tab: tab, width: all[ghost].width, height: all[ghost].height)
            }
        } }
        .coordinateSpace(name: "pins")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.grid = $0 }
    }

    // MARK: - the column under the squares

    /// What a row is drawn from: the space on screen's tabs, pressed and
    /// carried, or another space's passing in a swipe, drawn alike.
    private struct Drawn {
        let tabs: [Tab]
        let splits: [TabSplit]
        let active: Tab.ID?
        /// The space on screen's: pressed, carried and dropped on.
        let live: Bool
    }

    /// How tall the column's lines are drawn now.
    private var metrics: ColumnMetrics {
        ColumnMetrics(row: rowHeight, heading: GroupLook.heading(row: rowHeight),
                      gap: SideBar.gap, inset: GroupLook.inset, line: KeepLine.height)
    }

    /// The space on screen's column under the squares, laid out
    /// (ColumnLayout): what is drawn, and where every drop reads. With
    /// `carry`, the gap open for what is carried and its own place closed.
    private func layout(carrying carry: ColumnCarry?) -> ColumnLayout<Tab> {
        let visible = browser.visibleTabsOfGroups()
        let kept = browser.keptItems().map { shown($0, visible) }
        let open = runItems.map { shown($0, visible) }
        let shape = ColumnLayout<Tab>.Shape(
            kept: kept,
            keptHead: Self.head(of: kept),
            open: open,
            devices: devicesHere.map { device in
                (device.device, deviceLines(device, in: browser.spaceID), elsewhereOpened.contains(device.device))
            },
            line: showsLine(kept: keptCount),
            newTabOnTop: newTabOnTop)
        let splits = browser.splits
        return ColumnLayout(shape, metrics: metrics, width: width - 20, carry: carry, id: \.id,
                            lines: { lines(of: $0, splits: splits) })
    }

    /// An item with what it shows: a folded group only the tab in front, if
    /// it is one of its own, in either area (`visible`, from
    /// Browser.visibleTabsOfGroups).
    private func shown(_ item: SideItem, _ visible: (TabGroup) -> [Tab]) -> SideItem {
        guard case .group(let group, _) = item else { return item }
        return .group(group, visible(group))
    }

    /// How many of the kept area's first items are rows every space shows.
    private static func head(of kept: [SideItem]) -> Int {
        kept.prefix { item in
            if case .tab(let tab) = item { return tab.everywhere }
            return false
        }.count
    }

    /// The column under the squares, which scrolls as one: laid out once
    /// and drawn from that, the gap a carry opened and all. `rest`: as it
    /// is laid out with nothing carried, which it is drawn from while
    /// nothing is.
    private func rows(_ rest: ColumnLayout<Tab>) -> some View {
        let laid = carry == nil ? rest : layout(carrying: carry)
        if Store.testing {
            if browser.drawsKeptGroups { SideBar.drawnPinLines = laid.keptLines.map(\.described) }
            SideBar.lineLaid = laid.line?.minY
        }
        let drawn = Drawn(tabs: browser.tabs, splits: browser.splits, active: browser.liveID, live: true)
        let space = browser.spaceID
        return InSight(rows: inSight, space: space) { seen in
            column(laid, drawn: drawn, space: space, sight: sight(of: laid, seen: seen))
        }
            // Every line measured in one space, the whole column's, for a
            // tab or a group carried from one to another.
            .coordinateSpace(name: "rows")
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.rows = $0 }
            .onChange(of: carry) { _, now in if Store.testing { SideBar.shownGap = now } }
    }

    /// The tab in front's row, by the tab's id (a pair's by its first
    /// page), as the column's scroll finds it (proxy.scrollTo).
    private var frontRow: Tab.ID? {
        browser.activeSplit?.left ?? browser.activeID
    }

    /// The tab in front's row scrolled into sight, unless it is there.
    /// A turn of the run loop later, once the rows are laid out: the tab
    /// that makes them run past the room is there to be scrolled to only
    /// after they do.
    private func showFront(_ proxy: ScrollViewProxy) {
        guard let row = frontRow else { return }
        DispatchQueue.main.async {
            guard !fits, browser.editingGroupID == nil else { return }
            // Without the glide on a test run: a hidden probe's window draws
            // no frames, and the scroll stopped where its first one left it.
            withAnimation(Store.testing ? nil : Motion.glide) { proxy.scrollTo(row) }
        }
    }

    /// What of the space on screen's column is built (ColumnSight): the
    /// band the scroll shows, or its top until it says, and the rows round
    /// the tab in front; what is carried, a name being typed and a row
    /// settling into place wherever they are; every group's heading with
    /// keyboard navigation on; with VoiceOver on, or in a column only a few
    /// rooms tall, all of it.
    private func sight(of laid: ColumnLayout<Tab>, seen: RowsInSight.Seen) -> ColumnSight {
        guard !seen.all, !ColumnSight.whole(height: laid.height, room: seen.room) else { return .all }
        var bands = [seen.band ?? ColumnSight.top(room: seen.room)]
        if let front = seen.front.flatMap(laid.frame(ofRow:)) { bands.append(ColumnSight.around(front, room: seen.room)) }
        var keep = Set<UUID>()
        for item in [inHand, carry?.carried].compactMap({ $0 }) {
            switch item {
            case .tab(let id), .group(let id): keep.insert(id)
            }
        }
        for id in [browser.editingTab, browser.editingGroupID, settling?.tab].compactMap({ $0 }) { keep.insert(id) }
        return ColumnSight(bands: bands, keep: keep, headings: seen.headings)
    }

    /// The column under the squares as laid out: your other devices'
    /// groups; the kept area; the one line under all that is kept (#6) —
    /// Clear on it closes the tabs in no group under it, and keeps the
    /// groups among them, as it keeps the pins above — and the New Tab row
    /// where new tabs come in, at the top of your tabs and groups or under
    /// them all. Both areas drawn by the same code, a group above the line
    /// as one under it.
    ///
    /// Each line at its place in the layout (ColumnPlaces), the column as
    /// tall as all of it, and only the lines `sight` takes in built: your
    /// other devices' groups, the line and the New Tab row always.
    private func column(_ laid: ColumnLayout<Tab>, drawn: Drawn, space: UUID, sight: ColumnSight) -> some View {
        ColumnPlaces(height: laid.height) {
            // Your other devices' tabs first, under the squares: groups of
            // the browser's own, above what you keep, as Dia's Pull Requests
            // has (Elsewhere.swift).
            if !laid.devices.isEmpty {
                VStack(spacing: SideBar.gap) {
                    DeviceGroups(browser: browser, prefs: prefs, space: space, opened: $elsewhereOpened,
                                 folded: $elsewhereFolded,
                                 gap: drawn.live ? carry.flatMap { carry in carry.device.map { ($0, carry.height) } } : nil,
                                 gapFrame: gapFrame)
                }
                .lineTop(laid.devices.first?.frame.minY ?? 0)
            }
            pieces(laid.kept, in: laid, drawn: drawn, sight: sight)
            if let line = laid.line {
                KeepLine(clears: drawn.live && hasLooseTabs) { if drawn.live { browser.clearTabs() } }
                    .overlay { if drawn.live { GroupMenuArea(menu: columnMenu) } }
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named("rows")).minY }) { top in
                        if Store.testing, drawn.live { SideBar.lineDrawn = top }
                    }
                    .lineTop(line.minY)
            }
            // In the order they stand, which is the order VoiceOver and the
            // keyboard go through them in.
            if newTabOnTop { newTab.lineTop(laid.newTab.minY) }
            pieces(laid.open, in: laid, drawn: drawn, sight: sight)
            if !newTabOnTop { newTab.lineTop(laid.newTab.minY) }
            // Where the tab in front's row is, built or not, for the
            // column's scroll to go to: named by the tab's id, as the row
            // was before it could be left unbuilt.
            if drawn.live, let id = frontRow, let front = laid.frame(ofRow: id) {
                Color.clear
                    .frame(height: front.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .id(id)
                    .lineTop(front.minY)
            }
        }
    }

    /// An area's tabs in no group and its groups, and the gap open among
    /// them, as laid out: in either area, a tab carried along them by hand
    /// as one is, a group by its heading. Only those `sight` takes in are
    /// built, each at its place.
    private func pieces(_ area: ColumnLayout<Tab>.Area, in laid: ColumnLayout<Tab>, drawn: Drawn,
                        sight: ColumnSight) -> some View {
        let steps = laid.steps(in: area.area)
        let places = Self.places(area.pieces)
        return ForEach(area.pieces.filter(sight.builds)) { piece in
            Group {
                switch piece {
                case .post:
                    EmptyView()
                case .gap(let rect):
                    RowGapSlot(height: rect.height, frame: gapFrame)
                case .row(let row):
                    tabRow(row, run: ColumnRun(area: area.area), index: places[piece.id] ?? 0, steps: steps, drawn: drawn)
                case .group(let held):
                    groupView(held, in: area.area, index: places[piece.id] ?? 0, steps: steps, laid: laid, drawn: drawn,
                              sight: sight)
                }
            }
            .lineTop(piece.frame.minY)
        }
    }

    /// Where each piece stands among those carried along a run, the gap
    /// left out (Carried's index).
    private static func places(_ pieces: [ColumnLayout<Tab>.Piece]) -> [ColumnLayout<Tab>.Slot: Int] {
        var out: [ColumnLayout<Tab>.Slot: Int] = [:]
        var index = 0
        for piece in pieces {
            if case .gap = piece { continue }
            out[piece.id] = index
            index += 1
        }
        return out
    }

    /// A tab's row, at the top of an area or in a group, above the line or
    /// under it: carried along its own run, the others making way, or out
    /// of it, the run it is over parting for it (`carrying`). Only a tab
    /// under the line can leave the window (TabDrag, TabLift). A pinned
    /// split travels as one row.
    @ViewBuilder
    private func tabRow(_ row: ColumnLayout<Tab>.Row, run: ColumnRun, index: Int, steps: [CGFloat], drawn: Drawn) -> some View {
        let tab = row.member
        // Not named by its tab: the column's scroll finds the tab you go to
        // by a mark at its place, built whether its row is or not (column).
        let item = rowItem(tab, tabs: drawn.tabs, splits: drawn.splits, activeID: drawn.active,
                           interactive: drawn.live, close: { browser.closeTab(tab) })
        if drawn.live {
            let open = run.area == .open
            item
                .modifier(RowGapSource(away: row.away, landing: settling?.tab == tab.id ? settling?.offset ?? 0 : 0))
                .modifier(Carried(index: index, steps: steps, space: "rows",
                                  groupDestination: open ? { source, point in openGroup(for: source, at: point) } : nil,
                                  outside: { browser.dragOut(tab) },
                                  browser: open ? browser : nil, tab: tab,
                                  cross: { overSquares(tab, $0) },
                                  land: { landOnSquares(tab, $0) }, faded: crossing?.tab == tab.id,
                                  holding: { held in
                                      carryingGroup = held ? run.group : nil
                                      inHand = held ? .tab(tab.id) : nil
                                      lifting = held
                                      if !held { putDown() }
                                  },
                                  gap: { carrying(.tab(tab.id), row: tab, at: $0) },
                                  placed: { placed($0) }, back: PressBack(browser: browser, pin: tab),
                                  keep: { browser.arrangement() },
                                  keptInView: true) { shift(tab, along: run, to: $0) })
        } else {
            item
        }
    }

    /// A group, in either area: its heading and its tabs on its surface,
    /// carried by its heading along its area as a tab is, the others making
    /// way, and across the line, where the other area parts for it.
    @ViewBuilder
    private func groupView(_ held: ColumnLayout<Tab>.Group, in area: ColumnArea, index: Int, steps: [CGFloat],
                           laid: ColumnLayout<Tab>, drawn: Drawn, sight: ColumnSight) -> some View {
        let group = held.group
        let run = ColumnRun(area: area, group: group.id)
        let rowSteps = laid.steps(of: held)
        let places = Self.places(held.rows)
        let members = held.members
        // Lit while a tab carried over it would join it, which shows where
        // it would go even folded.
        let lit = drawn.live && carry?.place.map { ColumnRun(area: $0.area, group: $0.group) == run } == true
        let folded = group.isLive ? group.collapsed : members.isEmpty
        let surface = SideGroup(colour: group.colour, folded: folded, lit: lit, showsRows: held.showsRows,
                                indent: GroupLook.indent) {
            GroupHeading(browser: browser, group: group, interactive: drawn.live)
                .id(SideItemID.group(group.id))
        } rows: {
            // Its rows each at its place under the heading, only those in
            // sight built, as at the top of an area; all of them while it is
            // carried, drawn under the hand wherever it was laid out.
            let stack = laid.rows(of: held)
            let rowsSight = sight.keep.contains(group.id) ? ColumnSight.all : sight
            ColumnPlaces(height: stack.height) {
                ForEach(held.rows.filter(rowsSight.builds)) { piece in
                    Group {
                        switch piece {
                        case .gap(let rect):
                            RowGapSlot(height: rect.height, frame: gapFrame)
                        case .post(let post, _):
                            FeedItemRow(browser: browser, prefs: prefs, item: post, interactive: drawn.live)
                        case .row(let row):
                            tabRow(row, run: run, index: places[piece.id] ?? 0, steps: rowSteps, drawn: drawn)
                        case .group:
                            EmptyView()
                        }
                    }
                    .lineTop(piece.frame.minY - stack.top)
                }
            }
        }
        if drawn.live {
            surface
                .modifier(RowGapSource(away: held.away, landing: settling?.tab == group.id ? settling?.offset ?? 0 : 0))
                .modifier(Carried(index: index, steps: steps, space: "rows",
                                  holding: { now in
                                      carryingGroup = now ? group.id : nil
                                      inHand = now ? .group(group.id) : nil
                                      lifting = now
                                      if !now { putDown() }
                                  },
                                  gap: { carrying(.group(group.id), row: nil, at: $0) },
                                  placed: { placed($0, group: group.id) }, keptInView: true,
                                  pickupBottom: group.isLive ? held.heading.maxY : nil) { shift(group: group.id, in: area, to: $0) })
                // Over the others while it, or one of its tabs, is carried.
                .zIndex(carryingGroup == group.id ? 1 : 0)
        } else {
            surface
        }
    }

    /// The run under the pins: with groups on, the tabs in no group and the
    /// groups as they stand (Browser.sideItems); else every tab.
    private var runItems: [SideItem] {
        prefs.usesTabGroups ? browser.sideItems : looseTabs.map(SideItem.tab)
    }

    // MARK: - carried along the column

    /// A tab carried along its own run, moved as it goes, the others making
    /// way (Carried): in its group, or at the top of its area.
    private func shift(_ tab: Tab, along run: ColumnRun, to index: Int) {
        switch run.area {
        case .open:
            if let group = run.group {
                browser.move(tab, within: group, to: index)
            } else if prefs.usesTabGroups {
                browser.moveItem(.tab(tab.id), to: index)
            } else {
                browser.moveDisplayedTab(tab, to: index + browser.displayedPinCount)
            }
        case .kept:
            browser.moveKept(carrying: tab, in: run.group, to: index)
        }
    }

    /// A group carried along its own area, moved as it goes.
    private func shift(group id: UUID, in area: ColumnArea, to index: Int) {
        switch area {
        case .open: browser.moveItem(.group(id), to: index)
        case .kept: browser.move(group: id, to: ColumnPlace(area: .kept, index: index))
        }
    }

    /// The run something carried is along: a tab's area and its group in
    /// it, a group's area; none for a square, whose run is the grid's.
    private func run(of carried: SideItemID) -> ColumnRun? {
        switch carried {
        case .tab(let id):
            guard let tab = browser.tabs.first(where: { $0.id == id }), let area = browser.area(of: tab) else { return nil }
            switch area {
            case .kept: return ColumnRun(area: .kept, group: browser.keptGroup(of: tab))
            case .open: return ColumnRun(area: .open, group: prefs.usesTabGroups ? browser.group(of: tab) : nil)
            }
        case .group(let id):
            return browser.area(ofGroup: id).map { ColumnRun(area: $0) }
        }
    }

    /// The one carry (ColumnCarry). Something carried along its own run —
    /// its group, or the top of its area — moves as it goes, the others
    /// making way (Carried). Carried over another, that run parts for it
    /// where it would land, its own place closing behind it: above the
    /// line or under it, in a group in either, at the top of either, or on
    /// another device. Over one that won't take it, nothing opens and it
    /// holds still. As Arc's and Safari's columns show it, so where it will
    /// go is always in sight. `row`: the tab's row, nil for a group.
    private func carrying(_ carried: SideItemID, row tab: Tab?, at point: CGPoint?) -> CarryGap {
        guard let point, point.x >= -PinDrop.sideSlack, point.x <= width - 20 + PinDrop.sideSlack else {
            showCarry(nil)
            return .none
        }
        let laid = layout(carrying: carry)
        // The page picked up — a pair's half, either one — is what another
        // device is sent, and what it may have open already.
        let source = tab.map { TabDrag.shared.source(of: $0) ?? $0 }
        // A pair's half shown leaving it is carried on its own, one page;
        // the pair whole, its lines.
        let half = tab.map { tab in
            PairSeparation.shared.leaving.map { browser.split(for: tab)?.contains($0) == true } ?? false
        } ?? false
        var target: ColumnCarry.Target?
        var refused = false
        let answer = tab.flatMap { row in source.flatMap { device(for: sending($0, row: row), at: point, in: laid) } }
        switch answer {
        case .takes(let device):
            target = .device(device)
        case .refuses:
            // Over a device's group that won't take it — a pin at its home,
            // a page that device has open already, or one the devices
            // aren't shown: nothing parts, and it stays as it was picked
            // up, said if let go there (refused). Falling through to the
            // head of the kept area, letting go there pinned a tab that was
            // being sent, and moved a pin the device had turned down.
            break
        case nil:
            let unit = half ? source : tab
            let heading = unit.map { $0.pin != nil && $0.everywhere } ?? false
            let aim = laid.aim(for: carried, from: run(of: carried), at: point, holding: carry?.place, heading: heading) { place in
                switch carried {
                case .tab: unit.map { browser.takes($0, at: place, detaching: half) } ?? false
                case .group(let id): browser.takes(group: id, at: place)
                }
            }
            switch aim {
            case .along: break
            case .refused: refused = true
            case .place(let place): target = .place(place)
            }
        }
        let next = target.map { ColumnCarry(carried: carried, target: $0, height: height(of: carried, half: half, in: laid), whole: !half) }
        showCarry(next)
        // Turned down by a device, it stays here as it was, as one it takes
        // does: the places it took on the way given back.
        guard let next else { return answer != nil ? .copy : refused ? .held : .none }
        return next.moves ? .away : .copy
    }

    /// The room what is carried needs: a tab's line, a pair's lines, or a
    /// half's one; a group as tall as it was drawn when it left.
    private func height(of carried: SideItemID, half: Bool, in laid: ColumnLayout<Tab>) -> CGFloat {
        switch carried {
        case .tab(let id):
            guard !half, let tab = browser.tabs.first(where: { $0.id == id }) else { return rowHeight }
            return CGFloat(lines(of: tab, splits: browser.splits)) * rowHeight
        case .group(let id):
            if let carry, carry.carried == carried { return carry.height }
            for area in [ColumnArea.kept, .open] {
                for case .group(let held) in laid[area].pieces where held.group.id == id { return held.frame.height }
            }
            return rowHeight
        }
    }

    /// What another device's group under the hand makes of the pages
    /// carried over it (sending), nil when it is over none: it takes them
    /// when it takes any one of them — one the other devices can be shown
    /// (Sync.page(of:in:)) and that device hasn't open already — to open
    /// there too; the others are said to be turned down when let go
    /// (Browser.send). Kept a little past its edge, as a group keeps a tab
    /// (GroupDropFrames.resolve).
    ///
    /// A pin, row or square, goes only once it has gone on from its home:
    /// what goes is the page its row shows it on, and the pin stays here as
    /// it is. At its home it is on every device already.
    private func device(for pages: [Tab], at point: CGPoint, in laid: ColumnLayout<Tab>) -> DeviceAnswer? {
        guard Sync.shared.on, let over = laid.device(at: point.y, holding: carry?.device),
              // Drawn, so heard of: a group is laid out only for a device
              // with tabs (devices(in:)).
              let device = Sync.shared.devicesWithTabs.first(where: { $0.device == over }) else { return nil }
        // The same rules, and words, as Send to in a menu.
        return Sync.shared.refusal(sending: pages, from: browser.spaceID, to: device).map(DeviceAnswer.refuses) ?? .takes(over)
    }

    /// The pages a drop on a device sends: `source`, the page picked up
    /// with `row` (a pair's half, either one), or every tab picked with it,
    /// pins and tabs alike (Browser.travelling).
    private func sending(_ source: Tab, row: Tab) -> [Tab] {
        browser.isPickedAmongOthers(row) ? browser.travelling(with: row) : [source]
    }

    /// Let go on `device`, which takes some of what is carried: each page
    /// it takes opened there, as Send to sends them (Browser.send). Nothing
    /// is said of what went, which comes into the group under the hand;
    /// what was turned down is.
    private func send(_ source: Tab, row: Tab, to device: String) {
        guard let tabs = Sync.shared.devicesWithTabs.first(where: { $0.device == device }) else { return }
        browser.send(sending(source, row: row), to: tabs)
    }

    /// What a device's group makes of a tab carried over it (device(for:)):
    /// it opens the page there, or says why not if let go.
    private enum DeviceAnswer: Equatable {
        case takes(String)
        case refuses(String)

        var refusal: String? {
            if case .refuses(let why) = self { return why }
            return nil
        }
    }

    /// Let go at `point`, in the rows' space, over a device's group that
    /// won't take any of `pages`: letting go on a device is asking it to
    /// open them, and an ask turned down is told, not only shown (#25).
    /// True when it was, and nothing else is done with them. Asked where
    /// the hand let go, not where it last moved: a let-go just past the
    /// group, or out of the window, is not one.
    private func refused(_ pages: [Tab], at point: CGPoint) -> Bool {
        guard point.x >= -PinDrop.sideSlack, point.x <= width - 20 + PinDrop.sideSlack,
              let why = device(for: pages, at: point, in: layout(carrying: carry))?.refusal else { return false }
        browser.announce(why)
        return true
    }

    /// The open group a tab under the line is over, for a pair's half let
    /// go there with Split View on (Carried, TabDrag): none for what a group
    /// can't take.
    private func openGroup(for tab: Tab, at point: CGPoint) -> GroupDropTarget? {
        guard prefs.usesTabGroups, tab.pin == nil, !tab.shy, !tab.bench else { return nil }
        let laid = layout(carrying: carry)
        guard laid.area(at: point.y) == .open else { return nil }
        return GroupDropFrames.resolve(CGPoint(x: laid.width / 2, y: point.y), frames: laid.dropFrames(in: .open),
                                       groups: laid.groups(in: .open), excluding: tab.id,
                                       holding: carry?.group ?? browser.group(of: tab))
    }

    /// The gap moved, on the column's settle, the rows between parting and
    /// closing; a tap of the trackpad when it opens in another run.
    private func showCarry(_ next: ColumnCarry?) {
        guard next != carry else { return }
        if let next, next.run != carry?.run {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        withAnimation(Motion.settle) { carry = next }
        spring(toward: next)
    }

    /// Resting on a folded group, in either area, it opens after a moment,
    /// as Finder's folders spring open, so the tab can be placed among its
    /// tabs; one opened so and then left folds again.
    private func spring(toward next: ColumnCarry?) {
        let over = next?.group.flatMap { id in browser.columnGroup(id)?.collapsed == true ? id : nil }
        if let sprung, next?.group != sprung { foldAgain() }
        guard over != springing?.group else { return }
        springing?.work.cancel()
        springing = nil
        guard let over else { return }
        let work = DispatchWorkItem {
            guard springing?.group == over, browser.columnGroup(over)?.collapsed == true else { return }
            springing = nil
            sprung = over
            withAnimation(GroupLook.fold) { browser.toggleTabGroup(over) }
        }
        springing = (over, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + ColumnCarry.spring, execute: work)
    }

    /// The group opened for the carry, folded again: the tab went elsewhere.
    private func foldAgain() {
        guard let id = sprung else { return }
        sprung = nil
        if browser.columnGroup(id)?.collapsed == false {
            withAnimation(GroupLook.fold) { browser.toggleTabGroup(id) }
        }
    }

    /// A tab let go with a gap open for it: it goes there, where it was
    /// shown it would, by the column's move (Browser.move(_:to:)) — pinned
    /// above the line, unpinned under it, a pair whole or the half shown
    /// leaving it. Onto another device, the page picked up is opened there,
    /// and kept here, sliding home as it comes into that device's list.
    private func placed(_ drop: CarriedDrop) -> Bool {
        guard let carry, let row = drop.row, carry.carried == .tab(row.id) else {
            // Let go over a device's group that wouldn't take it: said, and
            // the tab left where it was.
            guard carry == nil, let row = drop.row else { return false }
            return refused(sending(drop.source ?? row, row: row), at: drop.point)
        }
        // Into the group it opened: it stays open.
        if carry.group == sprung { sprung = nil }
        let source = drop.source ?? row
        switch carry.target {
        case .device(let device):
            withAnimation(Motion.settle) {
                send(source, row: row, to: device)
                self.carry = nil
            }
        case .place(let place):
            let detaching = drop.detaching || !carry.whole
            let moving = detaching ? source : row
            land(moving.id, drawn: drop.drawn) { browser.move(carrying: moving, to: place, detaching: detaching) }
        }
        return true
    }

    /// A group let go with a gap open for it in the other area: a kept group
    /// there, or an open one (Browser.move(group:to:)).
    private func placed(_ drop: CarriedDrop, group id: UUID) -> Bool {
        guard let carry, carry.carried == .group(id), let place = carry.place else { return false }
        land(id, drawn: drop.drawn) { browser.move(group: id, to: place) }
        return true
    }

    /// Into the gap: what was carried goes at once — on the column's settle
    /// it slid back to its old place as it faded, a second one beside the
    /// first — and is drawn anew in the gap, which is just its size,
    /// starting under the hand (`drawn`, its leading edge in the rows'
    /// space) and settling into it.
    private func land(_ id: UUID, drawn: CGFloat?, move: () -> Void) {
        var offset: CGFloat = 0
        if let drawn, let top = gapFrame.top { offset = drawn - top }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            move()
            carry = nil
            settling = RowLanding(tab: id, offset: offset)
        }
        DispatchQueue.main.async {
            withAnimation(Motion.settle) { settling = nil }
        }
    }

    /// Put down, let go or called off: no gap, no group left open that it
    /// opened.
    private func putDown() {
        springing?.work.cancel()
        springing = nil
        if carry != nil { withAnimation(Motion.settle) { carry = nil } }
        foldAgain()
    }

    // MARK: - carried between the squares and the rows

    /// The space a carried thing's point is measured in.
    private enum From { case pins, rows }

    /// The place open in the grid, while a tab is carried over it.
    private var ghostSquare: Int? { crossing?.slot }

    /// The tab being carried over the grid, while it is.
    private var crossingTab: Tab? {
        crossing.flatMap { crossing in browser.tabs.first { $0.id == crossing.tab } }
    }

    /// A square being carried out over the rows.
    private var carriedPin: Bool {
        guard case .tab(let id)? = carry?.carried, let tab = browser.tabs.first(where: { $0.id == id }) else { return false }
        return tab.pin != nil && !tab.listed
    }

    private func columnPoint(_ point: CGPoint, from: From) -> CGPoint {
        let origin: CGPoint
        switch from {
        case .pins: origin = frames.grid?.origin ?? .zero
        case .rows: origin = frames.rows.origin
        }
        return CGPoint(x: point.x + origin.x, y: point.y + origin.y)
    }

    /// Where among the squares `tab` would land with the hand at `point`
    /// (the column's space): nil off the grid, or for what it won't take —
    /// a private tab, a split with a draft, a square already there.
    private func squareSlot(for tab: Tab, at point: CGPoint) -> Int? {
        let squares = browser.squarePins.filter { $0.id != tab.id }
        let gridShown = !squares.isEmpty || ghostSquare != nil
        guard PinDrop.zone(point, width: width - 20, gridBottom: gridShown ? frames.grid?.maxY : nil) == .squares else { return nil }
        let takes = tab.pin == nil ? browser.pinsByDrag(tab) : tab.listed
        guard takes else { return nil }
        let origin = gridShown ? frames.grid?.origin ?? .zero : .zero
        let slot = PinDrop.gridSlot(CGPoint(x: point.x - origin.x, y: point.y - origin.y),
                                    cells: pinCells(squares.count + 1))
        return browser.pinSlot(tab, listed: false, proposed: slot)
    }

    /// A row carried over the squares: the grid opens a place where it
    /// would land, and says so once, by touch, as it starts to. True while
    /// it does; the rows then let go of it.
    private func overSquares(_ tab: Tab, _ point: CGPoint) -> Bool {
        let now = squareSlot(for: tab, at: columnPoint(point, from: .rows)).map { PinDrop.Crossing(tab: tab.id, slot: $0) }
        if now != crossing {
            if crossing == nil, now != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            withAnimation(Motion.settle) { crossing = now }
        }
        return now != nil
    }

    /// A row let go (nil: called off): over the grid, a square where it was
    /// shown it would land (Browser.square). True when the grid took it.
    private func landOnSquares(_ tab: Tab, _ point: CGPoint?) -> Bool {
        let shown = crossing?.tab == tab.id ? crossing?.slot : nil
        guard point != nil, let shown else {
            if crossing != nil { withAnimation(Motion.settle) { crossing = nil } }
            return false
        }
        withAnimation(Motion.settle) {
            crossing = nil
            browser.square(carrying: tab, at: shown)
        }
        return true
    }

    /// A square carried out over the rows: they part for it where it would
    /// land, as for any tab carried there (`carrying`). What they show while
    /// the hand is past the grid, and the grid then holds still; nil while
    /// it is over the grid.
    private func squareOverRows(_ tab: Tab, _ point: CGPoint) -> CarryGap? {
        let at = columnPoint(point, from: .pins)
        let gridBottom = browser.squarePins.isEmpty ? nil : frames.grid?.maxY
        guard PinDrop.zone(at, width: width - 20, gridBottom: gridBottom) == .rows else {
            _ = carrying(.tab(tab.id), row: tab, at: nil)
            return nil
        }
        return carrying(.tab(tab.id), row: tab, at: CGPoint(x: at.x - frames.rows.minX, y: at.y - frames.rows.minY))
    }

    /// A square let go (nil: called off): over the rows, where they parted
    /// for it — a row above the line, a tab under it. True when they took it.
    private func squareLand(_ tab: Tab, _ point: CGPoint?) -> Bool {
        guard point != nil, let carry, carry.carried == .tab(tab.id) else {
            if let point, carry == nil {
                let at = columnPoint(point, from: .pins)
                let gridBottom = browser.squarePins.isEmpty ? nil : frames.grid?.maxY
                if PinDrop.zone(at, width: width - 20, gridBottom: gridBottom) == .rows {
                    _ = refused(sending(tab, row: tab), at: CGPoint(x: at.x - frames.rows.minX, y: at.y - frames.rows.minY))
                }
            }
            putDown()
            return false
        }
        if carry.group == sprung { sprung = nil }
        withAnimation(Motion.settle) {
            switch carry.target {
            case .device(let device): send(tab, row: tab, to: device)
            case .place(let place): browser.move(carrying: tab, to: place)
            }
            self.carry = nil
        }
        putDown()
        return true
    }

    /// The New Tab row where new tabs go: at the top of yours, under the
    /// line, with new tabs going to the top (Settings › Tabs); else under
    /// them all.
    private var newTabOnTop: Bool { prefs.newTabPlace == .top }

    /// The foot's door and its margin beneath.
    private var footHeight: CGFloat { 26 + 10 }
    /// Between what plays in another tab and the foot's doors.
    private static let playerGap: CGFloat = 4

    /// The New Tab row: under the line at the top of your tabs, or under
    /// them all (newTabOnTop). Never somewhere to put what is carried, from either area: the hand
    /// over it is over the head of your tabs, or their foot with it under
    /// them all (ColumnLayout.topLevel), and while a row, a group or a
    /// square is carried it doesn't light, as a place to drop would, nor
    /// answer the pointer at all.
    @ViewBuilder
    private var newTab: some View {
        let carried = lifting || carry != nil || crossing != nil
        Quiet(icon: "plus", title: "New tab", height: rowHeight, size: prefs.sideTitle,
              lit: browser.launching) { browser.launch() }
            .overlay { GroupMenuArea(menu: columnMenu) }
            .allowsHitTesting(!carried)
    }

    /// What a right-click on the column's own places offers: the New Tab
    /// row, the line and the room under the tabs (ColumnMenu).
    private func columnMenu() -> NSMenu {
        ColumnMenu.make(for: browser, clears: hasLooseTabs)
    }

    /// One small door at the bottom: the settings.
    private var foot: some View {
        SideFoot(browser: browser, prefs: prefs, fetches: browser.fetches)
    }

}

/// The row at the bottom of the column: the profile, the space's door and
/// downloads. The extensions are the address bar's (AddressBar).
private struct SideFoot: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var fetches: Fetches

    var body: some View {
        HStack(spacing: 2) {
            if Profiles.shared.several { ProfileBadge(browser: browser) }
            if prefs.usesSpaces { SpaceDot(browser: browser) }
            // Only while a download is running, and a moment after.
            FetchDoor(browser: browser, fetches: fetches, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }
}

/// The pinned squares' grid, every cell laid out at once. A lazy grid makes
/// its cells only once the column is on screen, where the column's slide
/// can't take them along: folded with ⌘S and brought back, the squares stood
/// in place while the column came in beneath them. A dozen squares need no
/// laziness.
private struct PinGrid: Layout {
    /// Each square's place, worked out by the column (see pinCells).
    let cells: [CGRect]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: cells.map(\.maxX).max() ?? 0, height: cells.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() where cells.indices.contains(index) {
            let cell = cells[index]
            subview.place(
                at: CGPoint(x: bounds.minX + cell.minX, y: bounds.minY + cell.minY),
                proposal: ProposedViewSize(width: cell.width, height: cell.height)
            )
        }
    }
}

/// A pinned tab as a cell in the block at the top of the column — as wide as
/// its row asks for, but never taller than the classic square, so a row with
/// room to spare turns into a wide, short button rather than a bigger icon.
private struct PinSquare: View, Equatable {
    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    let live: Bool
    var width: CGFloat = 34
    var height: CGFloat = 34
    /// Its letter being changed.
    private let lettering: Bool
    private let selected: Bool
    /// Picked with ⌘ or ⇧ along with others: its press leaves the pick be.
    private let pickedAmongOthers: Bool
    /// The peek it holds, up over it or waiting on it (Peek.swift).
    private let peek: Tab?
    /// Pressed and pointed at: not in another space's column passing by.
    private let interactive: Bool
    private let pair: TabSplit?
    private let pages: [Tab]

    init(browser: Browser, prefs: Preferences, tab: Tab, live: Bool,
         width: CGFloat = 34, height: CGFloat = 34, interactive: Bool = true, parked: Parked? = nil) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        let splits = parked?.splits ?? browser.splits
        let pair = prefs.splitView ? splits.first { $0.left == tab.id } : nil
        self.pair = pair
        let row = parked?.tabs ?? browser.tabs
        pages = pair?.tabs.compactMap { id in row.first { $0.id == id } } ?? []
        let front = interactive ? browser.liveID : parked?.active
        self.live = live || front.map { pair?.contains($0) == true } == true
        self.width = width
        self.height = height
        self.interactive = interactive
        lettering = browser.editingPin == tab.id
        selected = browser.selectedTabIDs.contains(tab.id)
        pickedAmongOthers = browser.isPickedAmongOthers(tab)
        peek = browser.peekPage(for: tab)
    }

    static func == (a: PinSquare, b: PinSquare) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.live == b.live && a.width == b.width && a.height == b.height
            && a.pair == b.pair && a.interactive == b.interactive && a.lettering == b.lettering && a.selected == b.selected
            && a.pickedAmongOthers == b.pickedAmongOthers && a.peek === b.peek && a.pages.elementsEqual(b.pages, by: ===)
    }

    @State private var hovering = false
    @State private var selectedOnPress = false
    @State private var pressed = false

    /// What taking it out would do (CloseMark): put down, or, put down
    /// already, delete. A square shows no mark, but VoiceOver names it.
    private var closeMark: CloseMark { CloseMark.of(tab, putsAway: false) }

    /// The colour its glow takes while it is in front: its site icon's own.
    private var accent: Color? {
        guard prefs.glyph == .icons, let icon, let colour = IconAccent.of(icon) else { return nil }
        return Color(nsColor: colour)
    }

    private var icon: NSImage? {
        tab.icon ?? StarterPin.all.first { $0.home == tab.address?.absoluteString }?.icon
    }

    /// Everything drawn inside scales off the shorter edge — the one that
    /// stays put — so the glyph sits at its usual size, centred, rather than
    /// stretching to chase the width.
    private var scale: CGFloat { min(width, height) }

    /// A split has one square. Its other pages can start a call too.
    @StateObject private var otherPages = TabsChanging()
    private var capturePages: [Tab] { pages.isEmpty ? [tab] : pages }

    var body: some View {
        Group {
            if lettering {
                PinField(browser: browser, tab: tab)
            } else if let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
            } else if let pair {
                PairSquareIcons(split: pair, tabs: pages, scale: scale, icons: prefs.glyph == .icons)
                    .frame(width: width * 0.8, height: height * 0.8)
            } else if tab.loading {
                // Its page on the way, as a row's ring says.
                Ring(size: scale * 11 / 34)
            } else if prefs.glyph == .icons, let icon {
                // At rest or not, a pin looks the same: it is always there.
                Mark(icon: icon, letter: tab.pin ?? "", size: scale * 16 / 34)
            } else {
                Text(tab.pin ?? "")
                    .font(.system(size: scale * 12 / 34, weight: .medium))
                    .foregroundStyle(live ? Palette.ink : greys.muted)
            }
        }
        .frame(width: scale * 16 / 34, height: scale * 16 / 34)
        .frame(width: width, height: height)
        .background {
            Group {
                if live {
                    // Darker than the resting squares' grey by as much as a live
                    // row is darker than the white it sits on (Drice: the live
                    // pin barely showed among the others); with a site icon
                    // of some colour, lit in it too (PinGlow).
                    RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous)
                        .fill(greys.pinLive)
                        .overlay { if let accent { PinGlow(colour: accent, radius: scale * 9 / 34) } }
                } else {
                    RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous)
                        .fill(selected ? greys.wash :
                              hovering ? greys.hover : greys.tile)
                }
            }
            // Lit at once when it comes to the front, as a row is.
            .animation(nil, value: live)
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            // The peek it holds, up or waiting.
            if let page = peek {
                PeekBadge(page: page, size: scale * 16 / 34)
                    .offset(x: scale * 4 / 34, y: -scale * 4 / 34)
            }
        }
        .overlay(alignment: .topLeading) {
            CaptureDot(tabs: capturePages)
                .padding(3)
                .allowsHitTesting(false)
        }
        .onChange(of: pages.map(ObjectIdentifier.init), initial: true) { _, _ in
            otherPages.follow(pages.filter { $0 !== tab })
        }
        .animation(Motion.quick, value: peek?.id)
        // Gives under the button as a row does, with the same setting.
        .modifier(Give(pressed: pressed && prefs.tabsGive))
        .contentShape(RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous))
        .modifier(TabPress(enabled: !lettering && !pickedAmongOthers, active: live, selected: $selectedOnPress,
                           pressing: $pressed) {
            browser.clearTabSelection()
            browser.select(browser.entry(tab))
        })
        .modifier(OneClick(double: live) {
            guard !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
            browser.clearTabSelection()
            if live { browser.goHome(tab) } else { browser.select(browser.entry(tab)) }
        })
        .modifier(ModifiedTabClick { browser.extendTabSelection(to: tab, modifiers: $0) })
        .modifier(OptionClick { if !lettering { browser.optionClick(tab) } })
        // Put down, like ⌘W: close() is what knows a pin isn't removed.
        .overlay { MiddleClick { browser.close(tab) } }
        .onHover { hovering = $0 }
        // Its title, which a square has no room for, and more: the card
        // takes the tooltip's place.
        .tabHoverCard(tab, in: browser, enabled: interactive && !lettering)
        .contextMenu { TabMenu(browser: browser, tab: tab, close: { browser.close(tab) }) }
        // One thing to VoiceOver, as a row is, its letter's field apart.
        .modifier(TabAccessibility(label: tab.label, live: live, open: lettering, closing: closeMark.name) {
            guard interactive else { return }
            browser.clearTabSelection()
            browser.select(browser.entry(tab))
        } close: {
            guard interactive else { return }
            if closeMark == .delete { browser.deletePin(tab) } else { browser.close(tab) }
        } menu: {
            if interactive { TabAccessibility.showMenu(TabMenu(browser: browser, tab: tab, close: { browser.close(tab) })) }
        })
        .accessibilityValue(CaptureSign.words(capturePages))
        .animation(nil, value: hovering)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

/// The icons of a split pinned whole, in one square: each page's where the
/// page stands in the split, side by side or stacked, as the split is laid.
private struct PairSquareIcons: View {
    let split: TabSplit
    let tabs: [Tab]
    let scale: CGFloat
    let icons: Bool

    /// Laid evenly: a square is too small for the shares to mean much.
    private var even: TabSplit {
        var even = split
        even.makeEven()
        return even
    }

    var body: some View {
        GeometryReader { geo in
            let laid = even.geometry(in: geo.size, gutter: scale * 2 / 34)
            let side = min(scale * (tabs.count > 2 ? 11 : 14) / 34,
                           laid.pages.map { min($0.width, $0.height) }.min() ?? 0)
            ZStack(alignment: .topLeading) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    if index < laid.pages.count {
                        PairSquareIcon(tab: tab, size: side, icons: icons)
                            .frame(width: side, height: side)
                            .position(x: laid.pages[index].midX, y: laid.pages[index].midY)
                    }
                }
            }
        }
    }
}

private struct PairSquareIcon: View {
    @ObservedObject var tab: Tab
    let size: CGFloat
    let icons: Bool

    var body: some View {
        Mark(icon: icons ? tab.icon : nil, letter: tab.pin ?? tab.monogram, size: size)
    }
}

/// The pinned tab in front, lit in its site icon's colour, as Dia's is: a
/// wash of it, a soft glow in from the edge, and the edge itself.
private struct PinGlow: View {
    let colour: Color
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(colour.opacity(0.16))
            shape.strokeBorder(colour.opacity(0.55), lineWidth: 5)
                .blur(radius: 4)
                .clipShape(shape)
            shape.strokeBorder(colour.opacity(0.9), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

/// One tab, as a line in the column.
///
/// It doesn't watch the Browser. The little of it a row shows is read as the
/// column makes the row, and a row is drawn again only when that, its tab or
/// the settings change (==): watching the whole Browser, every row was drawn
/// again for anything that changed in the window. The Browser is kept for
/// what a click on the row does.
private struct SideRow: View, Equatable {
    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    let live: Bool
    let close: () -> Void
    var interactive = true
    /// Its address being typed in the row.
    private let editing: Bool
    /// Picked with ⌘ or ⇧.
    private let selected: Bool
    /// Picked along with others: its press leaves the pick be.
    private let pickedAmongOthers: Bool
    /// The peek it holds, up over it or waiting on it (Peek.swift).
    private let peek: Tab?
    /// Its cross is a minus: closing it puts its page away (Browser.putsAway).
    private let putsAway: Bool
    /// In a group, in either area — a kept group, or an open one with
    /// groups on: a page put away or put down from it stays a row there.
    private let grouped: Bool

    init(browser: Browser, prefs: Preferences, tab: Tab, live: Bool,
         close: @escaping () -> Void, interactive: Bool = true) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        self.live = live
        self.close = close
        self.interactive = interactive
        editing = browser.editingTab == tab.id
        selected = browser.selectedTabIDs.contains(tab.id)
        pickedAmongOthers = browser.isPickedAmongOthers(tab)
        peek = browser.peekPage(for: tab)
        putsAway = browser.putsAway(tab)
        grouped = browser.area(of: tab) == .kept
            ? browser.keptGroup(of: tab) != nil
            : prefs.usesTabGroups && browser.group(of: tab) != nil
    }

    /// The close action is left out: it closes the same tab every time.
    static func == (a: SideRow, b: SideRow) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.live == b.live && a.interactive == b.interactive && a.editing == b.editing
            && a.selected == b.selected && a.pickedAmongOthers == b.pickedAmongOthers
            && a.peek === b.peek && a.putsAway == b.putsAway
            && a.grouped == b.grouped
    }

    @State private var hovering = false
    @State private var memory: String?
    @State private var selectedOnPress = false
    @State private var pressed = false
    /// The pointer on the home's icon of a pin away from it (HomeDoor).
    @State private var homeHovering = false

    /// The ring, which stays for as long as the page loads and so keeps a
    /// place of its own at the end of the row. The cross is only there under
    /// the pointer, and takes none.
    private var status: Bool { !editing && tab.loading }
    /// The speaker, just after the icon (Speaker), while the page plays or
    /// is muted.
    private var speaker: Bool { !editing && !tab.loading && (tab.noisy || tab.muted) }
    /// A pinned row holding a peek: the peek's icon at its end, as on a
    /// square's corner.
    private var peeking: Bool { !editing && tab.pin != nil && peek != nil }
    /// Keep the mark clear of the cross and its fade. A shortcut number
    /// already leaves room for both, and a peek takes part of that space.
    private static let crossFade: CGFloat = 16
    private static let crossEnd = RowCross.size + Metrics.rowCrossInset + 2
    private static let peekSize: CGFloat = 16
    private var badgeClearance: CGFloat {
        guard hovering, !status, !(interactive && shortcutNumbers[tab.id] != nil) else { return 0 }
        let reserved = peeking ? Metrics.rowSpacing + Self.peekSize + Metrics.rowCrossInset : Metrics.rowInset
        return Self.crossFade + Self.crossEnd - reserved
    }
    /// A loose row holding a peek: a mark before its title (PeekMark).
    private var peekMarked: Bool { !editing && tab.pin == nil && peek != nil }
    /// What the page warns of, on the row you're on: a glyph before its
    /// title (TabTitle).
    private var warning: AtRest? { live ? AtRest.warning(tab.restAddress) : nil }
    /// A pin already put down has nothing left to put down (#1050): its
    /// cross is a × that takes the pin out for good (Browser.deletePin).
    private var deletes: Bool { tab.pin != nil && tab.asleep }
    /// What its cross does, and says: close, put away, put down or delete.
    private var closeMark: CloseMark { CloseMark.of(tab, putsAway: putsAway) }
    /// A pin gone on from its page (Tab.wandered): its home's icon at the
    /// start, which takes it back there, then a slash and the page it is on.
    private var away: Bool { !editing && tab.wandered }
    /// How far the speaker sits from the row's start: after the icon, and
    /// after the slash too while the pin is away.
    private var speakerInset: CGFloat {
        if away { return Metrics.rowInset + prefs.sideMark + Self.slashPlace + Metrics.rowSpacing }
        return Metrics.rowInset + (tab.isBlank ? 0 : prefs.sideMark + Metrics.rowSpacing)
    }
    /// A title can fade under the cross. A capture button must stay clear
    /// of its whole click area, including before the pointer arrives.
    private var trailingInset: CGFloat {
        if status || peeking { return 0 }
        if !editing, tab.capture.devices, shortcutNumbers[tab.id] == nil {
            return Metrics.rowCrossInset + (RowCross.size + RowCross.reachWidth) / 2
        }
        return Metrics.rowInset
    }
    /// The slash's width, and its place after the icon, the space before it
    /// included: fixed, so the speaker laid over the row knows where to sit.
    private static let slashWidth: CGFloat = 4
    private static let slashPlace: CGFloat = 11
    /// A grouped tab put away or put down by hand, above the line or under
    /// it (Tab.rested): the row stays, dimmed, so the minus is seen to have
    /// done something, the same in both areas. One only not opened since
    /// launch, or put to sleep, holds no page either, but looks as a loose
    /// tab does. Read from the tab here, not when the column made the row:
    /// the column isn't drawn again when one of its tabs lets its page go.
    private var putAway: Bool { grouped && tab.rested && !live }

    var body: some View {
        let _ = Bench.count("row")
        line
            // One thing to VoiceOver (TabAccessibility). The speaker and the
            // way home, hidden with the row's other controls, are named
            // actions too while they show. While its address is typed, the
            // field is.
            .modifier(TabAccessibility(label: away ? tab.pageLabel : tab.label, live: live, open: editing,
                                       closing: closeMark.name, select: pressedBySpeech, close: {
                if interactive { closeByMark() }
            }, menu: {
                if interactive { TabAccessibility.showMenu(TabMenu(browser: browser, tab: tab, close: close)) }
            }))
            .accessibilityValue([editing ? nil : tab.pullRequestStatus?.label,
                                 CaptureSign.words([tab])]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityActions {
                if speaker { Button(tab.muted ? "Unmute Tab" : "Mute Tab", action: muteBySpeech) }
                if away { Button("Back to Pinned Page", action: homeBySpeech) }
                if interactive && !editing && tab.capture.devices { CaptureMenuItems(tab: tab) }
            }
            .animation(nil, value: hovering)
            .animation(Motion.glide, value: editing)
            .transition(.sideRow)
    }

    /// The row as drawn, and what the pointer does to it.
    private var line: some View {
        HStack(spacing: Metrics.rowSpacing) {
            HStack(spacing: Metrics.rowSpacing) {
                // The site's icon, or with Letters its letter: beside the
                // title either way, as Settings says (#919). Away, the
                // home's, then the slash. It stays while the tab is named,
                // the name typed where the title was.
                if !tab.isBlank {
                    HStack(spacing: 0) {
                        mark
                        if tab.pin != nil { slash }
                    }
                }
                if editing {
                    TabNameField(browser: browser, tab: tab.id, size: prefs.sideTitle)
                        .frame(height: 16)
                } else {
                    // The speaker's place: it is laid over it below, outside
                    // the row's press, so muting a tab doesn't also go to it.
                    if speaker { Color.clear.frame(width: RowCross.size, height: RowCross.size) }
                    CaptureSign(tab: tab, colour: colour)
                    if tab.bench {
                        // A script's tab, not yours.
                        Image(systemName: "flask")
                            .font(.system(size: 9))
                            .foregroundStyle(colour.opacity(0.7))
                    }
                    if tab.shy {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 9))
                            .foregroundStyle(colour.opacity(0.7))
                    }
                    if peekMarked { PeekMark(colour: colour) }
                    // A window the page asked for was refused (BlockedPopups).
                    PopupSign(browser: browser, tab: tab, colour: colour)
                    // The page is translated (Translate.swift).
                    TranslateSign(tab: tab, colour: colour)
                    TabTitle(label: away ? tab.pageLabel : tab.label, warning: warning, size: prefs.sideTitle, colour: colour,
                             memory: memory, pullRequestStatus: tab.pullRequestStatus, badgeClearance: badgeClearance)
                        // A new title arriving as the slash comes or goes
                        // takes its place at once: it moves with the slash,
                        // and is never laid over the old one as they fade.
                        .contentTransition(.identity)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, Metrics.rowInset)
            .padding(.trailing, trailingInset)
            .frame(height: prefs.sideRow)
            .contentShape(Rectangle())
            .modifier(TabPress(enabled: interactive && !editing && !pickedAmongOthers, active: live, selected: $selectedOnPress, pressing: $pressed) {
                browser.clearTabSelection()
                browser.select(tab)
            })
            .overlay(alignment: .leading) {
                if speaker {
                    Speaker(tab: tab)
                        .padding(.leading, speakerInset)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .leading) {
                // Over the icon, outside the row's press, so going home
                // doesn't also go to the row.
                if away && interactive {
                    HomeDoor(size: prefs.sideMark, hovering: $homeHovering) {
                        // A plain click only: with ⌘, ⇧ or ⌥ the click is the
                        // row's, which picks or splits as anywhere else on it.
                        guard TabClick.flags.intersection([.command, .shift, .option, .control]).isEmpty else { return }
                        browser.clearTabSelection()
                        if !live { browser.select(tab) }
                        browser.goHome(tab)
                    }
                    .padding(.leading, Metrics.rowInset - HomeDoor.margin)
                }
            }

            if peeking, let page = peek {
                // Under the pointer the cross takes its place, unless the
                // ring or the speaker already holds the end of the row.
                PeekBadge(page: page, size: Self.peekSize)
                    .opacity(hovering && !status ? 0 : 1)
            }

            if interactive, !editing, let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
                    .padding(.trailing, status ? 0 : 28)
            }

            if status {
                Ring()
                    .transition(.opacity)
                    .frame(width: 15, height: 15)
                    // The cross takes this place while the pointer is here.
                    .opacity(hovering ? 0 : 1)
            }
        }
        .padding(.trailing, status || peeking ? Metrics.rowCrossInset : 0)
        .frame(height: prefs.sideRow)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The title keeps its length under the pointer and fades out
        // beneath the cross, rather than being cut shorter, so its end
        // doesn't jump on each row the pointer passes.
        .mask {
            ZStack {
                Rectangle().opacity(hovering && !editing && !status ? 0 : 1)
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Self.crossFade)
                    Color.clear.frame(width: Self.crossEnd)
                }
            }
        }
        .overlay(alignment: .trailing) {
            if !editing {
                ZStack {
                    if hovering { cross }
                }
                .frame(width: RowCross.size, height: RowCross.size)
                .padding(.trailing, Metrics.rowCrossInset)
            }
        }
        .animation(Motion.quick, value: tab.loading)
        .animation(Motion.quick, value: speaker)
        .animation(Motion.quick, value: tab.blockedPopups.isEmpty)
        .animation(Motion.quick, value: tab.translation == nil)
        .animation(Motion.quick, value: peeking)
        .animation(Motion.quick, value: peekMarked)
        // The slash opens its place on the row's spring, the title moving
        // with it (see `slash`).
        .animation(Motion.settle, value: away)
        .onChange(of: away) { _, now in if !now { homeHovering = false } }
        // Lit at once when it comes to the front: nothing glides or fades
        // from the tab that was.
        .background { ground.animation(nil, value: live) }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .modifier(Give(pressed: pressed && prefs.tabsGive))
        .contentShape(RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))
        .modifier(OneClick(double: false) {
            guard interactive, !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
            browser.clearTabSelection()
            // The second click of a double-click names it, in place; the
            // address is the address bar's.
            if !live { browser.select(tab) } else if TabClick.count >= 2 { browser.beginTabRename(tab) }
        })
        .captureButtons(tab: tab, colour: colour, interactive: interactive)
        .modifier(ModifiedTabClick { if interactive && !editing { browser.extendTabSelection(to: tab, modifiers: $0) } })
        .modifier(OptionClick { if interactive && !editing { browser.optionClick(tab) } })
        .overlay { if interactive { MiddleClick(act: close) } }
        .tabMemoryTitle(tab, enabled: prefs.showsTabMemory && interactive && !editing, hovering: hovering, memory: $memory)
        .onHover(perform: hover)
        .tabHoverCard(tab, in: browser, enabled: interactive && !editing)
        .onAppear { if interactive { Bench.rowAppeared(tab.id, hover: hover) } }
        .onDisappear { if interactive { Bench.rowDisappeared(tab.id) } }
        .contextMenu { if interactive { TabMenu(browser: browser, tab: tab, close: close) } }
        .modifier(SplitDropMarks(browser: browser, tab: tab, on: interactive && prefs.splitView))
    }

    private func hover(_ over: Bool) { hovering = over }

    /// A pinned row is put down, not closed (see Browser.close), and says
    /// so with a minus; so is a grouped tab's page while it is open
    /// (closeTab). Put down, its × takes the pin out. The click is taken
    /// as a split's half takes it (CloseClick): a tap here never came in
    /// the column folded out over the page.
    private var cross: some View {
        RowCross(symbol: closeMark.symbol, height: prefs.sideRow)
            .help(closeMark.help)
            .overlay {
                CloseClick(armed: hovering, act: closeByMark)
                    .frame(width: RowCross.reachWidth, height: prefs.sideRow)
            }
            .closeClickOnly()
            .transition(.opacity)
    }

    /// Its cross pressed, or its named action: put down or put away as
    /// `close` does, or, put down already, the pin taken out.
    private func closeByMark() {
        if deletes { browser.deletePin(tab) } else { close() }
    }

    /// VoiceOver's press: to it, as a click.
    private func pressedBySpeech() {
        guard interactive, !editing else { return }
        browser.clearTabSelection()
        browser.pick(tab)
    }

    /// VoiceOver's mute, while the speaker shows.
    private func muteBySpeech() {
        if interactive && speaker { tab.toggleMute() }
    }

    /// VoiceOver's way home, while the pin is away (HomeDoor).
    private func homeBySpeech() {
        guard interactive, away else { return }
        browser.clearTabSelection()
        if !live { browser.select(tab) }
        browser.goHome(tab)
    }

    /// The icon, the same view at home and away, so going away or coming
    /// back changes only its picture where the two differ: away, the home's,
    /// on the square HomeDoor lights under the pointer.
    private var mark: some View {
        Mark(icon: prefs.glyph == .icons ? (away ? tab.homeIcon : tab.icon) : nil,
             letter: away ? tab.pin ?? tab.monogram : tab.monogram, size: prefs.sideMark, dim: putAway)
            .background {
                RoundedRectangle(cornerRadius: RowCross.corner, style: .continuous)
                    .fill(Palette.ink.opacity(away && homeHovering ? 0.1 : 0))
                    .padding(-HomeDoor.margin)
                    .animation(Motion.quick, value: homeHovering)
            }
    }

    /// The slash after the icon while the pin is away. Always there, its
    /// place opening and closing: it keeps to the title's side of that
    /// place, so it travels with the title as the title makes way or comes
    /// back, rather than fading where it stands while the title slides
    /// through it.
    private var slash: some View {
        Text("/")
            .font(.system(size: prefs.sideTitle))
            .foregroundStyle(greys.faint)
            .frame(width: Self.slashWidth)
            .frame(width: away ? Self.slashPlace : 0, alignment: .trailing)
            .clipped()
            .opacity(away ? 1 : 0)
            .accessibilityHidden(!away)
    }

    @ViewBuilder
    private var ground: some View {
        if live {
            ZStack(alignment: .leading) {
                Rectangle().fill(greys.wash)
                if prefs.showsReading {
                    GeometryReader { geo in
                        ReadingFill(meter: tab.meter, width: geo.size.width)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))
        } else if selected {
            RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                .fill(greys.wash)
        } else if hovering {
            RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                .fill(greys.hover)
        }
    }

    private var colour: Color {
        if live { return Palette.ink }
        let colour = hovering ? Palette.ink.opacity(0.7) : greys.muted
        return putAway ? colour.opacity(0.45) : colour
    }
}

/// What a tab's close mark does, read the same by every line that draws
/// one, a row or a split's half, and by VoiceOver on a square: a tab is
/// closed; a grouped tab's open page is put away, its row staying in the
/// group (Browser.putsAway); a pin is put down, and, put down already,
/// taken out for good (#1050). A minus for what stays, a cross for what
/// goes.
enum CloseMark: Equatable {
    case close, putAway, putDown, delete

    /// `putsAway`: Browser.putsAway(tab), read where the line is made.
    @MainActor
    static func of(_ tab: Tab, putsAway: Bool) -> CloseMark {
        if tab.pin != nil { return tab.asleep ? .delete : .putDown }
        return putsAway ? .putAway : .close
    }

    var symbol: String {
        switch self {
        case .putAway, .putDown: "minus"
        case .close, .delete: "xmark"
        }
    }

    /// Its name, as VoiceOver offers it.
    var name: String {
        switch self {
        case .close: "Close Tab"
        case .putAway: "Put Away"
        case .putDown: "Put Down"
        case .delete: "Delete"
        }
    }

    /// What the pointer resting on it is told.
    var help: String {
        switch self {
        case .close: "Close Tab"
        case .putAway: "Put Away: the page goes, the tab stays in its group"
        case .putDown: "Put Down: the page goes, the pin stays"
        case .delete: "Delete Pin"
        }
    }
}

/// A tab's row or pinned square as one thing to VoiceOver, named by the
/// page it shows, as a split's half is: pressed, it goes to the tab; its
/// close mark is a named action of the same name (CloseMark); Show Menu
/// opens the right-click's menu, as a group heading's does. `open`: what it
/// holds is spoken on its own, a field being typed in.
private struct TabAccessibility: ViewModifier {
    let label: String
    let live: Bool
    let open: Bool
    let closing: String
    let select: () -> Void
    let close: () -> Void
    let menu: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: open ? .contain : .ignore)
            .accessibilityLabel(label.isEmpty ? "New Tab" : label)
            .accessibilityAddTraits(live ? .isSelected : [])
            .accessibilityAction(.default, select)
            .accessibilityAction(named: closing, close)
            .accessibilityAction(named: "Show Menu", menu)
    }

    /// The tab's menu without a right-click, at the pointer, as a group
    /// heading's (GroupMenu.show). The menu is SwiftUI's, which AppKit can
    /// show on its own only from macOS 14.4.
    static func showMenu(_ menu: TabMenu) {
        guard #available(macOS 14.4, *) else { return }
        NSHostingMenu(rootView: menu).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// The column's own menu, for a right-click where there is no tab or group
/// to have one: the New Tab row, the line and the room under the tabs.
/// One menu for the three.
@MainActor
enum ColumnMenu {
    /// Menu rows call back into Swift through this, each kept by its own
    /// row, so it goes with the menu.
    private final class Action: NSObject {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func fire() { run() }
    }

    /// `command`: the command whose key it wears, as things stand
    /// (Settings › Shortcuts).
    private static func item(_ title: String, command: String? = nil, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = Action(run)
        let item = NSMenuItem(title: title, action: #selector(Action.fire), keyEquivalent: "")
        // The target is held weakly; the row's object is what keeps it.
        item.target = action
        item.representedObject = action
        if let command { item.shortcut(command) }
        return item
    }

    /// New Tab as ⌘T and the New Tab row make one (Browser.launch); New
    /// Group while groups are on; New Folder; Clear Tabs, as Clear on the
    /// line does, while there are tabs in no group (`clears`).
    static func make(for browser: Browser, clears: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("New Tab", command: "file.newTab") { browser.launch() })
        if browser.prefs.usesTabGroups {
            menu.addItem(item("New Group", command: "tabs.newGroup") { browser.newGroup() })
        }
        menu.addItem(item("New Folder") { browser.newKeptGroup() })
        if browser.canAddLiveFolder {
            menu.addItem(item("New Live Folder…") { LiveFolders.ask(for: browser) })
        }
        if clears {
            menu.addItem(.separator())
            menu.addItem(item("Clear Tabs") { browser.clearTabs() })
        }
        return menu
    }
}

/// A row that is an action rather than a page. Quiet until the pointer is on it.
struct Quiet: View {
    @Environment(\.greys) private var greys
    let icon: String
    let title: String
    var height: CGFloat = 28
    var size: CGFloat = 12.5
    /// Worn as the live tab's row is: the New tab row while ⌘T's field is
    /// up, as Zen's is, the tab that will be made being the one in front.
    var lit = false
    let act: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            HStack(spacing: Metrics.rowSpacing) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 15)
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: size))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(lit ? Palette.ink : hovering ? Palette.ink.opacity(0.7) : greys.faint)
            .padding(.leading, Metrics.rowInset)
            .frame(height: height)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                    .fill(lit ? greys.wash : hovering ? greys.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// The line between what is kept and the tabs that come and go, as Arc
/// draws it over its Today tabs, with Clear at its end under the pointer:
/// the tabs below it closed, everything above it left as it was.
extension AnyTransition {
    /// A line of the column coming or going: a tab's, or another device's
    /// page (Elsewhere.swift), shrinking a touch towards its start as it
    /// fades, while the column settles round it (Motion.settle).
    static let sideRow = AnyTransition.scale(scale: 0.94, anchor: .leading).combined(with: .opacity)
}

/// The face every small control on a line of the column wears, after Dia's:
/// a symbol alone, on a square of grey with rounded corners only while the
/// pointer is on it — the cross, the speaker and the player's buttons all
/// the same, so none reads as heavier than the one beside it. One face, so
/// a control restyled is restyled everywhere.
struct RowSquare: View {
    let symbol: String
    let hovering: Bool
    /// The symbol's size: the cross a touch larger, for its thin strokes.
    var glyph: CGFloat = 10
    /// The square's side: a line's, or a card's roomier one (TabHoverCard).
    var size: CGFloat = RowCross.size

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RowCross.corner, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: glyph, weight: .medium))
            .foregroundStyle(Palette.ink.opacity(hovering ? 0.9 : 0.65))
            .frame(width: size, height: size)
            .background(Palette.ink.opacity(hovering ? 0.1 : 0), in: shape)
            .contentShape(shape)
    }
}

/// The cross at the end of a line in the column, under the pointer: a
/// tab's, or a group heading's; a pinned tab's minus. As Dia's: a plain
/// cross the size of the line's text, on nothing, that wears a rounded
/// square of grey while the pointer is on it.
struct RowCross: View {
    var symbol = "xmark"
    /// The line's height: the pointer anywhere in its reach, that tall,
    /// lights it and its click takes it.
    var height: CGFloat = 28
    /// What a click in its reach does; nil where something round it takes
    /// the click (a button it is the face of, or CloseClick).
    var action: (() -> Void)?

    @State private var hovering = false

    static let size: CGFloat = 22
    /// Its square's corners, the speaker's too (Speaker).
    static let corner: CGFloat = 6
    /// How wide a reach around it takes the click.
    static let reachWidth: CGFloat = 30

    var body: some View {
        RowSquare(symbol: symbol, hovering: hovering, glyph: 11)
            .overlay {
                // Wider than it, and the line's whole height.
                Color.clear
                    .frame(width: Self.reachWidth, height: height)
                    .contentShape(Rectangle())
                    .onHover { hovering = $0 }
                    .taking(action)
            }
            .animation(Motion.quick, value: hovering)
    }
}

private extension View {
    /// The click, when there is something for it to do; else left to what
    /// is round it, a button the cross is the face of.
    @ViewBuilder func taking(_ action: (() -> Void)?) -> some View {
        if let action { onTapGesture(perform: action) } else { self }
    }
}

extension View {
    /// A cross whose click CloseClick takes, and only CloseClick. SwiftUI
    /// still hears the click, and hands it to the gestures of what the
    /// cross is laid over: the line's own click, which goes to the tab. A
    /// click on a row's cross went to the tab and then closed it, so the
    /// tab beside it came to the front, and a split's half was focused or
    /// had its address opened before it went. This tap, nearer, takes the
    /// click from them and does nothing with it.
    func closeClickOnly() -> some View {
        onTapGesture {}
    }
}

struct KeepLine: View {
    /// The bench sends the same hover changes without moving the real pointer.
    static let benchHover = Notification.Name("KeepLine.benchHover")
    @Environment(\.greys) private var greys
    static let height: CGFloat = 18
    /// How many are drawn, for the bench (`columnscroll`). Test runs only.
    @MainActor static var drawn = 0
    /// Whether there is anything under it to clear.
    let clears: Bool
    let act: () -> Void

    @State private var hovering = false
    @State private var showing = false
    /// The pointer on Clear itself, not only on the line: the word comes up
    /// to the ink, so it reads as the thing to press, with no ground of its
    /// own to make it a button.
    @State private var onClear = false

    var body: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(greys.hairline)
                .frame(height: 1)
            Button(action: act) {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 8, weight: .semibold))
                    Text("Clear")
                        .font(.system(size: 11))
                }
                .foregroundStyle(onClear ? Palette.ink : greys.muted)
                .frame(height: KeepLine.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { onClear = $0 }
            .help("Close the tabs under the line. Pins and groups stay; ⇧⌘T brings them all back.")
            // The slot stays put. Its tail fades away before the word
            // comes in, so no frame draws the hairline through Clear.
            .modifier(KeepLineEnd(amount: showing && clears ? 1 : 0))
        }
        .padding(.horizontal, 10)
        .frame(height: KeepLine.height)
        .contentShape(Rectangle())
        .onHover { hovering = $0; if !$0 { onClear = false } }
        .onReceive(NotificationCenter.default.publisher(for: Self.benchHover)) { note in
            guard Store.testing, let over = note.object as? Bool else { return }
            hovering = over
            if !over { onClear = false }
        }
        // Gone from under the pointer with nothing left to clear, it may
        // hear no leaving: it doesn't come back lit with the next tab.
        .onChange(of: clears) { _, now in if !now { onClear = false } }
        .onAppear { if Store.testing { KeepLine.drawn += 1 } }
        .onDisappear { if Store.testing { KeepLine.drawn -= 1 } }
        .task(id: hovering && clears) {
            guard hovering && clears else { showing = false; return }
            // A pointer crossing the line on its way to a pin needn't flash
            // Clear. Cancellation also covers leaving and coming straight back.
            if !Motion.reduced {
                do { try await Task.sleep(for: .milliseconds(120)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            showing = true
        }
        .animation(Motion.quick, value: showing)
        .animation(Motion.quick, value: onClear)
    }
}

/// One fade shared by the tail and the word. Their visible halves never
/// overlap, even when a hover reverses partway through the fade.
private struct KeepLineEnd: AnimatableModifier {
    @Environment(\.greys) private var greys
    var amount: Double
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity(max(0, amount * 2 - 1))
            // Pressed, and offered to VoiceOver, only while it can be seen:
            // as soon as it was asked to show, a click on what still looked
            // like the line closed the tabs under it.
            .allowsHitTesting(amount > 0.5)
            .accessibilityHidden(amount <= 0.5)
            .background {
                Rectangle()
                    .fill(greys.hairline)
                    .frame(height: 1)
                    .padding(.leading, -6)
                    .opacity(max(0, 1 - amount * 2))
            }
            // These opacities follow the interpolated amount itself, so the
            // fade's own animation is let go of; only while the amount
            // moves, or the word's ink under the pointer snapped as well.
            .transaction(value: amount) { $0.animation = nil }
    }
}

/// A pinned row's way home while it is away from its page: a click on its
/// home's icon takes the pin back. Nothing of its own to see, so nothing
/// fades in or out over the icon as the pin goes and comes back; the row
/// lights the icon's square while the pointer is here (SideRow.mark), as
/// the row's other small controls light theirs (RowSquare).
private struct HomeDoor: View {
    let size: CGFloat
    @Binding var hovering: Bool
    let act: () -> Void

    /// How far its square reaches past the icon on each side.
    static let margin: CGFloat = 3

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RowCross.corner, style: .continuous)
        Button(action: act) {
            Color.clear
                .frame(width: size + Self.margin * 2, height: size + Self.margin * 2)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Back to Pinned Page")
        .accessibilityLabel("Back to Pinned Page")
    }
}

/// A playing or muted tab's speaker, which mutes or unmutes it: as Dia's,
/// just after the site's icon, for as long as the page plays or is muted,
/// rather than a small circle at the row's end that stepped aside for the
/// cross under the pointer. It wears the cross's face (RowSquare).
struct Speaker: View {
    @ObservedObject var tab: Tab

    @State private var hovering = false

    var body: some View {
        Button(action: tab.toggleMute) {
            RowSquare(symbol: tab.muted ? "speaker.slash" : "speaker.wave.2", hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tab.muted ? "Unmute Tab" : "Mute Tab")
        .animation(Motion.quick, value: hovering)
    }
}

/// A small square holding one symbol. Lit when what it opens is open.
struct Door: View {
    @Environment(\.greys) private var greys
    let icon: String
    var on = false
    var help = ""
    /// What holding the button down opens, as Back and Forward list the
    /// pages that way. Nil, or a nil menu, and a hold is just a slow click.
    var held: (() -> NSMenu?)? = nil
    let act: () -> Void

    @State private var hovering = false
    /// The hold opened its menu: the click that ends the press is the
    /// menu's, not the button's.
    @State private var opened = false

    var body: some View {
        Button {
            if opened { opened = false } else { act() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(on ? Palette.ink : (hovering ? Palette.ink.opacity(0.7) : greys.muted))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? greys.wash : (hovering ? greys.hover : .clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                guard let menu = held?() else { return }
                opened = true
                // Opened under the pointer while the button is still down,
                // so dragging onto a row and letting go picks it, as in
                // Safari. popUp returns once the menu has closed.
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
                // The press ended inside the menu, so no click may reach the
                // button after all; don't let this one swallow the next.
                DispatchQueue.main.async { opened = false }
            },
            isEnabled: held != nil
        )
        // A right-click opens the same menu at once, as in Chrome.
        .overlay { if let held { RightClick(menu: held) } }
        .onHover { hovering = $0 }
        .help(help)
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: on)
    }
}

/// A right-click over a door, and only that. SwiftUI has no right-click of
/// its own short of a context menu built when the view is drawn, which would
/// list the pages as they were then. This view answers the hit test only for
/// a right-click, so every other click and the hover fall through to the
/// button beneath.
private struct RightClick: NSViewRepresentable {
    let menu: () -> NSMenu?

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.pages = menu }

    final class Catcher: NSView {
        var pages: (() -> NSMenu?)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, event.type == .rightMouseDown else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) {
            guard let menu = pages?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

/// A pinned square picked up and carried across the grid, its travel its
/// own: only the square being carried redraws as the hand moves, and the
/// grid only when it changes place.
struct PinCarried: ViewModifier {
    let index: Int
    let cells: [CGRect]
    /// Carried out over the tabs (see Carried.cross): what they show while
    /// the hand is past the grid, and the square then stays out of the
    /// grid's way; nil while it is over the grid.
    var cross: ((CGPoint) -> CarryGap?)? = nil
    /// Let go: true when the tabs took it.
    var land: ((CGPoint?) -> Bool)? = nil
    /// Taken when it is picked up: what puts the squares back as they stood
    /// then, for a carry called off with Escape, and for one sent to
    /// another device, which is kept here as it was.
    var keep: (() -> () -> Void)? = nil
    /// The tab you were on before the press that brought the square
    /// forward comes back once the carry is over (PressBack).
    var back: PressBack? = nil
    /// A Button, which takes the press for its own: the carry goes first,
    /// or the button would answer a carry let go over it as a click. A
    /// press that doesn't move is still the button's.
    var button = false
    /// Told as the square is picked up and put down.
    var lifted: ((Bool) -> Void)? = nil
    let move: (Int) -> Void

    @State private var held = false
    @State private var from = 0
    @State private var travel: CGSize = .zero
    @State private var putBack: (() -> Void)?
    /// Called off with Escape: put down until the hand lets go, not picked
    /// up again by its next move.
    @State private var escaped = false
    @State private var backTo: Tab.ID?
    /// Put back by SwiftUI when the drag is called off as well as when it
    /// ends: the square's look changing under the hand calls it off, and the
    /// square stayed floating (see CarryGuard).
    @GestureState private var carrying = false
    @State private var ticket = UUID()

    func body(content: Content) -> some View {
        content
            // Read where the square is drawn this frame, partway through the
            // spring to its new cell, and only for the square in hand.
            .visualEffect { [held, travel, from, cells] content, proxy in
                guard held else { return content.offset(.zero) }
                let frame = proxy.frame(in: .named("pins"))
                return content.offset(PinCarried.offset(travel: travel, from: from, cells: cells,
                                                        now: CGPoint(x: frame.midX, y: frame.midY)))
            }
            // Under the hand exactly, as a row is (see Carried).
            .transaction { if held { $0.animation = nil } }
            .zIndex(held ? 1 : 0)
            .shadow(color: .black.opacity(held ? 0.16 : 0), radius: 10, y: 3)
            .modifier(Carry(gesture: carry, first: button))
            .onChange(of: carrying) { _, now in if !now { callOff() } }
            .onChange(of: held) { _, now in lifted?(now) }
    }

    /// The carry, on the square or, for a Button, ahead of it.
    private struct Carry<Hand: Gesture>: ViewModifier {
        let gesture: Hand
        let first: Bool

        func body(content: Content) -> some View {
            if first { content.highPriorityGesture(gesture) } else { content.gesture(gesture) }
        }
    }

    /// Measured in the grid's own space, not the square's: a square that
    /// has just been moved to a new cell would otherwise report the drag
    /// from where it now is, and shuttle between two cells.
    private var carry: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("pins"))
            .updating($carrying) { _, carrying, _ in carrying = true }
            .onChanged { value in
                if !held {
                    guard !escaped else { return }
                    held = true
                    from = index
                    putBack = keep?()
                    backTo = back?.before()
                    CarryGuard.open(ticket, end: callOff, escape: escape)
                }
                travel = value.translation
                if let gap = cross?(value.location) {
                    // Sent to another device, it is kept here as well:
                    // back in the cell it was picked up from, as a row goes
                    // back to its place (CarryGap.copy), and the squares it
                    // crossed on the way, the others picked with it among
                    // them, back in theirs.
                    if gap == .copy, let putBack {
                        withAnimation(Motion.settle) { putBack() }
                    }
                    return
                }
                let target = PinCarried.target(travel: travel, from: from, cells: cells)
                if target != index {
                    withAnimation(Motion.settle) { move(target) }
                }
            }
            .onEnded { value in
                escaped = false
                guard CarryGuard.close(ticket) else { return }
                // Where it was let go, asked once more, as on every move:
                // over a device's group with no move there first, the
                // squares are still put back.
                if cross?(value.location) == .copy, let putBack {
                    withAnimation(Motion.settle) { putBack() }
                }
                _ = land?(value.location)
                withAnimation(Motion.settle) {
                    held = false
                    travel = .zero
                }
                goBack()
            }
    }

    /// Called off rather than let go: it stays in the cell it was last
    /// moved to, and nothing is dropped across.
    private func callOff() {
        CarryGuard.close(ticket)
        escaped = false
        guard held else { return }
        _ = land?(nil)
        withAnimation(Motion.settle) {
            held = false
            travel = .zero
        }
        goBack()
    }

    /// Called off with Escape (CarryGuard.escape), the button still down:
    /// nothing dropped across, and the pins back as they stood when it was
    /// picked up, the others picked with it and those it passed too.
    private func escape() {
        CarryGuard.close(ticket)
        guard held else { return }
        escaped = true
        _ = land?(nil)
        withAnimation(Motion.settle) {
            putBack?()
            held = false
            travel = .zero
        }
        goBack()
    }

    /// The carry over, however it ended: back on the tab you were on.
    private func goBack() {
        guard let id = backTo else { return }
        backTo = nil
        back?.go(to: id)
    }

    /// The held square stays glued to the fingers; every other square is
    /// already where it belongs, because the move put it there. This only
    /// takes off what the held square got for free by changing cell under
    /// its own drag: as far as its centre is drawn `now`, which the spring
    /// to the new cell hasn't finished carrying yet.
    nonisolated static func offset(travel: CGSize, from: Int, cells: [CGRect], now: CGPoint) -> CGSize {
        guard cells.indices.contains(from) else { return .zero }
        let start = cells[from]
        return CGSize(width: travel.width - (now.x - start.midX), height: travel.height - (now.y - start.midY))
    }

    /// The cell the held square is over: the one whose centre is nearest to
    /// where the fingers have taken the square's own centre. Rows of
    /// different lengths have cells of different widths, so a count of
    /// steps along one axis would land in the wrong one.
    static func target(travel: CGSize, from: Int, cells: [CGRect]) -> Int {
        guard cells.indices.contains(from) else { return 0 }
        let start = cells[from]
        let point = CGPoint(x: start.midX + travel.width, y: start.midY + travel.height)
        func distance(_ cell: CGRect) -> CGFloat { hypot(cell.midX - point.x, cell.midY - point.y) }
        return cells.indices.min { distance(cells[$0]) < distance(cells[$1]) } ?? from
    }
}
