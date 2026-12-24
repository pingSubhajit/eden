import EdenCore
import SwiftUI
import UniformTypeIdentifiers

// One space's page of the iPad's column: its pinned squares, your other
// devices' tabs, its pinned rows and folders, the line, and its open tabs
// and groups, each where the plan has it (ColumnPlan). One flat run of rows
// over the blocks' surfaces, so whatever moves, glides: a tab dragged into
// a group, over the line, or up among the squares is the same row all the
// way.

/// The corners and lengths the column's pieces share.
enum ColumnLook {
    static let radius: CGFloat = 11
    static let blockRadius = radius + 3
    /// Before a row's icon, and between it and the title.
    static let edge: CGFloat = 11
    static let spacing: CGFloat = 10
    /// A site's icon in a row.
    static let mark: CGFloat = 18
    /// A row's ✕, as wide as a finger needs.
    static let cross: CGFloat = 38
    /// From the column's sides to its rows.
    static let gutter: CGFloat = 10

    /// Rows closing up and making room, blocks folding.
    static var move: Animation { Motion.reduced ? Motion.quick : .spring(response: 0.26, dampingFraction: 0.86) }
}

struct ColumnPage: View {
    let browser: Browser
    let column: ColumnState
    let space: UUID
    /// The page's own room, its gutters included.
    let size: CGSize
    /// New Tab, which starts typing at once; private when asked.
    let newTab: (_ private: Bool) -> Void
    /// Its New Tab row is lit while a new tab is being typed.
    let composing: Bool

    @ScaledMetric(relativeTo: .subheadline) private var row: CGFloat = 44
    @State private var scroll = ScrollPosition(edge: .top)
    /// The stretch in sight, in steps, so a scroll seldom draws the column
    /// again: only the rows about it are made.
    @State private var stretch = 0
    private static let step: CGFloat = 400
    /// How far it is scrolled to the point, for `reveal` alone: nothing is
    /// drawn from it.
    @State private var scrolled = Scrolled()
    private final class Scrolled { var y: CGFloat = 0 }

    private var sizes: ColumnPlan.Sizes {
        .init(width: max(0, size.width - ColumnLook.gutter * 2), row: max(44, row.rounded()))
    }

