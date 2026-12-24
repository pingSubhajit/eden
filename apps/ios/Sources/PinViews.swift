import EdenCore
import SwiftUI

// Pins on iPhone and iPad are where pages are kept, as on the Mac: squares,
// rows, and folders of rows. The full-page iPad layout keeps that order.
// In its deck only squares are tiles: rows are cards, and folders open into
// decks of their own. The iPad's column has them as the Mac's does
// (PadRows.swift).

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
    var pinPlaces: [PinPlace] { pinPlaces(in: spaceID) }

    func pinPlaces(in space: UUID) -> [PinPlace] {
        let shown = shownPins(in: space)
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var placed = Set<UUID>()
        func take(_ pin: ShownPin?) -> ShownPin? {
            guard let pin, placed.insert(pin.id).inserted else { return nil }
            return pin
        }
        let squares = shown.filter { $0.def.listed != true }.compactMap(take).map(PinPlace.pin)
        let shared = shown.filter { $0.def.listed == true && $0.shared }.compactMap(take).map(PinPlace.pin)
        let own = pins.tree(in: space).compactMap { item -> PinPlace? in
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

    /// On the start page the glass supplies the ground.
    static let shortcut = TileSize(height: 58, corner: 16, wash: 0)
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

/// A pin as a tile: its site's icon, or its letter till the icon comes, a
/// ring there while its page loads; the pin you are on in the live grey; and
/// a mark in its corner when every space shows it.
struct PinTile: View {
    let pin: ShownPin
    let live: Bool
    let size: TileSize
    var markSize: CGFloat = 22

    var body: some View {
        PinFace(pin: pin, size: markSize)
            .foregroundStyle(live ? Palette.ink : Palette.muted)
            .modifier(TileFace(size: size, live: live))
            .overlay(alignment: .topTrailing) {
                if pin.shared {
                    Image(systemName: "square.on.square").font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.muted).padding(5)
                }
            }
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

extension PinTile {
    /// What VoiceOver says: its name, and that every space shows it.
    static func label(_ pin: ShownPin) -> String {
        pin.shared ? "\(pin.def.label), pinned in every space" : "\(pin.def.label), pinned"
    }

    /// As one place for all the pages it is shown with.
    static func label(_ pin: ShownPin, in browser: Browser) -> String {
        browser.split(of: pin.tab) == nil ? label(pin) : "\(names(pin, in: browser)), pinned in Split View"
    }

    static func names(_ pin: ShownPin, in browser: Browser) -> String {
        browser.shownPins(with: pin.tab).map(\.def.label).formatted(.list(type: .and))
    }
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
                ForEach(found?.rows.filter { browser.leads($0.tab) } ?? []) { pin in
                    let live = browser.pages(with: pin.tab).contains { $0.id == browser.activeID }
                    Button {
                        Feel.tick.play()
                        browser.select(browser.lastPage(with: pin.tab))
                        dismiss()
                        picked()
                    } label: {
                        PinRow(browser: browser, pin: pin, live: live)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        PinActions(onClose: { dismiss() }, browser: browser, tab: pin.tab, asking: $asking)
                    }
                    .accessibilityLabel(PinTile.label(pin, in: browser))
                    .accessibilityAddTraits(live ? .isSelected : [])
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
/// site's icon in a small tile, its name, its address under it. Shown with
/// others, all their icons and names.
struct PinRow: View {
    let browser: Browser
    let pin: ShownPin
    let live: Bool

    var body: some View {
        let split = browser.split(of: pin.tab)
        HStack(spacing: 12) {
            Group {
                if let split { SplitIcons(browser: browser, split: split) } else { PinMark(pin: pin, size: 18).frame(width: 34, height: 34) }
            }
                .background(live ? Palette.pinLive : Palette.wash,
                            in: RoundedRectangle(cornerRadius: Radius.icon, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(PinTile.names(pin, in: browser)).lineLimit(1)
                if split == nil, let home = pin.def.homeURL {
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

extension View {
    func deletePinQuestion(_ target: Binding<[ShownPin]?>, browser: Browser) -> some View {
        let names = target.wrappedValue?.map { "“\($0.def.label)”" } ?? []
        return self.alert(names.count > 1 ? "Delete Pins?" : "Delete Pin?",
               isPresented: Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } }),
               presenting: target.wrappedValue) { pins in
            Button(names.count > 1 ? "Delete Pins" : "Delete Pin", role: .destructive) { browser.deleteClosedPins(pins) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes \(names.formatted(.list(type: .and))) from everywhere \(names.count > 1 ? "they’re" : "it’s") pinned, including synced devices.")
        }
    }
}
