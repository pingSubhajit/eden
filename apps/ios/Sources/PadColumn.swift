import EdenCore
import SwiftUI

// The iPad's column round its pages of tabs (PadRows.swift): over them the
// way to put it away, Reload, Back and Forward, and the address; under them
// the spaces and Settings.

extension ColumnLook {
    /// The band across the top, and the address under it.
    static let head: CGFloat = 44
    static let address: CGFloat = 44
    /// Under the address, before the squares.
    static let underAddress: CGFloat = 10
    /// The spaces and Settings.
    static let foot: CGFloat = 44
    /// A button's own width in the band and the foot.
    static let button: CGFloat = 40

    /// How wide the column is: as a new one, and as narrow and as wide as
    /// its edge is pulled.
    static let width: CGFloat = 268
    static let widths: ClosedRange<CGFloat> = 220...400
    /// The least the page keeps beside it.
    static let page: CGFloat = 375

    static func width(_ wanted: CGFloat?, in window: CGFloat) -> CGFloat {
        let most = max(widths.lowerBound, min(widths.upperBound, window - page))
        return min(max(widths.lowerBound, wanted ?? width), most)
    }
}

struct PadColumn: View {
    let browser: Browser
    let column: ColumnState
    /// The tab whose page is beside the column.
    let tab: Tab?
    let composing: Bool
    /// Not beside the page but over it, or away: it can be kept open there.
    /// Beside it, it can be put away.
    let over: Bool
    let visible: Bool
    @Binding var sheet: BrowserSheet?
    /// The address tapped, to type over it.
    let type: () -> Void
    let newTab: (_ private: Bool) -> Void
    let keep: () -> Void
    let hide: () -> Void

    private var isPrivate: Bool { browser.active?.isPrivate == true }
    @ObservedObject private var defaultOffer = DefaultBrowserOffer.shared

    var body: some View {
        VStack(spacing: 0) {
            head
            ColumnAddress(browser: browser, column: column, tab: tab, sheet: $sheet, newTab: newTab, tap: type)
                .padding(.horizontal, ColumnLook.gutter)
                .padding(.bottom, ColumnLook.underAddress)
            GeometryReader { room in
                ColumnPages(browser: browser, column: column, size: room.size, composing: composing, over: over, newTab: newTab)
            }
            // Rows pass out of sight under the address and the foot, a
            // little before their edges rather than cut off at them.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10)
                }
            }
            // New Tab has its own copy. Never put two invitations in one window.
            if visible, defaultOffer.visible, !isPrivate, tab?.url != nil {
                DefaultAppsCard()
                    .modifier(DefaultBrowserClose())
                    .onChange(of: sheet == nil && !composing, initial: true) { _, inFront in
                        if inFront { defaultOffer.appeared() }
                    }
                    .padding(.horizontal, ColumnLook.gutter)
                    .padding(.bottom, 4)
            }
            if column.selecting {
                SelectionBar(column: column, browser: browser)
            } else {
                foot
            }
        }
        .environment(\.greys, .on(SpaceWash(browser.space), isPrivate: isPrivate, overPage: over))
        .chromeText()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("column")
        .alert("Close all private tabs?", isPresented: Bindable(column).confirmingPrivateClose) {
            Button("Close All Private Tabs", role: .destructive) {
                column.finishSelecting()
                browser.closeAll(private: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Private tabs can't be reopened.")
        }
        .onChange(of: browser.spaceID) { column.finishSelecting() }
        .onChange(of: visible) { if !visible { column.finishSelecting() } }
        .onChange(of: column.selection(in: browser).map(\.id)) {
            column.pruneSelection(in: browser)
        }
    }

    private var head: some View {
        HStack(spacing: 0) {
            Button(over ? "Keep Sidebar Open" : "Hide Sidebar",
                   systemImage: over ? "inset.filled.leadingthird.rectangle" : "sidebar.leading", action: over ? keep : hide)
                .buttonStyle(ColumnPress())
                .animation(nil, value: over)
                .accessibilityIdentifier(over ? "keep-column" : "hide-column")
            Spacer(minLength: 0)
            Group {
                if tab?.isLoading == true || browser.settings.phone.showReload {
                    ReloadButton(tab: tab, size: ColumnPress.size)
                }
                TravelButton(tab: tab, way: .back, size: ColumnPress.size)
                TravelButton(tab: tab, way: .forward, size: ColumnPress.size)
            }
            .menuStyle(.button)
            .buttonStyle(ColumnPress())
        }
        .frame(height: ColumnLook.head)
        // Clear of a window's own buttons, where it has them. The whole row,
        // since it is moved by no more than it lies under them itself, and
        // one button is narrower than they are.
        .containerCornerOffset(.leading, sizeToFit: true)
        .padding(.horizontal, ColumnLook.gutter - 4)
    }

    private var foot: some View {
        HStack(spacing: 0) {
            if !browser.settings.usesSpaces, let profiles = browser.profiles, profiles.several {
                ProfileButton(profiles: profiles, sidebar: true)
            }
            if browser.settings.usesSpaces { SpaceStrip(browser: browser, column: column) }
            Spacer(minLength: 0)
            if browser.downloads.busy {
                Button { sheet = .downloads } label: {
                    Image(systemName: "arrow.down")
                        .font(.footnote.weight(.semibold))
                        .overlay { DownloadRing(downloads: browser.downloads).frame(width: 40, height: 40) }
                }
                .buttonStyle(ColumnPress())
                .accessibilityLabel("Downloads")
                .accessibilityValue(browser.downloads.tenths.map { "Downloading, \($0 * 10) percent" } ?? "")
                .transition(.opacity)
            }
            Button("Settings", systemImage: "gearshape") { sheet = .settings }
                .buttonStyle(ColumnPress())
                .accessibilityIdentifier("column-settings")
        }
        .frame(height: ColumnLook.foot)
        .padding(.leading, ColumnLook.gutter)
        .padding(.trailing, ColumnLook.gutter - 4)
        .animation(Motion.quick, value: browser.downloads.busy)
    }
}

