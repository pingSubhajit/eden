import EdenCore
import SwiftUI
import WebKit

struct SettingDetail: View {
    let setting: PhoneSetting
    let browser: Browser
    @Bindable var settings: Settings
    @State private var field = ""
    @State private var keyword = ""
    @State private var template = ""
    @State private var problem: String?
    @State private var asking: PinAsk?
    @State private var range: HistoryRange?
    @State private var confirm = false
    @ObservedObject private var shield = Shield.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch setting {
            case .engine: engines
            case .shortcuts: shortcuts
            case .downloads: downloads
            case .pins: pins
            case .exceptions: exceptions
            case .filters: FilterSettings()
            case .history: history
            case .data, .cookies:
                WebsiteData(browser: browser, all: setting == .cookies)
                    .id(browser.space.storeKey(profileHome: browser.library.profile.home))
            case .privacy: privacy
            default: EmptyView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .tint(Palette.ink)
    }

    private var engines: some View {
        List {
            Section("Search with") {
                ForEach(Engine.allCases.filter { $0 != .custom }) { engine in
                    Button {
                        settings.engine = engine
                    } label: {
                        HStack {
                            Text(engine.title)
                            Spacer()
                            if settings.engine == engine { Image(systemName: "checkmark") }
                        }
                    }
                    .accessibilityAddTraits(settings.engine == engine ? .isSelected : [])
                }
            }
            Section {
                TextField("https://example.com/search?q=%s", text: $field)
                    .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .accessibilityLabel("Custom search address").accessibilityIdentifier("custom-url")
                Button {
                    settings.customEngine = Engine.written(field)
                    settings.engine = .custom
                } label: {
                    HStack {
                        Text("Use custom engine")
                        Spacer()
                        if settings.engine == .custom && settings.customEngine == Engine.written(field) {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .disabled(!Engine.accepts(Engine.written(field)))
            } header: {
                Text("Custom")
            } footer: {
                Text("Use %s where your search words go. Custom engines do not receive suggestions as you type.")
            }
            Section {
                Picker("Shift-Return searches with", selection: $settings.phone.shiftEngine) {
                    Text("Off").tag(String?.none)
                    ForEach(Engine.allCases.filter { $0 != .custom || Engine.accepts(settings.customEngine) }) { engine in
                        Text(engine.title).tag(Optional(engine.rawValue))
                    }
                }
            }
        }
        .onAppear { field = settings.customEngine }
        .navigationTitle("Search engine")
    }

    private var shortcuts: some View {
        List {
            Section("Your shortcuts") {
                ForEach(settings.keywords) { key in
                    LabeledContent(key.keyword, value: key.name)
                }
                .onDelete { settings.keywords.remove(atOffsets: $0) }
                TextField("Keyword", text: $keyword)
                TextField("https://example.com/search?q=%s", text: $template).keyboardType(.URL)
                let word = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                let address = Engine.written(template)
                let problem = Keyword.problem(word: word, template: address, among: settings.keywords)
                if let problem, !keyword.isEmpty, !template.isEmpty {
                    Text(problem).font(.footnote).foregroundStyle(Palette.muted)
                }
                Button("Add shortcut") {
                    settings.keywords.append(Keyword(keyword: word, template: address))
                    keyword = ""
                    template = ""
                }
                .disabled(problem != nil)
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            Section {
                ForEach(SearchSite.builtIn) { site in
                    Toggle(isOn: Binding(get: { !settings.phone.hiddenSites.contains(site.host) }, set: { on in
                        if on { settings.phone.hiddenSites.remove(site.host) }
                        else { settings.phone.hiddenSites.insert(site.host) }
                    })) {
                        VStack(alignment: .leading) {
                            Text(site.name)
                            Text(([site.host] + site.aliases).joined(separator: " · "))
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                }
            } footer: {
                Text("Type the start of a site’s name and tap its shortcut to search there.")
            }
        }
        .navigationTitle("Site search shortcuts")
    }

    private var downloads: some View {
        let folder = field.trimmingCharacters(in: .whitespacesAndNewlines)
        return List {
            Section {
                TextField("Folder name (optional)", text: $field)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                Button("Save location") {
                    do {
                        _ = try browser.downloads.destination(folder)
                        settings.phone.downloadFolder = folder
                        dismiss()
                    } catch {
                        problem = error.localizedDescription
                    }
                }
                .disabled(!folder.isEmpty && !Downloads.validFolder(folder))
                if let problem { Text(problem).foregroundStyle(.red) }
            } header: {
                Text(Downloads.place)
            } footer: {
                Text("Name a folder inside Downloads or leave it blank to use Downloads itself. Existing files stay in place. Private downloads stay with their tab.")
            }
        }
        .onAppear { field = settings.phone.downloadFolder }
        .navigationTitle("Downloads")
    }

    private var pins: some View {
        List {
            Section(browser.space.name) {
                ForEach(browser.pinPlaces) { place in
                    switch place {
                    case .pin(let pin): pinMenu(pin)
                    case .folder(let folder, let rows):
                        HStack {
                            Label(folder.name, systemImage: "folder")
                            Spacer()
                            Menu {
                                FolderActions(browser: browser, folder: folder, asking: $asking)
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Edit " + folder.name)
                        }
                        ForEach(rows) { pin in pinMenu(pin).padding(.leading, 26) }
                    }
                }
            }
        }
        .overlay {
            if browser.pinPlaces.isEmpty {
                ContentUnavailableView("No pins", systemImage: "pin",
                                       description: Text("Pin a page from its page menu."))
            }
        }
        .pinQuestions($asking, browser: browser)
        .navigationTitle("Manage pins")
    }

    private func pinMenu(_ pin: ShownPin) -> some View {
        Menu {
            PinActions(browser: browser, tab: pin.tab, asking: $asking)
        } label: {
            HStack(spacing: 12) {
                PinMark(pin: pin, size: 28)
                VStack(alignment: .leading) {
                    Text(pin.def.label).lineLimit(2)
                    Text(pin.def.listed == true ? "Row" : "Square")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                Spacer()
                Image(systemName: "ellipsis")
            }
            .frame(minHeight: 44)
        }
    }

    private var host: String? {
        Shield.normalizedHost(field).flatMap { shield.paused.contains($0) ? nil : $0 }
    }

    private var exceptions: some View {
        List {
            Section {
                TextField("example.com", text: $field)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .accessibilityIdentifier("exception-site")
                Button("Add exception") {
                    if let host { shield.pause(host, true); field = "" }
                }
                .disabled(host == nil)
            } footer: {
                Text("Blocking stays off for these sites and their subdomains. Reload an open page for the change to take effect.")
            }
            Section("Allowed sites") {
                ForEach(shield.paused.sorted(), id: \.self) { name in
                    HStack {
                        Text(name)
                        Spacer()
                        Button("Remove") { shield.pause(name, false) }
                            .accessibilityLabel("Remove exception for \(name)")
                    }
                }
            }
        }
        .navigationTitle("Blocking exceptions")
    }

    private var history: some View {
        List {
            Section {
                ForEach(HistoryRange.allCases, id: \.self) { item in
                    Button(item.rawValue) {
                        range = item
                        confirm = true
                    }
                }
            } footer: {
                Text("Removes visits in this period across synced devices and recent closures on this \(DeviceTabs.Kind.here.name). Open tabs and pins stay.")
            }
        }
        .confirmationDialog("Clear history?", isPresented: $confirm, titleVisibility: .visible, presenting: range) { value in
            Button("Clear \(value.rawValue)", role: .destructive) {
                browser.clearHistory(since: value.cutoff)
                dismiss()
            }
        }
        .navigationTitle("Clear history")
    }

    private var privacy: some View {
        List {
            Section("On this \(DeviceTabs.Kind.here.name)") {
                Text("Eden keeps history, sign-ins and page previews on this device. Spaces can keep separate sign-ins. Spaces that share sign-ins also share website data.")
                Text("Private tabs use temporary website storage. Eden leaves them out of history, Handoff and sync. Their downloads disappear when their tab closes.")
            }
            Section("Other devices") {
                Text("With sync on, tabs, pins, history and some settings go to your private iCloud database. You can turn off tab preview sync separately.")
                Text("Eden may visit a public page from another device to make a local preview, without your sign-in.")
            }
            Section("Searching") {
                Text("A search goes to the engine you choose. Suggestions start on. While they’re on, supported engines also receive search words as you type in ordinary tabs.")
            }
        }
        .navigationTitle("Privacy information")
    }
}

enum HistoryRange: String, CaseIterable {
    case hour = "Last hour", day = "Today", week = "Last seven days", all = "All history"
    var cutoff: Date? {
        switch self {
        case .hour: return Date().addingTimeInterval(-3600)
        case .day: return Calendar.current.startOfDay(for: Date())
        case .week: return Date().addingTimeInterval(-7 * 86400)
        case .all: return nil
        }
    }
}

private struct WebsiteData: View {
    let browser: Browser
    let all: Bool
    @State private var records: [WKWebsiteDataRecord] = []
    @State private var target: WKWebsiteDataRecord?
    @State private var asking = false
    @State private var working = true
    @State private var message: String?

    var body: some View {
        let store = browser.store(for: .space(browser.spaceID))
        let key = browser.space.storeKey(profileHome: browser.library.profile.home)
        let names = browser.spaces.filter { $0.storeKey(profileHome: browser.library.profile.home) == key }.map(\.name)
        List {
            Section {
                if working { ProgressView() }
                else if all {
                    Button("Clear cookies and cache", role: .destructive) { asking = true }
                } else if records.isEmpty {
                    Text("No stored website data").foregroundStyle(Palette.muted)
                } else {
                    ForEach(records, id: \.displayName) { record in
                        Button {
                            target = record
                            asking = true
                        } label: {
                            HStack {
                                Text(record.displayName)
                                Spacer()
                                Image(systemName: "trash").foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
            } header: {
                Text(names.joined(separator: ", "))
            } footer: {
                Text("Sites can sign you out in every space listed here. Open pages may save new data.")
            }
            if let message { Text(message) }
        }
        .task(id: browser.spaceID) {
            if !all { await load(store) }
            working = false
        }
        .confirmationDialog(target.map { "Remove data for \($0.displayName)?" } ?? "Clear cookies and cache?",
                            isPresented: $asking, titleVisibility: .visible) {
            Button("Clear data", role: .destructive) {
                guard browser.space.storeKey(profileHome: browser.library.profile.home) == key else { return }
                let record = target
                working = true
                Task {
                    let ok = await Self.clear(record, in: store)
                    if !all { await load(store) }
                    working = false
                    message = ok ? "Data cleared." : "Some saved sign-ins could not be removed."
                }
            }
        } message: {
            Text("This affects \(names.joined(separator: ", ")). You may lose unsaved work.")
        }
        .navigationTitle(all ? "Cookies and cache" : "Website data")
    }

    private func load(_ store: WKWebsiteDataStore) async {
        let data = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        if !Task.isCancelled { records = data.sorted { $0.displayName < $1.displayName } }
    }

    static func clear(_ record: WKWebsiteDataRecord?, in store: WKWebsiteDataStore) async -> Bool {
        let site = record?.displayName.lowercased()
        return await SessionCookies.shared.clearing(store, matching: { domain in
            guard let site else { return true }
            let name = domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            return name == site || name.hasSuffix("." + site)
        }) {
            if let record {
                await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: [record])
            } else {
                let types: Set<String> = [WKWebsiteDataTypeCookies, WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
                                          WKWebsiteDataTypeFetchCache]
                await store.removeData(ofTypes: types, modifiedSince: .distantPast)
            }
        }
    }
}

private struct FilterSettings: View {
    @ObservedObject private var custom = CustomFilters.shared
    @State private var draft = ""
    @State private var listURL = ""
    @FocusState private var editing: Bool

    private var newList: URL? {
        CustomFilters.subscriptionURL(listURL).flatMap { custom.lists.contains($0.absoluteString) ? nil : $0 }
    }

    var body: some View {
        List {
            Section {
                Toggle("Use my own filters", isOn: Binding(get: { custom.enabled }, set: custom.setEnabled))
                    .accessibilityIdentifier("use-custom-filters")
            } footer: {
                Text("Rules and subscriptions stay on this \(DeviceTabs.Kind.here.name). Turn on Block ads and trackers to use them.")
            }
            if custom.enabled {
                Section {
                    TextEditor(text: $draft)
                        .font(.system(.callout, design: .monospaced))
                        .focused($editing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 120)
                        .accessibilityLabel("My filters")
                        .accessibilityIdentifier("personal-filters")
                    Button("Save") {
                        editing = false
                        custom.save(draft)
                    }
                        .disabled(draft == custom.myFilters)
                        .accessibilityIdentifier("save-filters")
                } header: {
                    Text("My filters")
                } footer: {
                    Text("Enter one filter per line. Exceptions apply only to custom filters. To turn off all blocking for a site, use Blocking exceptions.")
                }

                subscriptions
                Section {
                    Button("Update now") { custom.updateNow() }
                        .disabled(custom.lists.isEmpty || custom.refreshing)
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(custom.summary)
                            .accessibilityIdentifier("filter-count")
                        if let status = custom.status { Text(status) }
                    }
                }
            }
        }
        .navigationTitle("Custom filters")
        .onAppear { draft = custom.myFilters }
        .onChange(of: custom.myFilters) { old, new in
            if draft == old { draft = new }
        }
    }

    private var subscriptions: some View {
        Section {
            TextField("https://example.com/filters.txt", text: $listURL)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityLabel("Filter list URL")
                .onSubmit(addList)
            Button("Add", action: addList).disabled(newList == nil)
            ForEach(custom.lists, id: \.self) { list in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: list).lineLimit(3)
                    if let status = custom.listStatus(list) {
                        Text(status).font(.footnote).foregroundStyle(Palette.muted)
                    }
                    Button("Remove") { custom.remove(list) }
                        .frame(minHeight: 44)
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove subscription \(list)")
                }
            }
        } header: {
            Text("Filter subscriptions")
        } footer: {
            Text("Add an HTTPS filter list URL. Lists update daily.")
        }
    }

    private func addList() {
        guard let url = newList else { return }
        custom.add(url)
        listURL = ""
    }
}