    var body: some View {
        let holding = browser.columnHolding(in: space, devices: column.devices)
        let carry = column.carry.flatMap { $0.space == space ? $0 : nil }
        let aim = carry.map { aim(for: $0, in: holding) }
        let contents = aim?.shown(at: carry?.place) ?? holding.contents
        let plan = ColumnPlan(contents, sizes: sizes, carrying: aim != nil, shelf: aim?.squares ?? false)
        ScrollView(.vertical) {
            ZStack(alignment: .topLeading) {
                ForEach(plan.surfaces) { surface in
                    BlockSurface(colour: colour(of: surface.id, in: holding), bare: surface.bare,
                                 lit: lit(surface.id, by: carry), isPrivate: surface.id == .privateRoom)
                        .frame(width: surface.frame.width, height: surface.frame.height)
                        .offset(x: surface.frame.minX, y: surface.frame.minY)
                        .transition(.opacity)
                }
                ForEach(inSight(plan, keeping: carry)) { line in
                    self.line(line, holding: holding, carry: carry)
                        .frame(width: line.frame.width, height: line.frame.height)
                        // Or VoiceOver takes a button in it to be as tall as
                        // the column, and taps the middle of that.
                        .accessibilityElement(children: .contain)
                        .offset(x: line.frame.minX, y: line.frame.minY)
                        .transition(.asymmetric(insertion: .opacity.animation(Motion.quick.delay(0.05)),
                                                removal: .opacity.animation(.easeOut(duration: 0.09))))
                }
            }
            .frame(width: sizes.width, height: max(plan.height, size.height - Self.foot), alignment: .topLeading)
            .contentShape(Rectangle())
            .onDrop(of: [.columnCargo, .url], delegate: ColumnDrop(browser: browser, column: column, space: space) {
                self.aim(for: $0, in: holding)
            })
            .animation(ColumnLook.move, value: Moves(contents: contents, carrying: aim != nil))
            .padding(.horizontal, ColumnLook.gutter)
            .padding(.bottom, Self.foot)
        }
        .scrollPosition($scroll)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Int.self) { Int(($0.contentOffset.y / Self.step).rounded(.down)) } action: { _, now in
            stretch = now
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, now in scrolled.y = now }
        // Told by its row, not by the browser's word alone: a new tab is in
        // front while its address is typed, before it has one.
        .onChange(of: browser.activeID.flatMap { holding.tabs[$0]?.id }, initial: true) { before, front in
            reveal(front, in: plan, gliding: before != front)
        }
        // Chosen again while in front, which changes nothing above.
        .onChange(of: browser.frontPicks) {
            reveal(browser.activeID.flatMap { holding.tabs[$0]?.id }, in: plan, gliding: true)
        }
    }

    /// Under the last row, so it isn't flush with the column's foot.
    private static let foot: CGFloat = 8

    /// What a change of which moves the rows. Not which tab is in front: a
    /// row is lit at once.
    private struct Moves: Equatable {
        var contents: ColumnContents
        let carrying: Bool

        init(contents: ColumnContents, carrying: Bool) {
            self.contents = contents
            self.carrying = carrying
            // Only where a folded block goes on showing it does it move any.
            let front = contents.front
            let shows = (contents.kept + contents.open).contains { item in
                guard case .block(let block) = item, block.folded, let front else { return false }
                return block.rows.contains(front)
            }
            if !shows { self.contents.front = nil }
        }
    }

    private func inSight(_ plan: ColumnPlan, keeping carry: ColumnState.Carry?) -> [ColumnPlan.Line] {
        let top = CGFloat(stretch) * Self.step
        let sight = (top - Self.step)...(top + size.height + Self.step * 2)
        return plan.lines.filter { line in
            // The row being carried stays however far the column scrolls:
            // it is what the drag came from.
            (line.frame.maxY >= sight.lowerBound && line.frame.minY <= sight.upperBound) || line.id == carry?.cargo.line
        }
    }

    /// The tab that has come to the front brought into sight, when it isn't.
    private func reveal(_ front: UUID?, in plan: ColumnPlan, gliding: Bool) {
        guard let front, column.carry == nil,
              let frame = plan.lines.first(where: { $0.pages.contains(front) })?.frame else { return }
        let y: CGFloat
        if frame.minY < scrolled.y {
            y = max(0, frame.minY - Self.clear)
        } else if frame.maxY > scrolled.y + size.height - Self.foot {
            y = frame.maxY - size.height + Self.clear
        } else {
            return
        }
        withAnimation(gliding ? Motion.glide : nil) { scroll.scrollTo(y: y) }
    }

    /// How far inside the column's edge a tab brought into sight stops, so
    /// the one beyond it shows there are more.
    private static let clear: CGFloat = 60

    private func aim(for carry: ColumnState.Carry, in holding: ColumnHolding) -> ColumnAim {
        let tab = holding.tabs[carry.cargo.id]
        let keeps: Bool = switch carry.cargo {
        case .tab: carry.isLink || tab.map { $0.pin != nil || browser.canPin($0) } ?? false
        case .block(let id): holding.folders[id] != nil || holding.contents.block(id)?.rows.contains { row in
            holding.tabs[row].map(browser.canPin) ?? false
        } ?? false
        }
        return ColumnAim(contents: holding.contents, cargo: carry.cargo, sizes: sizes, keeps: keeps,
                         isShared: holding.pins[carry.cargo.id]?.shared ?? false)
    }

    // MARK: - colours

    private func colour(of id: ColumnPlan.ID, in holding: ColumnHolding) -> GroupColour {
        switch id {
        case .block(let id): blockColour(id, in: holding)
        case .section(let device, let group):
            GroupColour(synced: holding.devices[device]?.groups?.first { $0.id == group }?.colour)
        default: .stone
        }
    }

    private func blockColour(_ id: UUID, in holding: ColumnHolding) -> GroupColour {
        GroupColour(synced: holding.folders[id]?.colour ?? holding.groups[id]?.colour)
    }

    private func lit(_ id: ColumnPlan.ID, by carry: ColumnState.Carry?) -> Bool {
        if case .device(let device) = id { return carry?.device == device }
        guard case .block(let block) = id else { return false }
        return carry?.device == nil && carry?.place?.block == block
    }

    // MARK: - lines

    private func line(_ line: ColumnPlan.Line, holding: ColumnHolding, carry: ColumnState.Carry?) -> some View {
        let isCarried = carry?.cargo.line == line.id
        let cargo = isCarried ? nil : self.cargo(line, holding: holding)
        return ZStack {
            if isCarried {
                CarriedSlot(isSquare: line.isSquare)
            }
            LineFace(line: line, page: self, holding: holding)
                // Still there under its slot: the drag is this view's, and
                // ends with it.
                .opacity(isCarried ? 0 : 1)
                .accessibilityHidden(isCarried)
                .modifier(SelectionClick(tab: selectionTab(line, holding: holding), browser: browser, column: column))
        }
        .environment(\.blockColour, line.block.map { blockColour($0, in: holding) } ?? headingColour(line.id, holding))
        .environment(\.lineSize, line.frame.size)
        .modifier(Lifts(column: column, browser: browser, space: space, cargo: isCarried ? carry?.cargo : cargo,
                        page: pageAddress(line, holding: holding), size: line.frame.size, isSquare: line.isSquare) {
            LineFace(line: line, page: self, holding: holding, isPreview: true)
        })
    }

    private func selectionTab(_ line: ColumnPlan.Line, holding: ColumnHolding) -> Tab? {
        // The rows of a split are picked one by one (SplitRow).
        if case .tab(let id) = line.id, line.pages.count == 1 || line.isSquare { return holding.tabs[id] }
        return nil
    }

    /// A heading's own colour, and another device's page's group's.
    private func headingColour(_ id: ColumnPlan.ID, _ holding: ColumnHolding) -> GroupColour? {
        switch id {
        case .page(let device, let key):
            let group = holding.pages[.page(device, key)]?.group
            return GroupColour(synced: holding.devices[device]?.groups?.first { $0.id == group }?.colour)
        case .block, .section, .device: return colour(of: id, in: holding)
        default: return nil
        }
    }

    /// What a line is carried as: a tab of this space, or one of its blocks.
    private func cargo(_ line: ColumnPlan.Line, holding: ColumnHolding) -> ColumnCargo? {
        switch line.id {
        case .tab(let id): holding.tabs[id]?.isPrivate == false ? .tab(id) : nil
        case .block(let id): .block(id)
        default: nil
        }
    }

    private func pageAddress(_ line: ColumnPlan.Line, holding: ColumnHolding) -> URL? {
        switch line.id {
        // Not a private tab's: put down in the column it would be kept, and
        // synced.
        case .tab(let id): holding.tabs[id]?.isPrivate == false ? Continuity.page(holding.tabs[id]?.url) : nil
        case .page: holding.pages[line.id]?.address
        default: nil
        }
    }
}

private extension ColumnCargo {
    var line: ColumnPlan.ID {
        switch self {
        case .tab(let id): .tab(id)
        case .block(let id): .block(id)
        }
    }
}

extension EnvironmentValues {
    /// The colour of the folder or group a row is in: its greys are that
    /// colour's there.
    @Entry var blockColour: GroupColour?
    /// The room the column gives a line.
    @Entry var lineSize = CGSize(width: 248, height: 44)
}

// MARK: - carrying

