import EdenCore
import SwiftUI

// What spaces look like on iPhone and iPad: the space in front by name and
// icon, and a sheet of them all to switch, make, change, reorder and delete;
// and what a pin looks like and what can be done to it. How the pins are
// laid out is PinViews.swift's.

extension SpaceAppearance.Colour {
    var color: Color { Color(red: red, green: green, blue: blue) }
}

extension Space {
    /// Its colour, or nil for none.
    var tint: Color? { tintIndex.map { SpaceAppearance.colours[$0].color } }
}

/// A space's icon, in its colour.
struct SpaceIcon: View {
    let space: Space

    var body: some View {
        Image(systemName: space.symbol)
            .foregroundStyle(space.tint ?? .secondary)
            .accessibilityHidden(true)
    }
}

/// The space in front, by name and icon: a tap opens every space.
struct SpaceSwitcher: View {
    let browser: Browser
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 8) {
                SpaceIcon(space: browser.space)
                Text(browser.space.name).fontWeight(.semibold).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Space: \(browser.space.name)")
        .accessibilityHint("Shows every space")
        .accessibilityIdentifier("space-switcher")
        .sheet(isPresented: $showing) { SpacesSheet(browser: browser) }
    }
}

/// Every space: tap one to go there; make, change, reorder or delete them.
struct SpacesSheet: View {
    let browser: Browser
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Space?
    @State private var making = false
    @State private var deleting: Space?

    var body: some View {
        NavigationStack {
            List {
                ForEach(browser.spaces) { space in
                    Button {
                        browser.enter(space.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            SpaceIcon(space: space).frame(width: 24)
                            Text(space.name)
                            Spacer(minLength: 0)
                            if space.id == browser.spaceID {
                                Image(systemName: "checkmark").foregroundStyle(Palette.ink).accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(space.id == browser.spaceID ? .isSelected : [])
                    .accessibilityIdentifier("space-option-\(space.id.uuidString)")
                    .swipeActions {
                        if !space.isFirst {
                            Button("Delete", role: .destructive) { deleting = space }
                        }
                        Button("Edit") { editing = space }.tint(.gray)
                    }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { editing = space }
                        if !space.isFirst {
                            Button("Delete…", systemImage: "trash", role: .destructive) { deleting = space }
                        }
                    }
                }
                .onMove { from, to in
                    guard let index = from.first else { return }
                    let space = browser.spaces[index]
                    browser.library.move(space.id, to: to > index ? to - 1 : to)
                }
            }
            .navigationTitle("Spaces")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton() }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Space", systemImage: "plus") { making = true }
                        .accessibilityIdentifier("space-new")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $making) { SpaceForm(browser: browser, editing: nil) { dismiss() } }
            .sheet(item: $editing) { space in SpaceForm(browser: browser, editing: space) {} }
            .confirmationDialog(deleting.map { "Delete “\($0.name)”?" } ?? "", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete Space", role: .destructive) {
                    if let deleting { browser.deleteSpace(deleting.id) }
                    deleting = nil
                }
                .accessibilityIdentifier("space-delete-confirm")
            } message: {
                Text("Its tabs and pins close, and its own cookies and sign-ins are erased from this device. History and bookmarks stay.")
            }
        }
    }
}

