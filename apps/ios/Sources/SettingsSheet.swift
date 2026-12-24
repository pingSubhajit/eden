import EdenCore
import SwiftUI

struct SettingsSheet: View {
    @Bindable var settings: Settings
    let browser: Browser
    @Environment(\.dismiss) private var dismiss
    @State private var path: NavigationPath
    @State private var query = ""

    init(settings: Settings, browser: Browser, page: SettingsPage? = nil, detail: PhoneSetting? = nil) {
        self.settings = settings
        self.browser = browser
        var path = NavigationPath()
        if let page { path.append(page) }
        if let detail { path.append(detail) }
        _path = State(initialValue: path)
    }
    @FocusState private var finding: Bool

    var body: some View {
        NavigationStack(path: $path) {
            page(nil)
                .navigationDestination(for: SettingsPage.self) { section in
                    if section == .spaces {
                        SpaceSettings(browser: browser) { dismiss() }
                    } else {
                        page(section)
                    }
                }
                .navigationDestination(for: PhoneSetting.self) { setting in
                    SettingDetail(setting: setting, browser: browser, settings: settings)
                        .toolbar { done }
                }
        }
        .tint(Palette.ink)
        .preferredColorScheme(settings.phone.theme.scheme)
        .onChange(of: settings.phone.darkPages) { applyPageStyles() }
        .onChange(of: settings.phone.textSize) { applyPageStyles() }
        .onChange(of: settings.phone.sharePictures) { browser.sync?.picturePreferenceChanged() }
        .onChange(of: settings.blocks) { browser.applyBlocking() }
        .onChange(of: settings.usesSpaces) { _, _ in
            browser.spacesPreferenceChanged()
        }
    }

    private func applyPageStyles() {
        for tab in browser.siblings.flatMap(\.tabs) where tab.isBuilt { tab.applyPageStyle() }
    }

    private var done: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }.tint(Palette.ink)
        }
    }

    private func page(_ section: SettingsPage?) -> some View {
        let name = section?.title ?? "Settings"
        let filter = section == nil ? query.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if section == nil { search }
                if section == nil && filter.isEmpty {
                    index
                } else {
                    let groups = SettingGroup.groups(on: section, matching: filter)
                    if groups.isEmpty {
                        ContentUnavailableView.search(text: filter)
                    }
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.title.uppercased())
                                .font(.caption.weight(.semibold)).tracking(0.7)
                                .foregroundStyle(Palette.ink.opacity(0.68))
                                .padding(.leading, 12)
                                .accessibilityAddTraits(.isHeader)
                            VStack(spacing: 0) {
                                ForEach(group.rows) { line in
                                    if line.id != group.rows.first?.id { divider }
                                    SettingRow(line: line, browser: browser, settings: settings)
                                }
                            }
                            .settingsCard()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Palette.ground)
        .foregroundStyle(Palette.ink)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text(name).displayFont(25).accessibilityAddTraits(.isHeader) }
            done
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.ink.opacity(0.68))
            TextField("Find a setting", text: $query)
                .focused($finding)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityIdentifier("settings-search")
            if !query.isEmpty {
                Button {
                    query = ""
                    finding = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44)
                        .foregroundStyle(Palette.ink.opacity(0.68))
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 46)
        .background(Palette.wash, in: Capsule())
    }

    private var index: some View {
        VStack(spacing: 0) {
            ForEach(SettingGroup.sections, id: \.page) { item in
                if item.page != .general { divider }
                NavigationLink(value: item.page) {
                    HStack(spacing: 12) {
                        SettingIcon(symbol: item.page.icon)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.page == .spaces ? "Spaces and Profiles" : item.page.title).font(.body.weight(.medium))
                            Text(item.subtitle).font(.footnote).foregroundStyle(Palette.ink.opacity(0.68))
                        }
                        Spacer(minLength: 0)
                        Chevron()
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-" + item.page.rawValue)
            }
        }
        .settingsCard()
    }

    private var divider: some View { Divider().padding(.leading, 62) }
}