/// A row that can be picked up: held and moved with a finger, or dragged
/// with the pointer.
private struct Lifts<Preview: View>: ViewModifier {
    let column: ColumnState
    let browser: Browser
    let space: UUID
    let cargo: ColumnCargo?
    let page: URL?
    let size: CGSize
    let isSquare: Bool
    @ViewBuilder let preview: () -> Preview
    @Environment(\.colorScheme) private var scheme
    @Environment(\.greys) private var greys

    func body(content: Content) -> some View {
        if cargo != nil || page != nil {
            content
                .onDrag {
                    guard let cargo else {
                        // Another device's page: a link, wherever it goes.
                        return page.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
                    }
                    return column.lift(cargo, from: space, page: page, in: browser)
                } preview: {
                    let shape = RoundedRectangle(cornerRadius: isSquare ? Radius.pin : ColumnLook.radius, style: .continuous)
                    preview()
                        .frame(width: size.width, height: size.height)
                        .background(ChromeGround.base, in: shape)
                        .contentShape(.dragPreview, shape)
                        .environment(\.colorScheme, scheme)
                        .environment(\.greys, .plain)
                }
                .onDragSessionUpdated { session in
                    guard cargo != nil else { return }
                    switch session.phase {
                    case .active: column.dragging = true
                    case .ended: column.end(in: browser)
                    default: break
                    }
                }
        } else {
            content
        }
    }
}

/// Where what is carried would go: the room it leaves, and takes.
private struct CarriedSlot: View {
    let isSquare: Bool
    @Environment(\.greys) private var greys

    var body: some View {
        RoundedRectangle(cornerRadius: isSquare ? Radius.pin : ColumnLook.radius, style: .continuous)
            .fill(greys.hover)
            .overlay {
                RoundedRectangle(cornerRadius: isSquare ? Radius.pin : ColumnLook.radius, style: .continuous)
                    .strokeBorder(greys.faint, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
    }
}

private struct ColumnDrop: DropDelegate {
    let browser: Browser
    let column: ColumnState
    let space: UUID
    let aim: (ColumnState.Carry) -> ColumnAim

    private func isLink(_ info: DropInfo) -> Bool { !info.hasItemsConforming(to: [.columnCargo]) }

    func validateDrop(info: DropInfo) -> Bool {
        guard browser.columnTakesDrops else { return false }
        return isLink(info) ? browser.columnTakesLinks && info.hasItemsConforming(to: [.url]) : true
    }

    func dropEntered(info: DropInfo) { move(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard move(info) else { return DropProposal(operation: .cancel) }
        return DropProposal(operation: isLink(info) || column.carry?.device != nil ? .copy : .move)
    }

    func dropExited(info: DropInfo) { column.leave(in: browser) }

    func performDrop(info: DropInfo) -> Bool {
        let previous = column.carry?.device
        guard validateDrop(info: info), move(info), let carry = column.carry, carry.isLink || column.isAsLifted(in: browser) else {
            column.end(in: browser)
            return false
        }
        // A refresh can remove the device just before release. Never pin
        // the tab or send it somewhere else in its place.
        if let previous, carry.device != previous {
            column.end(in: browser)
            return false
        }
        if let device = carry.device {
            column.end(in: browser)
            guard space == browser.spaceID, let tab = browser.tabs.first(where: { $0.id == carry.cargo.id }) else { return false }
            for page in browser.pages(with: tab) { browser.sendDraggedTab(page.id, to: device) }
            return true
        }
        guard let place = carry.place else {
            column.end(in: browser)
            return false
        }
        guard carry.isLink else {
            browser.put(carry.cargo, at: place, in: space)
            column.end(in: browser, keeping: place.block)
            return true
        }
        // Over as far as the column goes, though its address may be a while
        // coming: something else can be picked up before it has.
        column.end(in: browser, keeping: place.block)
        guard let provider = info.itemProviders(for: [.url]).first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in browser.put(url, at: place, in: space) }
        }
        return true
    }

    @discardableResult private func move(_ info: DropInfo) -> Bool {
        guard column.enter(space, isLink: isLink(info)), let carry = column.carry else { return false }
        let target = aim(carry)
        if !carry.isLink, let device = target.device(at: info.location, holding: carry.place) {
            column.aim(at: carry.place, device: device, in: browser)
        } else {
            column.aim(at: target.place(at: info.location, holding: carry.place), in: browser)
        }
        return true
    }
}

extension Browser {
    /// Not while picking things to hide, which is about the page in front.
    var columnTakesDrops: Bool { picking == nil }
    /// A link says nothing of the page it came from, and one from a private
    /// page would be kept here: none is taken while such a page is in front.
    var columnTakesLinks: Bool { (underDraft ?? active)?.isPrivate != true }
}

// MARK: - a block's surface

/// Behind a folder, a tab group or another device: its colour, thin over
/// the column's ground, with a fine edge. Folded, none until something
/// carried over it would join it: a heading among the tabs.
private struct BlockSurface: View {
    let colour: GroupColour
    let bare: Bool
    let lit: Bool
    let isPrivate: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ColumnLook.blockRadius, style: .continuous)
        Group {
            if isPrivate {
                // Dark, whatever the column is, as private pages' chrome is.
                shape.fill(Color(white: scheme == .dark ? 0.16 : 0.17))
                    .overlay { shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.5) }
            } else {
                shape.fill(lit ? colour.lit : colour.fill)
                    .overlay { shape.strokeBorder(colour.edge, lineWidth: 0.5) }
            }
        }
        .opacity(bare && !lit ? 0 : 1)
        .animation(Motion.quick, value: lit)
        .animation(Motion.quick, value: colour)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - a line's face

/// What a line shows, by what it is. The preview under a finger is the same
/// face, taking no touch.
private struct LineFace: View {
    let line: ColumnPlan.Line
    let page: ColumnPage
    let holding: ColumnHolding
    var isPreview = false

    private var browser: Browser { page.browser }
    private var column: ColumnState { page.column }

