import EdenCore
import SwiftUI

struct SettingsSheet: View {
    @Bindable var settings: Settings
    let browser: Browser
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var finding: Bool

    var body: some View {
        NavigationStack {
            page(nil)
                .navigationDestination(for: SettingsPage.self) { section in page(section) }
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
        .onChange(of: settings.usesSpaces) { _, enabled in
            if !enabled { browser.leaveSpaces() }
            browser.pinsChanged()
        }
    }

    private func applyPageStyles() {
        for tab in browser.tabs where tab.isBuilt { tab.applyPageStyle() }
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
                            Text(item.page.title).font(.body.weight(.medium))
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
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.openURL) private var openURL
    @State private var expanded = false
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
            case .manageSpaces, .welcome, .defaultBrowser, .report:
                Button(action: open) {
                    layout {
                        if line.id == .manageSpaces || line.id == .welcome { Chevron() }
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
        .sheet(isPresented: $showingSpaces) { SpacesSheet(browser: browser) }
        .fullScreenCover(isPresented: $showingWelcome) { Welcome(browser: browser, replay: true) { showingWelcome = false } }
    }

    private func open() {
        switch line.id {
        case .manageSpaces: showingSpaces = true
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
            return folder.isEmpty ? "On My iPhone › Eden › Downloads" : "Downloads › " + folder
        case .pins: return "Rows and squares in " + browser.space.name
        case .external where !settings.usesSpaces: return "Turn on Spaces to choose."
        default: return line.detail
        }
    }

    private func layout<T: View>(@ViewBuilder trailing: () -> T) -> some View {
        HStack(alignment: .center, spacing: 12) {
            SettingIcon(symbol: line.icon)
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
        case .spaces: toggle($settings.usesSpaces, "uses-spaces")
        case .external:
            Picker(line.title, selection: $settings.phone.externalSpace) {
                Text("Current").tag(nil as UUID?)
                ForEach(browser.spaces) { space in Text(space.name).tag(Optional(space.id)) }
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
