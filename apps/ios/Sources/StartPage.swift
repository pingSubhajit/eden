import EdenCore
import SwiftUI

/// A tab with nowhere to be yet: your pins and the sites you visit most, by
/// the thumb, just over the bar, each a tile a tap away; above them what
/// you were reading on another device. A private tab says what it keeps,
/// which is nothing.
struct StartPage: View {
    let browser: Browser
    let tab: Tab?
    /// Whether it is a private tab's: its own tab's kind, or, for a tab not
    /// yet made (a walk past the last private tab), the kind it will be.
    private let isPrivate: Bool
    /// Watched, so a visit recorded, or the history arriving from disk,
    /// shows in Often Visited.
    @ObservedObject private var history: History
    @Environment(\.dynamicTypeSize) private var typeSize
    /// What covers the screen's foot: the bar, or the field and keyboard.
    @Environment(\.footNow) private var foot
    @State private var asking: PinAsk?
    @State private var opened: UUID?

    init(browser: Browser, tab: Tab?, private isPrivate: Bool? = nil) {
        self.browser = browser
        self.tab = tab
        self.isPrivate = isPrivate ?? tab?.isPrivate ?? false
        _history = ObservedObject(wrappedValue: browser.history)
    }

    /// Four tiles across, three at the largest sizes so their names still read.
    private var across: Int { typeSize.isAccessibilitySize ? 3 : 4 }

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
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
                .frame(minHeight: max(0, space.size.height - foot), alignment: .bottom)
            }
            .defaultScrollAnchor(.bottom)
            // Kept clear of the bar, or of the field and keyboard while
            // typing, the tiles just above them, moving with them.
            .contentMargins(.bottom, foot, for: .scrollContent)
            .animation(Motion.settle, value: foot)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Palette.ground)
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
            elsewhere
            let pending = browser.pendingBookmarks
            if !pending.isEmpty {
                section("Saved Pages") {
                    ForEach(pending) { site in
                        if let url = site.address, Continuity.page(url) != nil {
                            Button {
                                if let tab { tab.load(url); browser.select(tab) } else { browser.newTab(url: url) }
                            } label: {
                                named(site.title.isEmpty ? Address.pretty(url) : site.title) {
                                    Image(systemName: "bookmark").modifier(TileFace(size: .start))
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
            if !places.isEmpty {
                section("Pins") {
                    ForEach(places) { place in pinTile(place) }
                }
            }
            let often = history.topSites(limit: across * 2)
            if !often.isEmpty {
                section("Often Visited") {
                    ForEach(often) { trace in siteTile(trace) }
                }
                .accessibilityIdentifier("often-visited")
            }
        }
    }

    // MARK: - carrying on from your other devices

    /// The page in front on the device just put down, and pages closed there
    /// a moment ago.
    @ViewBuilder private var elsewhere: some View {
        let now = Date().timeIntervalSince1970
        if let carry = Elsewhere.continuing(from: browser.elsewhere, now: now, frontHere: nil) {
            continuing(carry)
        }
        let closed = Elsewhere.closed(on: browser.elsewhere, now: now, openHere: browser.openHere)
        if !closed.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recently Closed on Your Other Devices").displayFont(Tokens.Display.heading)
                ForEach(Array(closed.enumerated()), id: \.offset) { _, offer in
                    Button { browser.open(offer, in: tab) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: offer.kind.symbol)
                                .frame(width: 34, height: 34)
                                .background(Palette.wash, in: RoundedRectangle(cornerRadius: Radius.icon, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(offer.page.shownTitle).lineLimit(1)
                                Text("Closed on \(offer.deviceName)").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if let url = offer.page.address { OpenInNewTab(browser: browser, url: url, source: tab) }
                    }
                    .accessibilityIdentifier("closed-elsewhere")
                }
            }
        }
    }

    /// The page in front on the device just put down, to carry on with here.
    private func continuing(_ offer: Elsewhere.Offer) -> some View {
        Button { browser.open(offer, in: tab) } label: {
            HStack(spacing: 14) {
                Image(systemName: offer.kind.symbol).font(.title2).foregroundStyle(Palette.ink).frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Continue from \(offer.deviceName)").font(.footnote).foregroundStyle(.secondary)
                    Text(offer.page.shownTitle).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                    if let scroll = offer.page.scroll, scroll > 0 {
                        Text("\(Int((scroll * 100).rounded()))% read").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right.circle.fill").font(.title2).foregroundStyle(Palette.ink)
            }
            .padding(14)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("continue-elsewhere")
    }

    // MARK: - tiles

    /// A heading in Astheric over a grid of tiles.
    private func section<Tiles: View>(_ title: String, @ViewBuilder tiles: () -> Tiles) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).displayFont(Tokens.Display.heading)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: across),
                      spacing: 14, content: tiles)
        }
    }

    /// A tile with its name under it.
    private func named<Tile: View>(_ name: String, @ViewBuilder _ tile: () -> Tile) -> some View {
        VStack(spacing: 6) {
            tile()
            Text(name)
                .font(.caption)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                // Said once, as the tile's own label.
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func pinTile(_ place: PinPlace) -> some View {
        switch place {
        case .pin(let pin):
            Button {
                Feel.tick.play()
                browser.select(pin.tab)
            } label: {
                named(pin.def.label) { PinTile(pin: pin, live: false, size: .start) }
            }
            .buttonStyle(.plain)
            .contextMenu { PinActions(browser: browser, tab: pin.tab, asking: $asking) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PinTile.label(pin))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("start-pin-\(pin.id.uuidString)")
        case .folder(let folder, let rows):
            Button {
                Feel.tick.play()
                opened = folder.id
            } label: {
                named(folder.name) { FolderTile(folder: folder, size: .start) }
            }
            .buttonStyle(.plain)
            .contextMenu { FolderActions(browser: browser, folder: folder, asking: $asking) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(folder.name), folder of \(rows.count) pinned \(rows.count == 1 ? "page" : "pages")")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("start-folder-\(folder.id.uuidString)")
        }
    }

    /// One of the sites visited most, by its icon, or its letter till the
    /// icon comes.
    private func siteTile(_ trace: History.Trace) -> some View {
        let name = trace.url.host().map(Address.withoutWWW) ?? Address.pretty(trace.url)
        return Button {
            Feel.tick.play()
            if let tab { tab.load(trace.url); browser.select(tab) } else { browser.newTab(url: trace.url) }
        } label: {
            named(name) { SiteMark(url: trace.url, size: 24).modifier(TileFace(size: .start)) }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trace.title.isEmpty ? name : trace.title)
        .accessibilityAddTraits(.isButton)
        .contextMenu { OpenInNewTab(browser: browser, url: trace.url, source: tab) }
        .accessibilityIdentifier("often-site")
    }
}

/// A folder's id as a sheet's item.
private struct StartFolder: Identifiable {
    let id: UUID
}