    var body: some View {
        switch line.id {
        case .tab(let id):
            if let tab = holding.tabs[id] {
                let live = tab.id == browser.activeID && !isPreview
                if line.isSquare, let pin = holding.pins[id] {
                    ColumnSquare(browser: browser, column: column, pin: pin, live: !isPreview && line.pages.contains { $0 == browser.activeID },
                                 split: line.pages.count > 1 ? browser.split(of: tab) : nil)
                } else if line.pages.count > 1 {
                    SplitRow(pages: line.pages.compactMap { holding.tabs[$0] }) { tab in
                        ColumnRow(browser: browser, column: column, tab: tab, pin: holding.pins[tab.id],
                                  live: tab.id == browser.activeID && !isPreview, isPreview: isPreview)
                            .modifier(SelectionClick(tab: tab, browser: browser, column: column))
                    }
                    .modifier(PrivateRow(on: tab.isPrivate))
                } else {
                    ColumnRow(browser: browser, column: column, tab: tab, pin: holding.pins[id], live: live,
                              isPreview: isPreview)
                        .modifier(PrivateRow(on: tab.isPrivate))
                }
            }
        case .block(let id):
            if let folder = holding.folders[id] {
                BlockHeading(name: folder.name, count: holding.contents.block(id)?.rows.count ?? 0, folded: folder.folded) {
                    FolderMark(folder: folder)
                } toggle: {
                    browser.foldBlock(id, !folder.folded)
                }
                .heldMenu { FolderMenu(browser: browser, column: column, folder: folder) }
                .accessibilityIdentifier("sidebar-folder-\(id.uuidString)")
            } else if let group = holding.groups[id] {
                let rows = holding.contents.block(id)?.rows ?? []
                let folded = browser.foldedGroups.contains(id)
                BlockHeading(name: group.name, count: rows.count, folded: folded) {
                    GroupMark(tab: rows.first.flatMap { holding.tabs[$0] })
                } toggle: {
                    browser.foldBlock(id, !folded)
                }
                .heldMenu { TabActionItems(actions: browser.groupActions(group, asking: Bindable(column).askingGroup)) }
                .accessibilityIdentifier("sidebar-group-\(id.uuidString)")
            }
        case .device(let id):
            if let device = holding.devices[id] {
                let opened = column.devices.opened.contains(id)
                BlockHeading(name: device.name, count: device.tabs.count, folded: !opened) {
                    Image(systemName: device.kind.symbol)
                } toggle: {
                    if opened { column.devices.opened.remove(id) } else { column.devices.opened.insert(id) }
                }
                .heldMenu { DeviceMenu(browser: browser, column: column, device: device) }
                .accessibilityIdentifier("sidebar-device")
            }
        case .section(let device, let group):
            if let held = holding.devices[device], let named = held.groups?.first(where: { $0.id == group }) {
                let folded = column.devices.folded.contains(line.id)
                let pages = held.tabs.filter { $0.group == group }
                BlockHeading(name: named.name, count: pages.count, folded: folded) {
                    RemoteMark(page: pages.first)
                } toggle: {
                    if folded { column.devices.folded.remove(line.id) } else { column.devices.folded.insert(line.id) }
                }
                .heldMenu {
                    Button("Open All in Tab Group", systemImage: "rectangle.stack.badge.plus") {
                        browser.importGroup(named, from: held)
                    }
                    pages.copyLinks.button
                }
            }
        case .page(let device, _):
            if let held = holding.devices[device], let page = holding.pages[line.id] {
                RemoteRow(browser: browser, column: column, device: held, page: page)
            }
        case .privateRoom:
            PrivateHeading(column: column, newTab: { page.newTab(true) })
        case .line:
            KeepLine(clears: holding.contents.open.contains { if case .row = $0 { true } else { false } }) {
                browser.clearOpenTabs(in: page.space)
            }
        case .newTab:
            NewTabRow(live: page.composing) { page.newTab($0) }
        case .shelf:
            CarriedSlot(isSquare: true).opacity(0.6)
                .overlay { Image(systemName: "pin").font(.footnote).foregroundStyle(Palette.muted) }
                .accessibilityHidden(true)
        }
    }
}

/// A row in the private room, dark as the room is.
private struct PrivateRow: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.environment(\.colorScheme, .dark).environment(\.greys, .tinted)
        } else {
            content
        }
    }
}

// MARK: - how a row looks

/// A row's ground: the live tab's wash at once, a finger's or the pointer's
/// hover on the rest.
private struct RowGround: View {
    let live: Bool
    let hovering: Bool
    @Environment(\.greys) private var greys
    @Environment(\.blockColour) private var block

    var body: some View {
        // On a bold space a block's own greys can match its ground: the
        // column's keep their contrast there.
        let block = greys.strong ? nil : block
        RoundedRectangle(cornerRadius: ColumnLook.radius, style: .continuous)
            .fill(live ? block?.card ?? greys.wash : hovering ? block?.hover ?? greys.hover : .clear)
            .animation(nil, value: live)
    }
}

/// The whole of a row as a button, its ground under a finger the pointer's.
private struct RowPress: ButtonStyle {
    let live: Bool
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background { RowGround(live: live, hovering: hovering || configuration.isPressed) }
            .contentShape(RoundedRectangle(cornerRadius: ColumnLook.radius, style: .continuous))
    }
}

/// A line of words at its own length, fading out at its end where it runs
/// past its room, rather than cut short with dots.
struct FadingTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).lineLimit(1).fixedSize()
            // A row's worth of room, the words running on past it.
            Color.clear
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) { Text(text).lineLimit(1).fixedSize() }
                .clipped()
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                    }
                }
        }
    }
}

/// A line held for its menu: lifted off the column on a ground of its own,
/// or its words would be lost over the dimmed rows behind.
private struct HeldMenu<Items: View>: ViewModifier {
    @ViewBuilder let items: () -> Items
    @Environment(\.lineSize) private var size
    @Environment(\.blockColour) private var block
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.contextMenu(menuItems: items) {
            content
                .frame(width: size.width, height: size.height)
                .background(block?.fill ?? .clear)
                .background(ChromeGround.base)
                .environment(\.greys, .plain)
                .environment(\.blockColour, block)
                .environment(\.colorScheme, scheme)
        }
    }
}

