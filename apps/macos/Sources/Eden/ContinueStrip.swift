import EdenCore
import SwiftUI

/// The device cards sit just below the floating New Tab field.
struct ContinueStrip: View {
    let pages: [Elsewhere.Offer]
    let width: CGFloat
    let open: (Elsewhere.Offer) -> Void

    static let height: CGFloat = 76
    static let gap: CGFloat = 10

    struct Layout {
        let cardWidth: CGFloat
        let scrolls: Bool

        init(width: CGFloat, count: Int) {
            // A lone page sits in the middle. Show up to three side by
            // side, leaving the next one's edge in sight when there's more.
            let capacity = width >= 680 ? 3 : width >= 480 ? 2 : 1
            let columns = min(max(1, count), capacity)
            scrolls = count > columns
            let room = width - (scrolls ? 36 : 0) - CGFloat(columns - 1) * gap
            cardWidth = max(0, count == 1 ? min(400, width) : room / CGFloat(columns))
        }
    }

    var body: some View {
        let layout = Layout(width: width, count: pages.count)
        let cards = HStack(spacing: Self.gap) {
            ForEach(pages, id: \.device) { offer in
                Button { open(offer) } label: {
                    ContinueCard(offer: offer, width: layout.cardWidth)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("continue-\(offer.device)")
            }
        }
        Group {
            if layout.scrolls {
                ScrollView(.horizontal) {
                    cards.scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            } else {
                cards
            }
        }
        .frame(height: Self.height)
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

private struct ContinueCard: View {
    let offer: Elsewhere.Offer
    let width: CGFloat
    @State private var loaded: (ContinuePicture, NSImage)?
    @State private var hovered = false

    private var compact: Bool { width < 300 }

    var body: some View {
        let key = ContinuePicture(offer: offer)
        let page = offer.page
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let title = page.title.isEmpty ? Address.pretty(Suggestion(offer).url) : page.title
        HStack(spacing: 10) {
            if width >= 200 {
                thumbnail(key)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    ViewThatFits(in: .horizontal) {
                        if !compact {
                            Text("Continue from \(offer.deviceName)").fixedSize()
                        }
                        Text(offer.deviceName)
                    }
                    .accessibilityLabel("Continue from \(offer.deviceName)")
                    if let scroll = page.scroll, scroll.isFinite, scroll > 0 {
                        Text("· \(Int(min(1, scroll) * 100))% read").fixedSize()
                    }
                }
                .lineLimit(1)
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink.opacity(0.68))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !compact {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(hovered ? Palette.ink : Palette.muted)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(width: width, height: ContinueStrip.height)
        .background(hovered ? Palette.hover : Palette.ground, in: shape)
        .overlay(shape.strokeBorder(Palette.ink.opacity(hovered ? 0.25 : 0.10), lineWidth: 1))
        .contentShape(shape)
        .onHover { hovered = $0 }
        .help("Continue from \(offer.deviceName)\n\(title)")
    }

    private func thumbnail(_ key: ContinuePicture?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Palette.wash
            .frame(width: compact ? 48 : 76, height: 56)
            .overlay {
                if let loaded, loaded.0 == key {
                    Image(nsImage: loaded.1)
                        .resizable().scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    Image(systemName: offer.kind.symbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Palette.muted)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.ink.opacity(0.08), lineWidth: 1))
            .accessibilityHidden(true)
            .task(id: key) {
                guard let key, loaded?.0 != key else { return }
                // A page can reach us before its picture does.
                for delay in [0, 2, 6] {
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    if let bytes = await Sync.shared.picture(for: key), let image = NSImage(data: bytes),
                       !Task.isCancelled {
                        loaded = (key, image)
                        return
                    }
                }
            }
    }
}
