import EdenCore
import SwiftUI

/// The device cards sit just below the floating New Tab field.
struct ContinueStrip: View {
    let pages: [Elsewhere.Offer]
    let width: CGFloat
    let height: CGFloat
    let open: (Elsewhere.Offer) -> Void

    var body: some View {
        let gap: CGFloat = 12
        let columns = width >= 500 && pages.count > 1 ? 2 : 1
        let more = pages.count > columns
        let cardWidth = max(0, (width - (more ? 28 : 0) + gap) / CGFloat(columns) - gap)
        ScrollView(.horizontal) {
            HStack(spacing: gap) {
                ForEach(pages, id: \.device) { offer in
                    Button { open(offer) } label: {
                        ContinueCard(offer: offer)
                            .frame(width: cardWidth, height: height)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("continue-\(offer.device)")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(height: height)
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
    }
}

private struct ContinueCard: View {
    let offer: Elsewhere.Offer
    @State private var loaded: (ContinuePicture, NSImage)?
    @State private var hovered = false

    var body: some View {
        let key = ContinuePicture(offer: offer)
        let page = offer.page
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Continue from \(offer.deviceName)", systemImage: offer.kind.symbol)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let scroll = page.scroll, scroll.isFinite, scroll > 0 {
                    Text("\(Int(min(1, scroll) * 100))% read")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.88))
            HStack {
                Text(page.title.isEmpty ? Address.pretty(Suggestion(offer).url) : page.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right")
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background {
            if let loaded, loaded.0 == key {
                GeometryReader { space in
                    Image(nsImage: loaded.1)
                        .resizable().scaledToFill()
                        .frame(width: space.size.width, height: space.size.height, alignment: .top)
                }
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.10), .black.opacity(0.76), .black.opacity(0.85)],
                                   startPoint: .top, endPoint: .bottom)
                }
            } else {
                ZStack(alignment: .topTrailing) {
                    Color(white: 0.19)
                    Image(systemName: offer.kind.symbol)
                        .font(.system(size: 90))
                        .foregroundStyle(.white.opacity(0.08))
                        .offset(x: -20, y: -12)
                }
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(hovered ? 0.55 : 0.16), lineWidth: 1))
        .contentShape(shape)
        .onHover { hovered = $0 }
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