/// A new space, or one being changed: its name, icon and colour, and — only
/// as it is made — whether it is signed in where Personal is.
struct SpaceForm: View {
    let browser: Browser
    let editing: Space?
    /// Told once a new space is made, to put the sheets away.
    let made: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = ""
    @State private var colour = 0
    @State private var sharesSignIns = false
    private let icons = [GridItem(.adaptive(minimum: 44), spacing: 8)]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("space-name")
                }
                Section("Icon") {
                    LazyVGrid(columns: icons, spacing: 8) {
                        ForEach(Array(zip(SpaceAppearance.icons, SpaceAppearance.iconNames)), id: \.0) { symbol, label in
                            Button { icon = symbol } label: {
                                Image(systemName: symbol)
                                    .frame(width: 40, height: 40)
                                    .background(icon == symbol ? Palette.selection : .clear,
                                                in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(label)
                            .accessibilityAddTraits(icon == symbol ? .isSelected : [])
                        }
                    }
                }
                Section("Colour") {
                    Picker("Colour", selection: $colour) {
                        ForEach(SpaceAppearance.colourNames.indices, id: \.self) { index in
                            Text(SpaceAppearance.colourNames[index]).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if editing == nil {
                    Section {
                        Toggle("Share Sign-Ins with Personal", isOn: $sharesSignIns)
                            .accessibilityIdentifier("space-share-signins")
                    } footer: {
                        Text("Off, the space starts signed out, with cookies and sign-ins of its own. This can't be changed later.")
                    }
                }
            }
            .navigationTitle(editing == nil ? "New Space" : "Edit Space")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Create" : "Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("space-save")
                }
            }
            .onAppear {
                name = editing?.name ?? ""
                icon = editing?.symbol ?? SpaceAppearance.freeIcon(among: browser.spaces)
                colour = editing?.tintIndex ?? 0
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let editing {
            browser.library.edit(editing.id) { space in
                space.name = trimmed
                space.icon = icon
                space.colour = colour
            }
            dismiss()
        } else {
            browser.addSpace(named: trimmed, icon: icon, colour: colour, sharesSignIns: sharesSignIns)
            dismiss()
            made()
        }
    }
}

// MARK: - pins

/// A pin's face: its site's icon (SiteIcons), the site it was pinned at,
/// or its letter until the icon has come.
struct PinMark: View {
    let pin: ShownPin
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let icon = SiteIcons.shared.icon(for: PinMark.site(of: pin)) {
            Image(uiImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                // One grey on nothing, in the tile's own tone, turned over
                // to stand out from it: GitHub's black cat, white at night.
                .turnedOver(SiteIcons.shared.needsTurning(icon, dark: scheme == .dark))
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        } else {
            Text(pin.def.letter)
                .font(.system(size: size * 0.72, weight: .semibold, design: .rounded))
        }
    }

    /// Its home's site, whatever page it was taken to since.
    static func site(of pin: ShownPin) -> URL? { pin.def.homeURL ?? pin.tab.url }
}

extension View {
    /// Its colours turned over, light for dark, when `on`.
    @ViewBuilder func turnedOver(_ on: Bool) -> some View {
        if on { colorInvert() } else { self }
    }
}

/// What can be done to a pin, or to a tab that could be one: in the page
/// menu and on each pin. Named as the Mac names them.
struct PinActions: View {
    var onClose: () -> Void = {}
    let browser: Browser
    let tab: Tab
    @Binding var asking: PinAsk?
    /// After any of them: the page menu closing round them.
    var then: () -> Void = {}

    var body: some View {
        if let def = browser.pinDef(of: tab) {
            if let url = def.homeURL {
                OpenInNewTab(browser: browser, url: url, source: tab)
            }
            Button(def.listed == true ? "Show as Square" : "Show as Row",
                   systemImage: def.listed == true ? "square" : "list.bullet") {
                browser.editPin(tab) { pin in
                    pin.listed = pin.listed == true ? nil : true
                    // A square is in no folder.
                    if pin.listed != true { pin.group = nil }
                }
                then()
            }
            if browser.canFile(tab) {
                Button("New Folder…", systemImage: "folder.badge.plus") { asking = .newFolder(holding: tab); then() }
                    .accessibilityIdentifier("pin-new-folder")
                let folders = browser.pins.folders(in: browser.spaceID)
                if !folders.isEmpty {
                    Menu("Move to Folder", systemImage: "folder") {
                        ForEach(folders) { folder in
                            Button(folder.name) { browser.file(tab, into: folder.id); then() }
                                .disabled(def.group == folder.id)
                        }
                        if def.group.map({ group in folders.contains { $0.id == group } }) == true {
                            Divider()
                            Button("Remove from Folder", systemImage: "folder.badge.minus") {
                                browser.file(tab, into: nil)
                                then()
                            }
                        }
                    }
                    .accessibilityIdentifier("pin-move-to-folder")
                }
            }
            Button("Back to Pinned Page", systemImage: "house") { browser.goHome(tab); then() }
                .disabled(Browser.samePage(def.homeURL, tab.url))
                .accessibilityIdentifier("pin-go-home")
            Button("Replace Pinned Page with Current URL", systemImage: "house.and.flag") { browser.setHome(tab); then() }
                .disabled(Browser.samePage(def.homeURL, tab.url) || Continuity.page(tab.url) == nil)
            Button("Open as New Tab", systemImage: "plus.square.on.square") { browser.openAsNewTab(tab); then() }
            Button("Rename…", systemImage: "pencil") { asking = .rename(tab); then() }
            if browser.settings.usesSpaces {
                if browser.pins.isShared(def.id) {
                    Button("Only in This Space", systemImage: "square") { browser.keepHere(tab); then() }
                } else {
                    Button("Keep in Every Space", systemImage: "square.on.square") {
                        browser.showEverywhere(tab)
                        then()
                    }
                }
            }
            Button("Close Tab", systemImage: "xmark") {
                onClose()
                browser.closeWithUndo(tab)
                then()
            }
                .accessibilityIdentifier("pin-close")
            Button("Unpin", systemImage: "pin.slash") {
                Feel.nudge.play()
                browser.unpin(tab)
                then()
            }
            .accessibilityIdentifier("pin-unpin")
        } else if browser.canPin(tab) {
            Button("Pin Tab", systemImage: "pin") {
                Feel.nudge.play()
                browser.pin(tab)
                then()
            }
            .accessibilityIdentifier("pin-tab")
        }
    }
}
