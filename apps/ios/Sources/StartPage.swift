import CoreImage.CIFilterBuiltins
import EdenCore
import SwiftUI

extension EnvironmentValues {
    /// Only the live page sets this. A swipe can draw another copy of New Tab
    /// beside it, and the tab overview keeps the page alive underneath.
    @Entry var startPageInFront = false
}

/// New Tab keeps the pages you can return to within thumb reach.
struct StartPage: View {
    let browser: Browser
    let tab: Tab?
    /// Whether it is a private tab's: its own tab's kind, or, for a tab not
    /// yet made (a walk past the last private tab), the kind it will be.
    private let isPrivate: Bool
    private let searching: Bool
    private let openDeck: ((StartTarget) -> Void)?
    /// Beside the iPad's column, which has the pins: the field stands on the
    /// page, and this raises it.
    private let type: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var showingClosed = false
    @Environment(\.startPageInFront) private var inFront
    @State private var offerInView = false
    @ObservedObject private var defaultOffer = DefaultBrowserOffer.shared
    @ScaledMetric(relativeTo: .headline) private var cardHeight: CGFloat = 330
    @ScaledMetric(relativeTo: .footnote) private var minimumPinWidth: CGFloat = 82
    @Environment(\.dynamicTypeSize) private var typeSize
    /// What covers the screen's foot: the bar, or the field and keyboard.
    @Environment(\.footNow) private var foot
    /// The bar at rest, unchanged while editing on the phone.
    @Environment(\.pageCovered) private var covered
    @State private var asking: PinAsk?
    @State private var opened: UUID?

    init(browser: Browser, tab: Tab?, private isPrivate: Bool? = nil, searching: Bool = false,
         openDeck: ((StartTarget) -> Void)? = nil, type: (() -> Void)? = nil) {
        self.openDeck = openDeck
        self.type = type
        self.searching = searching
        self.browser = browser
        self.tab = tab
        self.isPrivate = isPrivate ?? tab?.isPrivate ?? false
    }

    /// Four tiles across, three at the largest sizes so their names still read.
    private var across: Int { typeSize.isAccessibilitySize ? 3 : 4 }

