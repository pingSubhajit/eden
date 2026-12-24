import CoreGraphics
import Foundation

/// Tabs shown side by side, sharing one place in the row. The first tab is
/// the split's place among the others; the rest follow it, next to it.
///
/// Two to four pages (`most`): side by side, one above
/// the other, or both at once — one page on the left and two stacked on its
/// right, or four in a square. The pages stand in lanes along the split's
/// axis (`lanes`, how many pages each lane holds, in order): across for
/// `horizontal`, each lane a column; down for `vertical`, each lane a row.
/// A lane of more than one page stacks them the other way. Every lane of
/// one page is the split there always was, a row of pages side by side,
/// written to the file as it always was (see Session.Split), so a file
/// written with two reads as it always did.
public struct TabSplit: Identifiable, Equatable, Sendable {
    public typealias Axis = PinDef.SplitShape.Axis

    /// The most pages one split holds: past four side by side,
    /// each is too narrow to read in most windows.
    public static let most = 4

    /// A side of a page, where another page goes beside it.
    public enum Edge: String, Equatable, CaseIterable, Sendable {
        case left, right, top, bottom

        /// Left and right lie across; top and bottom down.
        public var across: Bool { self == .left || self == .right }
        /// Before the page: on its left, or above it.
        public var before: Bool { self == .left || self == .top }
    }

    public let id: UUID
    /// In the order they are read: lane by lane, and in each lane from its
    /// start (left, or top).
    public var tabs: [UUID]
    /// The way the lanes go: across, each lane a column, or down, each a row.
    public var axis: Axis
    /// How many pages each lane holds, in order, adding up to the pages.
    /// One each, the pages simply go along the axis.
    public var lanes: [Int]
    /// Each lane's share of the stage along the axis, in order, adding up to
    /// 1. With a page in each lane, each page's share, as it always was.
    public var sizes: [Double]
    /// Each page's share of its lane the other way, in the pages' order,
    /// those of a lane adding up to 1. A page alone in its lane has it all.
    public var across: [Double]
    /// The page last focused, to come back to.
    public var focused: UUID?

    public init(id: UUID = UUID(), tabs: [UUID], axis: Axis = .horizontal,
                sizes: [Double]? = nil, focused: UUID? = nil,
                lanes: [Int]? = nil, across: [Double]? = nil) {
        self.id = id
        self.tabs = tabs
        self.axis = axis
        let laid = lanes.flatMap { counts in
            counts.count <= tabs.count && counts.allSatisfy { $0 > 0 && $0 <= tabs.count }
                && counts.reduce(0, +) == tabs.count ? counts : nil
        }
        self.lanes = laid ?? Array(repeating: 1, count: tabs.count)
        self.sizes = TabSplit.even(self.lanes.count)
        self.across = Array(repeating: 1, count: tabs.count)
        self.focused = focused.flatMap { tabs.contains($0) ? $0 : nil }
        if let sizes, sizes.count == self.lanes.count { self.sizes = TabSplit.clamp(sizes) }
        if let across, across.count == tabs.count { self.across = across }
        settleAcross()
        normalize()
    }

    public init(left: UUID, right: UUID, fraction: Double = 0.5) {
        self.init(tabs: [left, right], sizes: [fraction, 1 - fraction])
    }

    /// As it is kept: with a session's tabs, or with a pinned split's pins.
    public init(id: UUID = UUID(), tabs: [UUID], shape: PinDef.SplitShape?, focused: UUID? = nil) {
        self.init(id: id, tabs: tabs, axis: shape?.axis ?? .horizontal, sizes: shape?.sizes, focused: focused,
                  lanes: shape?.lanes, across: shape?.across)
    }

    /// The same pages laid the same way, as a split of its own.
    public func renewed() -> TabSplit { TabSplit(tabs: tabs, shape: shape, focused: focused) }

    public var shape: PinDef.SplitShape { .init(axis: axis, lanes: lanes, sizes: sizes, across: across) }

    /// The first page: the split's place in the row.
    public var left: UUID { tabs[0] }
    /// The last page.
    public var right: UUID { tabs[tabs.count - 1] }