/// One of the column's own buttons: its symbol alone, a ground coming under
/// it with the pointer or a finger. A little narrower where the column is at
/// its narrowest and a window's own buttons are beside them.
struct ColumnPress: ButtonStyle {
    static let size = CGSize(width: ColumnLook.button, height: ColumnLook.head)
    private static let narrowest: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        Pressed(configuration: configuration)
    }

    private struct Pressed: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.greys) private var greys

        var body: some View {
            configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: 17, weight: .regular))
                // On a bold colour even the faint grey is strong: what can't
                // be pressed is fainter still there.
                .foregroundStyle(isEnabled ? greys.muted : greys.strong ? greys.muted.opacity(0.4) : greys.faint)
                .frame(minWidth: narrowest, maxWidth: size.width)
                .frame(height: size.height)
                .background {
                    RoundedRectangle(cornerRadius: ColumnLook.radius - 2, style: .continuous)
                        .fill(isEnabled && (hovering || configuration.isPressed) ? greys.hover : .clear)
                        .padding(.vertical, 3)
                }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - the address

/// The page in front's address, at the head of the column: a tap types over
/// it. The page's menu is at its end, on its own: with Reload beside it, one
/// was often pressed for the other.
private struct ColumnAddress: View {
    let browser: Browser
    let column: ColumnState
    let tab: Tab?
    @Binding var sheet: BrowserSheet?
    let newTab: (_ private: Bool) -> Void
    let tap: () -> Void
    @State private var hovering = false
    @Environment(\.greys) private var greys

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ColumnLook.radius, style: .continuous)
        HStack(spacing: 0) {
            Button(action: tap) {
                HStack(spacing: ColumnLook.spacing) {
                    mark.frame(width: ColumnLook.mark, height: ColumnLook.mark)
                    ViewThatFits(in: .horizontal) {
                        // The warning's words where there is room for them
                        // beside the whole name; its mark is always there.
                        if tab?.url?.scheme == "http" {
                            HStack(spacing: 6) {
                                Text("Not Secure").font(.footnote.weight(.medium)).foregroundStyle(greys.muted)
                                name
                            }
                        }
                        name
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, ColumnLook.edge)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(CarriedLink(url: Continuity.page(tab?.url)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tab?.url == nil ? "Search or enter address" : "Address, \(Address.label(for: tab))")
            .accessibilityValue(Address.spokenState(of: tab))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tap() }
            .accessibilityIdentifier("address")
            BrowserMenu(browser: browser, tab: tab, sheet: $sheet, besideNewTab: true, onPage: column.pick, newTab: newTab,
                        size: CGSize(width: 44, height: ColumnLook.address))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(greys.muted)
                .menuStyle(.button)
                .buttonStyle(.plain)
        }
        .frame(height: ColumnLook.address)
        .background { shape.fill(hovering ? greys.wash : greys.tile) }
        .overlay(alignment: .bottom) { LoadProgress(tab: tab).id(tab?.id).clipShape(shape) }
        .contentShape(shape)
        .onHover { hovering = $0 }
    }

    private var name: some View {
        Text(tab?.url == nil ? "Search" : Address.label(for: tab))
            .font(.subheadline)
            .foregroundStyle(tab?.url == nil ? greys.muted : Palette.ink)
            .truncationMode(.middle)
    }

    @ViewBuilder private var mark: some View {
        if let tab, let url = tab.url {
            AddressMark(tab: tab, url: url, size: ColumnLook.mark)
        } else {
            Image(systemName: tab?.isPrivate == true ? "eye.slash" : "magnifyingglass")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(greys.muted)
        }
    }
}

