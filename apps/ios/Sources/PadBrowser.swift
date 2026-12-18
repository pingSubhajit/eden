import EdenCore
import SwiftUI

/// iPad: the tabs down a sidebar, as on the Mac, and the address field at
/// the top of the page, its suggestions dropping down under it.
struct PadBrowser: View {
    let browser: Browser
    @State private var renaming: Tab?
    @State private var typing = Typing()
    @FocusState private var focused: Bool
    @State private var sheet: BrowserSheet?
    @State private var columns = NavigationSplitViewVisibility.all
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
        } detail: {
            detail
        }
        .modifier(TabRename(tab: $renaming))
        .modifier(BrowserKeys(browser: browser, typing: typing) {
            browser.dropPeek()
            sheet = nil
        })
        .sheet(item: $sheet) { which in BrowserSheets(which: which, browser: browser) }
        .onChange(of: typing.editing) { _, editing in focused = editing }
        .onChange(of: focused) { _, now in
            if now { typing.focused() } else if typing.editing { typing.cancel() }
        }
    }

    private var sidebar: some View {
        List {
            if browser.settings.usesSpaces {
                Section { SpaceSwitcher(browser: browser) }
            }
            if browser.hasPinPlaces {
                Section("Pinned") {
                    PinTiles(browser: browser, container: "sidebar", size: .start)
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
            }
            Section("Tabs") {
                ForEach(browser.looseTabs) { row($0) }
            }
            if !browser.privateTabs.isEmpty {
                Section("Private") {
                    ForEach(browser.privateTabs) { row($0) }
                }
            }
            OtherDeviceSections(browser: browser)
        }
        .navigationTitle("Eden")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("New Tab", systemImage: "plus.square") { browser.newTab() }
                    Button("New Private Tab", systemImage: "eye.slash") { browser.newTab(private: true) }
                } label: {
                    Label("New Tab", systemImage: "plus")
                } primaryAction: {
                    browser.newTab()
                }
                .accessibilityIdentifier("new-tab")
            }
        }
    }

    private func row(_ tab: Tab) -> some View {
        Button { browser.select(tab) } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.isPrivate ? "eye.slash" : "globe").foregroundStyle(.secondary)
                Text(tab.displayTitle.isEmpty ? (tab.url.map(Address.pretty) ?? "New Tab") : tab.displayTitle)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if tab.putAway { Text("Closed").font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(tab.id == browser.activeID ? Palette.selection : nil)
        .swipeActions { Button("Close Tab", role: .destructive) { browser.closeWithUndo(tab) } }
        .contextMenu {
            let actions = browser.tabActions(tab, rename: { renaming = tab }, closeTab: { browser.closeWithUndo(tab) })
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
        .accessibilityIdentifier("tab-row")
    }

    private var detail: some View {
        let tab = browser.active
        return VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button("Back", systemImage: "chevron.backward") { tab?.goBack() }
                    .disabled(!(tab?.canGoBack ?? false))
                    .accessibilityIdentifier("back")
                Button("Forward", systemImage: "chevron.forward") { tab?.goForward() }
                    .disabled(!(tab?.canGoForward ?? false))
                    .accessibilityIdentifier("forward")
                Group {
                    if typing.editing {
                        HStack(spacing: 10) {
                            AddressEditor(typing: typing, focus: $focused) {
                                typing.submit(in: browser)
                            }
                            .background(.regularMaterial, in: Capsule())
                            Button("Cancel") { typing.cancel() }
                                .font(.body)
                                .labelStyle(.titleOnly)
                                .accessibilityIdentifier("cancel")
                        }
                    } else {
                        AddressPill(tab: tab) { typing.start(over: tab) }
                            .background(.regularMaterial, in: Capsule())
                    }
                }
                .frame(maxWidth: 640)
                if browser.downloads.busy {
                    Button { sheet = .downloads } label: {
                        Image(systemName: "arrow.down")
                            .frame(width: 44, height: 44)
                            .overlay { DownloadRing(downloads: browser.downloads) }
                    }
                    .accessibilityLabel("Downloads")
                    .accessibilityValue(browser.downloads.tenths.map { "Downloading, \($0 * 10) percent" } ?? "")
                }
                BrowserMenu(browser: browser, tab: tab, sheet: $sheet)
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            .environment(\.colorScheme, (tab?.isPrivate ?? false) ? .dark : colorScheme)
            .tint(Palette.ink)
            .chromeText()

            TabContent(browser: browser, tab: tab, searching: typing.searching)
                // Below the page, never over what is to be tapped.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if browser.picking != nil { HidingBar(browser: browser) }
                }
                .overlay(alignment: .top) {
                    if typing.editing {
                        let offers = typing.offers(in: browser)
                        if !offers.isEmpty {
                            SuggestionCard(browser: browser, typing: typing, offers: offers) {
                                typing.filling($0) != nil
                            } pick: {
                                typing.pick($0, in: browser)
                            } fill: {
                                typing.fill($0)
                            }
                            .frame(maxWidth: 640)
                            .padding(.top, 4)
                        }
                    }
                }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}
