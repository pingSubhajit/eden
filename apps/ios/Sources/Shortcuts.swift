import EdenCore
import SwiftUI
import UIKit

/// Home Screen actions arrive either with the new scene or in the one
/// already running. Keep the request until the browser can take it.
enum HomeAction: String, CaseIterable {
    case newTab, newPrivateTab, search

    var item: UIApplicationShortcutItem {
        let title: String
        let icon: String
        switch self {
        case .newTab: (title, icon) = ("New Tab", "plus")
        case .newPrivateTab: (title, icon) = ("New Private Tab", "eye.slash")
        case .search: (title, icon) = ("Search", "magnifyingglass")
        }
        return UIApplicationShortcutItem(type: rawValue, localizedTitle: title, localizedSubtitle: nil,
                                         icon: UIApplicationShortcutIcon(systemImageName: icon), userInfo: nil)
    }
}

final class BrowserScene: NSObject, UIWindowSceneDelegate {
    private var privacyScreen: UIView?

    // iOS can take the app-switcher snapshot before SwiftUI has replaced
    // the page. Cover the whole window, including any presented sheet.
    func sceneWillResignActive(_ scene: UIScene) {
        guard let window = (scene as? UIWindowScene)?.keyWindow, let browser = AppDelegate.browser,
              browser.settings.phone.lockPrivate || browser.settings.phone.closePrivate,
              browser.active?.isPrivate == true || !browser.privateTabs.isEmpty else { return }
        privacyScreen?.removeFromSuperview()
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = UIColor(Palette.ground)
        window.addSubview(cover)
        privacyScreen = cover
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        privacyScreen?.removeFromSuperview()
        privacyScreen = nil
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let action = HomeAction(rawValue: shortcutItem.type), let browser = AppDelegate.browser else {
            completionHandler(false)
            return
        }
        browser.homeAction = action
        completionHandler(true)
    }
}

extension Browser {
    /// Explicit Home Screen choices have fixed meanings. The keyboard
    /// resolves New Tab against the room before asking for either one.
    func openLocation(_ action: HomeAction, privateRoom: Bool) {
        switch action {
        case .newTab: newTab()
        case .newPrivateTab: newTab(private: true)
        case .search:
            if active?.isPrivate != privateRoom { newTab(private: privateRoom) }
        }
    }

    func reopenLast(privateRoom: Bool = false) {
        if let action = toasts.current?.action, action.identifier == "reopen-tab" {
            // A deck swipe restores the card without selecting it. Select
            // that new card before the keyboard takes us out of the deck.
            let existing = Set(tabs.map(\.id))
            toasts.dismiss()
            action.perform()
            if let restored = tabs.last(where: { !existing.contains($0.id) }) { select(restored) }
            return
        }
        guard !privateRoom, active?.isPrivate != true else { return }
        reopenClosedTab()
    }

    /// Follow the sidebar, counting a folder's tabs where it stands.
    private func shortcutTabs(privateRoom: Bool?) -> [Tab] {
        let row = privateRoom ?? (active?.isPrivate == true) ? privateTabs : columnTabs(in: spaceID)
        guard splitRoom != nil else { return row }
        // Tabs shown together are one stop: the one in front, or else the
        // one last touched.
        var seen: [TabSplit] = []
        return row.compactMap { tab in
            guard let split = split(of: tab) else { return tab }
            guard !seen.contains(split) else { return nil }
            seen.append(split)
            let front = activeID.flatMap { split.contains($0) ? $0 : nil } ?? split.focused
            return row.first { $0.id == front } ?? tab
        }
    }

    func selectNumber(_ number: Int, privateRoom: Bool? = nil) {
        let row = shortcutTabs(privateRoom: privateRoom)
        let index = number == 9 ? row.count - 1 : number - 1
        if row.indices.contains(index) { pick(row[index]) }
    }

    func nextTab(privateRoom: Bool? = nil) { stepTab(1, privateRoom: privateRoom) }

    /// The next tab along, or the one before, round from either end.
    func stepTab(_ step: Int, privateRoom: Bool? = nil) {
        let row = shortcutTabs(privateRoom: privateRoom)
        guard !row.isEmpty else { return }
        let index = row.firstIndex(where: { $0.id == activeID }) ?? (step > 0 ? -1 : row.count)
        select(row[(index + step + row.count) % row.count])
    }
}

