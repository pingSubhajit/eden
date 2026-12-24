import CoreGraphics
import EdenCore
import Foundation

// The iPad's column of tabs, worked out before any of it is drawn: what it
// holds and in what order, where each line of it lies, and where something
// carried over it would land. By id and number alone, so the whole of it is
// tested without a view or a page. PadRows.swift draws it, ColumnMoves.swift
// makes the browser match it.

/// What a space's column holds, from the top down.
nonisolated struct ColumnContents: Equatable {
    /// A folder of pinned rows, above the line, or a tab group, under it.
    struct Block: Equatable {
        let id: UUID
        var rows: [UUID]
        var folded = false
    }

    /// One thing at the top level of an area. A row is known by its tab's
    /// id, a pin's too, so a tab pinned by a drag is the same row still.
    enum Item: Equatable {
        case row(UUID)
        case block(Block)

        var id: UUID {
            switch self {
            case .row(let id): id
            case .block(let block): block.id
            }
        }
    }

    /// Another device, folded until opened, its pages in runs by tab group.
    struct Device: Equatable {
        struct Section: Equatable {
            let group: UUID?
            let pages: [String]
            var folded = false
        }

        let id: String
        let sections: [Section]
        var opened = false
    }

    var squares: [UUID] = []
    var devices: [Device] = []
    var kept: [Item] = []
    var open: [Item] = []
    var privates: [UUID] = []
    /// The squares, and the rows, every space shows. They come first, and a
    /// space's own pins never stand among them.
    var sharedSquares = 0
    var sharedRows = 0
    /// The tab in front, which a folded block goes on showing.
    var front: UUID?
    /// Tabs shown together have one row, or one square, known by the first
    /// of them: here, all of them by that one.
    var splits: [UUID: [UUID]] = [:]

    func pages(of row: UUID) -> [UUID] { splits[row] ?? [row] }

    var hasKept: Bool { !squares.isEmpty || !devices.isEmpty || !kept.isEmpty }
}

/// What a finger or the pointer carries over the column.
nonisolated enum ColumnCargo: Equatable {
    /// A tab, or a link from elsewhere under the id it would be given.
    case tab(UUID)
    case block(UUID)

    var id: UUID {
        switch self {
        case .tab(let id), .block(let id): id
        }
    }
}

/// A place in the column, counted without what is being carried.
nonisolated enum ColumnPlace: Equatable {
    case square(Int)
    case kept(Int)
    case folder(UUID, Int)
    case open(Int)
    case group(UUID, Int)

    /// Pinned there, above the line.
    var isKept: Bool {
        switch self {
        case .square, .kept, .folder: true
        case .open, .group: false
        }
    }

    var block: UUID? {
        switch self {
        case .folder(let id, _), .group(let id, _): id
        default: nil
        }
    }
}