/// Keep the same setting rows and bindings as search. In their own page,
/// the two management links show the space and profile in front.
private struct SpaceSettings: View {
    let browser: Browser
    let done: () -> Void
    @Environment(\.dismiss) private var back

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Settings", systemImage: "chevron.left") { back() }
                    .labelStyle(.titleAndIcon)
                Spacer()
                Button("Done", action: done).fontWeight(.semibold)
            }
            .buttonStyle(.plain)
            .font(.subheadline)
            .frame(minHeight: 44)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Spaces and Profiles").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 14).padding(.vertical, 16)
                    ForEach(SettingGroup.groups(on: .spaces, matching: "")) { group in
                        ForEach(group.rows) { line in
                            Divider().padding(.horizontal, 14)
                            SettingRow(line: line, browser: browser, settings: browser.settings, onPaper: true)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 24)
            }
        }
        .foregroundStyle(Paper.ink)
        .background(Paper.page)
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct SpaceSwitch: ToggleStyle {
    var showsLabel = false

    func makeBody(configuration: Configuration) -> some View {
        Button {
            Feel.tick.play()
            withAnimation(Motion.quick) { configuration.isOn.toggle() }
        } label: {
            HStack {
                if showsLabel {
                    configuration.label
                    Spacer(minLength: 0)
                }
                Capsule().fill(configuration.isOn ? Paper.ink : Paper.rule)
                    .frame(width: 48, height: 28)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(Paper.page).frame(width: 22, height: 22).padding(3)
                    }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

private extension View {
    func settingsCard() -> some View {
        background(Palette.wash, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct SettingIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .frame(width: 36, height: 36)
            .background(Palette.hover, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.ink.opacity(0.68))
            .accessibilityHidden(true)
    }
}

private struct SettingRow: View {
    let line: SettingLine
    let browser: Browser
    @Bindable var settings: Settings
    var onPaper = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.openURL) private var openURL
    @State private var expanded = false
    @State private var showingProfiles = false
    @State private var showingSpaces = false
    @State private var showingWelcome = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch line.id {
            case .downloads, .engine, .shortcuts, .pins, .exceptions, .filters, .data, .history, .cookies, .privacy:
                NavigationLink(value: line.id) {
                    layout { Chevron() }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("setting-" + line.id.rawValue)
            case .manageSpaces, .profiles, .welcome, .defaultBrowser, .report:
                Button(action: open) {
                    layout {
                        if line.id == .manageSpaces || line.id == .profiles || line.id == .welcome { Chevron() }
                        else { Image(systemName: "arrow.up.right").foregroundStyle(Palette.ink.opacity(0.68)) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(line.id == .welcome ? "show-welcome" : "setting-" + line.id.rawValue)
            default:
                layout { control }
            }
            if expanded, let more = line.more {
                Text(more).font(.footnote).foregroundStyle(Palette.ink.opacity(0.68)).padding(.leading, 48)
            }
            if line.id == .sync, let sync = browser.sync, settings.syncs || sync.hasProblem {
                Text(sync.summary).font(.footnote).foregroundStyle(Palette.ink.opacity(0.68)).padding(.leading, 48)
                    .accessibilityIdentifier("sync-status")
            }
            if line.id == .blocks, let trouble = Shield.shared.trouble {
                Text(trouble).font(.footnote).foregroundStyle(.red)
            }
        }
        .padding(14)
        .disabled((line.id == .manageSpaces || line.id == .external) && !settings.usesSpaces)
        .opacity((line.id == .manageSpaces || line.id == .external) && !settings.usesSpaces ? 0.45 : 1)
        .sheet(isPresented: $showingProfiles) {
            if let profiles = browser.profiles { ProfilesSheet(profiles: profiles) }
        }
        .sheet(isPresented: $showingSpaces) { SpacesSheet(browser: browser) }
        .fullScreenCover(isPresented: $showingWelcome) { Welcome(browser: browser, replay: true) { showingWelcome = false } }
    }

    private func open() {
        switch line.id {
        case .manageSpaces: showingSpaces = true
        case .profiles: showingProfiles = true
        case .welcome: showingWelcome = true
        case .defaultBrowser:
            if let url = URL(string: UIApplication.openDefaultApplicationsSettingsURLString) { openURL(url) }
        case .report:
            if let url = URL(string: "https://github.com/pingSubhajit/eden/issues/new/choose") { openURL(url) }
        default: break
        }
    }

    private var detail: String {
        switch line.id {
        case .engine: return settings.engine.title
        case .downloads:
            let folder = settings.phone.downloadFolder
            return folder.isEmpty ? Downloads.place : "Downloads › " + folder
        case .manageSpaces where onPaper && settings.usesSpaces: return browser.space.name
        case .profiles where onPaper || browser.profiles?.several == true: return "Using " + browser.profile.name
        case .pins: return "Rows and squares in " + browser.space.name
        case .external where !settings.usesSpaces: return "Turn on Spaces to choose."
        default: return line.detail
        }
    }

    private func layout<T: View>(@ViewBuilder trailing: () -> T) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if onPaper {
                switch line.id {
                case .profiles:
                    ProfileMark(name: browser.profile.name, size: 36)
                case .manageSpaces:
                    SpaceMark(space: browser.space, size: 36)
                default:
                    Image(systemName: line.icon).frame(width: 36).accessibilityHidden(true)
                }
            } else {
                SettingIcon(symbol: line.icon)
            }
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(line.title).font(.body.weight(.medium))
                        if line.more != nil {
                            Button {
                                withAnimation(Motion.quick) { expanded.toggle() }
                            } label: {
                                Image(systemName: expanded ? "info.circle.fill" : "info.circle")
                                    .font(.footnote).foregroundStyle(Palette.ink.opacity(0.68))
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                                    .padding(-7)
                            }
                            .accessibilityLabel((expanded ? "Less about " : "More about ") + line.title)
                        }
                    }
                    Text(detail).font(.footnote).foregroundStyle(Palette.ink.opacity(0.68))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing()
            }
        }
        .contentShape(Rectangle())
    }

    private func toggle(_ value: Binding<Bool>, _ id: String? = nil) -> some View {
        Toggle(line.title, isOn: value).labelsHidden()
            .accessibilityIdentifier(id ?? line.id.rawValue)
    }

    private func choice<T: CaseIterable & Hashable & RawRepresentable>(_ selection: Binding<T>) -> some View where T.RawValue == String {
        Picker(line.title, selection: selection) {
            ForEach(Array(T.allCases), id: \.self) { option in Text(option.rawValue).tag(option) }
        }
        .labelsHidden().tint(Palette.ink).accessibilityIdentifier(line.id.rawValue)
    }

    @ViewBuilder private var control: some View {
        switch line.id {
        case .sync:
            if let sync = browser.sync {
                toggle(Binding(get: { settings.syncs }, set: { $0 ? sync.turnOn() : sync.turnOff() }))
            }
        case .handoff: toggle($settings.handsOff)
        case .theme: choice($settings.phone.theme)
        case .darkPages: toggle($settings.phone.darkPages)
        case .reload: toggle($settings.phone.showReload)
        case .collapse: toggle($settings.phone.collapseBar)
        case .placement: choice($settings.phone.placement)
        case .lifetime: choice($settings.phone.lifetime)
        case .lock:
            toggle(Binding(get: { settings.phone.lockPrivate }, set: {
                if $0 { settings.phone.closePrivate = false }
                settings.phone.lockPrivate = $0
            }))
        case .close:
            toggle(Binding(get: { settings.phone.closePrivate }, set: {
                if $0 { settings.phone.lockPrivate = false }
                settings.phone.closePrivate = $0
            }))
        case .suggestions: toggle($settings.suggestions)
        case .swipe: toggle($settings.phone.swipeAnywhere)
        case .size:
            Picker(line.title, selection: $settings.phone.textSize) {
                ForEach(SiteOptions.sizes, id: \.self) { Text("\($0)%").tag($0) }
            }
            .labelsHidden().tint(Palette.ink)
        case .desktop: toggle($settings.phone.desktop)
        case .twins: toggle($settings.readsTwins, "reads-twins")
        case .spaces:
            Toggle("Spaces", isOn: $settings.usesSpaces).toggleStyle(SpaceSwitch())
                .accessibilityIdentifier("uses-spaces")
        case .external:
            Picker(line.title, selection: $settings.phone.externalSpace) {
                Text("Current").tag(nil as UUID?)
                ForEach(browser.siblings, id: \.library.profile.id) { owner in
                    ForEach(owner.spaces) { space in
                        Text(browser.siblings.count > 1 ? "\(owner.profile.name) › \(space.name)" : space.name)
                            .tag(Optional(space.id))
                    }
                }
            }
            .labelsHidden().tint(Palette.ink)
        case .blocks: toggle($settings.blocks)
        case .camera: choice($settings.phone.camera)
        case .microphone: choice($settings.phone.microphone)
        case .pictures: toggle($settings.phone.sharePictures)
        case .version:
            let info = Bundle.main.infoDictionary
            let version = info?["CFBundleShortVersionString"] as? String ?? ""
            let build = info?["CFBundleVersion"] as? String ?? ""
            Text("\(version) (\(build))").font(.footnote.monospacedDigit()).foregroundStyle(Palette.ink.opacity(0.68))
        default: EmptyView()
        }
    }
}