/// The focused window supplies its own field, sheets and sidebar to the
/// menu bar. A locked window and Welcome have no browser commands.
private extension FocusedValues {
    @Entry var browserKeys: BrowserKeys?
}

struct BrowserCommands: Commands {
    @FocusedValue(\.browserKeys) private var keys

    var body: some Commands {
        // iPadOS already assigns Command-comma to its Settings item.
        CommandGroup(replacing: .appSettings) {
            if let keys { Button("Settings…") { keys.show(.settings) }.keyboardShortcut(",") }
        }
        CommandGroup(replacing: .newItem) {
            if let keys {
                keys.file
                Divider()
                keys.pageButton(.share)
            }
        }
        CommandGroup(after: .pasteboard) {
            if let keys {
                keys.pageButton(.copyLink).keyboardShortcut("c", modifiers: [.command, .shift])
                keys.pageButton(.find).keyboardShortcut("f")
            }
        }
        CommandGroup(after: .toolbar) {
            if let keys { keys.view }
        }
        CommandMenu("Tabs") {
            if let keys { keys.tabs }
        }
        if let keys, keys.browser.settings.usesSpaces {
            CommandMenu("Spaces") {
                keys.spaces
                Divider()
                Button("New Space…") { keys.show(.newSpace) }
                Button("Manage Spaces…") { keys.show(.spaces) }
            }
        }
        CommandMenu("History") {
            if let keys { keys.history }
        }
    }
}

struct BrowserKeys: ViewModifier {
    let browser: Browser
    let typing: Typing
    let sheet: Binding<BrowserSheet?>
    var column: ColumnState? = nil
    var sidebarSpace: ((BrowserSheet) -> Void)? = nil
    var editingSpace = false
    var deckPrivate: Bool? = nil
    /// Puts the iPad's column away, or back.
    var toggleColumn: (() -> Void)? = nil
    let prepare: () -> Void

    private var privateRoom: Bool { deckPrivate ?? (browser.active?.isPrivate == true) }

    /// The tab a shortcut is for. Each one asks as its key is pressed: the
    /// system can run the shortcut as it was set up for the tab before, for
    /// a moment after another comes to the front.
    private var front: Tab? {
        guard let tab = browser.active, tab.isPrivate == privateRoom else { return nil }
        return tab
    }

    private func take(_ action: HomeAction) {
        let room = privateRoom
        prepare()
        typing.cancel()
        browser.openLocation(action, privateRoom: room)
        typing.start(over: browser.active)
    }

    private func step(_ step: Int) {
        typing.cancel()
        browser.stepTab(step, privateRoom: privateRoom)
        prepare()
    }

    private var available: Bool {
        !editingSpace && column?.showingSpaces != true && !browser.privateLocked && browser.peek == nil && browser.picking == nil && sheet.wrappedValue == nil
            && column?.renaming == nil && column?.asking == nil && column?.askingGroup == nil
    }

    fileprivate func show(_ which: BrowserSheet) {
        if let sidebarSpace, which == .spaces || which == .newSpace {
            typing.cancel()
            sidebarSpace(which)
            return
        }
        prepare()
        typing.cancel()
        sheet.wrappedValue = which
    }

    private var page: PageActions? {
        front.map { PageActions(browser: browser, tab: $0, show: show) }
    }

    @ViewBuilder fileprivate func pageButton(_ action: PageAction) -> some View {
        if let actions = page {
            Button(actions.title(action)) {
                guard available, let page, page.isEnabled(action) else { return }
                prepare()
                typing.cancel()
                page.perform(action)
            }
            .disabled(!actions.isEnabled(action))
        }
    }

    @ViewBuilder private var newTabs: some View {
        Button("New Tab") { take(privateRoom ? .newPrivateTab : .newTab) }.keyboardShortcut("t")
        Button("New Private Tab") { take(.newPrivateTab) }.keyboardShortcut("n", modifiers: [.command, .shift])
    }

    @ViewBuilder fileprivate var file: some View {
        newTabs
        Button("Open Address…") { take(.search) }.keyboardShortcut("l")
        Divider()
        ReopenButton(browser: browser, toasts: browser.toasts, privateRoom: privateRoom, reopen: reopen)
        if let column, column.selecting {
            Button("Close Selected Tabs") { column.closeSelection(in: browser) }.keyboardShortcut("w")
        } else {
            pageButton(.closeTab).keyboardShortcut("w")
        }
    }

