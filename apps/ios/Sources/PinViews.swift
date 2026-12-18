import EdenCore
import SwiftUI

// Pins on iPhone and iPad are where pages are kept, as on the Mac: squares,
// rows, and folders of rows. The start page and iPad sidebar show them
// as tiles. In the phone deck only squares are tiles. Rows are cards and
// folders open into decks of their own.

/// One place among a space's pins: a pin, or a folder of pinned rows.
enum PinPlace: Identifiable {
    case pin(ShownPin)
    case folder(PinFolder, [ShownPin])

    var id: UUID {
        switch self {
        case .pin(let pin): pin.id
        case .folder(let folder, _): folder.id
        }
    }
}

extension Browser {
    /// The space in front's pins as they are laid out everywhere: its
    /// squares, then its rows, those every space shows first, then its own
    /// with their folders where the Mac's column has them (PinTree).
    var pinPlaces: [PinPlace] {
        let shown = shownPins
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var placed = Set<UUID>()
        func take(_ pin: ShownPin?) -> ShownPin? {
            guard let pin, placed.insert(pin.id).inserted else { return nil }
            return pin
        }
        let squares = shown.filter { $0.def.listed != true }.compactMap(take).map(PinPlace.pin)
        let shared = shown.filter { $0.def.listed == true && $0.shared }.compactMap(take).map(PinPlace.pin)
        let own = pins.tree(in: spaceID).compactMap { item -> PinPlace? in
            switch item {
            case .row(let def): return take(byID[def.id]).map(PinPlace.pin)
            case .folder(let folder, let defs): return .folder(folder, defs.compactMap { take(byID[$0.id]) })
            }
        }
        return squares + shared + own
    }

    /// A folder of the space in front, with its rows.
    func pinFolder(_ id: UUID) -> (folder: PinFolder, rows: [ShownPin])? {
        for place in pinPlaces {
            if case .folder(let folder, let rows) = place, folder.id == id { return (folder, rows) }
        }
        return nil
    }
}

// MARK: - a tile

/// How big a tile is where it is drawn.
struct TileSize {
    let height: CGFloat
    let corner: CGFloat
    /// The tiles' ground: thinner on the tabs' own grey.
    let wash: Double

    /// At the foot of the tabs.
    static let foot = TileSize(height: Metrics.pinTile, corner: Radius.pin, wash: 0.55)
    /// On the start page the glass supplies the ground.
    static let shortcut = TileSize(height: 58, corner: 16, wash: 0)
    static let start = TileSize(height: Metrics.startTile, corner: Radius.startTile, wash: 1)
}

/// What a tile wears: the wash, or the live pin's grey.
struct TileFace: ViewModifier {
    let size: TileSize
    var live = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: size.corner, style: .continuous)
        content
            .frame(maxWidth: .infinity)
            .frame(height: size.height)
            .background(live ? Palette.pinLive : Palette.wash.opacity(size.wash), in: shape)
            .contentShape(shape)
    }
}

/// A pin as a tile: its site's icon, or its letter till the icon comes;
/// the pin you are on in the live grey; a small ring at its foot while its
/// page loads, and a mark in its corner when every space shows it.
struct PinTile: View {
    let pin: ShownPin
    let live: Bool
    let size: TileSize
    var markSize: CGFloat = 22

    var body: some View {
        PinMark(pin: pin, size: markSize)
            .foregroundStyle(live ? Palette.ink : Palette.muted)
            .modifier(TileFace(size: size, live: live))
            .overlay(alignment: .bottom) {
                if pin.tab.isLoading {
                    LoadingRing(size: Metrics.pinRing).padding(.bottom, 4)
                }
            }
            .overlay(alignment: .topTrailing) {
                if pin.shared {
                    Image(systemName: "square.on.square").font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.muted).padding(5)
                }
            }
    }
}

/// A folder of pinned rows as a tile: its icon, or a folder, over its name,
/// so folders can be told apart where tiles carry no caption.
struct FolderTile: View {
    let folder: PinFolder
    let size: TileSize
    /// Its name on the tile itself: at the foot of the tabs and in the
    /// iPad's sidebar, where tiles have no caption under them.
    var named = false