/// The page's link, to be dragged from its address into another app, and
/// copied or shared from its menu.
private struct CarriedLink: ViewModifier {
    let url: URL?

    func body(content: Content) -> some View {
        if let url {
            content
                .draggable(url)
                .contextMenu {
                    Button("Copy Link", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
                    Button("Share", systemImage: "square.and.arrow.up") { ShareSheet.present(url) }
                }
        } else {
            content
        }
    }
}

// MARK: - the spaces' pages

/// Each space's tabs on a page of their own, side by side: a swipe goes to
/// the next one, its colour coming with it (PadGround).
private struct ColumnPages: View {
    let browser: Browser
    let column: ColumnState
    let size: CGSize
    let composing: Bool
    let over: Bool
    let newTab: (_ private: Bool) -> Void
    @State private var page: UUID?
    @State private var phase = ScrollPhase.idle

    var body: some View {
        if browser.settings.usesSpaces, browser.switchableSpaces.count > 1 {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(browser.switchableSpaces) { space in
                        self.page(of: space)
                            .accessibilityHidden(space.id != browser.spaceID)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            // What is carried up and down the column never turns it.
            .scrollDisabled(column.carry != nil)
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                scroll.containerSize.width > 0 ? scroll.contentOffset.x / scroll.containerSize.width : 0
            } action: { _, now in
                column.swiped = now
            }
            .onScrollPhaseChange { _, now in
                phase = now
                land()
            }
            .onChange(of: page) { land() }
            .onChange(of: browser.spaceID, initial: true) { old, now in
                guard page != now else { return }
                if old == now { page = now } else { withAnimation(Motion.glide) { page = now } }
            }
            .onDisappear { column.swiped = nil }
        } else {
            page(of: browser.space)
        }
    }

    @ViewBuilder private func page(of space: Space) -> some View {
        if let owner = browser.spaceOwner(space.profileID) {
            ColumnPage(browser: owner, column: column, space: space.id, size: size, newTab: newTab,
                       composing: composing && space.id == browser.spaceID)
                .frame(width: size.width, height: size.height)
                .environment(\.greys, .on(SpaceWash(space), isPrivate: browser.active?.isPrivate == true, overPage: over))
                .allowsHitTesting(owner === browser)
        }
    }

    /// The space swiped to comes to the front once the finger has let go and
    /// more of it shows than of the one before, not when the page has quite
    /// stopped.
    private func land() {
        guard phase != .interacting, phase != .animating, let page, page != browser.spaceID else { return }
        if let space = browser.switchableSpaces.first(where: { $0.id == page }) { browser.selectSpace(space) }
    }
}

/// The window's ground, in the space's colour, and between two spaces' as
/// the column is swiped from one to the other. Its own view, the only one
/// drawn again with each step of the finger. Dark and plain while a private
/// tab is in front, whatever the space.
struct PadGround: View {
    let browser: Browser
    let column: ColumnState

    var body: some View {
        let isPrivate = browser.active?.isPrivate == true
        let spaces = browser.switchableSpaces
        let (from, to, share) = sides(spaces.count)
        ZStack {
            ChromeGround(wash: SpaceWash(from.map { spaces[$0] } ?? browser.space),
                         toward: to.map { SpaceWash(spaces[$0]) }, share: share)
            if isPrivate {
                ChromeGround.base.environment(\.colorScheme, .dark).transition(.opacity)
            }
        }
        .animation(Motion.quick, value: isPrivate)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func sides(_ count: Int) -> (Int?, Int?, Double) {
        guard browser.settings.usesSpaces, let swiped = column.swiped, count > 1 else { return (nil, nil, 0) }
        let at = min(max(0, swiped), CGFloat(count - 1))
        let from = Int(at.rounded(.down))
        return (from, from + 1 < count ? from + 1 : nil, Double(at) - Double(from))
    }
}

// MARK: - the foot

/// The spaces, as their icons, the one in front with its name: a tap on
/// another goes there, on the one in front opens them all.
private struct SpaceStrip: View {
    let browser: Browser
    @Bindable var column: ColumnState
    @Environment(\.sidebarEditor) private var sidebarEditor
    /// Which ends have more of them past the edge, to fade out there.
    @State private var past = Past()
    @Environment(\.greys) private var greys

