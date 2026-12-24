import EdenCore
import SwiftUI
import UIKit
import WebKit

/// Something to do with the page in front, or with the app around it. The
/// iPhone's page menu lays them out as a panel and the iPad's More menu as a
/// system menu, both from PageActions, so the two offer the same things.
enum PageAction: Hashable, Identifiable {
    case back, forward, copyLink, reload
    case share, pin, find, reading
    case hideElements, hiddenHere
    case history, downloads, settings, closeTab

    var id: Self { self }
}

/// Which actions the page in front offers, what each is called and does.
@MainActor
struct PageActions {
    let browser: Browser
    let tab: Tab
    /// Sheets for Downloads, Settings and what is hidden.
    let show: (BrowserSheet) -> Void

    /// Under the address: the ways about the page, and two things done to
    /// it from where it is.
    static let address: [PageAction] = [.back, .forward, .copyLink, .reload]
    /// The four used most, as big tiles. No bookmarking: pins are how a
    /// page is kept (#8).
    static let tiles: [PageAction] = [.share, .pin, .find, .reading]
    /// The page's tools.
    var tools: [PageAction] { browser.veils(for: tab).isEmpty ? [.hideElements] : [.hideElements, .hiddenHere] }
    /// The app's own, apart from the page's.
    static let app: [PageAction] = [.history, .downloads, .settings, .closeTab]
    /// The same as a system menu's sections, on the iPad, whose bar has
    /// Back, Forward and Reload of its own.
    var menuSections: [[PageAction]] { [[.copyLink] + Self.tiles, tools, Self.app] }

    /// How an action is offered: most are done at once; a pin's opens its
    /// own menu, as on its tile in the tabs, for there is more to it than
    /// pinning.
    enum Kind {
        case button, pinMenu
    }

    func kind(_ action: PageAction) -> Kind {
        action == .pin && pinned ? .pinMenu : .button
    }

    /// The web page shown, if it is one: what is shared, copied or pinned.
    var page: URL? { Continuity.page(tab.url) }
    /// The tab is one of the pins, whose own menu the Pin tile opens.
    var pinned: Bool { browser.pinDef(of: tab) != nil }

    func title(_ action: PageAction) -> String {
        switch action {
        case .back: "Back"
        case .forward: "Forward"
        case .copyLink: "Copy Link"
        case .reload: tab.isLoading ? "Stop" : "Reload"
        case .share: "Share"
        case .pin: pinned ? "Pinned" : "Pin \(browser.pinKind(tab))"
        case .find: "Find on Page"
        case .reading: tab.isReading ? "Leave Reading Mode" : "Reading Mode"
        case .hideElements: "Hide Elements…"
        case .hiddenHere: "Hidden on This Site"
        case .history: "History"
        case .downloads: "Downloads"
        case .settings: "Settings"
        case .closeTab: pinned ? "Close Pin" : "Close Tab"
        }
    }

    /// What a tile says under its symbol, where the full title won't fit.
    func caption(_ action: PageAction) -> String {
        switch action {
        case .pin: pinned ? "Pinned" : "Pin"
        case .find: "Find"
        case .reading: "Reading"
        default: title(action)
        }
    }

    func symbol(_ action: PageAction) -> String {
        switch action {
        case .back: "chevron.backward"
        case .forward: "chevron.forward"
        case .copyLink: "doc.on.doc"
        case .reload: tab.isLoading ? "xmark" : "arrow.clockwise"
        case .share: "square.and.arrow.up"
        case .pin: pinned ? "pin.fill" : "pin"
        case .find: "text.magnifyingglass"
        case .reading: tab.isReading ? "doc.plaintext.fill" : "doc.plaintext"
        case .hideElements: "eye.slash"
        case .hiddenHere: "eye"
        case .history: "clock"
        case .downloads: "arrow.down.circle"
        case .settings: "gearshape"
        case .closeTab: "xmark"
        }
    }

    /// What the tests find each action by, on the iPhone and the iPad, kept
    /// as it was where the action was there before.
    func identifier(_ action: PageAction) -> String {
        switch action {
        case .back: "menu-back"
        case .forward: "menu-forward"
        case .copyLink: "copy-link"
        case .reload: "menu-reload"
        case .share: "share"
        case .pin: pinned ? "pin-menu" : "pin-tab"
        case .find: "find"
        case .reading: "reading-mode"
        case .hideElements: "hide-elements"
        case .hiddenHere: "hidden-here"
        case .history: "menu-history"
        case .downloads: "menu-downloads"
        case .settings: "menu-settings"
        case .closeTab: "close-tab"
        }
    }

