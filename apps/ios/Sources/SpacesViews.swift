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
    var tint: Color? {
        if let gradient, gradient.usable { return gradient.drawn.first.map(Color.init) }
        return tintIndex.map { SpaceAppearance.colours[$0].color }
    }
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

/// A small sample of the actual background. An uncoloured space
/// needs only its symbol.
struct SpaceMark: View {
    let space: Space
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: space.symbol)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(Palette.ink)
            .frame(width: size, height: size)
            .background {
                if space.look != nil {
                    WashLayer(wash: SpaceWash(space)).clipShape(RoundedRectangle(cornerRadius: 9))
                }
            }
            .accessibilityHidden(true)
    }
}

struct SidebarEditor: Identifiable {
    let id = UUID()
    let space: Space?
}

extension EnvironmentValues {
    /// Only a window with a sidebar can host the form beside its page.
    @Entry var sidebarEditor: Binding<SidebarEditor?>?
}

struct SpacesSheet: View {
    @Environment(\.sidebarEditor) private var sidebarEditor
    let browser: Browser
    var sidebar = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.verticalSizeClass) private var height
    private var compact: Bool { sidebar && !type.isAccessibilitySize }
    private var phone: Bool { !sidebar && sidebarEditor == nil }
    private var singleLine: Bool { compact || (phone && !type.isAccessibilitySize) }

    private struct RowMetrics {
        let inset, mark, gap, height: CGFloat
        let font: Font
    }

    private var rows: RowMetrics {
        if compact { return RowMetrics(inset: 14, mark: 24, gap: 8, height: 36, font: .footnote) }
        if phone { return RowMetrics(inset: 22, mark: 30, gap: 12, height: 48, font: .callout) }
        return RowMetrics(inset: 24, mark: 44, gap: 14, height: 66, font: .body)
    }

    private var detents: Set<PresentationDetent> {
        if type.isAccessibilitySize { return [.large] }
        let count = CGFloat(browser.switchableSpaces.count)
        let total = phone ? 112 + count * rows.height : 210 + count * 74
        return [.height(min(460, total)), .large]
    }

    @Environment(\.dismiss) private var dismiss
    @State private var editing: Space?
    @State private var making = false
    @State private var deleting: Space?
    @State private var editMode: EditMode = .inactive

    var body: some View {
        spaces
            .frame(idealWidth: sidebar ? (compact ? 250 : 360) : nil,
                   idealHeight: sidebar ? (compact ? min(460, 88 + CGFloat(browser.switchableSpaces.count) * 36) : 500) : nil)
    }

    private func open(_ space: Space?) {
        if let sidebarEditor {
            dismiss()
            sidebarEditor.wrappedValue = SidebarEditor(space: space)
        } else if let space {
            editing = space
        } else {
            making = true
        }
    }

    private var editButton: some View {
        Button {
            withAnimation(Motion.quick) { editMode = editMode.isEditing ? .inactive : .active }
        } label: {
            Text(editMode.isEditing ? "Done" : "Edit")
                .font(compact ? .footnote.weight(.medium) : .subheadline.weight(.medium))
                .frame(minWidth: 44, minHeight: compact ? 36 : 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var spaces: some View {
        VStack(spacing: 0) {
            if singleLine {
                if phone && height != .compact {
                    Capsule().fill(Paper.ink.opacity(0.22))
                        .frame(width: 34, height: 4)
                        .padding(.top, 7)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 6) {
                    Text("Spaces").font(compact ? .footnote.weight(.semibold) : .callout.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    editButton
                    if phone && height == .compact { PaperClose() }
                }
                .padding(.horizontal, rows.inset)
                .padding(.top, compact ? 4 : 1)
            } else {
                PaperHeading(title: "Spaces") {
                    editButton
                    if !editMode.isEditing { PaperClose() }
                }
            }
            Divider().padding(.horizontal, rows.inset)
            List {
                ForEach(browser.switchableSpaces) { space in
                    if let owner = browser.spaceOwner(space.profileID) {
                        row(space, profile: owner.profile)
                            .listRowInsets(EdgeInsets(top: 0, leading: rows.inset, bottom: 0, trailing: rows.inset))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .onMove { from, to in
                    let spaces = browser.switchableSpaces
                    guard let index = from.first, spaces.indices.contains(index) else { return }
                    let space = spaces[index]
                    let next = spaces.indices.contains(to) ? spaces[to].id : nil
                    browser.spaceOwner(space.profileID)?.library.move(space.id, before: next)
                }
                Button { open(nil) } label: {
                    HStack(spacing: rows.gap) {
                        Image(systemName: "plus").font(rows.font).frame(width: rows.mark)
                        Text("New Space").font(rows.font.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: compact ? 38 : rows.height, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: rows.inset, bottom: 0, trailing: rows.inset))
                .accessibilityIdentifier("space-new")
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, compact ? 36 : 44)
            .scrollBounceBehavior(.basedOnSize)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
        }
        .paperPanel()
        .presentationDetents(detents)
        .accessibilityAction(.escape) { dismiss() }
        .sheet(isPresented: $making) { SpaceForm(browser: browser, editing: nil) { dismiss() } }
        .sheet(item: $editing) { space in SpaceForm(browser: browser, editing: space) {} }
        .confirmationDialog(deleting.map { "Delete “\($0.name)”?" } ?? "", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible,
                            presenting: deleting) { space in
            Button("Delete Space", role: .destructive) { browser.spaceOwner(space.profileID)?.deleteSpace(space.id) }
                .accessibilityIdentifier("space-delete-confirm")
        } message: { _ in
            Text("Its tabs and pins close, and its own cookies and sign-ins are erased from this device. History and bookmarks stay.")
        }
    }

    private func row(_ space: Space, profile: Profile) -> some View {
        let selected = space.id == browser.spaceID
        return Button {
            if editMode.isEditing { open(space); return }
            Feel.tick.play()
            browser.selectSpace(space)
            dismiss()
        } label: {
            HStack(spacing: rows.gap) {
                SpaceMark(space: space, size: rows.mark)
                VStack(alignment: .leading, spacing: 3) {
                    Text(space.name).font(rows.font.weight(selected ? .semibold : .regular))
                        .lineLimit(singleLine ? 1 : nil)
                    if !singleLine, case .space = space.storeKey(profileHome: profile.home) {
                        Text("Separate sign-ins").font(.footnote).foregroundStyle(Paper.quiet)
                    }
                }
                Spacer(minLength: 0)
                if singleLine, case .space = space.storeKey(profileHome: profile.home) {
                    Image(systemName: "lock").font(.caption2).foregroundStyle(Paper.quiet).accessibilityLabel("Separate sign-ins")
                }
                if editMode.isEditing {
                    Image(systemName: "pencil").foregroundStyle(Paper.quiet)
                } else if selected {
                    Image(systemName: "checkmark").font(compact ? .caption.bold() : .subheadline.bold()).accessibilityHidden(true)
                }
            }
            .font(rows.font)
            .padding(.vertical, singleLine ? 0 : 8)
            .frame(minHeight: rows.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("space-option-\(space.id.uuidString)")
        .swipeActions {
            if space.id != profile.home {
                Button("Delete", role: .destructive) { deleting = space }
            }
            Button("Edit") { open(space) }.tint(.gray)
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { open(space) }
            if space.id != profile.home {
                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = space }
            }
        }
    }
}

/// Whether a space shares its profile's sign-ins is set only at creation.
struct SpaceForm: View {
    let browser: Browser
    let editing: Space?
    let made: () -> Void
    private let sidebarTop: CGFloat
    private let closeSidebarEditor: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Space
    @State private var theme: PhonePreferences.Theme
    private let originalTheme: PhonePreferences.Theme
    @State private var profileID: UUID
    private var owner: Browser? { browser.spaceOwner(profileID) }
    @State private var sharesSignIns = false
    @State private var showingIcons = false
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool

    init(browser: Browser, editing: Space?, sidebarTop: CGFloat = 0,
         closeSidebarEditor: (() -> Void)? = nil, made: @escaping () -> Void) {
        self.sidebarTop = sidebarTop
        self.closeSidebarEditor = closeSidebarEditor
        self.browser = browser
        self.editing = editing
        _profileID = State(initialValue: editing?.profileID ?? browser.profile.id)
        self.made = made
        originalTheme = browser.settings.phone.theme
        _theme = State(initialValue: browser.settings.phone.theme)
        _draft = State(initialValue: editing ?? Space(id: UUID(), name: "", colour: 0,
                                                       icon: SpaceAppearance.freeIcon(among: browser.switchableSpaces)))
    }

    private var trimmed: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        if let closeSidebarEditor {
            sidebar(cancel: closeSidebarEditor)
        } else {
            sheetForm
        }
    }

    private func sidebar(cancel: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(action: cancel) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .medium))
                        .frame(width: 38, height: 42).contentShape(Rectangle())
                }
                .accessibilityLabel("Cancel")
                .accessibilityIdentifier("panel-close")
                .keyboardShortcut(.cancelAction)
                Text(editing == nil ? "New Space" : "Edit Space")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                saveButton
            }
            .buttonStyle(.plain)
            .padding(.trailing, 6)
            .containerCornerOffset(.leading, sizeToFit: true)
            .padding(.bottom, 10)
            HStack(spacing: 8) {
                Button {
                    focused = false
                    withAnimation(Motion.quick) { showingIcons.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: draft.symbol).font(.system(size: 16, weight: .medium))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(showingIcons ? 180 : 0))
                    }
                    .frame(width: 44, height: 42).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showingIcons ? "Done choosing icon" : "Change icon")
                .accessibilityIdentifier("space-icon")
                TextField("Space name", text: $draft.name)
                    .font(.subheadline.weight(.medium)).textFieldStyle(.plain)
                    .focused($focused).submitLabel(.done)
                    .accessibilityIdentifier("space-name")
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .background(Palette.ink.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 8)
            ScrollView {
                VStack(spacing: 0) {
                    if showingIcons {
                        icons.padding(8)
                    } else {
                        SpaceBackground(space: $draft, theme: $theme, wide: false, sidebar: true)
                            .simultaneousGesture(TapGesture().onEnded { focused = false })
                        signIns
                            .font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.top, sidebarTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Palette.ink)
        .background { WashLayer(wash: SpaceWash(draft)).allowsHitTesting(false) }
        .environment(\.colorScheme, theme.scheme ?? scheme)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sidebar-space-editor")
        .onAppear { focused = editing == nil }
    }

    private var sheetForm: some View {
        GeometryReader { room in
            let wide = height == .compact && room.size.width >= 580
            VStack(spacing: 0) {
                if !wide {
                    HStack {
                        cancelButton
                        Spacer()
                        Text(editing == nil ? "New Space" : "Edit Space")
                            .font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        saveButton
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                }
                // Keep the field mounted across rotation and changes in keyboard height.
                HStack(spacing: 10) {
                    if wide { cancelButton }
                    identityFields
                    if wide { saveButton }
                }
                .padding(.top, wide ? 6 : 0)
                ScrollView {
                    controls(wide: wide)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(.horizontal, wide ? 14 : 20)
            .frame(maxWidth: wide ? 680 : 408)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .presentationDragIndicator(.hidden)
        .presentationBackground {
            // Draw through the sheet's safe areas, including behind the keyboard.
            if draft.look == nil { Paper.page }
            else { WashLayer(wash: SpaceWash(draft)) }
        }
        .preferredColorScheme(theme.scheme)
        .onAppear { focused = editing == nil }
    }

    private var cancelButton: some View {
        Button { dismiss() } label: {
            Text("Cancel").font(.callout)
                .frame(minWidth: 58, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("panel-close")
        .keyboardShortcut(.cancelAction)
    }

    private var saveButton: some View {
        let sidebar = closeSidebarEditor != nil
        return Button(action: save) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: sidebar ? 30 : 34, weight: .medium))
                .frame(width: 48, height: 48)
                .padding(.leading, sidebar ? 0 : 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(trimmed.isEmpty || owner == nil)
        .accessibilityLabel(editing == nil ? "Create" : "Save")
        .accessibilityIdentifier("space-save")
    }

    private func controls(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if showingIcons { icons }
            else {
                SpaceBackground(space: $draft, theme: $theme, wide: wide)
                    .simultaneousGesture(TapGesture().onEnded { focused = false })
            }
            signIns
        }
        .padding(.vertical, 12)
    }

    @ViewBuilder private var identityFields: some View {
        Button {
            focused = false
            withAnimation(Motion.quick) { showingIcons.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: draft.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(showingIcons ? 180 : 0))
            }
            .frame(width: 64, height: 48)
            .background(Palette.selection, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showingIcons ? "Done choosing icon" : "Change icon")
        .accessibilityValue(draft.lookName)
        .accessibilityIdentifier("space-icon")

        TextField("Space name", text: $draft.name, prompt: Text("Space name").foregroundStyle(Paper.quiet))
            .font(.body.weight(.medium)).textFieldStyle(.plain)
            .focused($focused).submitLabel(.done)
            .onChange(of: focused) { if focused { showingIcons = false } }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Palette.selection, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("space-name")
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 36), spacing: 0), count: closeSidebarEditor == nil ? 6 : 4)
    }

    private var icons: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(zip(SpaceAppearance.icons, SpaceAppearance.iconNames)), id: \.0) { symbol, label in
                Button {
                    focused = false
                    Feel.tick.play()
                    draft.icon = symbol
                    withAnimation(Motion.quick) { showingIcons = false }
                } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(draft.symbol == symbol ? Paper.page : Paper.ink)
                        .frame(width: 40, height: 40)
                        .background(draft.symbol == symbol ? Paper.ink : .clear, in: Circle())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(draft.symbol == symbol ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var signIns: some View {
        let compact = closeSidebarEditor != nil
        if let profile = owner?.profile {
            VStack(alignment: .leading, spacing: 4) {
                if editing == nil, let profiles = browser.profiles, profiles.several {
                    Menu {
                        Picker("Profile", selection: $profileID) {
                            ForEach(profiles.list) { Text($0.name).tag($0.id) }
                        }
                    } label: {
                        HStack {
                            Text("Profile")
                            Spacer()
                            Text(profile.name).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(profile.name)
                    .accessibilityIdentifier("space-profile")
                }
                if let editing {
                    LabeledContent("Profile", value: profile.name)
                        .frame(minHeight: 36)
                        .accessibilityIdentifier("space-attached-profile")
                    if case .space = editing.storeKey(profileHome: profile.home) {
                        Label("Separate sign-ins", systemImage: "lock")
                    } else {
                        Label("Shared sign-ins", systemImage: "person")
                    }
                } else {
                    sharing(profile: profile, compact: compact)
                }
            }
        }
    }

    private func sharing(profile: Profile, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $sharesSignIns) {
                Text(browser.profiles?.several == true ? "Share Sign-Ins" : "Share Sign-Ins with \(profile.name)")
                    .font((compact ? Font.footnote : .body).weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(SpaceSwitch(showsLabel: true))
            .onChange(of: sharesSignIns) { focused = false }
            .accessibilityIdentifier("space-share-signins")
            SpaceSignInNote(shared: sharesSignIns)
                .font(compact ? .caption : .footnote).foregroundStyle(Paper.quiet).lineSpacing(2)
        }
    }

    private func save() {
        guard let owner, !trimmed.isEmpty else { return }
        if originalTheme != theme { browser.settings.phone.theme = theme }
        if let editing {
            owner.library.edit(editing.id) { space in
                // A sync may have arrived during editing. Leave fields
                // alone unless the user changed them in this draft.
                if draft.name != editing.name { space.name = trimmed }
                if draft.icon != editing.icon { space.icon = draft.icon }
                if draft.colour != editing.colour || draft.gradient != editing.gradient {
                    space.colour = draft.colour
                    space.gradient = draft.gradient
                }
                if draft.strength != editing.strength || draft.look == nil && editing.look != nil {
                    space.strength = draft.strength
                }
            }
            if let closeSidebarEditor { closeSidebarEditor() } else { dismiss() }
        } else {
            owner.addSpace(named: trimmed, icon: draft.icon, colour: draft.colour, sharesSignIns: sharesSignIns,
                             gradient: draft.gradient, strength: draft.strength)
            if let closeSidebarEditor { closeSidebarEditor() } else { dismiss() }
            made()
            browser.profiles?.open(profileID)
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
        if let icon = SiteIcons.shared.icon(for: pin) {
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
}

/// A pin's face on a square or a tile: a turning ring in its place while its
/// page loads, as on the Mac's squares. A row has its ring at its end, and
/// its icon stays.
struct PinFace: View {
    let pin: ShownPin
    let size: CGFloat

    var body: some View {
        Group {
            if pin.tab.isLoading {
                LoadingRing(size: size * Metrics.pinRing)
            } else {
                PinMark(pin: pin, size: size)
            }
        }
        .frame(width: size, height: size)
    }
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
                browser.setListed(tab, def.listed != true)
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
            // Those there as it is read, and no others: a sync can put more
            // beside it while the menu is up.
            let pages = browser.pages(with: tab), pins = browser.shownPins(with: tab), several = pages.count > 1
            Button(several ? "Close Pages" : "Close Tab", systemImage: "xmark") {
                onClose()
                browser.closeWithUndo(pages)
                then()
            }
                .accessibilityIdentifier("pin-close")
            Button(several ? "Unpin Split View" : "Unpin", systemImage: "pin.slash") {
                Feel.nudge.play()
                browser.unpin(pins)
                then()
            }
            .accessibilityIdentifier("pin-unpin")
        } else if browser.canPin(tab) {
            Button("Pin \(browser.pinKind(tab))", systemImage: "pin") {
                Feel.nudge.play()
                browser.pin(tab)
                then()
            }
            .accessibilityIdentifier("pin-tab")
        }
    }
}