nonisolated extension ColumnContents {
    /// Where `cargo` stands now; nil for what isn't here.
    func place(of cargo: ColumnCargo) -> ColumnPlace? {
        if let at = squares.firstIndex(of: cargo.id) { return .square(at) }
        for (items, isKept) in [(kept, true), (open, false)] {
            for (index, item) in items.enumerated() {
                if item.id == cargo.id { return isKept ? .kept(index) : .open(index) }
                if case .block(let block) = item, let row = block.rows.firstIndex(of: cargo.id) {
                    return isKept ? .folder(block.id, row) : .group(block.id, row)
                }
            }
        }
        return nil
    }

    /// The column with `cargo` lifted out. A block it leaves empty stays
    /// while it is carried, so nothing jumps the moment it is picked up.
    func removing(_ cargo: ColumnCargo) -> ColumnContents {
        var out = self
        if let at = squares.firstIndex(of: cargo.id), at < sharedSquares { out.sharedSquares -= 1 }
        if let at = kept.firstIndex(where: { $0.id == cargo.id }), at < sharedRows { out.sharedRows -= 1 }
        out.squares.removeAll { $0 == cargo.id }
        out.kept = Self.lifting(cargo.id, from: kept)
        out.open = Self.lifting(cargo.id, from: open)
        return out
    }

    private static func lifting(_ id: UUID, from items: [Item]) -> [Item] {
        items.compactMap { item in
            guard item.id != id else { return nil }
            guard case .block(var block) = item else { return item }
            block.rows.removeAll { $0 == id }
            return .block(block)
        }
    }

    /// The block `cargo` is, for one being carried.
    func block(_ id: UUID) -> Block? {
        for case .block(let block) in kept + open where block.id == id { return block }
        return nil
    }

    /// The column with `cargo` put down at `place`. `self` no longer holds
    /// it (removing); `block` is what it was, when it is one.
    func putting(_ cargo: ColumnCargo, block: Block? = nil, at place: ColumnPlace) -> ColumnContents {
        var out = self
        let item: Item = block.map(Item.block) ?? .row(cargo.id)
        func index(_ wanted: Int, in count: Int) -> Int { min(max(0, wanted), count) }
        func filing(into items: [Item], _ id: UUID, _ at: Int) -> [Item] {
            items.map { item in
                guard case .block(var block) = item, block.id == id else { return item }
                block.rows.insert(cargo.id, at: index(at, in: block.rows.count))
                return .block(block)
            }
        }
        switch place {
        case .square(let at): out.squares.insert(cargo.id, at: index(at, in: squares.count))
        case .kept(let at): out.kept.insert(item, at: index(at, in: kept.count))
        case .open(let at): out.open.insert(item, at: index(at, in: open.count))
        case .folder(let id, let at): out.kept = filing(into: kept, id, at)
        case .group(let id, let at): out.open = filing(into: open, id, at)
        }
        return out
    }
}

nonisolated extension ColumnContents {
    /// This with the kept area as the pins can keep it (PinTree): a folder
    /// holding nothing has no row to stand by, so it goes right after the
    /// folder before it, or first of the space's own.
    func asKept() -> ColumnContents {
        let own = kept.dropFirst(sharedRows)
        var rows: [(id: UUID, folder: UUID?)] = []
        var folders: [Block] = []
        for item in own {
            switch item {
            case .row(let id): rows.append((id, nil))
            case .block(let block):
                folders.append(block)
                rows += block.rows.map { ($0, block.id) }
            }
        }
        var out = self
        out.kept = kept.prefix(sharedRows) + PinTree.lay(rows, folder: \.folder, folders: folders, id: \.id, keepingEmpty: true).map { laid in
            switch laid {
            case .member(let row): .row(row.id)
            case .folder(let block, _): .block(block)
            }
        }
        return out
    }
}

// MARK: - where each line lies