    func isEnabled(_ action: PageAction) -> Bool {
        switch action {
        case .back: tab.canGoBack
        case .forward: tab.canGoForward
        case .copyLink, .share, .reading: page != nil
        case .find: tab.historyPage != nil || (page != nil && tab.isBuilt)
        case .reload: tab.url != nil
        case .pin: pinned || browser.canPin(tab)
        case .hideElements: tab.shown != nil
        case .hiddenHere, .history, .downloads, .settings, .closeTab: true
        }
    }

    /// Does it. A pin's own menu (`kind`) is drawn as the menu it opens, so
    /// it does nothing here.
    func perform(_ action: PageAction) {
        switch action {
        case .back: tab.goBack()
        case .forward: tab.goForward()
        case .copyLink: if let page { UIPasteboard.general.url = page }
        case .reload: if tab.isLoading { tab.stop() } else { tab.reload() }
        case .share: if let page { ShareSheet.present(page) }
        case .pin: if browser.canPin(tab) { browser.pin(tab) }
        case .find: tab.find()
        case .reading: browser.toggleReading(tab)
        case .hideElements: browser.startHiding(tab)
        case .hiddenHere: show(.hidden)
        case .history: browser.showHistory()
        case .downloads: show(.downloads)
        case .settings: show(.settings)
        case .closeTab: browser.closeWithUndo(tab)
        }
    }

    /// Back's or Forward's pages, nearest first: what holding it lists.
    func pages(_ action: PageAction) -> [WKBackForwardListItem] {
        switch action {
        case .back: tab.backList
        case .forward: tab.forwardList
        default: []
        }
    }
}