    var body: some View {
        VStack(spacing: 2) {
            FolderMark(folder: folder)
                .font(.system(size: named ? 15 : 19))
            if named {
                Text(folder.name)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 6)
                    // Inside a tile of fixed height: grown no further than
                    // the tile holds.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        .foregroundStyle(Palette.muted)
        .modifier(TileFace(size: size))
    }
}

/// A folder's face: its own icon, a symbol or an emoji, or a folder.
struct FolderMark: View {
    let folder: PinFolder

    var body: some View {
        switch folder.iconShown {
        case .emoji(let text):
            Text(text)
        case .symbol(let name) where UIImage(systemName: name) != nil:
            Image(systemName: name)
        default:
            Image(systemName: "folder")
        }
    }
}

// MARK: - the tiles

/// The space in front's pins and folders as tiles, in rows as the Mac's
/// column lays out its squares (PinRows): at most four to a row, the rows
/// even, a lone short row keeping three places. Past `most` points tall
/// they scroll, so many pins never push the tabs out of reach.
struct PinTiles: View {
    let browser: Browser
    /// Scopes the tiles' identifiers: "tabs", "sidebar".
    let container: String
    let size: TileSize
    var most: CGFloat = .infinity
    /// Told once a pin is picked: the tabs, or a sheet, going away.
    var picked: () -> Void = {}
    @State private var asking: PinAsk?
    @State private var opened: UUID?
    private static let gap: CGFloat = 6

    var body: some View {
        let places = browser.pinPlaces
        let split = PinRows.split(places.count, most: 4)
        let room = PinRows.places(split, least: 3)
        let starts = split.indices.map { split[..<$0].reduce(0, +) }
        let tall = CGFloat(split.count) * size.height + CGFloat(max(0, split.count - 1)) * Self.gap
        ScrollView(.vertical) {
            VStack(spacing: Self.gap) {
                ForEach(split.indices, id: \.self) { line in
                    HStack(spacing: Self.gap) {
                        ForEach(places[starts[line]..<starts[line] + split[line]]) { place in tile(place) }
                        ForEach(0..<(room[line] - split[line]), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity).frame(height: size.height)
                        }
                    }
                }
            }
        }
        .scrollDisabled(tall <= most)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(tall > most ? .automatic : .hidden)
        .frame(height: min(tall, most))
        .animation(Motion.closeUp, value: places.map(\.id))
        .pinQuestions($asking, browser: browser)
        .sheet(item: Binding(get: { opened.map(OpenedFolder.init) }, set: { opened = $0?.id })) { open in
            PinFolderSheet(browser: browser, folder: open.id) { picked() }
        }
    }

    @ViewBuilder private func tile(_ place: PinPlace) -> some View {
        switch place {
        case .pin(let pin):
            let live = pin.tab.id == browser.activeID
            Button {
                Feel.tick.play()
                browser.select(pin.tab)
                picked()
            } label: {
                PinTile(pin: pin, live: live, size: size)
            }
            .buttonStyle(.plain)
            .contextMenu { PinActions(browser: browser, tab: pin.tab, asking: $asking) }
            .accessibilityLabel(PinTile.label(pin))
            .accessibilityAddTraits(live ? .isSelected : [])
            .accessibilityIdentifier("\(container)-pin-\(pin.id.uuidString)")
        case .folder(let folder, let rows):
            Button {
                Feel.tick.play()
                opened = folder.id
            } label: {
                FolderTile(folder: folder, size: size, named: true)
            }
            .buttonStyle(.plain)
            .contextMenu { FolderActions(browser: browser, folder: folder, asking: $asking) }
            .accessibilityLabel("\(folder.name), folder of \(rows.count) pinned \(rows.count == 1 ? "page" : "pages")")
            .accessibilityIdentifier("\(container)-folder-\(folder.id.uuidString)")
        }
    }
}

extension PinTile {
    /// What VoiceOver says: its name, and that every space shows it.
    static func label(_ pin: ShownPin) -> String {
        pin.shared ? "\(pin.def.label), pinned in every space" : "\(pin.def.label), pinned"
    }
}

/// A folder's id as a sheet's item.
private struct OpenedFolder: Identifiable {
    let id: UUID
}

// MARK: - a folder opened