    var body: some View {
        GeometryReader { space in
            let phone = openDeck != nil
            let bottom = phone ? covered : foot
            let lift = max(0, foot - bottom)
            ScrollView {
                if let type {
                    VStack(alignment: .leading, spacing: 20) {
                        RestingField(isPrivate: isPrivate, tap: type)
                        content
                    }
                    .padding(.horizontal, PadField.margin)
                    .padding(.top, PadField.top(in: space.size.height))
                    .padding(.bottom, 24)
                    .frame(maxWidth: PadField.width + PadField.margin * 2)
                    .frame(maxWidth: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Spacer()
                            Logomark()
                                .fill(.primary)
                                .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
                                .frame(height: 28)
                                .accessibilityLabel("Eden")
                            Spacer()
                        }
                        .padding(.top, 24)
                        // What follows sits at the foot, by the thumb.
                        Spacer(minLength: 0)
                        content
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: max(0, space.size.height - bottom), alignment: .bottom)
                }
            }
            .defaultScrollAnchor(type == nil ? .bottom : .top)
            .allowsHitTesting(!showingClosed)
            .accessibilityHidden(showingClosed)
            // A new bottom margin jumps a bottom-anchored scroll view to
            // its final offset. Move the whole view instead, reserving the
            // same space at the top so the first row stays reachable.
            .contentMargins(.bottom, bottom, for: .scrollContent)
            .contentMargins(.top, lift, for: .scrollContent)
            .offset(y: -lift)
            .animation(phone ? Motion.land : Motion.settle, value: foot)
            .overlayPreferenceValue(ClosedSlot.self) { slot in
                // The phone draws its folded stack here too. On iPad the
                // folded card stays inside the scrolling row so it clips there.
                if let slot, openDeck != nil || showingClosed {
                    ClosedDeck(browser: browser, pages: slot.pages, origin: space[slot.bounds],
                               compactCards: openDeck == nil, foot: foot, expanded: $showingClosed) { offer in
                        showingClosed = false
                        if offer.device.isEmpty, let url = offer.page.address {
                            browser.select(browser.reopenRecent(url))
                        } else {
                            browser.open(offer, in: tab)
                        }
                    }
                }
            }
            .opacity(searching ? 0 : 1)
            .allowsHitTesting(!searching)
            .accessibilityHidden(searching)
            .animation(still ? nil : Motion.quick, value: searching)
            .onChange(of: searching) { if searching { showingClosed = false } }
            .onChange(of: browser.spaceID) { showingClosed = false }
        }
        .scrollDismissesKeyboard(.immediately)
        .background {
            if type == nil, !isPrivate, browser.settings.usesSpaces, browser.space.look != nil {
                ChromeGround(wash: SpaceWash(browser.space))
            } else {
                Palette.ground
            }
        }
        .pinQuestions($asking, browser: browser)
        .sheet(item: Binding(get: { opened.map(StartFolder.init) }, set: { opened = $0?.id })) { open in
            PinFolderSheet(browser: browser, folder: open.id)
        }
    }

    @ViewBuilder private var content: some View {
        if isPrivate {
            Label("A private tab keeps no history and its own cookies, gone when it closes.",
                  systemImage: "eye.slash")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("private-note")
        } else {
            FirstTabOffers(browser: browser)
            if defaultOffer.visible, !searching {
                DefaultAppsCard()
                    .onScrollVisibilityChange { offerInView = $0 }
                    .onDisappear { offerInView = false }
                    .onChange(of: offerInView && inFront && !showingClosed && opened == nil) { _, visible in
                        if visible { defaultOffer.appeared() }
                    }
            }
            ContinuePages(browser.elsewhere) { pages in
                // The iPad field shows its own cards. Keep the order here,
                // without loading or exposing a second set underneath.
                if !searching || openDeck != nil {
                    elsewhere(pages)
                }
            }
            // Two empty spaces can replace one draft with another
            // without taking StartPage out of the view hierarchy.
            .id(tab?.id ?? browser.spaceID)
            let pending = browser.pendingBookmarks
            if !pending.isEmpty {
                section("Saved Pages") {
                    ForEach(pending) { site in
                        if let url = site.address, Continuity.page(url) != nil {
                            Button {
                                if let tab { tab.load(url); browser.select(tab) } else { browser.newTab(url: url) }
                            } label: {
                                named(site.title.isEmpty ? Address.pretty(url) : site.title) {
                                    Image(systemName: "bookmark").modifier(TileFace(size: .shortcut))
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                OpenInNewTab(browser: browser, url: url, source: tab)
                                Button("Remove from Saved Pages", systemImage: "minus.circle", role: .destructive) {
                                    browser.removePendingPage(url)
                                }
                            }
                            .accessibilityLabel(site.title.isEmpty ? Address.pretty(url) : site.title)
                        }
                    }
                }
            }
            let places = browser.pinPlaces
            if let openDeck {
                destinations(DeckPins(places), open: openDeck)
            } else if type == nil, !places.isEmpty {
                // As in the sidebar, a split pinned whole is one place.
                padPins(DeckPins(places.filter { if case .pin(let pin) = $0 { browser.leads(pin.tab) } else { true } }))
            }
        }
    }

    // MARK: - continuing and reopening

    /// Use the same time window and page identity as the synced list.
    /// The empty device id marks local entries, which can restore a group.
    private func lastClosed(now: Double) -> [Elsewhere.Offer] {
        let local = (browser.closedHere[browser.spaceID] ?? []).map {
            DeviceTabs.Closed(url: $0.url, title: $0.nickname ?? $0.title, space: $0.space, at: $0.at)
        }
        let here = DeviceTabs(device: "", name: "This \(DeviceTabs.Kind.here.name)", kind: .here,
                              tabs: [], at: now, closed: local)
        return Elsewhere.closed(on: [here] + browser.elsewhere, now: now, openHere: browser.openHere, limit: 12)
    }

    @ViewBuilder private func elsewhere(_ pages: [Elsewhere.Offer]) -> some View {
        let closed = lastClosed(now: Date().timeIntervalSince1970)
        let count = pages.count + (closed.isEmpty ? 0 : 1)
        if count > 0, openDeck == nil {
            PadContinueRow(count: count) { size in
                ForEach(pages, id: \.device) { offer in
                    continueButton(offer) {
                        PadContinueCard(browser: browser, offer: offer, size: size)
                    }
                }
                if let latest = closed.first {
                    closedButton(latest, pages: closed) {
                        PadContinueCard(browser: browser, offer: latest, size: size, kind: .lastClosed(closed.count))
                    }
                }
            }
            .chromeText()
        } else if count > 0 {
            let height = min(490, max(310, cardHeight))
            let cardWidth: (CGFloat, Axis) -> CGFloat = { width, _ in count == 1 ? width : width - 28 }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(pages, id: \.device) { offer in
                        continueButton(offer) {
                            ReturnCard(browser: browser, offer: offer).frame(height: height)
                        }
                        .containerRelativeFrame(.horizontal, cardWidth)
                    }
                    if let latest = closed.first {
                        closedButton(latest, pages: closed) {
                            Color.clear.frame(height: height).contentShape(Rectangle())
                        }
                        .containerRelativeFrame(.horizontal, cardWidth)
                    }
                }
                .buttonStyle(.plain)
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // Allow the next page to travel through the gutter to the screen edge.
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .padding(.horizontal, -20)
            .padding(.bottom, closed.count > 1 ? 16 : 0)
        }
    }

    private func continueButton<Card: View>(_ offer: Elsewhere.Offer, @ViewBuilder card: () -> Card) -> some View {
        Button { browser.open(offer, in: tab) } label: { card() }
            .accessibilityIdentifier("continue-elsewhere")
            .contextMenu {
                if let url = offer.page.address { OpenInNewTab(browser: browser, url: url, source: tab) }
            }
    }

    private func closedButton<Card: View>(_ latest: Elsewhere.Offer, pages: [Elsewhere.Offer],
                                          @ViewBuilder card: () -> Card) -> some View {
        Button {
            withAnimation(still ? nil : Motion.settle) { showingClosed = true }
        } label: {
            card().anchorPreference(key: ClosedSlot.self, value: .bounds) {
                ClosedSlot(bounds: $0, pages: pages)
            }
        }
        .accessibilityLabel("Last closed, \(pages.count), \(latest.page.shownTitle)")
        .accessibilityIdentifier("last-closed")
        .accessibilityHint("Shows recently closed tabs across devices")
    }

    @ViewBuilder private func destinations(_ pins: DeckPins, open: @escaping (StartTarget) -> Void) -> some View {
        let devices = browser.elsewhere.filter(\.hasTabs)
        let hasPins = !pins.rows.isEmpty || !pins.squares.isEmpty
        let count = devices.count + (hasPins ? 1 : 0)
        if count > 0 {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                      count: typeSize.isAccessibilitySize || count == 1 ? 1 : 2), spacing: 10) {
                if hasPins {
                    destination("Pinned", id: "start-pinned", action: { open(.pinned) }) {
                        Image(systemName: "pin.fill")
                    }
                }
                ForEach(devices, id: \.device) { device in
                    destination(device.name, id: "start-device-\(device.device)", action: { open(.device(device.device)) }) {
                        Image(systemName: device.kind.symbol)
                    }
                }
            }
        }
    }

    private func destination<Mark: View>(_ name: String, id: String, action: @escaping () -> Void,
                                         @ViewBuilder mark: () -> Mark) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                mark().frame(width: 26, height: 26).accessibilityHidden(true)
                Text(name).font(.subheadline.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityHint("Opens in the tab overview")
        .accessibilityIdentifier(id)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: across)
    }

    /// A heading in Astheric over a grid of tiles.
    private func section<Tiles: View>(_ title: String, @ViewBuilder tiles: () -> Tiles) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).displayFont(21)
            LazyVGrid(columns: columns, spacing: 12, content: tiles)
        }
    }

    /// A tile with its name under it.
    private func named<Tile: View>(_ name: String, @ViewBuilder _ tile: () -> Tile) -> some View {
        VStack(spacing: 6) {
            tile()
                .frame(maxWidth: TileSize.shortcut.height)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: TileSize.shortcut.corner, style: .continuous))
            Text(name)
                .font(.caption)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                // Said once, as the tile's own label.
                .accessibilityHidden(true)
        }
    }

    // On a full-width iPad page the pins take the sidebar's place. Keep its
    // squares together, then its named rows and folders in their own order.
    private func padPins(_ pins: DeckPins) -> some View {
        let large = typeSize.isAccessibilitySize
        let squares = GridItem(.adaptive(minimum: minimumPinWidth), spacing: 12)
        let rows = GridItem(.adaptive(minimum: 250), spacing: 12)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Pins").displayFont(21)
            if !pins.squares.isEmpty {
                LazyVGrid(columns: [large ? GridItem() : squares], spacing: 12) {
                    ForEach(pins.squares) { pin in
                        startPin(pin, square: !large)
                    }
                }
            }
            if !pins.rows.isEmpty {
                LazyVGrid(columns: [large || pins.rows.count == 1 ? GridItem() : rows], spacing: 12) {
                    ForEach(pins.rows) { place in
                        switch place {
                        case .pin(let pin): startPin(pin, square: false)
                        case .folder(let folder, let pins): startFolder(folder, count: pins.filter { browser.leads($0.tab) }.count)
                        }
                    }
                }
            }
        }
        .buttonStyle(StartPinStyle())
    }

    private func startPin(_ pin: ShownPin, square: Bool) -> some View {
        Button {
            Feel.tick.play()
            browser.select(browser.lastPage(with: pin.tab))
        } label: {
            let split = browser.split(of: pin.tab)
            let layout = square ? AnyLayout(VStackLayout(spacing: 7)) : AnyLayout(HStackLayout(spacing: 10))
            let shared = Image(systemName: "square.on.square").font(.caption2).foregroundStyle(.secondary)
            layout {
                if let split { SplitIcons(browser: browser, split: split) } else { PinFace(pin: pin, size: square ? 28 : 22) }
                Text(PinTile.names(pin, in: browser))
                    .font(square ? .footnote.weight(.medium) : .subheadline.weight(.medium))
                    .lineLimit(square ? 1 : 2)
                    .multilineTextAlignment(.leading)
                if !square {
                    Spacer(minLength: 0)
                    if pin.shared { shared }
                }
            }
            .padding(.horizontal, square ? 6 : 14)
            .padding(.vertical, square ? 12 : 10)
            .frame(maxWidth: .infinity, minHeight: square ? 80 : 54)
            .overlay(alignment: .topTrailing) {
                if square && pin.shared { shared.padding(7) }
            }
        }
        .contextMenu { PinActions(browser: browser, tab: pin.tab, asking: $asking) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PinTile.label(pin, in: browser))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("start-pin-\(pin.id.uuidString)")
    }

    private func startFolder(_ folder: PinFolder, count: Int) -> some View {
        Button {
            Feel.tick.play()
            opened = folder.id
        } label: {
            HStack(spacing: 10) {
                FolderMark(folder: folder).frame(minWidth: 22)
                Text(folder.name).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(count, format: .number).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .contextMenu { FolderActions(browser: browser, folder: folder, asking: $asking) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(folder.name), folder of \(count) pinned \(count == 1 ? "page" : "pages")")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("start-folder-\(folder.id.uuidString)")
    }
}

private struct StartPinStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.startTile, style: .continuous)
        configuration.label
            .background(configuration.isPressed ? Palette.selection : Palette.raised, in: shape)
            .contentShape(shape)
            .contentShape(.contextMenuPreview, shape)
            .hoverEffect(.highlight)
    }
}