    /// The first page's share.
    public var fraction: Double {
        get { sizes.first ?? 0.5 }
        set { if lanes.count == 2 { sizes = TabSplit.clamp([newValue, 1 - newValue]) } }
    }

    /// No room for another page.
    public var isFull: Bool { tabs.count >= TabSplit.most }

    /// Every page in a lane of its own: a row of pages along the axis, as
    /// every split was before they could be stacked.
    public var isFlat: Bool { lanes.allSatisfy { $0 == 1 } }

    /// Side by side and nothing else: the split there always was.
    public var isRow: Bool { isFlat && axis == .horizontal }

    /// The pages of lane `lane`, as places in `tabs`.
    public func places(inLane lane: Int) -> Range<Int> {
        let start = lanes.prefix(lane).reduce(0, +)
        return start..<(start + (lanes.indices.contains(lane) ? lanes[lane] : 0))
    }

    /// The lane the page at place `index` stands in, and its place in it.
    public func lane(of index: Int) -> (lane: Int, at: Int)? {
        var start = 0
        for (lane, count) in lanes.enumerated() {
            if index < start + count { return index >= start ? (lane, index - start) : nil }
            start += count
        }
        return nil
    }

    public func contains(_ tab: UUID) -> Bool { tabs.contains(tab) }

    /// The page beside this one: the next to its right, or, for the last,
    /// the one to its left. Of two, the other one. Where the keys go when
    /// this one leaves.
    public func partner(of tab: UUID) -> UUID? {
        guard let index = tabs.firstIndex(of: tab), tabs.count > 1 else { return nil }
        return index + 1 < tabs.count ? tabs[index + 1] : tabs[index - 1]
    }

    /// Whether `tab` stands before `other` in it (to the left, side by side).
    public func isBefore(_ tab: UUID, _ other: UUID?) -> Bool {
        guard let other, let a = tabs.firstIndex(of: tab), let b = tabs.firstIndex(of: other) else { return false }
        return a < b
    }

    /// Every page but this one, in order.
    public func others(than tab: UUID) -> [UUID] { tabs.filter { $0 != tab } }

    public mutating func replace(_ old: UUID, with new: UUID) {
        tabs = tabs.map { $0 == old ? new : $0 }
        if focused == old { focused = new }
    }

    /// A page added beside `neighbour` (after it, or before it), or at the
    /// end: on the side the pages run along, the axis's own (to its right
    /// in a row of pages, below it in a column of them). The pages are made
    /// even, as each one coming in is given an equal share. Nothing when
    /// full, or already in it.
    @discardableResult
    public mutating func insert(_ tab: UUID, beside neighbour: UUID? = nil, before: Bool = false) -> Bool {
        guard let neighbour, contains(neighbour) else {
            guard !isFull, !contains(tab) else { return false }
            tabs.append(tab)
            lanes.append(1)
            across.append(1)
            sizes = TabSplit.even(lanes.count)
            normalize()
            return true
        }
        let edge: Edge = axis == .horizontal ? (before ? .left : .right) : (before ? .top : .bottom)
        return insert(tab, beside: neighbour, on: edge)
    }

    /// A page added on `edge` of `neighbour`, as a tab dropped on a
    /// page's side: on a side the lanes run along (left or right of a
    /// column), a lane of its own there, the lanes made even; on the other
    /// (above or below a page in its column), into that page's lane, its
    /// pages made even, the other lanes keeping their room. Nothing when
    /// full, or already in it.
    @discardableResult
    public mutating func insert(_ tab: UUID, beside neighbour: UUID, on edge: Edge) -> Bool {
        guard !isFull, !contains(tab), let index = tabs.firstIndex(of: neighbour),
              let found = lane(of: index) else { return false }
        let lane = found.lane
        if alongLanes(edge) {
            // A lane of its own, before or after the neighbour's whole lane.
            let range = places(inLane: lane)
            let place = edge.before ? range.lowerBound : range.upperBound
            tabs.insert(tab, at: place)
            across.insert(1, at: place)
            lanes.insert(1, at: edge.before ? lane : lane + 1)
            sizes = TabSplit.even(lanes.count)
        } else {
            let place = index + (edge.before ? 0 : 1)
            tabs.insert(tab, at: place)
            across.insert(0, at: place)
            lanes[lane] += 1
            let range = places(inLane: lane)
            let even = 1 / Double(range.count)
            for i in range { across[i] = even }
        }
        normalize()
        return true
    }

