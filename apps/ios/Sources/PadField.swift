import EdenCore
import SwiftUI

/// Typing on the iPad: the field and what it could mean, on one piece of
/// glass over the page, which stays as it is behind them. Raised out of the
/// column's address it grows from there; for a new tab it stands over the
/// middle of the page. A tap anywhere else puts it away.
struct PadField: View {
    enum Place { case address, page }

    let browser: Browser
    let typing: Typing
    let focus: FocusState<Bool>.Binding
    let place: Place
    /// The address in the column, and the page's card, in this view's own
    /// space.
    let address: CGRect
    let card: CGRect

    /// Over the column, as wide as an address and its page's title need.
    private static let overAddress: CGFloat = 460
    /// Over the page, and how tall the field is there.
    static let width: CGFloat = 620
    static let height: CGFloat = 54
    /// From the window's edges, and from the keyboard.
    static let margin: CGFloat = 16
    /// The most its list stands under it.
    private static let most: CGFloat = 450
    static let radius: CGFloat = 18

    /// How far down a page of this height it stands.
    static func top(in height: CGFloat) -> CGFloat { (height * 0.2).rounded() }

    var body: some View {
        GeometryReader { room in
            let frame = frame(in: room.size)
            ZStack(alignment: .topLeading) {
                // Not there to see, or to VoiceOver but as the way out.
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { typing.cancel() }
                    .accessibilityElement()
                    .accessibilityLabel("Cancel")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { typing.cancel() }
                    .accessibilityIdentifier("cancel")
                VStack(spacing: 10) {
                    panel
                    if place == .page, browser.active?.url == nil, !isPrivate {
                        // Clearing the field brings the cards back in the
                        // same order even if another device synced meanwhile.
                        ContinuePages(browser.fieldDevices) { pages in
                            if !typing.searching, !pages.isEmpty {
                                PadContinueRow(count: pages.count, room: frame.height - Self.height - 10) { size in
                                    ForEach(pages, id: \.device) { offer in
                                        Button { typing.pick(Suggestion(offer), in: browser) } label: {
                                            PadContinueCard(browser: browser, offer: offer, size: size)
                                        }
                                        .accessibilityIdentifier("pad-continue-\(offer.device)")
                                    }
                                }
                                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                                .chromeText()
                            }
                        }
                        .id(browser.activeID)
                    }
                }
                .frame(width: frame.width)
                .frame(maxHeight: frame.height, alignment: .top)
                .offset(x: frame.minX, y: frame.minY)
            }
        }
        .environment(\.colorScheme, isPrivate ? .dark : scheme)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { typing.cancel() }
    }

    @Environment(\.colorScheme) private var scheme
    private var isPrivate: Bool { browser.active?.isPrivate == true }

    /// The room for the panel: from its top left corner down to clear of the
    /// keyboard.
    private func frame(in room: CGSize) -> CGRect {
        switch place {
        case .address:
            let width = min(max(address.width, Self.overAddress), room.width - address.minX - Self.margin)
            return CGRect(x: address.minX, y: address.minY, width: width,
                          height: min(Self.height + Self.most, max(0, room.height - address.minY - Self.margin)))
        case .page:
            // In a split, wider than its page where that is narrow.
            let width = min(Self.width, max(card.width, Self.overAddress) - Self.margin * 2)
            // Up from its usual place for the keyboard, so the list isn't
            // left a slit to show in.
            let spare = room.height - Self.height - Self.most - Self.margin
            let top = min(card.minY + Self.top(in: card.height), max(Self.margin, spare))
            let x = min(max(Self.margin, card.midX - width / 2), room.width - Self.margin - width)
            return CGRect(x: x, y: top, width: width,
                          height: min(Self.height + Self.most, max(0, room.height - top - Self.margin)))
        }
    }

    private var panel: some View {
        let offers = typing.offers(in: browser)
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        return VStack(spacing: 0) {
            AddressEditor(browser: browser, offers: offers, typing: typing, focus: focus, height: place == .page ? Self.height : ColumnLook.address + 4,
                          isPrivate: isPrivate, isAligned: true) {
                typing.submit(in: browser)
            }
            .onKeyPress(.downArrow) { mark(1, in: offers) }
            .onKeyPress(.upArrow) { mark(-1, in: offers) }
            .onKeyPress(.escape) {
                typing.cancel()
                return .handled
            }
            if !offers.isEmpty {
                Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 14)
                // A size under what is typed, as the column's titles are: the
                // field leads.
                HeightCap(most: typing.searching ? .infinity : 260) {
                    SuggestionRows(browser: browser, typing: typing, offers: offers, fixedList: place == .page,
                                   titleFont: .subheadline, detailFont: .caption) {
                        typing.filling($0) != nil
                    } pick: {
                        typing.pick($0, in: browser)
                    } fill: {
                        typing.fill($0)
                    }
                }
                .transition(.opacity)
            }
        }
        .clipShape(shape)
        // Firmer than a menu's glass: a whole list is read over the page.
        .background(Palette.ground.opacity(0.8), in: shape)
        .glassEffect(.regular, in: shape)
        .animation(Motion.settle, value: offers.isEmpty)
        .chromeText()
    }

    private func mark(_ step: Int, in offers: [Suggestion]) -> KeyPress.Result {
        guard !offers.isEmpty else { return .ignored }
        typing.mark(by: step, in: offers)
        return .handled
    }
}