    private func reopen() {
        typing.cancel()
        browser.reopenLast(privateRoom: privateRoom)
        prepare()
    }

    @ViewBuilder fileprivate var view: some View {
        if let toggleColumn {
            Button(browser.settings.phone.columnHidden ? "Show Sidebar" : "Hide Sidebar", action: toggleColumn)
                .keyboardShortcut("s")
            Divider()
        }
        Button("Reload Page") { front?.reload() }.keyboardShortcut("r")
            .disabled(front?.url == nil)
        if front?.isLoading == true {
            Button("Stop Loading") { front?.stop() }
        }
        pageButton(.reading).keyboardShortcut("r", modifiers: [.command, .shift])
        if let page, let host = page.page?.host()?.lowercased() {
            SiteControls(tab: page.tab, host: host)
                .environment(\.horizontalSizeClass, .regular)
        }
        Divider()
        pageButton(.hideElements)
        if page?.tools.contains(.hiddenHere) == true { pageButton(.hiddenHere) }
    }

    private var pin: some View {
        let tab = front, kind = tab.map(browser.pinKind) ?? "Tab", pins = tab.map(browser.shownPins(with:)) ?? []
        return Button(pins.isEmpty ? "Pin \(kind)" : "Unpin \(kind)") {
            // What it says, or nothing: a sync can pin or unpin the tab
            // while the menu is open.
            guard let tab, tab === front else { return }
            if !pins.isEmpty { browser.unpin(pins) } else if browser.canPin(tab) { browser.pin(tab) }
        }
        .keyboardShortcut("d")
        .disabled(page?.isEnabled(.pin) != true)
    }