/// Every line of the column and the surfaces behind its blocks, each with
/// its frame. Drawn as one flat run of rows, so a tab that moves from one
/// block to another, or over the line, glides there as the row it was.
nonisolated struct ColumnPlan: Equatable {
    /// The column's lengths, at the text size it is drawn at.
    struct Sizes: Equatable {
        var width: CGFloat
        var row: CGFloat = 44
        var square: CGFloat = 50
        /// The line between what is kept and what is open, and its Clear.
        var line: CGFloat = 30
        var gap: CGFloat = 2
        /// And how much further apart two surfaces stand, one under the other.
        var surfaceGap: CGFloat = 4
        var squareGap: CGFloat = 6
        /// Under the squares, before the first row.
        var underSquares: CGFloat = 10
        /// From a block's edge to its heading and rows, and how much
        /// further in its rows start.
        var inset: CGFloat = 3
        var indent: CGFloat = 12
        /// A block's heading: with the surface round it, one row's height.
        var heading: CGFloat { row - inset * 2 }
    }

    enum ID: Hashable {
        /// A square, a pinned row, an open tab or a private one.
        case tab(UUID)
        /// A folder's heading, or a tab group's.
        case block(UUID)
        case device(String)
        case section(String, UUID)
        case page(String, String)
        case privateRoom
        case line
        case newTab
        /// Where the first square would go, shown while something that
        /// could be one is carried.
        case shelf
    }

    struct Line: Identifiable, Equatable {
        let id: ID
        let frame: CGRect
        var isSquare = false
        /// The tabs it stands for, a line of its height each: one, but for
        /// a split's.
        var pages: [UUID] = []
        /// The block it is in: a folder or a group, not a device's.
        var block: UUID?
    }

    struct Surface: Identifiable, Equatable {
        let id: ID
        let frame: CGRect
        /// Folded with nothing under its heading: no surface at rest.
        let bare: Bool
    }

    private(set) var lines: [Line] = []
    private(set) var surfaces: [Surface] = []
    private(set) var height: CGFloat = 0
    /// Where the rows start, under the squares.
    private(set) var rowsTop: CGFloat = 0
    /// Halfway down the line: above it a page is kept, under it open.
    private(set) var divide: CGFloat = 0
    /// Each top-level item's whole frame, its surface included.
    private(set) var keptFrames: [CGRect] = []
    private(set) var openFrames: [CGRect] = []

    let sizes: Sizes
    private let splits: [UUID: [UUID]]

    /// `carrying`: something that could land anywhere is over the column, so
    /// the line shows, and a shelf for a first square with `shelf`.
    init(_ contents: ColumnContents, sizes: Sizes, carrying: Bool = false, shelf: Bool = false) {
        self.sizes = sizes
        splits = contents.splits
        var y: CGFloat = 0

        let cells = Self.cells(contents.squares.count, sizes: sizes)
        for (id, frame) in zip(contents.squares, cells) {
            lines.append(Line(id: .tab(id), frame: frame, isSquare: true, pages: contents.pages(of: id)))
        }
        if let last = cells.last {
            y = last.maxY + sizes.underSquares
        } else if shelf {
            lines.append(Line(id: .shelf, frame: CGRect(x: 0, y: 0, width: sizes.width, height: sizes.square)))
            y = sizes.square + sizes.underSquares
        }
        rowsTop = y

        for device in contents.devices { y = lay(device, at: y) }
        for item in contents.kept {
            let top = y
            y = lay(item, at: y, front: contents.front)
            keptFrames.append(CGRect(x: 0, y: top, width: sizes.width, height: y - top - sizes.gap))
        }
        if contents.hasKept || carrying {
            lines.append(Line(id: .line, frame: CGRect(x: 0, y: y, width: sizes.width, height: sizes.line)))
            divide = y + sizes.line / 2
            y += sizes.line + sizes.gap
        }
        y = row(.newTab, at: y)
        for item in contents.open {
            let top = y
            y = lay(item, at: y, front: contents.front)
            openFrames.append(CGRect(x: 0, y: top, width: sizes.width, height: y - top - sizes.gap))
        }
        if !contents.privates.isEmpty {
            // Clear of the open tabs, as a room of its own.
            y += sizes.underSquares
            y = block(.privateRoom, at: y, bare: false) { plan, top, x in
                contents.privates.reduce(top) { plan.row(.tab($1), at: $0, x: x) }
            }
        }
        height = max(0, y - sizes.gap)
    }

    func frame(of id: ID) -> CGRect? { lines.first { $0.id == id }?.frame }

    /// The squares' cells: at most four to a row and the rows even, a lone
    /// short row keeping three places (PinRows).
    static func cells(_ count: Int, sizes: Sizes) -> [CGRect] {
        let split = PinRows.split(count, most: 4)
        let places = PinRows.places(split, least: 3)
        return split.indices.flatMap { line -> [CGRect] in
            let across = CGFloat(places[line])
            let width = (sizes.width - (across - 1) * sizes.squareGap) / across
            return (0..<split[line]).map { column in
                CGRect(x: CGFloat(column) * (width + sizes.squareGap), y: CGFloat(line) * (sizes.square + sizes.squareGap),
                       width: width, height: sizes.square)
            }
        }
    }

    // MARK: laying out

    /// Each of these lays its piece from `y` down and answers with where the
    /// next one starts.
    private mutating func row(_ id: ID, at y: CGFloat, x: CGFloat = 0, block: UUID? = nil) -> CGFloat {
        // As far from the block's far edge as from the column's, when in one.
        let trailing = x > 0 ? sizes.inset * (x > sizes.inset + sizes.indent ? 2 : 1) : 0
        let pages: [UUID] = if case .tab(let tab) = id { splits[tab] ?? [tab] } else { [] }
        let height = sizes.row * CGFloat(max(1, pages.count))
        lines.append(Line(id: id, frame: CGRect(x: x, y: y, width: sizes.width - x - trailing, height: height),
                          pages: pages, block: block))
        return y + height + sizes.gap
    }

    private mutating func lay(_ item: ColumnContents.Item, at y: CGFloat, front: UUID?) -> CGFloat {
        switch item {
        case .row(let id):
            return row(.tab(id), at: y)
        case .block(let held):
            let shown = held.folded ? held.rows.filter { $0 == front } : held.rows
            return block(.block(held.id), at: y, bare: held.folded && shown.isEmpty) { plan, top, x in
                shown.reduce(top) { plan.row(.tab($1), at: $0, x: x, block: held.id) }
            }
        }
    }

    private mutating func lay(_ device: ColumnContents.Device, at y: CGFloat) -> CGFloat {
        block(.device(device.id), at: y, bare: !device.opened) { plan, top, x in
            guard device.opened else { return top }
            return device.sections.reduce(top) { y, section in
                guard let group = section.group else {
                    return section.pages.reduce(y) { plan.row(.page(device.id, $1), at: $0, x: x) }
                }
                return plan.block(.section(device.id, group), at: y, x: x, bare: section.folded) { plan, top, x in
                    guard !section.folded else { return top }
                    return section.pages.reduce(top) { plan.row(.page(device.id, $1), at: $0, x: x) }
                }
            }
        }
    }

    /// A heading and what is under it, on a surface of their own.
    private mutating func block(_ id: ID, at y: CGFloat, x: CGFloat = 0, bare: Bool,
                                rows: (inout ColumnPlan, CGFloat, CGFloat) -> CGFloat) -> CGFloat {
        let place = surfaces.count
        let follows = surfaces.last.map { !$0.bare && !bare && $0.frame.maxY + sizes.gap == y } ?? false
        let y = follows ? y + sizes.surfaceGap : y
        let trailing = x > 0 ? sizes.inset : 0
        let width = sizes.width - x - trailing
        surfaces.append(Surface(id: id, frame: .zero, bare: bare))
        lines.append(Line(id: id, frame: CGRect(x: x + sizes.inset, y: y + sizes.inset, width: width - sizes.inset * 2,
                                                height: sizes.heading)))
        let top = y + sizes.inset + sizes.heading + sizes.gap
        let end = rows(&self, top, x + sizes.inset + sizes.indent)
        let bottom = end - sizes.gap + sizes.inset
        surfaces[place] = Surface(id: id, frame: CGRect(x: x, y: y, width: width, height: bottom - y), bare: bare)
        return bottom + sizes.gap
    }
}