    private struct Past: Equatable {
        var start = false
        var end = false
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(browser.switchableSpaces) { space in mark(space).id(space.id) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onScrollGeometryChange(for: Past.self) { scroll in
                Past(start: scroll.contentOffset.x > 1,
                     end: scroll.contentOffset.x + scroll.containerSize.width < scroll.contentSize.width - 1)
            } action: { past = $1 }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [past.start ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                    Color.black
                    LinearGradient(colors: [.black, past.end ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                }
            }
            .onChange(of: browser.spaceID) { _, now in withAnimation(Motion.glide) { scroll.scrollTo(now, anchor: .center) } }
            .onAppear { scroll.scrollTo(browser.spaceID, anchor: .center) }
        }
        .animation(Motion.glide, value: browser.spaceID)
        .popover(isPresented: $column.showingSpaces, arrowEdge: .bottom) {
            SpacesSheet(browser: browser, sidebar: true)
                .presentationCompactAdaptation(.popover)
        }
    }

    private func mark(_ space: Space) -> some View {
        let here = space.id == browser.spaceID
        return Button {
            Feel.tick.play()
            if here { column.showingSpaces = true } else { browser.selectSpace(space) }
        } label: {
            HStack(spacing: 7) {
                if here {
                    Image(systemName: space.symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink)
                } else {
                    Image(systemName: space.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(space.tint ?? greys.muted)
                }
                if here {
                    Text(space.name).font(.footnote.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                        .frame(maxWidth: 110)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.medium))
                }
            }
            .padding(.horizontal, here ? 5 : 0)
            .frame(minWidth: 36, minHeight: 32)
            .frame(height: ColumnLook.foot)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Edit Space…", systemImage: "pencil") { sidebarEditor?.wrappedValue = SidebarEditor(space: space) }
            Button("New Space…", systemImage: "plus") { sidebarEditor?.wrappedValue = SidebarEditor(space: nil) }
        }
        .accessibilityLabel(here ? "Space: \(space.name)" : space.name)
        .accessibilityHint(here ? "Shows every space" : "Goes to this space")
        .accessibilityAddTraits(here ? .isSelected : [])
        .accessibilityIdentifier(here ? "space-switcher" : "space-\(space.id.uuidString)")
    }
}

private struct SelectionBar: View {
    let column: ColumnState
    let browser: Browser

    var body: some View {
        let tabs = column.selection(in: browser)
        HStack {
            Button("Done") { column.finishSelecting() }
                .keyboardShortcut(.cancelAction)
            Spacer()
            Text("\(tabs.count) selected").font(.subheadline).lineLimit(1)
            Spacer()
            Menu {
                Button("Copy All Links", systemImage: "doc.on.doc") {
                    Browser.copyLinks(column.selection(in: browser).compactMap { Continuity.page($0.url) })
                    column.finishSelecting()
                }
                .disabled(!tabs.contains { Continuity.page($0.url) != nil })
                if browser.canOpenTogether(tabs) {
                    Button("Open \(tabs.count) Tabs in Split View", systemImage: "rectangle.split.2x1") {
                        browser.openTogether(column.selection(in: browser))
                        column.finishSelecting()
                        column.pick()
                    }
                    .accessibilityIdentifier("open-selected-in-split")
                }
                if !tabs.isEmpty, tabs.allSatisfy({ !$0.isPrivate && $0.pin == nil }) {
                    Button("New Group…", systemImage: "rectangle.stack.badge.plus") {
                        column.askingGroup = .new(holding: column.selection(in: browser))
                        column.finishSelecting()
                    }
                    if !browser.elsewhere.isEmpty {
                        Menu("Send to", systemImage: "paperplane") {
                            ForEach(browser.elsewhere, id: \.device) { device in
                                Button(device.name, systemImage: device.kind.symbol) {
                                    for tab in column.selection(in: browser) {
                                        browser.sendDraggedTab(tab.id, to: device.device)
                                    }
                                    column.finishSelecting()
                                }
                            }
                        }
                    }
                }
                Button("Close Selected Tabs", systemImage: "xmark", role: .destructive) {
                    column.closeSelection(in: browser)
                }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 40, height: ColumnLook.foot)
            }
            .accessibilityLabel("Selected Tab Actions")
            .accessibilityIdentifier("selected-tab-actions")
        }
        .padding(.horizontal, ColumnLook.gutter)
        .foregroundStyle(Palette.ink)
        .frame(height: ColumnLook.foot)
    }
}