/// A folder's id as a sheet's item.
private struct StartFolder: Identifiable {
    let id: UUID
}

enum StartTarget {
    case pinned, device(String)
}

/// The carousel owns the tap target. The cards themselves live above the
/// scroll views so they can travel beyond the horizontal row in either direction.
private struct ClosedSlot: PreferenceKey {
    let bounds: Anchor<CGRect>
    let pages: [Elsewhere.Offer]
    static var defaultValue: ClosedSlot? { nil }
    static func reduce(value: inout ClosedSlot?, nextValue: () -> ClosedSlot?) {
        value = nextValue() ?? value
    }
}

private struct ClosedDeck: View {
    let browser: Browser
    let pages: [Elsewhere.Offer]
    let origin: CGRect
    let compactCards: Bool
    let foot: CGFloat
    @Binding var expanded: Bool
    let open: (Elsewhere.Offer) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    // The scroll view already moves the pages. Only folding needs the
    // distance, so a scroll tick must not invalidate every preview.
    private final class Position { var y: CGFloat = 0 }
    @State private var position = Position()

    private let header: CGFloat = 60
    private let gap: CGFloat = 14

    private func back() {
        withAnimation(still ? nil : Motion.settle) { expanded = false }
    }

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .top) {
                Palette.ground.opacity(expanded ? 1 : 0)
                ScrollView {
                    VStack(spacing: gap) {
                        ForEach(Array(pages.enumerated()), id: \.element.page.url) { index, offer in
                            let depth = CGFloat(min(index, 2))
                            // Cancel the scroll distance on the way back. Every page
                            // returns to its slot, even after a long vertical scroll.
                            let foldedY = origin.minY - header + position.y - CGFloat(index) * (origin.height + gap)
                            Button { open(offer) } label: {
                                if compactCards {
                                    let width = min(420, max(0, space.size.width - 40))
                                    PadContinueCard(browser: browser, offer: offer,
                                                    size: CGSize(width: width, height: origin.height), kind: .closedPage)
                                        .chromeText()
                                } else {
                                    ReturnCard(browser: browser, offer: offer, closedCount: pages.count,
                                               stacked: !expanded && index == 0, fetch: expanded || index < 3)
                                        .frame(width: origin.width, height: origin.height)
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                                .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
                                        }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("last-closed-page")
                            .scaleEffect(expanded ? 1 : 1 - depth * 0.045, anchor: .bottom)
                            .offset(x: expanded ? 0 : origin.midX - space.size.width / 2,
                                    y: expanded ? 0 : foldedY + depth * 9)
                            .zIndex(-Double(index))
                        }
                    }
                    .padding(.bottom, foot + 20)
                    .frame(maxWidth: .infinity)
                }
                .scrollClipDisabled()
                .scrollDisabled(!expanded)
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                    position.y = y
                }
                .padding(.top, header)
                HStack(spacing: 12) {
                    Button(action: back) {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .glassEffect(.regular, in: .circle)
                    .tint(Palette.ink)
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("last-closed-back")
                    Text("Last closed").font(.headline)
                    Text("\(pages.count)").foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .frame(height: header)
                .background(Palette.ground)
                .opacity(expanded ? 1 : 0)
            }
        }
        .clipped()
        .allowsHitTesting(expanded)
        .accessibilityHidden(!expanded)
        .accessibilityAction(.escape) { back() }
        .onDisappear { expanded = false }
    }
}