    /// Whether a page can go on `edge` of the whole split, as a tab let go
    /// on the split's outer edge goes: along the lanes always (a lane of
    /// its own at that end); the other way only while every page has a lane
    /// of its own, which all become one lane beside it. A split already
    /// stacked both ways would need a third level for that.
    public func takesWhole(_ edge: Edge) -> Bool { !isFull && (alongLanes(edge) || isFlat) }

    /// A page added on `edge` of the whole split (see takesWhole): on the
    /// left of everything, under everything. The lanes are made even.
    @discardableResult
    public mutating func insert(_ tab: UUID, onWhole edge: Edge) -> Bool {
        guard takesWhole(edge), !contains(tab) else { return false }
        if alongLanes(edge) {
            if edge.before {
                tabs.insert(tab, at: 0); across.insert(1, at: 0); lanes.insert(1, at: 0)
            } else {
                tabs.append(tab); across.append(1); lanes.append(1)
            }
        } else {
            // The pages there were, along the old axis, are one lane now,
            // across the new one, keeping their shares.
            let count = tabs.count
            let shares = sizes.count == count ? sizes : TabSplit.even(count)
            axis = axis == .horizontal ? .vertical : .horizontal
            if edge.before {
                tabs.insert(tab, at: 0); lanes = [1, count]; across = [1] + shares
            } else {
                tabs.append(tab); lanes = [count, 1]; across = shares + [1]
            }
        }
        sizes = TabSplit.even(lanes.count)
        settleAcross()
        normalize()
        return true
    }

    /// `added` put on `edge` of `base`, both kept as they are laid, as one
    /// split: each read as lanes going the way `edge` puts them side by side
    /// (or one above the other), and those lanes one after the other. Nil
    /// past four pages, or when either is stacked the other way already, a
    /// layout three deep.
    public static func combine(_ base: TabSplit, _ added: TabSplit, on edge: Edge) -> TabSplit? {
        guard base.tabs.count + added.tabs.count <= most,
              Set(base.tabs).isDisjoint(with: added.tabs) else { return nil }
        let along: Axis = edge.across ? .horizontal : .vertical
        guard let one = base.lanesGoing(along), let two = added.lanesGoing(along) else { return nil }
        let lanes = edge.before ? two + one : one + two
        // Give each side room for its lane count, keeping the dividers
        // within that room where the user put them.
        let sizes = lanes.map { $0.weight / Double(lanes.count) }
        return TabSplit(tabs: lanes.flatMap(\.pages), axis: along, sizes: sizes, focused: added.tabs.first,
                        lanes: lanes.map(\.pages.count), across: lanes.flatMap(\.shares))
    }

    /// Its pages as lanes going along `axis`: its own lanes when it goes
    /// that way; one lane of them all when every page has a lane of its own
    /// the other way; nil when it is stacked both ways.
    private func lanesGoing(_ axis: Axis) -> [(pages: [UUID], shares: [Double], weight: Double)]? {
        if tabs.count == 1 { return [([tabs[0]], [1], 1)] }
        if self.axis == axis {
            return lanes.indices.map { lane in
                let range = places(inLane: lane)
                return (Array(tabs[range]), Array(across[range]), sizes[lane] * Double(lanes.count))
            }
        }
        guard isFlat else { return nil }
        return [(tabs, sizes.count == tabs.count ? sizes : TabSplit.even(tabs.count), 1)]
    }

    /// Whether a page put on `edge` of another takes a lane of its own
    /// (the side the lanes run along) rather than joining that page's lane.
    public func alongLanes(_ edge: Edge) -> Bool { edge.across == (axis == .horizontal) }

