import EdenCore
import SwiftUI

extension Browser {
    /// Resolve both ends again at release. Sync can replace the device
    /// snapshot, remove a folder or close the tab while it is held.
    func sendFromDeck(_ id: UUID, to device: String) {
        guard let tab = spaceTabs.first(where: { $0.id == id }),
              let url = Continuity.page(tab.url) else { return }
        guard let sync, let target = elsewhere.first(where: { $0.device == device }) else {
            announce("Device unavailable", symbol: "exclamationmark.triangle")
            return
        }
        if PinDef.atHome(pinDef(of: tab)?.homeURL, showing: url) {
            announce("\(target.name) has this pin already", symbol: "pin")
        } else if target.tabs.contains(where: { $0.address.map(History.identity(for:)) == History.identity(for: url) }) {
            announce("Already open on \(target.name)", symbol: target.kind.symbol)
        } else {
            sync.send(tab, to: target)
        }
    }

    func fileFromDeck(_ id: UUID, into folder: UUID) -> Bool {
        guard let tab = spaceTabs.first(where: { $0.id == id }) else { return false }
        if tab.pin == nil {
            pin(tab, in: folder)
        } else {
            file(tab, into: folder)
        }
        return pinDef(of: tab)?.group == folder
    }

    func members(of id: UUID) -> [Tab] { looseTabs.filter { $0.group?.id == id } }

    func assign(_ group: DeviceTabs.Group?, to members: [Tab]) {
        let local = Set(looseTabs.map(\.id))
        guard let first = members.first, members.allSatisfy({ local.contains($0.id) }) else { return }
        for tab in members { tab.group = group }
        tabChanged(first)
    }

    /// Reopening a member after a rename uses the name of the surviving group.
    func restoreGroup(_ group: DeviceTabs.Group?, to tab: Tab) {
        guard let group, tab.pin == nil, !tab.isPrivate else {
            tab.group = nil
            return
        }
        tab.group = tabs.first { $0.owner == tab.owner && $0.group?.id == group.id }?.group ?? group
    }

    func remoteMatches(_ query: String) -> [Elsewhere.Offer] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        return elsewhere.flatMap { device in
            let groups = Dictionary((device.groups ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            return device.tabs.compactMap { page -> Elsewhere.Offer? in
                let group = page.group.flatMap { groups[$0] } ?? ""
                let text = [device.name, group, page.title, page.url].joined(separator: " ")
                guard words.allSatisfy({ text.localizedStandardContains($0) }) else { return nil }
                return Elsewhere.Offer(device: device, page: page)
            }
        }
    }
}

/// Device snapshots have no local tab IDs. Keep a card's identity across
/// refreshes for as long as this overview is open.
final class RemoteCardIDs {
    private var ids: [[String]: UUID] = [:]

    func id(_ parts: String...) -> UUID {
        if let id = ids[parts] { return id }
        let id = UUID()
        ids[parts] = id
        return id
    }
}

enum StackTint: String, CaseIterable {
    case stone, sage, sky, heather, ochre, rose, madder, umber