private extension View {
    func heldMenu<Items: View>(@ViewBuilder _ items: @escaping () -> Items) -> some View {
        modifier(HeldMenu(items: items))
    }
}

// MARK: - a tab

/// One tab, pinned or not, as a line of the column.
private struct ColumnRow: View {
    let browser: Browser
    let column: ColumnState
    let tab: Tab
    let pin: ShownPin?
    let live: Bool
    var isPreview = false
    @State private var hovering = false
    @Environment(\.greys) private var greys

    /// A pin gone on from its page: its home's icon at the start, which
    /// takes it back there, then a slash and the page it is on.
    private var away: Bool { pin?.wandered ?? false }

    private var title: String {
        if let pin, !away { return pin.def.label }
        if !tab.displayTitle.isEmpty { return tab.displayTitle }
        return tab.url.map(Address.pretty) ?? "New Tab"
    }

    private var colour: Color {
        let colour = live ? Palette.ink : hovering ? Palette.ink.opacity(0.7) : greys.muted
        return tab.putAway ? colour.opacity(0.45) : colour
    }

    /// The ✕ stands on the row you are on, for a finger, and comes under
    /// the pointer on the rest. A pin at rest has nothing to close.
    private var closes: Bool { (live || hovering) && !isPreview && !tab.putAway && !(pin != nil && tab.restsAtHome && !tab.isBuilt) }
    private var speaks: Bool { tab.mediaMuted != nil && !isPreview }

    private var selected: Bool { column.selected.contains(tab.id) }

    private func open() {
        if column.selecting, tab.canSelectInColumn {
            column.toggle(tab, in: browser)
            return
        }
        browser.select(tab)
        column.pick()
    }

    private func goHome() {
        open()
        browser.goHome(tab)
    }