    /// A page out of it: the others keep their order and their places, and
    /// its share goes to the others in its lane in proportion, or, alone in
    /// its lane, the lane's to the other lanes. Whether two or more are
    /// left — one alone is no split, and the caller lets it go.
    @discardableResult
    public mutating func remove(_ tab: UUID) -> Bool {
        guard let index = tabs.firstIndex(of: tab) else { return tabs.count >= 2 }
        if let lane = lane(of: index)?.lane {
            tabs.remove(at: index)
            if across.indices.contains(index) { across.remove(at: index) }
            lanes[lane] -= 1
            if lanes[lane] == 0 {
                lanes.remove(at: lane)
                if sizes.indices.contains(lane) { sizes.remove(at: lane) }
                if sizes.count != lanes.count { sizes = TabSplit.even(lanes.count) }
                let total = sizes.reduce(0, +)
                if !lanes.isEmpty, total.isFinite, total > 0 { sizes = TabSplit.clamp(sizes.map { $0 / total }) }
            }
        } else {
            tabs.remove(at: index)
            lanes = Array(repeating: 1, count: tabs.count)
            sizes = TabSplit.even(tabs.count)
            across = Array(repeating: 1, count: tabs.count)
        }
        settleAcross()
        normalize()
        if focused == tab { focused = nil }
        return tabs.count >= 2
    }

    /// Every lane and every page in it even.
    public mutating func makeEven() {
        sizes = TabSplit.even(lanes.count)
        across = lanes.flatMap { count in Array(repeating: 1 / Double(count), count: count) }
    }

    /// Each lane's pages' shares adding up to 1, none under its least; even
    /// where they don't say.
    private mutating func settleAcross() {
        if across.count != tabs.count { across = Array(repeating: 1, count: tabs.count) }
        for lane in lanes.indices {
            let range = places(inLane: lane)
            guard !range.isEmpty, range.upperBound <= across.count else { continue }
            let given = Array(across[range]).map { $0.isFinite && $0 > 0 ? $0 : 0 }
            let total = given.reduce(0, +)
            let shares = total > 0 ? TabSplit.clamp(given.map { $0 / total }) : TabSplit.even(range.count)
            for (i, share) in zip(range, shares) { across[i] = share }
        }
    }

    /// One shape for each layout: a single lane of several pages is the
    /// same pages along the other axis, a lane each; and the counts always
    /// match the pages.
    private mutating func normalize() {
        if lanes.reduce(0, +) != tabs.count || lanes.contains(where: { $0 <= 0 }) {
            lanes = Array(repeating: 1, count: tabs.count)
            sizes = TabSplit.even(tabs.count)
            across = Array(repeating: 1, count: tabs.count)
        }
        if lanes.count == 1, tabs.count > 1 {
            axis = axis == .horizontal ? .vertical : .horizontal
            let shares = across.count == tabs.count ? TabSplit.clamp(across) : TabSplit.even(tabs.count)
            lanes = Array(repeating: 1, count: tabs.count)
            sizes = shares
            across = Array(repeating: 1, count: tabs.count)
        }
        if sizes.count != lanes.count { sizes = TabSplit.even(lanes.count) }
        if across.count != tabs.count { settleAcross() }
    }

    /// The way from the page at `index` to the one `step` places along: on
    /// across or down the lanes, or within its own lane, the other way.
    public func edge(from index: Int, by step: Int) -> Edge {
        let sameLane = lane(of: index)?.lane == lane(of: index + step)?.lane
        if (axis == .horizontal) != sameLane { return step < 0 ? .left : .right }
        return step < 0 ? .top : .bottom
    }

    /// The order turned round: each page where its opposite was, the lanes
    /// and the pages in them mirrored, as Swap Pages turns a row of pages.
    public mutating func reverse() {
        tabs.reverse()
        lanes.reverse()
        sizes.reverse()
        across.reverse()
    }

    /// The narrowest share a page has, of `count`: a fifth of the stage
    /// for two, as it always was; a tenth for three or four.
    public static func least(_ count: Int) -> Double { count <= 2 ? 0.2 : 0.1 }