/// A folder of pinned rows, opened: its rows, each a tap from its page, and
/// what can be done to the folder.
struct PinFolderSheet: View {
    let browser: Browser
    let folder: UUID
    /// Told once a row is picked.
    var picked: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var asking: PinAsk?

    var body: some View {
        let found = browser.pinFolder(folder)
        NavigationStack {
            List {
                ForEach(found?.rows ?? []) { pin in
                    Button {
                        Feel.tick.play()
                        browser.select(pin.tab)
                        dismiss()
                        picked()
                    } label: {
                        PinRow(pin: pin, live: pin.tab.id == browser.activeID)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        PinActions(onClose: { dismiss() }, browser: browser, tab: pin.tab, asking: $asking)
                    }
                    .accessibilityLabel(PinTile.label(pin))
                    .accessibilityAddTraits(pin.tab.id == browser.activeID ? .isSelected : [])
                    .accessibilityIdentifier("folder-pin-\(pin.id.uuidString)")
                }
            }
            .listStyle(.plain)
            .overlay {
                if found?.rows.isEmpty ?? true {
                    ContentUnavailableView("No Pins", systemImage: "folder",
                                           description: Text("Move a pinned row here from its menu."))
                }
            }
            .navigationTitle(found?.folder.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if let found {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            FolderActions(browser: browser, folder: found.folder, asking: $asking)
                        } label: {
                            Label("Folder", systemImage: "ellipsis")
                        }
                        .accessibilityIdentifier("folder-menu")
                    }
                }
            }
            .pinQuestions($asking, browser: browser)
            // Deleted, here or on another device: nothing left to show.
            .onChange(of: found == nil, initial: true) { _, gone in if gone { dismiss() } }
        }
    }
}

/// A pinned row as a list shows it, as the start page shows a place: its
/// site's icon in a small tile, its name, its address under it.
struct PinRow: View {
    let pin: ShownPin
    let live: Bool