private struct ReturnCard: View {
    let browser: Browser
    let offer: Elsewhere.Offer
    var closedCount = 0
    var stacked = false
    var fetch = true
    @State private var captionHeight: CGFloat = 54

    // The tint reaches full strength at the first line of the caption.
    private static let shade: [Gradient.Stop] = (0...16).map { step in
        let t = Double(step) / 16
        return .init(color: .black.opacity(0.64 * t * t * (3 - 2 * t)), location: CGFloat(t))
    }

    var body: some View {
        ReturnPicture(browser: browser, offer: offer, fetch: fetch) { image in
            card(image: image)
        }
    }

    private func card(image: UIImage?) -> some View {
        let page = offer.page
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: closedCount > 0 ? "clock.arrow.circlepath" : offer.kind.symbol)
                Text(stacked ? "Last closed" : closedCount > 0 ? offer.deviceName : "Continue from \(offer.deviceName)").lineLimit(1)
                Spacer(minLength: 0)
                if stacked {
                    Label("\(closedCount)", systemImage: "square.stack")
                } else if let scroll = page.scroll, scroll.isFinite, scroll > 0 {
                    Text("\(Int(min(1, scroll) * 100))% read")
                }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            HStack(spacing: 10) {
                if let url = page.address {
                    SiteMark(url: url, icon: SiteIcons.shared.knownIcon(for: page), size: 26)
                }
                Text(page.shownTitle).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: stacked ? "chevron.up" : "arrow.up.right").font(.body.weight(.medium))
            }
        }
        .foregroundStyle(.white)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { captionHeight = $0 }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background {
            GeometryReader { box in
                let caption = captionHeight + 18
                ZStack {
                    if let image {
                        ProgressivePreview(image: image, size: box.size, caption: caption)
                    } else {
                        Image(systemName: closedCount > 0 ? "square.stack" : offer.kind.symbol).font(.system(size: 72))
                            .foregroundStyle(.white.opacity(0.25)).offset(y: -36)
                    }
                    LinearGradient(stops: Self.shade,
                                   startPoint: UnitPoint(x: 0.5, y: 1 - (caption + 64) / max(1, box.size.height)),
                                   endPoint: UnitPoint(x: 0.5, y: 1 - (caption - 6) / max(1, box.size.height)))
                }
                .frame(width: box.size.width, height: box.size.height)
                .background(Color(white: 0.2))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// The start page and the iPad field can show the same page. Both use
/// the saved picture until a matching preview arrives from the device.
struct ReturnPicture<Content: View>: View {
    let browser: Browser
    let offer: Elsewhere.Offer
    var fetch = true
    let content: (UIImage?) -> Content
    @State private var recalled: (RemotePicture, UIImage)?
    @State private var loaded: (ContinuePicture, UIImage)?
    @Environment(\.accessibilityReduceMotion) private var still

    private var key: ContinuePicture? {
        browser.settings.phone.sharePictures ? ContinuePicture(offer: offer) : nil
    }

    private var image: UIImage? {
        if let loaded, loaded.0 == key { return loaded.1 }
        guard let request = RemotePicture(offer.page, browser: browser), request.canRecall else { return nil }
        if let recalled, recalled.0 == request { return recalled.1 }
        return CardPictures.shared.fronts.images[request]
    }

    var body: some View {
        let page = offer.page
        content(image)
            .task(id: RemotePicture(page, browser: browser)) {
                guard let request = RemotePicture(page, browser: browser), request.canRecall, image == nil else { return }
                let ticket = RemotePictures.saved.ticket()
                // Closing the last tab can show New Tab while its picture is
                // still being written. Give that local write time to finish.
                for delay in offer.device.isEmpty ? [0, 150, 500] : [0] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled, ticket == RemotePictures.saved.ticket() else { return }
                    if let saved = await RemotePictures().recalled(request), !Task.isCancelled,
                       ticket == RemotePictures.saved.ticket() {
                        recalled = (request, saved)
                        return
                    }
                }
            }
            .task(id: fetch ? key : nil) {
                guard fetch, let key, loaded?.0 != key else { return }
                // The tab list and the picture travel separately. Give a late
                // asset another chance without hiding the title or delaying taps.
                for delay in [0, 2, 6] {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    if let bytes = await browser.sync?.picture(for: key), let image = UIImage(data: bytes),
                       !Task.isCancelled {
                        withAnimation(still ? nil : Motion.quick) { loaded = (key, image) }
                        return
                    }
                }
            }
    }
}

/// Render once for the visible crop. Scrolling the cards only moves the result.
private struct ProgressivePreview: View {
    let image: UIImage
    let size: CGSize
    let caption: CGFloat
    @Environment(\.displayScale) private var displayScale
    @State private var rendered: (source: UIImage, preview: UIImage)?

    private struct Crop: Equatable {
        let source: UIImage
        let size: CGSize
        let caption: CGFloat
    }

    // Scrolling can change the last few digits of the measured height.
    // Only a change in pixels needs another pass through Core Image.
    private func snapped(_ value: CGFloat) -> CGFloat {
        (value * displayScale).rounded() / displayScale
    }

    var body: some View {
        let crop = Crop(source: image, size: CGSize(width: snapped(size.width), height: snapped(size.height)),
                        caption: snapped(caption))
        let centered = image.size.height > image.size.width * 1.5
        Group {
            // Keep the blur during a resize, but never show another page's picture.
            if let rendered, rendered.source == image {
                Image(uiImage: rendered.preview).resizable()
            } else {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: size.width, height: size.height, alignment: centered ? .center : .top)
        .clipped()
        .task(id: crop) {
            guard let input = crop.source.cgImage, crop.size.width > 0, crop.size.height > 0 else { return }
            let output = await Self.blur(input, size: crop.size, centered: centered, caption: crop.caption)
            guard !Task.isCancelled, let output else { return }
            rendered = (crop.source, UIImage(cgImage: output))
        }
    }

    nonisolated private static let context = CIContext(options: [.cacheIntermediates: false])

    @concurrent private static func blur(_ input: CGImage, size: CGSize, centered: Bool, caption: CGFloat) async -> CGImage? {
        let scale = min(2, max(CGFloat(input.width) / size.width, CGFloat(input.height) / size.height))
        let rect = CGRect(x: 0, y: 0, width: (size.width * scale).rounded(.up), height: (size.height * scale).rounded(.up))
        let fill = max(rect.width / CGFloat(input.width), rect.height / CGFloat(input.height))
        let page = CIImage(cgImage: input).transformed(by: .init(scaleX: fill, y: fill))
        let y = (rect.height - page.extent.height) * (centered ? 0.5 : 1)
        let visible = page.transformed(by: .init(translationX: rect.midX - page.extent.midX, y: y)).cropped(to: rect)

        // Core Image measures y from the bottom. Keep the top sharp and
        // gradually increase the radius as the page meets the caption.
        let ramp = CIFilter.smoothLinearGradient()
        ramp.point0 = CGPoint(x: 0, y: (caption + 64) * scale)
        ramp.point1 = CGPoint(x: 0, y: max(0, caption - 24) * scale)
        ramp.color0 = .black
        ramp.color1 = .white
        let blur = CIFilter.maskedVariableBlur()
        blur.inputImage = visible.clampedToExtent()
        blur.mask = ramp.outputImage?.cropped(to: rect)
        blur.radius = Float(26 * scale)
        guard let result = blur.outputImage else { return nil }
        return context.createCGImage(result, from: rect)
    }
}