/// Gives its one piece no more than `most` of the height there is, and is as
/// tall as the piece then is. A frame's maxHeight takes all it is offered up
/// to that, and leaves a shorter piece between two blank bands.
private struct HeightCap: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(capped(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: capped(proposal))
    }

    private func capped(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width, height: min(proposal.height ?? .infinity, most))
    }
}

/// Both the resting page and the raised field measure the space left by
/// the sidebar. Leave a glimpse of the next card when the row scrolls.
struct PadContinueRow<Cards: View>: View {
    let count: Int
    var room: CGFloat = .infinity
    @ViewBuilder let cards: (CGSize) -> Cards
    @ScaledMetric(relativeTo: .subheadline) private var cardHeight: CGFloat = 86
    @ScaledMetric(relativeTo: .subheadline) private var minimumWidth: CGFloat = 250

    var body: some View {
        let height = min(room, max(80, cardHeight))
        if height >= 60 {
            GeometryReader { bounds in
                let width = bounds.size.width
                let gap: CGFloat = 10
                let pair = count > 1 && width >= minimumWidth * 2 + gap
                let scrolls = count > (pair ? 2 : 1)
                let available = max(0, width - (scrolls ? 36 : 0))
                let cardWidth = pair ? (available - gap) / 2 : count == 1 ? min(420, width) : available
                let row = HStack(spacing: gap) {
                    cards(CGSize(width: cardWidth, height: height))
                }
                if scrolls {
                    ScrollView(.horizontal) {
                        row.scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.never)
                } else {
                    row.frame(maxWidth: .infinity)
                }
            }
            .frame(height: height)
            .buttonStyle(.plain)
        }
    }
}

struct PadContinueCard: View {
    enum Kind {
        case continuing
        case lastClosed(Int)
        case closedPage
    }

    let browser: Browser
    let offer: Elsewhere.Offer
    let size: CGSize
    var kind: Kind = .continuing

    var body: some View {
        let width = size.width, height = size.height
        let shape = RoundedRectangle(cornerRadius: PadField.radius, style: .continuous)
        let compact = width < 300
        return HStack(spacing: 10) {
            if width >= 215 {
                ReturnPicture(browser: browser, offer: offer) { image in
                    Palette.wash.overlay {
                        if let image {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        } else {
                            Image(systemName: fallback).font(.title2).foregroundStyle(Palette.muted)
                        }
                    }
                }
                .frame(width: compact ? 54 : 80, height: height - 20)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(offer.page.shownTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(height < 80 ? 1 : 2)
                    .multilineTextAlignment(.leading)
                detail
                    .font(.footnote)
                    .lineLimit(1)
                    .foregroundStyle(Palette.ink.opacity(0.68))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if case .lastClosed = kind {
                Image(systemName: "chevron.up").font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.muted).accessibilityHidden(true)
            } else if !compact {
                Image(systemName: "arrow.up.right").font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.muted).accessibilityHidden(true)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(width: width, height: height)
        .background(Palette.ground, in: shape)
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(shape)
    }

    private var fallback: String {
        if case .lastClosed = kind { return "square.stack" }
        return offer.kind.symbol
    }

    @ViewBuilder private var detail: some View {
        switch kind {
        case .lastClosed(let count):
            HStack(spacing: 6) {
                Text("Last closed")
                Label("\(count)", systemImage: "square.stack")
            }
        case .continuing, .closedPage:
            HStack(spacing: 5) {
                if case .continuing = kind {
                    ViewThatFits(in: .horizontal) {
                        Text("Continue from \(offer.deviceName)").fixedSize()
                        Text(offer.deviceName)
                    }
                    .accessibilityLabel("Continue from \(offer.deviceName)")
                } else {
                    Text(offer.deviceName)
                }
                if let scroll = offer.page.scroll, scroll.isFinite, scroll > 0 {
                    Text("· \(Int(min(1, scroll) * 100))% read").fixedSize()
                }
            }
        }
    }
}

/// The field at rest on an empty page, where typing will stand: a tap raises
/// it (PadField).
struct RestingField: View {
    let isPrivate: Bool
    let tap: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PadField.radius, style: .continuous)
        Button(action: tap) {
            HStack(spacing: Metrics.suggestionInset) {
                Image(systemName: isPrivate ? "eye.slash" : "magnifyingglass").frame(width: Metrics.menuSymbol)
                Text("Search or enter address")
                Spacer(minLength: 0)
            }
            .font(.body)
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, Metrics.floatingPadding + Metrics.suggestionInset)
            .frame(height: PadField.height)
            .background { shape.fill(hovering ? Palette.wash : Palette.hover) }
            .overlay { shape.strokeBorder(Palette.hairline, lineWidth: 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .chromeText()
        .accessibilityIdentifier("start-field")
    }
}