// MARK: - where it would land

/// Works out where something carried would go, from where the finger is and
/// where it would go already. Measured against the column without it, so the
/// room made for it never moves the answer about under a still finger.
nonisolated struct ColumnAim {
    let contents: ColumnContents
    let cargo: ColumnCargo
    let sizes: ColumnPlan.Sizes
    /// It could be pinned: a web page, or already a pin.
    var keeps = true
    /// One of the pins every space shows, which stay ahead of its own and
    /// in no folder.
    var isShared = false

    private var isBlock: Bool { if case .block = cargo { true } else { false } }
    var squares: Bool { keeps && !isBlock }

    /// The column as it is drawn with the cargo at `place`, a block carried
    /// folded: only its heading moves.
    func shown(at place: ColumnPlace?) -> ColumnContents {
        guard let place = place ?? contents.place(of: cargo) else { return contents }
        let block = isBlock ? ColumnContents.Block(id: cargo.id, rows: [], folded: true) : nil
        return contents.removing(cargo).putting(cargo, block: block, at: place)
    }

    func plan(at place: ColumnPlace?) -> ColumnPlan {
        ColumnPlan(shown(at: place), sizes: sizes, carrying: true, shelf: squares)
    }

    /// The whole device, including expanded groups, takes a tab.
    func device(at point: CGPoint, holding: ColumnPlace?) -> String? {
        guard case .tab = cargo, !contents.devices.isEmpty else { return nil }
        for surface in plan(at: holding).surfaces where surface.frame.contains(point) {
            if case .device(let id) = surface.id { return id }
        }
        return nil
    }

    func place(at point: CGPoint, holding: ColumnPlace?) -> ColumnPlace {
        let place = nearest(to: point, holding: holding)
        guard place.isKept, !isShared else { return place }
        // Where it would be found afterwards, so the room made for it is
        // never one it would jump out of.
        return contents.removing(cargo).putting(cargo, block: contents.block(cargo.id), at: place).asKept().place(of: cargo) ?? place
    }

    private func nearest(to point: CGPoint, holding: ColumnPlace?) -> ColumnPlace {
        let rest = contents.removing(cargo)
        let bare = ColumnPlan(rest, sizes: sizes, carrying: true, shelf: squares)
        let held = holding ?? contents.place(of: cargo)
        if squares, let square = square(at: point, rest: rest, bare: bare, held: held) { return square }

        // From the column as it is drawn, the room made for the cargo in it,
        // to the column without it.
        var y = point.y
        if let held {
            let drawn = plan(at: held)
            if case .square = held {
                y -= drawn.rowsTop - bare.rowsTop
            } else if let room = drawn.frame(of: isBlock ? .block(cargo.id) : .tab(cargo.id)) {
                let edge = isBlock ? sizes.inset : 0
                if y >= room.minY - edge, y <= room.maxY + edge { return held }
                if y > room.maxY { y -= room.height + edge * 2 + sizes.gap }
            }
        }

        let isKept = keeps && y < bare.divide
        let items = isKept ? rest.kept : rest.open
        let frames = isKept ? bare.keptFrames : bare.openFrames
        func top(_ index: Int) -> ColumnPlace {
            guard isKept else { return .open(index) }
            return .kept(isShared ? min(index, rest.sharedRows) : max(index, rest.sharedRows))
        }
        for (index, (item, frame)) in zip(items, frames).enumerated() {
            guard case .block(let block) = item, !isBlock, !(isShared && isKept) else {
                if y < frame.midY { return top(index) }
                continue
            }
            // Its top and its bottom edge are beside it, the rest is in it.
            if y < frame.minY + sizes.row * 0.28 { return top(index) }
            let rows = bare.lines.filter { $0.block == block.id }
            let open = !block.folded && !block.rows.isEmpty
            guard y < frame.maxY - (open ? sizes.inset + sizes.gap : sizes.row * 0.28) else { continue }
            let at = open ? rows.firstIndex { y < $0.frame.midY } ?? block.rows.count : block.rows.count
            return isKept ? .folder(block.id, at) : .group(block.id, at)
        }
        return top(items.count)
    }

    private func square(at point: CGPoint, rest: ColumnContents, bare: ColumnPlan, held: ColumnPlace?) -> ColumnPlace? {
        let cells = ColumnPlan.cells(rest.squares.count + 1, sizes: sizes)
        let bottom: CGFloat
        if case .square = held {
            bottom = (cells.last?.maxY ?? 0) + sizes.underSquares / 2
        } else {
            bottom = bare.rowsTop - sizes.underSquares / 2
        }
        guard point.y < bottom else { return nil }
        let nearest = cells.indices.min { distance(point, cells[$0]) < distance(point, cells[$1]) } ?? 0
        return .square(isShared ? min(nearest, rest.sharedSquares) : max(nearest, rest.sharedSquares))
    }

    private func distance(_ point: CGPoint, _ cell: CGRect) -> CGFloat { hypot(point.x - cell.midX, point.y - cell.midY) }
}