/// The iPhone's page menu, held up out of the pill: the address with its
/// ways about, four big tiles, the page's tools, then the app's own. One
/// pane of glass over enough of the ground that a vivid page doesn't read
/// through its words.
struct PageMenu: View {
    let actions: PageActions
    /// The address tapped: typing over it.
    let edit: () -> Void
    /// Closes the menu, once any of its actions has been picked.
    let done: () -> Void
    /// A question a pin asks, from the Pin tile's own menu: its name, a
    /// new folder's.
    @Binding var asking: PinAsk?

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.panel, style: .continuous) }

    var body: some View {
        // Whole where it fits; scrolling, the address first, where the text
        // is so large it doesn't.
        ViewThatFits(in: .vertical) {
            panel
            ScrollView { panel }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
        }
        .frame(maxWidth: Metrics.menuWidth)
        .clipShape(shape)
        .background(Palette.underGlass, in: shape)
        .glassEffect(.regular, in: shape)
        .padding(.horizontal, Metrics.menuInset)
        .chromeText()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-menu")
        // For Voice Control and Switch Control, which have no escape
        // gesture and can't reach the page behind to tap it away.
        .accessibilityAction(named: "Close Menu", done)
    }

    private var panel: some View {
        VStack(spacing: Metrics.menuPadding) {
            addressCard
            HStack(spacing: Metrics.menuPadding) {
                ForEach(PageActions.tiles) { tile($0) }
            }
            card {
                if let host = actions.page?.host()?.lowercased() {
                    SiteControls(tab: actions.tab, host: host, done: done)
                }
                rows(actions.tools)
            }
            card { rows(PageActions.app) }
        }
        .padding(Metrics.menuPadding)
    }

    // MARK: - the address

    /// The site, its icon and the page's title, a tap away from typing over
    /// it; under them Back, Forward, Copy Link and Reload.
    private var addressCard: some View {
        let tab = actions.tab
        return card {
            Button {
                Feel.tick.play()
                done()
                edit()
            } label: {
                HStack(spacing: 12) {
                    if let page = actions.page {
                        SiteMark(url: page, icon: SiteIcons.shared.icon(for: tab), size: Metrics.siteIcon)
                            // Its own view per site: kept, it showed the last
                            // site's icon a moment over the next one's name.
                            .id(page.host())
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Address.label(for: tab, empty: "New Tab"))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        if !tab.title.isEmpty {
                            Text(tab.title)
                                .font(.footnote)
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: Metrics.menuAddress)
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressed())
            .accessibilityHint("Edits the address")
            .accessibilityIdentifier("menu-address")
            Palette.hairline.frame(height: 1)
            HStack(spacing: 0) {
                ForEach(PageActions.address) { small($0) }
            }
        }
    }

    /// Back, Forward, Copy Link or Reload: a symbol across a quarter of the
    /// card. Back and Forward, held, list every page that way.
    private func small(_ action: PageAction) -> some View {
        let enabled = actions.isEnabled(action)
        let pages = actions.pages(action)
        return Button {
            pick(action)
        } label: {
            Image(systemName: actions.symbol(action))
                .font(.body.weight(.medium))
                .foregroundStyle(enabled ? Palette.ink : Palette.off)
                .frame(maxWidth: .infinity, minHeight: Metrics.menuButton)
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressed())
        .disabled(!enabled)
        .accessibilityLabel(actions.title(action))
        .accessibilityIdentifier(actions.identifier(action))
        .contextMenu {
            ForEach(pages, id: \.self) { page in
                Button(page.label) {
                    actions.tab.go(to: page)
                    done()
                }
            }
        }
    }

    // MARK: - the tiles

    @ViewBuilder private func tile(_ action: PageAction) -> some View {
        switch actions.kind(action) {
        case .pinMenu:
            // Every choice in the pin's own menu closes this one too.
            Menu {
                PinActions(browser: actions.browser, tab: actions.tab, asking: $asking, then: done)
            } label: {
                tileFace(action, enabled: true)
            }
            .buttonStyle(Pressed())
            .tileShape(label: actions.title(action), identifier: actions.identifier(action))
            .accessibilityHint("Shows the pin's actions")
        case .button:
            let enabled = actions.isEnabled(action)
            Button { pick(action) } label: { tileFace(action, enabled: enabled) }
                .buttonStyle(Pressed())
                .disabled(!enabled)
                .tileShape(label: actions.title(action), identifier: actions.identifier(action))
        }
    }

    /// A tile's symbol over its caption.
    private func tileFace(_ action: PageAction, enabled: Bool) -> some View {
        VStack(spacing: 7) {
            Image(systemName: actions.symbol(action))
                .font(.title3)
            Text(actions.caption(action))
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(enabled ? Palette.ink : Palette.off)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: Metrics.menuTile)
        .contentShape(Rectangle())
    }

    // MARK: - the rows

    /// A card's rows, a line between each, under the words.
    private func rows(_ list: [PageAction]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element) { index, action in
            if index > 0 {
                Palette.hairline.frame(height: 1).padding(.leading, Metrics.menuLineInset)
            }
            row(action)
        }
    }

    private func row(_ action: PageAction) -> some View {
        let enabled = actions.isEnabled(action)
        return Button {
            pick(action)
        } label: {
            HStack(spacing: Metrics.menuRowGap) {
                Image(systemName: actions.symbol(action))
                    .font(.callout)
                    .frame(width: Metrics.menuSymbol)
                Text(actions.title(action)).font(.callout)
                Spacer(minLength: 0)
            }
            .foregroundStyle(enabled ? Palette.ink : Palette.off)
            .padding(.horizontal, Metrics.menuRowInset)
            .frame(minHeight: Metrics.menuRow)
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressed())
        .disabled(!enabled)
        .accessibilityIdentifier(actions.identifier(action))
    }

    /// An action picked: felt, the menu put away, then done, so what it
    /// opens (a sheet, the find bar, the share sheet) comes up over the page
    /// rather than over the menu. Pinning is felt as a hold's opening is:
    /// something of the page kept.
    private func pick(_ action: PageAction) {
        (action == .pin ? Feel.nudge : Feel.tick).play()
        done()
        actions.perform(action)
    }

    /// A group of rows on the glass, a shade off it.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.panelCard, style: .continuous)
        return VStack(spacing: 0) { content() }
            .background(Palette.raised, in: shape)
            .clipShape(shape)
    }
}

private extension View {
    /// A tile's own card on the glass, named for VoiceOver and the tests.
    func tileShape(label: String, identifier: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
        return background(Palette.raised, in: shape)
            .clipShape(shape)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }
}

/// The system's share sheet for `url`, a page or a downloaded file, over
/// whatever the app shows: from the page menu, which closes as it opens.
/// The iPad's More menu shares through ShareLink instead, which knows where
/// to point its popover.
@MainActor
enum ShareSheet {
    static func present(_ url: URL) {
        guard let top = Presenter.top, let window = top.view.window else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = window
        sheet.popoverPresentationController?.sourceRect = CGRect(x: window.bounds.midX, y: window.bounds.maxY,
                                                                 width: 1, height: 1)
        top.present(sheet, animated: true)
    }
}