    var color: Color {
        switch self {
        case .stone: Palette.muted
        case .sage: Color(red: 0.31, green: 0.53, blue: 0.43)
        case .sky: Color(red: 0.26, green: 0.51, blue: 0.75)
        case .heather: Color(red: 0.52, green: 0.43, blue: 0.68)
        case .ochre: Color(red: 0.73, green: 0.50, blue: 0.16)
        case .rose: Color(red: 0.77, green: 0.42, blue: 0.51)
        case .madder: Color(red: 0.69, green: 0.27, blue: 0.24)
        case .umber: Color(red: 0.53, green: 0.35, blue: 0.23)
        }
    }
}

/// A synced page has a cover from the first frame. It stays in place
/// while the picture is made, and when the site cannot be photographed.
struct RemoteCover: View {
    let offer: Elsewhere.Offer
    let space: String?
    let tint: UIColor?

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 300
            let page = offer.page
            ZStack(alignment: .leading) {
                Color(uiColor: .systemBackground)
                LinearGradient(colors: [Color(uiColor: tint ?? .systemGray).opacity(0.16), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(alignment: .leading, spacing: compact ? 6 : 14) {
                    if !compact {
                        Label(offer.deviceName, systemImage: offer.kind.symbol)
                            .font(.caption.weight(.medium)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let url = page.address {
                        SiteMark(url: url, size: compact ? 28 : 44, cachedOnly: true)
                    }
                    Text(page.shownTitle)
                        .font(.system(compact ? .headline : .title, design: .serif, weight: .medium))
                        .lineLimit(compact ? 2 : 4).minimumScaleFactor(0.78)
                    if let host = page.address?.host() {
                        Text(Address.withoutWWW(host)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if !compact, let progress = page.scroll, progress > 0 {
                        let fraction = min(1, progress)
                        ProgressView(value: fraction).tint(.primary)
                        Text("\(Int(fraction * 100))% read").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if !compact, let space {
                        Text(space).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(compact ? 12 : 20)
                .padding(.trailing, proxy.size.width * 0.13)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The selected page fills the stack. Its closest neighbours sit behind
/// it, farthest first, so the same pages are visible at either end of a pull.
struct StackSlots {
    let front: UUID?
    let backs: [UUID]

    init(_ pages: [UUID], front: UUID?) {
        let i = front.flatMap { pages.firstIndex(of: $0) } ?? 0
        self.front = pages.isEmpty ? nil : pages[i]
        backs = [i + 1, i - 1, i + 2, i - 2].filter { pages.indices.contains($0) }
            .prefix(2).reversed().map { pages[$0] }
    }

    func frame(for id: UUID, behind page: CGRect, spread: CGFloat = 1) -> CGRect {
        guard let index = backs.firstIndex(of: id) else { return page }
        let depth = CGFloat(backs.count - index) * spread
        return page.insetBy(dx: depth * 6, dy: 0).offsetBy(dx: 0, dy: depth * 9)
    }

    // At the change of drawing order the two pages must be clear of
    // each other. Both curves have zero speed there, in either direction.
    static let crossing: CGFloat = 0.28

    static func separation(folded: CGFloat, width: CGFloat, tucked: CGFloat, spread: CGFloat) -> CGFloat {
        let peak = max(width + 6, spread)
        if folded > crossing {
            let t = (folded - crossing) / (1 - crossing)
            return peak + (tucked - peak) * t * t
        }
        let t = 1 - folded / crossing
        return peak + (spread - peak) * t * t
    }
}

/// All positions are in the same viewport, including the neighbouring
/// pages left in sight when a stack opens.
struct StackLayout {
    let width: CGFloat
    let margin: CGFloat
    let viewport: CGFloat

    static func window(count: Int, standing: CGFloat) -> Range<Int> {
        let first = min(count, max(0, Int(ceil(standing - 3.2))))
        return first..<min(count, max(first, Int(floor(standing + 1.75)) + 1))
    }

    func left(_ index: Int, standing: CGFloat, count: Int, grid: Bool) -> CGFloat {
        let delta = CGFloat(index) - standing
        if grid && index == count - 1 { return margin + (width + 16) * delta }
        let reveal = grid ? min(1, max(0, standing - CGFloat(count - 2))) : 0
        return margin + width * 0.39 * (pow(3.24, delta) - 1) - reveal * (width + margin)
    }

    static func nameOpacity(_ distance: CGFloat) -> CGFloat {
        min(1, max(0, 1 - (abs(distance) - 0.25) / 0.5))
    }

    func neighbour(at x: CGFloat, right: Bool, fold: CGFloat, reduced: Bool, peek: Bool = true) -> CGFloat {
        if reduced { return x }
        let peek = peek ? min(14, margin / 4) : -56
        let parked = right ? max(x, viewport - peek) : min(x, peek - width)
        return parked + (x - parked) * fold
    }
}