    /// No page narrower than its least share; shares that add up to 1.
    public static func clamp(_ sizes: [Double]) -> [Double] {
        if sizes.count == 2 {
            let first = min(0.8, max(0.2, sizes[0].isFinite ? sizes[0] : 0.5))
            return [first, 1 - first]
        }
        let finite = sizes.map { $0.isFinite && $0 > 0 ? $0 : 1 }
        let total = finite.reduce(0, +)
        guard total.isFinite, total > 0 else { return even(sizes.count) }
        var shares = finite.map { $0 / total }
        guard shares.count > 2 else { return shares }
        // Raise any page under its least share, taking the difference from
        // the pages above it in proportion to what they have over theirs.
        let least = least(shares.count)
        let short = shares.reduce(0) { $0 + max(0, least - $1) }
        guard short > 0 else { return shares }
        let spare = shares.reduce(0) { $0 + max(0, $1 - least) }
        shares = shares.map { share in
            share < least ? least : share - (share - least) / spare * short
        }
        return shares
    }

    public static func even(_ count: Int) -> [Double] {
        Array(repeating: 1 / Double(max(1, count)), count: count)
    }
}

// MARK: - where the pages go

extension TabSplit {
    /// A divider between pages: between two lanes, the whole way across the
    /// stage, or between two pages of one lane, the length of that lane.
    public enum Seam: Equatable {
        /// After lane `index`.
        case lanes(Int)
        /// After the page at `index` in lane `lane`.
        case pages(lane: Int, index: Int)
    }

    /// Where every page and divider goes in a stage `size` big, from its top
    /// left, the pages `gutter` apart: each lane its share along the axis,
    /// each page its share of its lane the other way, none narrower than
    /// `least` (its width) or shorter (its height) while there is room for
    /// that, what one is short taken from the others in proportion to what
    /// they have over it. `sizes` and `across` in place of the split's own,
    /// for a divider held.
    public struct Geometry: Equatable {
        public var pages: [CGRect]
        public var seams: [(seam: Seam, frame: CGRect, upright: Bool)]

        public static func == (a: Geometry, b: Geometry) -> Bool {
            a.pages == b.pages && a.seams.map(\.frame) == b.seams.map(\.frame)
        }
    }

    public func geometry(in size: CGSize, gutter: CGFloat, least: CGSize = .zero,
                         sizes: [Double]? = nil, across: [Double]? = nil) -> Geometry {
        let sizes = sizes.flatMap { $0.count == lanes.count ? $0 : nil } ?? self.sizes
        let across = across.flatMap { $0.count == tabs.count ? $0 : nil } ?? self.across
        let wide = axis == .horizontal
        let along = wide ? size.width : size.height
        let other = wide ? size.height : size.width
        let leastAlong = wide ? least.width : least.height
        let leastOther = wide ? least.height : least.width
        let laneLengths = TabSplit.lengths(sizes, room: along - CGFloat(max(0, lanes.count - 1)) * gutter, least: leastAlong)
        var pages = Array(repeating: CGRect.zero, count: tabs.count)
        var seams: [(Seam, CGRect, Bool)] = []
        var start: CGFloat = 0
        for lane in lanes.indices {
            let range = places(inLane: lane)
            let length = laneLengths[lane]
            let shares = range.map { across.indices.contains($0) ? across[$0] : 1 / Double(range.count) }
            let pageLengths = TabSplit.lengths(shares, room: other - CGFloat(max(0, range.count - 1)) * gutter, least: leastOther)
            var cross: CGFloat = 0
            for (k, place) in range.enumerated() {
                let l = pageLengths[k]
                pages[place] = wide ? CGRect(x: start, y: cross, width: length, height: l)
                    : CGRect(x: cross, y: start, width: l, height: length)
                cross += l
                if k < range.count - 1 {
                    let frame = wide ? CGRect(x: start, y: cross, width: length, height: gutter)
                        : CGRect(x: cross, y: start, width: gutter, height: length)
                    seams.append((.pages(lane: lane, index: k), frame, !wide))
                    cross += gutter
                }
            }
            start += length
            if lane < lanes.count - 1 {
                let frame = wide ? CGRect(x: start, y: 0, width: gutter, height: other)
                    : CGRect(x: 0, y: start, width: other, height: gutter)
                seams.append((.lanes(lane), frame, wide))
                start += gutter
            }
        }
        return Geometry(pages: pages, seams: seams)
    }