/// A row or a tile that greys while a finger is on it, as the Mac's rows do
/// under the pointer.
struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // A shade deeper than the card it is on, whatever the look.
            .background(configuration.isPressed ? Palette.selection : Color.clear)
    }
}

/// The iPad's More menu: the same actions as the iPhone's page menu, as a
/// system menu on its bar, and new tabs, for when the sidebar is hidden.
struct BrowserMenu: View {
    let browser: Browser
    let tab: Tab?
    @Binding var sheet: BrowserSheet?
    /// New Tab has a row of its own in sight, and needn't be here too.
    var besideNewTab = false
    /// Something was done that is to be seen or gone on with on the page.
    var onPage: () -> Void = {}
    /// A new tab, private when asked, with the field up to type in.
    let newTab: (_ private: Bool) -> Void
    /// All of it opens the menu, not its three dots alone.
    var size = CGSize(width: Metrics.bar, height: Metrics.bar)
    @State private var asking: PinAsk?

    var body: some View {
        Menu {
            Section {
                if !besideNewTab { Button("New Tab", systemImage: "plus.square") { newTab(false) } }
                Button("New Private Tab", systemImage: "eye.slash") { newTab(true) }
                if let tab, browser.split(of: tab) != nil, browser.splitRoom != nil {
                    Menu("Split View", systemImage: "rectangle.split.2x1") { TabActionItems(actions: browser.splitActions(for: tab)) }
                } else if let tab, browser.hasRoomBeside(tab) {
                    Button("Split Current Page", systemImage: "rectangle.split.2x1") { browser.splitWithNewPage() }
                        .accessibilityIdentifier("menu-split")
                }
            }
            if let tab {
                let actions = PageActions(browser: browser, tab: tab) { sheet = $0 }
                ForEach(Array(actions.menuSections.enumerated()), id: \.offset) { _, section in
                    Section {
                        if section == actions.tools, let host = actions.page?.host()?.lowercased() {
                            SiteControls(tab: tab, host: host)
                        }
                        ForEach(section) { item($0, actions) }
                    }
                }
            } else {
                Button("History", systemImage: "clock") { browser.showHistory() }
                Button("Downloads", systemImage: "arrow.down.circle") { sheet = .downloads }
                Button("Settings", systemImage: "gearshape") { sheet = .settings }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("menu")
        .pinQuestions($asking, browser: browser)
    }

    @ViewBuilder private func item(_ action: PageAction, _ actions: PageActions) -> some View {
        switch (action, actions.kind(action)) {
        case (_, .pinMenu):
            Menu(actions.title(action), systemImage: actions.symbol(action)) {
                PinActions(browser: browser, tab: actions.tab, asking: $asking)
            }
            .accessibilityIdentifier(actions.identifier(action))
        case (.share, .button):
            // ShareLink, which knows where to point its popover.
            if let page = actions.page {
                ShareLink(item: page) { Label(actions.title(action), systemImage: actions.symbol(action)) }
                    .accessibilityIdentifier(actions.identifier(action))
            } else {
                Button(actions.title(action), systemImage: actions.symbol(action)) {}
                    .disabled(true)
            }
        case (_, .button):
            Button(actions.title(action), systemImage: actions.symbol(action),
                   role: action == .closeTab ? .destructive : nil) {
                actions.perform(action)
                if [.find, .reading, .hideElements].contains(action) { onPage() }
            }
            .disabled(!actions.isEnabled(action))
            .accessibilityIdentifier(actions.identifier(action))
        }
    }
}

extension WKBackForwardListItem {
    /// What a page behind or ahead is called in a list of them: its title,
    /// or its address without one.
    var label: String {
        if let title, !title.isEmpty { return title }
        return Address.pretty(url)
    }
}

/// A site's icon, or its first letter on a square of the wash until the
/// icon has come (SiteIcons).
struct SiteMark: View {
    let url: URL
    let icon: UIImage?
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.greys) private var greys

    var body: some View {
        // Radius.icon at 28 points, and in proportion at every other size,
        // so a small icon isn't rounded to a pebble.
        let shape = RoundedRectangle(cornerRadius: size * Radius.icon / Metrics.siteIcon, style: .continuous)
        Group {
            if let icon {
                Image(uiImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .turnedOver(SiteIcons.shared.needsTurning(icon, dark: scheme == .dark))
            } else {
                Text(String(Address.pretty(url).prefix(1)).uppercased())
                    .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(greys.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(greys.letter)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}