    private var ending: CGFloat {
        if column.selecting { return ColumnLook.cross }
        return (closes ? ColumnLook.cross : ColumnLook.edge) + (speaks ? 30 : 0) + (tab.isLoading ? 20 : 0)
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: ColumnLook.spacing) {
                mark.frame(width: ColumnLook.mark, height: ColumnLook.mark).opacity(tab.putAway ? 0.45 : 1)
                if away {
                    Text("/").foregroundStyle(greys.faint).padding(.horizontal, -4).accessibilityHidden(true)
                }
                FadingTitle(title).foregroundStyle(colour)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(live ? .medium : .regular))
            .padding(.leading, ColumnLook.edge)
            .padding(.trailing, ending)
        }
        .buttonStyle(RowPress(live: column.selecting ? selected : live, hovering: hovering))
        .overlay(alignment: .trailing) {
            if column.selecting, tab.canSelectInColumn {
                SelectionMark(selected: selected)
            } else {
                controls
            }
        }
        .overlay(alignment: .leading) {
            if away, !column.selecting {
                // Over the icon, and as wide as a finger needs.
                Button(action: goHome) { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .frame(width: 34)
                    .accessibilityHidden(true)
            }
        }
        .animation(Motion.quick, value: tab.isLoading)
        .animation(Motion.quick, value: speaks)
        .onHover { hovering = $0 }
        .contextMenu {
            menu
        } preview: {
            TabGlance(tab: tab, title: title)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.isPrivate ? "\(title), private" : pin.map { $0.shared ? "\(title), pinned in every space" : "\(title), pinned" } ?? title)
        .accessibilityValue(tab.putAway ? "Closed" : tab.isLoading ? "Loading" : "")
        .accessibilityAddTraits((column.selecting ? selected : live) ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open() }
        .accessibilityActions {
            Button("Close Tab") { browser.closeWithUndo(tab) }
            if speaks { Button(tab.mediaMuted == true ? "Unmute Tab" : "Mute Tab") { tab.toggleMuted() } }
            if away { Button("Back to Pinned Page", action: goHome) }
        }
        .accessibilityIdentifier(pin.map { "sidebar-pin-\($0.id.uuidString)" } ?? "tab-row")
    }

    @ViewBuilder private var mark: some View {
        if tab.historyPage != nil {
            Image(systemName: "clock").foregroundStyle(colour)
        } else if let pin {
            PinMark(pin: pin, size: ColumnLook.mark).foregroundStyle(colour)
        } else if let url = tab.url {
            if FieldGuide(url: url) != nil {
                Logomark().foregroundStyle(colour)
            } else {
                SiteMark(url: url, icon: SiteIcons.shared.icon(for: tab), size: ColumnLook.mark)
            }
        } else {
            Image(systemName: "globe").foregroundStyle(colour)
        }
    }

    /// Beside the row's own press, not in it, so muting or closing a tab
    /// doesn't also go to it.
    private var controls: some View {
        HStack(spacing: 0) {
            if tab.isLoading, !isPreview { LoadingRing().padding(.trailing, 8) }
            if speaks {
                Button { tab.toggleMuted() } label: {
                    Image(systemName: tab.mediaMuted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(colour)
                        .frame(width: 30)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .transition(.opacity)
            }
            if closes {
                Button { browser.closeWithUndo(tab) } label: {
                    // A minus for what stays when its page goes, a cross for
                    // what goes with it.
                    Image(systemName: pin != nil || tab.group != nil ? "minus" : "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(greys.muted)
                        .frame(width: ColumnLook.cross)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
            } else if tab.isLoading || speaks {
                Color.clear.frame(width: ColumnLook.edge - 4)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var menu: some View {
        if let pin {
            PinMenu(browser: browser, column: column, pin: pin)
        } else {
            TabMenu(browser: browser, column: column, tab: tab)
        }
    }
}

/// Tabs shown together: one piece of the column, a line for each page.
private struct SplitRow<Row: View>: View {
    let pages: [Tab]
    @ViewBuilder let row: (Tab) -> Row
    @Environment(\.greys) private var greys
    @Environment(\.blockColour) private var block

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ColumnLook.radius, style: .continuous)
        let edge = greys.strong ? greys.faint : block?.edge ?? greys.faint
        VStack(spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.element.id) { index, tab in
                row(tab)
                    .overlay(alignment: .top) {
                        if index > 0 { edge.opacity(0.5).frame(height: 0.5).padding(.horizontal, ColumnLook.edge) }
                    }
            }
        }
        .background { shape.fill(greys.tile) }
        .overlay { shape.strokeBorder(edge, lineWidth: 0.5).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Split View, \(pages.count) tabs")
    }
}

/// The icons of a split pinned whole, in one square: each where its page
/// stands, evenly, a square being too small for the shares to mean much.
struct SplitIcons: View {
    let browser: Browser
    let split: TabSplit

    var body: some View {
        GeometryReader { room in
            let frames = even.geometry(in: room.size, gutter: 3).pages
            let side = min(split.tabs.count > 2 ? 14 : 18, frames.map { min($0.width, $0.height) }.min() ?? 0)
            ForEach(Array(zip(pins, frames)), id: \.0.id) { pin, frame in
                PinFace(pin: pin, size: side).position(x: frame.midX, y: frame.midY)
            }
        }
        .frame(width: 44, height: 40)
    }

    private var pins: [ShownPin] {
        split.tabs.compactMap { id in
            guard let tab = browser.tabs.first(where: { $0.id == id }), let def = browser.pinDef(of: tab) else { return nil }
            return ShownPin(def: def, tab: tab, shared: browser.pins.isShared(def.id))
        }
    }

    private var even: TabSplit {
        var even = split
        even.makeEven()
        return even
    }
}

/// A pinned square: its site's icon, or a ring while its page loads, lit in
/// the icon's own colour while its tab is in front.
private struct ColumnSquare: View {
    let browser: Browser
    let column: ColumnState
    let pin: ShownPin
    let live: Bool
    /// The pages it is pinned with, shown together.
    var split: TabSplit?
    @State private var hovering = false
    @Environment(\.greys) private var greys

    private var tab: Tab { browser.lastPage(with: pin.tab) }

    private var accent: Color? {
        guard live, split == nil, let icon = SiteIcons.shared.icon(for: pin) else { return nil }
        return SiteIcons.shared.accent(of: icon)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.pin, style: .continuous)
        Button {
            if column.selecting, pin.tab.canSelectInColumn {
                column.toggle(pin.tab, in: browser)
                return
            }
            // Pressed again, it goes back to its page, as on the Mac.
            if live { browser.goHome(tab) } else { browser.select(tab) }
            column.pick()
        } label: {
            Group {
                if let split { SplitIcons(browser: browser, split: split) } else { PinFace(pin: pin, size: 22) }
            }
                .foregroundStyle(live ? Palette.ink : greys.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    shape.fill(live ? greys.pinLive : hovering ? greys.hover : greys.tile)
                        .overlay { if let accent { PinGlow(colour: accent) } }
                        .animation(nil, value: live)
                }
                .contentShape(shape)
        }
        .buttonStyle(SquarePress())
        .overlay {
            if column.selecting, pin.tab.canSelectInColumn {
                shape.fill(ChromeGround.base.opacity(0.85)).allowsHitTesting(false)
                SelectionMark(selected: column.selected.contains(pin.tab.id))
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            PinMenu(browser: browser, column: column, pin: pin)
        } preview: {
            TabGlance(tab: pin.tab, title: pin.def.label)
        }
        .accessibilityLabel(PinTile.label(pin, in: browser))
        .accessibilityAddTraits((column.selecting ? column.selected.contains(pin.tab.id) : live) ? .isSelected : [])
        .accessibilityActions {
            let pages = browser.pages(with: pin.tab)
            Button(pages.count > 1 ? "Close Pages" : "Close Tab") { browser.closeWithUndo(pages) }
        }
        .accessibilityIdentifier("sidebar-pin-\(pin.id.uuidString)")
    }
}

/// Gives a little under a finger.
private struct SquarePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !Motion.reduced ? 0.95 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// The pinned square in front, lit in its site icon's colour: a wash of it,
/// a soft glow in from the edge, and the edge itself.
private struct PinGlow: View {
    let colour: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.pin, style: .continuous)
        ZStack {
            shape.fill(colour.opacity(0.16))
            shape.strokeBorder(colour.opacity(0.55), lineWidth: 5).blur(radius: 4).clipShape(shape)
            shape.strokeBorder(colour.opacity(0.9), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

/// A held tab's page, over its menu: its picture as it was last seen, its
/// title and where it is.
private struct TabGlance: View {
    let tab: Tab
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let picture = tab.snapshot, !tab.isPrivate {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 320, height: 200, alignment: .top)
                    .clipped()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(2)
                if let url = tab.url {
                    Text(Address.pretty(url)).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .frame(width: 320, alignment: .leading)
        .background(Palette.ground)
    }
}

// MARK: - headings

/// A folder's, a tab group's or a device's heading: its icon, its name in
/// its colour, and a chevron, down while it is open. A tap folds it.
private struct BlockHeading<Mark: View>: View {
    let name: String
    let count: Int
    let folded: Bool
    @ViewBuilder let mark: Mark
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.greys) private var greys
    @Environment(\.blockColour) private var block

    var body: some View {
        // Stone has no hue of its own: it takes the column's, whatever its
        // ground.
        let ink = greys.strong ? Palette.ink : block.flatMap { $0 == .stone ? nil : $0.title } ?? greys.muted
        Button(action: toggle) {
            HStack(spacing: ColumnLook.spacing) {
                mark
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: ColumnLook.mark, height: ColumnLook.mark)
                HStack(spacing: 6) {
                    FadingTitle(name).fontWeight(.semibold).layoutPriority(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .opacity(0.7)
                        .rotationEffect(.degrees(folded ? 0 : 90))
                }
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .foregroundStyle(ink)
            .brightness(hovering ? 0.04 : 0)
            // Its icon under the rows' own, the surface being that far in.
            .padding(.leading, ColumnLook.edge - 3)
            .padding(.trailing, ColumnLook.edge)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(folded ? "Folded" : "Open"), \(count) \(count == 1 ? "tab" : "tabs")")
        .accessibilityHint(folded ? "Shows its tabs" : "Hides its tabs")
        .accessibilityAddTraits([.isButton, .isHeader])
        .accessibilityAction(.default, toggle)
    }
}

/// What stands for a tab group's icon: its first tab's site.
private struct GroupMark: View {
    let tab: Tab?

    var body: some View {
        if let tab, let url = tab.url {
            SiteMark(url: url, icon: SiteIcons.shared.icon(for: tab), size: ColumnLook.mark)
        } else {
            Image(systemName: "rectangle.stack")
        }
    }
}

private struct PrivateHeading: View {
    let column: ColumnState
    let newTab: () -> Void

    var body: some View {
        HStack(spacing: ColumnLook.spacing) {
            Image(systemName: "eye.slash").font(.system(size: 13, weight: .medium)).frame(width: ColumnLook.mark)
            Text("Private").font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            Button("New Private Tab", systemImage: "plus", action: newTab)
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.semibold))
                .frame(width: ColumnLook.cross)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                .accessibilityIdentifier("sidebar-new-private")
        }
        .foregroundStyle(Palette.muted)
        .padding(.leading, ColumnLook.edge - 3)
        .contentShape(Rectangle())
        .contextMenu {
            Button("New Private Tab", systemImage: "plus", action: newTab)
            Button("Close All Private Tabs", systemImage: "xmark", role: .destructive) {
                column.confirmingPrivateClose = true
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Private tabs")
    }
}

// MARK: - the line, and New Tab

/// Between what is kept and what is open, with the open tabs' Clear.
private struct KeepLine: View {
    /// Whether there is anything under it to clear.
    let clears: Bool
    let act: () -> Void
    @State private var hovering = false
    @Environment(\.greys) private var greys

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(greys.faint.opacity(0.55)).frame(height: 1)
            if clears {
                Button(action: act) {
                    Label("Clear", systemImage: "arrow.down")
                        .labelStyle(ClearLabel())
                        .foregroundStyle(hovering ? Palette.ink : greys.muted)
                        .padding(.leading, 8)
                        .frame(minWidth: 58, maxHeight: .infinity, alignment: .trailing)
                        // Taller than the line, for a finger.
                        .contentShape(Rectangle().inset(by: -7))
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .accessibilityLabel("Clear Tabs")
                .accessibilityHint("Closes the tabs under the line. Pins and groups stay.")
                .accessibilityIdentifier("sidebar-clear")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, ColumnLook.edge)
        // Or the button would be taken to be as wide as the line.
        .accessibilityElement(children: .contain)
    }

    private struct ClearLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 3) {
                configuration.icon.font(.system(size: 9, weight: .semibold))
                configuration.title.font(.caption)
            }
        }
    }
}

/// The row that makes a new tab, at the head of the open ones; held, a
/// private one.
private struct NewTabRow: View {
    let live: Bool
    let act: (_ private: Bool) -> Void
    @State private var hovering = false
    @Environment(\.greys) private var greys

    var body: some View {
        Button { act(false) } label: {
            HStack(spacing: ColumnLook.spacing) {
                Image(systemName: "plus").font(.system(size: 14, weight: .medium)).frame(width: ColumnLook.mark)
                Text("New Tab").font(.subheadline)
                Spacer(minLength: 0)
            }
            .foregroundStyle(live ? Palette.ink : hovering ? Palette.ink.opacity(0.7) : greys.muted)
            .padding(.leading, ColumnLook.edge)
        }
        .buttonStyle(RowPress(live: live, hovering: hovering))
        .onHover { hovering = $0 }
        .heldMenu {
            Button("New Tab", systemImage: "plus.square") { act(false) }
            Button("New Private Tab", systemImage: "eye.slash") { act(true) }
        }
        .accessibilityIdentifier("new-tab")
    }
}

// MARK: - another device's page

private struct RemoteMark: View {
    let page: DeviceTabs.Page?

    var body: some View {
        if let page, let url = page.address {
            SiteMark(url: url, icon: SiteIcons.shared.knownIcon(for: page), size: ColumnLook.mark)
        } else {
            Image(systemName: "globe")
        }
    }
}

/// Leave a clear ring around the dot so it shows on any site icon.
private struct OpenHereDot: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        let dot = (ColumnLook.mark * 0.32).rounded()
        let ring = max(1.25, ColumnLook.mark * 0.08)
        let out = dot * 0.2
        content
            .overlay(alignment: .bottomTrailing) {
                if on {
                    Circle()
                        .frame(width: dot + ring * 2, height: dot + ring * 2)
                        .offset(x: out + ring, y: out + ring)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
            .overlay(alignment: .bottomTrailing) {
                if on {
                    Circle()
                        .fill(Color(uiColor: .systemGreen))
                        .frame(width: dot, height: dot)
                        .offset(x: out, y: out)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// One of another device's pages: a tap brings it here, to its tab if it is
/// open here already.
private struct RemoteRow: View {
    let browser: Browser
    let column: ColumnState
    let device: DeviceTabs
    let page: DeviceTabs.Page
    @State private var hovering = false
    @Environment(\.greys) private var greys

    var body: some View {
        let here = browser.isOpenHere(page)
        Button {
            browser.open(Elsewhere.Offer(device: device, page: page))
            column.pick()
        } label: {
            HStack(spacing: ColumnLook.spacing) {
                RemoteMark(page: page).frame(width: ColumnLook.mark, height: ColumnLook.mark)
                    .modifier(OpenHereDot(on: here))
                FadingTitle(page.shownTitle).font(.subheadline)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : greys.muted)
            .padding(.leading, ColumnLook.edge)
            .padding(.trailing, hovering ? ColumnLook.cross : ColumnLook.edge)
        }
        .buttonStyle(RowPress(live: false, hovering: hovering))
        .overlay(alignment: .trailing) {
            if hovering {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(greys.muted)
                        .frame(width: ColumnLook.cross)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
        }
        .onHover { hovering = $0 }
        .heldMenu {
            Button("Open in New Tab", systemImage: "plus.square.on.square") {
                browser.openCopy(page, from: device.name)
                column.pick()
            }
            if let url = page.address {
                Button("Copy Link", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
                Button("Share", systemImage: "square.and.arrow.up") { ShareSheet.present(url) }
            }
            CloseElsewhere(browser: browser, device: device, page: page)
        }
        .accessibilityLabel(here ? "\(page.shownTitle), open here" : page.shownTitle)
        .accessibilityHint(here ? "Switches to it here" : "Opens it here")
        .accessibilityAction(named: "Close Tab on \(device.name)", close)
        .accessibilityIdentifier("other-tab")
    }

    private func close() { browser.sync?.close(page, on: device) }
}

// MARK: - menus

/// A list of actions as a menu's items, those with choices as menus.
struct TabActionItems: View {
    let actions: [TabAction]

    var body: some View {
        ForEach(actions) { action in
            if action.choices.isEmpty {
                action.button
            } else {
                Menu(action.title, systemImage: action.symbol) {
                    ForEach(action.choices.indices, id: \.self) { action.choices[$0].button }
                }
            }
        }
    }
}

private struct TabMenu: View {
    let browser: Browser
    let column: ColumnState
    let tab: Tab

    var body: some View {
        SelectItem(browser: browser, column: column, tab: tab)
        if !tab.isPrivate {
            browser.moveToGroup(tab, asking: Bindable(column).askingGroup).menu
        }
        TabActionItems(actions: browser.tabActions(tab, rename: { column.renaming = tab },
                                                   closeTab: { browser.closeWithUndo(tab) }))
    }
}

private struct PinMenu: View {
    let browser: Browser
    let column: ColumnState
    let pin: ShownPin
    private var tab: Tab { pin.tab }

    var body: some View {
        if let url = Continuity.page(tab.url) {
            Button("Copy Link", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
            Button("Share", systemImage: "square.and.arrow.up") { ShareSheet.present(url) }
        }
        SelectItem(browser: browser, column: column, tab: tab)
        PinActions(browser: browser, tab: tab, asking: Bindable(column).asking)
        if let split = browser.splitAction(for: tab) { TabActionItems(actions: [split]) }
        // A split pinned whole is one place here, and goes whole.
        let pins = browser.shownPins(with: tab)
        if pins.allSatisfy({ browser.isClosed($0.tab) }) {
            Button(pins.count > 1 ? "Delete Pins…" : "Delete Pin…", systemImage: "trash", role: .destructive) { column.deletingPins = pins }
        }
    }
}

private struct FolderMenu: View {
    let browser: Browser
    let column: ColumnState
    let folder: PinFolder

    var body: some View {
        if let copy = browser.copyFolderLinks(folder) { copy.button }
        TabActionItems(actions: [.colours(of: folder.colour) { browser.pins.colourFolder(folder.id, $0.rawValue) }])
        FolderActions(browser: browser, folder: folder, asking: Bindable(column).asking)
    }
}

private struct DeviceMenu: View {
    let browser: Browser
    let column: ColumnState
    let device: DeviceTabs

    var body: some View {
        Button("Open All Here", systemImage: "square.stack") { browser.openAllHere(device) }
        device.tabs.copyLinks.button
        ForEach(device.groups ?? [], id: \.id) { group in
            if device.tabs.contains(where: { $0.group == group.id }) {
                Button("Open “\(group.name)” in Tab Group", systemImage: "rectangle.stack.badge.plus") {
                    browser.importGroup(group, from: device)
                    column.pick()
                }
            }
        }
        Button("Refresh Tabs", systemImage: "arrow.clockwise") { browser.sync?.refresh() }
    }
}

private extension TabAction {
    @ViewBuilder var menu: some View { TabActionItems(actions: [self]) }
}

private struct SelectItem: View {
    let browser: Browser
    let column: ColumnState
    let tab: Tab

    var body: some View {
        if tab.canSelectInColumn {
            Button(column.selected.contains(tab.id) ? "Deselect Tab" : "Select Tabs", systemImage: "checkmark.circle") {
                column.toggle(tab, in: browser)
            }
        }
    }
}

private struct SelectionMark: View {
    let selected: Bool

    var body: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(selected ? Palette.ink : Palette.muted)
            .frame(width: ColumnLook.cross)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// SwiftUI's gesture modifiers are Mac-only. Reject ordinary taps before
/// recognition so the row keeps its own press, drag and context menu.
private struct SelectionClick: ViewModifier {
    let tab: Tab?
    let browser: Browser
    let column: ColumnState

    func body(content: Content) -> some View {
        if let tab, tab.canSelectInColumn {
            content.gesture(ModifiedTap { column.toggle(tab, in: browser, range: $0) })
        } else {
            content
        }
    }

    private struct ModifiedTap: UIGestureRecognizerRepresentable {
        let select: (Bool) -> Void

        final class Click: UITapGestureRecognizer {
            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
                guard !event.modifierFlags.intersection([.command, .shift]).isEmpty else {
                    state = .failed
                    return
                }
                super.touchesBegan(touches, with: event)
            }
        }

        func makeUIGestureRecognizer(context: Context) -> Click { Click() }

        func handleUIGestureRecognizerAction(_ recognizer: Click, context: Context) {
            select(recognizer.modifierFlags.contains(.shift))
        }
    }
}