    /// Whether every page gets its least room in a stage `size` big.
    public func fits(in size: CGSize, gutter: CGFloat, least: CGSize) -> Bool {
        let wide = axis == .horizontal
        let along = wide ? size.width : size.height
        let other = wide ? size.height : size.width
        let leastAlong = wide ? least.width : least.height
        let leastOther = wide ? least.height : least.width
        guard along - CGFloat(max(0, lanes.count - 1)) * gutter >= CGFloat(lanes.count) * leastAlong else { return false }
        return lanes.allSatisfy { count in
            other - CGFloat(max(0, count - 1)) * gutter >= CGFloat(count) * leastOther
        }
    }

    /// Lengths from shares of `room`, none under `least` where there is room
    /// for that: what one is short is taken from the others in proportion
    /// to what they have over theirs. Of two, the first clamped between the
    /// least and the room less the least, as the divider always was.
    public static func lengths(_ shares: [Double], room: CGFloat, least: CGFloat) -> [CGFloat] {
        guard !shares.isEmpty else { return [] }
        let room = max(0, room)
        if shares.count == 1 { return [room] }
        if shares.count == 2, room >= 2 * least {
            let first = min(max(room * CGFloat(shares[0]), least), room - least)
            return [first, room - first]
        }
        var lengths = shares.map { room * CGFloat($0) }
        let short = lengths.reduce(0) { $0 + max(0, least - $1) }
        guard short > 0 else { return lengths }
        let spare = lengths.reduce(0) { $0 + max(0, $1 - least) }
        guard spare > 0, room >= CGFloat(shares.count) * least else {
            return Array(repeating: room / CGFloat(shares.count), count: shares.count)
        }
        lengths = lengths.map { $0 < least ? least : $0 - ($0 - least) / spare * short }
        return lengths
    }

    /// The divider `seam` moved by `distance` in a stage `size` big, as
    /// `geometry` lays it: the two sides it parts share their room anew,
    /// neither under its `least`, and the rest keep theirs. Within `snap` of
    /// even, the two are even.
    public func moving(_ seam: Seam, by distance: CGFloat, in size: CGSize, gutter: CGFloat, least: CGSize,
                       snap: CGFloat) -> (split: TabSplit, isEven: Bool) {
        let wide = axis == .horizontal
        let pages = geometry(in: size, gutter: gutter, least: least).pages
        func shares(_ lengths: [CGFloat], after index: Int, least: CGFloat) -> (shares: [Double], isEven: Bool)? {
            guard lengths.indices.contains(index), lengths.indices.contains(index + 1) else { return nil }
            var lengths = lengths
            let room = lengths[index] + lengths[index + 1], total = lengths.reduce(0, +)
            guard total > 0 else { return nil }
            let wanted = lengths[index] + distance
            let isEven = abs(wanted - room / 2) <= snap
            lengths[index] = isEven ? room / 2 : min(max(wanted, min(least, room / 2)), room - min(least, room / 2))
            lengths[index + 1] = room - lengths[index]
            return (lengths.map { Double($0 / total) }, isEven)
        }
        var moved = self
        switch seam {
        case .lanes(let index):
            let lengths = lanes.indices.map { lane in
                let page = pages[places(inLane: lane).lowerBound]
                return wide ? page.width : page.height
            }
            guard let found = shares(lengths, after: index, least: wide ? least.width : least.height) else { return (self, false) }
            moved.sizes = found.shares
            return (moved, found.isEven)
        case .pages(let lane, let index):
            let range = places(inLane: lane)
            let lengths = pages[range].map { wide ? $0.height : $0.width }
            guard let found = shares(lengths, after: index, least: wide ? least.height : least.width) else { return (self, false) }
            for (place, share) in zip(range, found.shares) { moved.across[place] = share }
            return (moved, found.isEven)
        }
    }
}