    /// Nothing where one page is all the window has room for.
    @ViewBuilder private var splitKeys: some View {
        if browser.splitRoom != nil, let column {
            let picked = column.selection(in: browser)
            Button(picked.count > 1 ? "Open \(picked.count) Tabs in Split View"
                   : browser.activeSplit == nil ? "Split Current Page" : "Separate Pages") {
                let picked = column.selection(in: browser)
                prepare()
                typing.cancel()
                if picked.count > 1 {
                    browser.openTogether(picked)
                    column.finishSelecting()
                } else if let split = browser.activeSplit {
                    browser.separate(split)
                } else {
                    browser.splitWithNewPage()
                }
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(picked.count > 1 ? !browser.canOpenTogether(picked)
                      : browser.activeSplit == nil && front.map(browser.hasRoomBeside) != true)
            if browser.activeSplit != nil, let tab = front {
                Button("Previous Page in Split View") { browser.stepPage(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: .control)
                Button("Next Page in Split View") { browser.stepPage(1) }
                    .keyboardShortcut(.rightArrow, modifiers: .control)
                Menu("Split View") { TabActionItems(actions: browser.splitActions(for: tab)) }
            }
            Divider()
        }
    }

    @ViewBuilder private var neighbours: some View {
        Button("Next Tab") { step(1) }.keyboardShortcut("]", modifiers: [.command, .shift])
        Button("Previous Tab") { step(-1) }.keyboardShortcut("[", modifiers: [.command, .shift])
    }

    @ViewBuilder fileprivate var tabs: some View {
        pageButton(.back).keyboardShortcut("[")
        pageButton(.forward).keyboardShortcut("]")
        Divider()
        neighbours
        Divider()
        splitKeys
        pin
        if let tab = front, page?.page != nil {
            if let column, tab.pin != nil {
                Menu("Pinned Page") {
                    PinActions(browser: browser, tab: tab, asking: Bindable(column).asking)
                }
            }
            if let column, tab.pin == nil {
                Button("Rename Tab…") {
                    guard let tab = front, tab.pin == nil else { return }
                    prepare()
                    typing.cancel()
                    column.renaming = tab
                }
            }
            Button("Duplicate Tab") {
                guard let tab = front, let url = Continuity.page(tab.url) else { return }
                browser.newTab(url: url, private: tab.isPrivate, select: false, after: tab)
            }
            if let muted = tab.mediaMuted {
                Button(muted ? "Unmute Tab" : "Mute Tab") { front?.toggleMuted() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
            }
            if tab.pin == nil {
                if let column, !tab.isPrivate {
                    TabActionItems(actions: [browser.moveToGroup(tab, asking: Bindable(column).askingGroup)])
                }
                TabActionItems(actions: browser.destinations(for: tab))
                let neighbours = browser.neighbourActions(for: tab)
                if !neighbours.isEmpty {
                    Divider()
                    TabActionItems(actions: neighbours)
                }
            }
        }
    }

    @ViewBuilder fileprivate var spaces: some View {
        let choices = UIDevice.current.userInterfaceIdiom == .pad ? browser.switchableSpaces : Array(browser.switchableSpaces.prefix(9))
        ForEach(Array(choices.enumerated()), id: \.element.id) { index, space in
            Button(space.name) {
                typing.cancel()
                browser.selectSpace(space)
                prepare()
            }
            .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control) : nil)
        }
    }

    @ViewBuilder fileprivate var history: some View {
        Button("Show History") {
            prepare()
            typing.cancel()
            browser.showHistory()
        }.keyboardShortcut("y")
        Button("Downloads…") { show(.downloads) }.keyboardShortcut("j", modifiers: [.command, .shift])
        if !privateRoom, browser.active?.isPrivate != true, let closed = browser.closedHere[browser.spaceID], !closed.isEmpty {
            Menu("Recently Closed") {
                ForEach(closed.reversed(), id: \.url) { entry in
                    Button(entry.nickname ?? (entry.title.isEmpty ? entry.url : entry.title)) {
                        guard !privateRoom, entry.space == browser.spaceID, let url = URL(string: entry.url) else { return }
                        typing.cancel()
                        browser.select(browser.reopenRecent(url))
                        prepare()
                    }
                }
            }
        }
    }

    func body(content: Content) -> some View {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        content
            .onChange(of: browser.homeAction, initial: true) { _, action in
                guard let action else { return }
                browser.homeAction = nil
                take(action)
            }
            .onChange(of: browser.activeID) { typing.checkTab(in: browser) }
            .onChange(of: typing.requestedSheet) { _, requested in
                guard let requested else { return }
                typing.requestedSheet = nil
                show(requested)
            }
            .focusedSceneValue(\.browserKeys, pad && available ? self : nil)
            .background {
                if browser.peek == nil && browser.picking == nil && (!pad || available) {
                    VStack {
                        if !pad { phoneKeys }
                        // Alternate keys and numbered jumps need no extra menu rows.
                        Button("Next Tab") { step(1) }.keyboardShortcut(.tab, modifiers: .control)
                        Button("Previous Tab") { step(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
                        ForEach(1...9, id: \.self) { number in
                            Button(number == 9 ? "Last Tab" : "Tab \(number)") {
                                typing.cancel()
                                browser.selectNumber(number, privateRoom: privateRoom)
                                prepare()
                            }.keyboardShortcut(KeyEquivalent(Character(String(number))))
                        }
                    }
                    .frame(width: 0, height: 0)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    @ViewBuilder private var phoneKeys: some View {
        newTabs
        Button("Close Tab") {
            guard let tab = front else { return }
            prepare()
            typing.cancel()
            browser.closeWithUndo(tab)
        }.keyboardShortcut("w")
        Button("Reopen Closed Tab", action: reopen).keyboardShortcut("t", modifiers: [.command, .shift])
        Button("Open Location") { take(.search) }.keyboardShortcut("l")
        if front != nil {
            Button("Reload") { front?.reload() }.keyboardShortcut("r")
            Button("Back") { front?.goBack() }.keyboardShortcut("[")
            Button("Forward") { front?.goForward() }.keyboardShortcut("]")
            Button("Find on Page") {
                guard let tab = front else { return }
                prepare()
                typing.cancel()
                tab.find()
            }.keyboardShortcut("f")
            pin
        }
        neighbours
        if browser.settings.usesSpaces { spaces }
    }
}

private struct ReopenButton: View {
    let browser: Browser
    @ObservedObject var toasts: Toasts
    let privateRoom: Bool
    let reopen: () -> Void

    var body: some View {
        let undo = toasts.current?.action?.identifier == "reopen-tab"
        Button("Reopen Closed Tab", action: reopen)
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(!undo && (privateRoom || !browser.canReopenClosedTab))
    }
}