    var body: some View {
        HStack(spacing: 12) {
            PinMark(pin: pin, size: 18)
                .frame(width: 34, height: 34)
                .background(live ? Palette.pinLive : Palette.wash,
                            in: RoundedRectangle(cornerRadius: Radius.icon, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(pin.def.label).lineLimit(1)
                if let home = pin.def.homeURL {
                    Text(Address.pretty(home)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - a folder's actions

/// What can be done to a folder: its name, and taking it away, its pins
/// staying pinned where it stood.
struct FolderActions: View {
    let browser: Browser
    let folder: PinFolder
    @Binding var asking: PinAsk?

    var body: some View {
        Button("Rename…", systemImage: "pencil") { asking = .renameFolder(folder) }
            .accessibilityIdentifier("folder-rename")
        Button("Delete Folder", systemImage: "folder.badge.minus", role: .destructive) {
            Feel.nudge.play()
            withAnimation(Motion.closeUp) { browser.deleteFolder(folder.id) }
        }
        .accessibilityIdentifier("folder-delete")
    }
}

/// A question a pin or a folder asks before anything is done: a pin's
/// name and letter, a new folder's name, a folder's new name.
enum PinAsk: Identifiable {
    case rename(Tab)
    case newFolder(holding: Tab)
    case renameFolder(PinFolder)

    var id: String {
        switch self {
        case .rename(let tab): "rename " + tab.id.uuidString
        case .newFolder(let tab): "folder " + tab.id.uuidString
        case .renameFolder(let folder): "rename folder " + folder.id.uuidString
        }
    }
}

extension View {
    /// The questions pins and folders ask, while `ask` is set.
    func pinQuestions(_ ask: Binding<PinAsk?>, browser: Browser) -> some View {
        modifier(PinQuestions(ask: ask, browser: browser))
    }
}

private struct PinQuestions: ViewModifier {
    @Binding var ask: PinAsk?
    let browser: Browser
    @State private var name = ""
    @State private var letter = ""
    /// The folder question is a new folder's: kept as it was asked, so its
    /// title and button don't change as it goes away.
    @State private var isNewFolder = false

    func body(content: Content) -> some View {
        content
            .alert("Rename Pin", isPresented: shown { if case .rename = $0 { true } else { false } }) {
                TextField("Name", text: $name).accessibilityIdentifier("pin-name")
                TextField("Letter", text: $letter).accessibilityIdentifier("pin-letter")
                Button("Rename") {
                    if case .rename(let tab) = ask {
                        let named = name.trimmingCharacters(in: .whitespaces)
                        let first = letter.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() }
                        browser.editPin(tab) { def in
                            def.name = named.isEmpty ? nil : named
                            // Empty leaves the letter as it was: a square with
                            // nothing on it could never be told apart.
                            if let first { def.letter = first }
                        }
                    }
                    ask = nil
                }
                Button("Cancel", role: .cancel) { ask = nil }
            } message: {
                Text("Its name, and the letter on its square.")
            }
            .alert(isNewFolder ? "New Folder" : "Rename Folder",
                   isPresented: shown { if case .rename = $0 { false } else { true } }) {
                TextField("Name", text: $name)
                Button(isNewFolder ? "Create" : "Rename") {
                    switch ask {
                    case .newFolder(let tab): withAnimation(Motion.closeUp) { browser.newFolder(holding: tab, named: name) }
                    case .renameFolder(let folder): browser.renameFolder(folder.id, to: name)
                    case .rename, nil: break
                    }
                    ask = nil
                }
                Button("Cancel", role: .cancel) { ask = nil }
            }
            .onChange(of: ask?.id) {
                switch ask {
                case .rename(let tab):
                    name = browser.pinDef(of: tab)?.name ?? ""
                    letter = browser.pinDef(of: tab)?.letter ?? ""
                case .renameFolder(let folder):
                    name = folder.name
                    isNewFolder = false
                case .newFolder:
                    name = ""
                    isNewFolder = true
                case nil: break
                }
            }
    }

    /// Shown while `ask` is one `which` takes; put away, no question.
    private func shown(_ which: @escaping (PinAsk) -> Bool) -> Binding<Bool> {
        Binding(get: { ask.map(which) ?? false }, set: { if !$0 { ask = nil } })
    }
}

/// Preserve the sidebar's order and use the live tab for each place.
/// A shared pin has a separate tab in each space.
struct DeckPins {
    var rows: [PinPlace] = []
    var squares: [ShownPin] = []

    init(_ places: [PinPlace]) {
        for place in places {
            if case .pin(let pin) = place, pin.def.listed != true {
                squares.append(pin)
            } else {
                rows.append(place)
            }
        }
    }

    func matching(_ query: String) -> [ShownPin] {
        (pages + squares).filter { pin in
            let text = [pin.def.label, pin.def.home, pin.tab.displayTitle, pin.tab.url?.absoluteString ?? ""]
            return text.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var pages: [ShownPin] {
        rows.flatMap { place -> [ShownPin] in
            switch place {
            case .pin(let pin): [pin]
            case .folder(_, let pins): pins
            }
        }
    }
}

/// The last stop in the deck has no backing page. Only the individual
/// buttons take taps, and the deck still owns a sideways swipe.
struct DeckShortcuts: View {
    let browser: Browser
    let pins: [ShownPin]
    @Binding var asking: PinAsk?
    let pick: (Tab) -> Void

    var body: some View {
        GeometryReader { proxy in
            let columns = proxy.size.width > 420 ? 5 : 3
            let side = min(88, max(44, (proxy.size.width - CGFloat(columns - 1) * 12) / CGFloat(columns)))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 20) {
                    ForEach(pins) { pin in
                        let live = pin.tab.id == browser.activeID
                        Button {
                            guard pin.tab.browser === browser, pin.tab.pin == pin.id else { return }
                            pick(pin.tab)
                        } label: {
                            VStack(spacing: 7) {
                                PinTile(pin: pin, live: live, size: TileSize(height: side, corner: 19, wash: 0),
                                        markSize: 32)
                                    .background(Palette.ground, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous)
                                        .strokeBorder(Palette.raised, lineWidth: 0.5))
                                    .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
                                Text(pin.def.label).font(.caption.weight(.medium)).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu { PinActions(browser: browser, tab: pin.tab, asking: $asking) }
                        .accessibilityLabel(PinTile.label(pin))
                        .accessibilityAddTraits(live ? .isSelected : [])
                        .accessibilityIdentifier("tabs-square-\(pin.id.uuidString)")
                    }
                }
                .padding(.vertical, 12)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
