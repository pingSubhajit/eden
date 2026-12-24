import EdenCore
import Observation
import SwiftUI

/// What is being typed in the address field, and where it goes: shared by
/// the iPhone's bar and the iPad's, which differ only in where they sit.
@Observable
final class Typing {
    var text = "" {
        didSet {
            if text != oldValue {
                chosen = nil
                suppressCompletion = text.count < oldValue.count && oldValue.hasPrefix(text)
            }
        }
    }
    var editing = false
    var requestedSheet: BrowserSheet?
    enum SidebarAction: Equatable { case toggle, rename(UUID), group(UUID) }
    var sidebarAction: SidebarAction?
    let hasSidebar: Bool

    init(hasSidebar: Bool = false) {
        self.hasSidebar = hasSidebar
    }

    private var draft: (words: String, until: Date, profile: UUID)?
    private var origin: UUID?
    private var composing: UUID?

    // A link, the keyboard or another window can replace a draft while
    // this field still has focus. Never carry a query into another tab.
    private func current(in browser: Browser) -> Bool {
        editing && !browser.privateLocked && (origin == nil || origin == browser.activeID)
    }

    func checkTab(in browser: Browser) {
        guard editing, !current(in: browser) else { return }
        text = ""
        cancel()
    }

    private var clipboard: Int?
    private var usedClipboard: Int?
    private var original = ""
    private var suppressCompletion = false
    /// The last of it went somewhere, and wasn't given up.
    private(set) var went = false
    /// The suggestion the arrow keys have come to, none until they move and
    /// again with each letter. Which one rather than how far down: the
    /// engine's come in above others already there.
    private var chosen: Suggestion.ID?
    private(set) var site: SearchSite?

    func suggestedSite(in browser: Browser) -> SearchSite? {
        guard current(in: browser), site == nil, !text.contains("."), !text.contains(":") else { return nil }
        let shy = browser.active?.isPrivate == true
        let match = SearchSite.match(text, learned: shy ? [] : browser.learnedSearches.sites,
                                     keywords: browser.settings.keywords) { sites in
            shy ? [:] : browser.history.visits(to: sites.map(\.host))
        }
        guard let match, !browser.settings.phone.hiddenSites.contains(match.host) else { return nil }
        return match
    }

    var searching: Bool { editing && (site != nil || !text.isEmpty) }

    func scope(to target: SearchSite) {
        site = target
        selection = nil
        text = ""
    }

    func removeScope() {
        site = nil
    }

    /// What is selected in the field: all of the address it starts with, so
    /// typing replaces it, as in Safari; a tap puts the cursor where it lands.
    var selection: TextSelection?

    /// Starts typing over the tab's address, or an empty field.
    func start(over tab: Tab?) {
        site = nil
        origin = tab?.id
        original = tab?.url.flatMap { Continuity.page($0) }.map(Address.editable) ?? ""
        composing = tab?.url == nil && tab?.isPrivate == false ? tab?.browser?.profile.id : nil
        text = original
        if let draft, draft.profile == composing, draft.until > Date() { text = draft.words }
        suppressCompletion = false
        draft = nil
        clipboard = nil
        if !Store.testing, composing != nil, UIPasteboard.general.hasURLs {
            clipboard = UIPasteboard.general.changeCount
        }
        chosen = nil
        selection = nil
        went = false
        editing = true
        // Started again while it was being typed in (⌘L), the field keeps the
        // keyboard, and no focus comes to select the address.
        if hasKeyboard { selectAll() }
    }

    /// Whether the field has the keyboard, as its view last said.
    private var hasKeyboard = false

    /// The field took the keyboard, or lost it, which gives the typing up.
    func focus(_ now: Bool) {
        hasKeyboard = now
        if now { selectAll() } else if editing { cancel() }
    }

    /// All of the address selected. Only once the field has the keyboard:
    /// selected before, the field putting its cursor at the end as it takes
    /// the keyboard undid it.
    private func selectAll() {
        let typed = text
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, self.editing, self.text == typed, !typed.isEmpty else { return }
            self.selection = TextSelection(range: typed.startIndex..<typed.endIndex)
        }
    }

    func cancel() {
        if editing, !went, site == nil, let composing, !text.isEmpty {
            draft = (text, Date().addingTimeInterval(45), composing)
        }
        editing = false
        site = nil
    }

    /// What putting `offer` in the field would leave there to go on typing
    /// from: a search's words with a space, a page's address. Nil where it
    /// would change nothing, and for a tab or another device's page, which
    /// are gone to rather than typed from.
    func filling(_ offer: Suggestion) -> String? {
        offer.filling(text)
    }

    /// A suggestion put in the field, the caret after it.
    func fill(_ offer: Suggestion) {
        guard let filled = filling(offer) else { return }
        text = filled
        selection = TextSelection(insertionPoint: text.endIndex)
    }

    /// An empty field has no default action, even when a clipboard link is first.
    func marked(in offers: [Suggestion]) -> Int {
        chosen.flatMap { id in offers.firstIndex { $0.id == id } } ?? (text.isEmpty ? -1 : 0)
    }

    func mark(by step: Int, in offers: [Suggestion]) {
        guard !offers.isEmpty else { return }
        let first = text.isEmpty ? -1 : 0
        let next = min(max(first, marked(in: offers) + step), offers.count - 1)
        chosen = next >= 0 ? offers[next].id : nil
    }

    // Move the place being completed to the default row. Display,
    // keyboard and touch now use the very same destination.
    private func completion(in browser: Browser, offers: [Suggestion]) -> (String, Int)? {
        guard !suppressCompletion, site == nil, !text.isEmpty, text != original,
              offers.first?.kind.isCommand != true, browser.active?.isPrivate != true,
              Keyword.match(text, in: browser.settings.keywords) == nil,
              Address.url(from: text) == nil else { return nil }
        let places = offers.filter { $0.kind == .visited || $0.kind == .known || $0.kind == .bookmark }
        guard let suffix = browser.history.completion(for: text, among: places),
              let url = History.finishedPlace(text + suffix, among: places) ?? Address.url(from: text + suffix),
              let index = offers.firstIndex(where: { $0.url == url }) else { return nil }
        return (suffix, index)
    }

    func ending(in browser: Browser, offers: [Suggestion]) -> String? {
        guard current(in: browser), chosen == nil else { return nil }
        return completion(in: browser, offers: offers)?.0
    }

    /// Accept the same address as Return. The grey text can leave out
    /// the www prefix, so appending just that text could change sites.
    func acceptCompletion(in browser: Browser, offers: [Suggestion]) -> Bool {
        guard current(in: browser), chosen == nil, let (_, index) = completion(in: browser, offers: offers) else { return false }
        text = Address.editable(offers[index].url)
        selection = TextSelection(insertionPoint: text.endIndex)
        return true
    }

    func submit(in browser: Browser) {
        let rows = offers(in: browser)
        if let chosen {
            if let row = rows.first(where: { $0.id == chosen }) { pick(row, in: browser) }
        } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let first = rows.first, !first.kind.isCommand || FieldCommands.exact(text, row: first) {
            pick(first, in: browser)
        }
    }

    func alternate(in browser: Browser) -> KeyPress.Result {
        guard current(in: browser), let key = browser.settings.phone.shiftEngine, let engine = Engine(rawValue: key),
              engine != .custom || Engine.accepts(browser.settings.customEngine),
              let url = Engine.url(for: text, template: engine.template(custom: browser.settings.customEngine)) else { return .ignored }
        navigate(url, in: browser)
        return .handled
    }

    private func navigate(_ url: URL, in browser: Browser) {
        guard current(in: browser) else { return }
        went = true
        cancel()
        if let tab = browser.active {
            tab.load(url)
            browser.select(tab)
        } else {
            browser.newTab(url: url)
        }
    }

    func pick(_ offer: Suggestion, in browser: Browser) {
        guard current(in: browser) else { return }
        if case .command(let command) = offer.kind {
            if let clipboard, browser.active?.isPrivate != true, command.id == "clipboard:\(clipboard)", !Store.testing,
               UIPasteboard.general.changeCount == clipboard, let url = Continuity.page(UIPasteboard.general.url) {
                usedClipboard = clipboard
                navigate(url, in: browser)
                return
            }
            guard let action = FieldCommands.actions(text, in: browser, sidebar: hasSidebar).first(where: { $0.row.kind == offer.kind }) else { return }
            went = true
            cancel()
            action.run(self)
            return
        }
        if offer.kind == .open {
            guard let tab = browser.tabs.first(where: { $0.id == offer.tab }), !tab.putAway,
                  tab.isPrivate == (browser.active?.isPrivate == true) else { return }
            went = true
            cancel()
            // Asked for beside a page, it goes there, open already or not.
            if !browser.fill(browser.draftPlace, with: tab) { browser.pick(tab) }
            if let group = tab.group { browser.fold(group: group.id, false) }
            return
        }
        if let elsewhere = offer.elsewhere {
            guard browser.profile.isPersonal, browser.active?.isPrivate != true else { return }
            went = true
            cancel()
            browser.open(elsewhere, in: browser.active?.url == nil ? browser.active : nil)
            return
        }
        navigate(offer.url, in: browser)
    }

    struct Query: Equatable {
        let words: String
        let engine: Engine
        let tab: UUID?
    }

    private static let session = EngineSuggest.session()
    private var result: (Query, [String])?

    func query(in browser: Browser) -> Query? {
        guard current(in: browser), browser.settings.suggestions,
              text != original,
              browser.active?.isPrivate != true, browser.settings.engine != .custom,
              EngineSuggest.sendable(text) else { return nil }
        if let site {
            guard Engine.bareHost(of: browser.settings.searchTemplate) == site.host else { return nil }
        } else if Keyword.match(text, in: browser.settings.keywords) != nil { return nil }
        return Query(words: text.trimmingCharacters(in: .whitespacesAndNewlines), engine: browser.settings.engine, tab: browser.activeID)
    }

    func suggest(_ request: Query?, in browser: Browser) async {
        result = nil
        // Test runs use a local fixture or make no suggestion requests.
        let fixture = Store.testing ? ProcessInfo.processInfo.environment["EDEN_SUGGEST_TEST_URL"] : nil
        guard let request, !Store.testing || fixture != nil,
              let url = EngineSuggest.url(for: request.words, engine: request.engine, test: fixture) else { return }
        do {
            try await Task.sleep(for: EngineSuggest.pause)
            guard request == query(in: browser) else { return }
            let (data, response) = try await Self.session.data(for: EngineSuggest.request(for: url))
            guard !Task.isCancelled, request == query(in: browser),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            result = (request, EngineSuggest.parse(data, asked: request.words))
        } catch {
            // Local matches stay available offline and when the question changes.
        }
    }

    func offers(in browser: Browser) -> [Suggestion] {
        guard current(in: browser) else { return [] }
        if let site {
            let rows = (siteOffer(site).map { [$0] } ?? []) + Suggestions.past(text, on: site, in: browser)
            return addingSuggestions(to: rows, in: browser)
        }
        if text.isEmpty {
            var rows = Suggestions.starting(in: browser)
            if let clipboard, clipboard != usedClipboard, browser.active?.isPrivate != true,
               UIPasteboard.general.changeCount == clipboard {
                rows.insert(Suggestion(key: "Visit from clipboard", title: "", url: URL(fileURLWithPath: "/"),
                                       kind: .command(.init("clipboard:\(clipboard)"))), at: 0)
            }
            return rows
        }
        var rows = Suggestions.offers(for: text, in: browser, sidebar: hasSidebar)
        if let (_, index) = completion(in: browser, offers: rows), index != 0 {
            rows.insert(rows.remove(at: index), at: 0)
        }
        return addingSuggestions(to: rows, in: browser)
    }

    private func addingSuggestions(to offers: [Suggestion], in browser: Browser) -> [Suggestion] {
        var rows = offers
        guard let result, result.0 == query(in: browser) else { return rows }
        var seen = Set(rows.map { $0.key.lowercased() })
        let more = result.1.compactMap { words -> Suggestion? in
            guard seen.insert(words.lowercased()).inserted,
                  let url = Engine.url(for: words, template: site?.template ?? browser.settings.searchTemplate) else { return nil }
            return Suggestion(key: words, title: words, url: url, kind: .suggested)
        }
        rows.append(contentsOf: more.prefix(EngineSuggest.most))
        return rows
    }

    /// Scoped text is always a query, even when it looks like an address.
    private func siteOffer(_ site: SearchSite) -> Suggestion? {
        guard let url = site.url(for: text) else { return nil }
        return Suggestion(key: text, title: site.name, url: url, kind: .search)
    }
}

/// The page, its start page, or why it didn't arrive.
struct TabContent: View {
    @Environment(\.footNow) private var foot
    let browser: Browser
    let tab: Tab?
    var searching = false
    var openDeck: ((StartTarget) -> Void)? = nil
    /// Beside the iPad's column: raises the field, from an empty page.
    var type: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let state = tab?.historyPage {
            NavigationStack {
                HistoryPage(browser: browser, state: state, phone: false)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .id(state.id)
            .frame(maxWidth: HistoryPage.maximumWidth)
            .frame(maxWidth: .infinity)
            .padding(.bottom, foot)
        } else if let tab, tab.url != nil, !Clearing.shared.done {
            // A test's fresh start still clearing its website store: the page
            // is made, and loads, once it has (EdenApp.startFreshIfAsked).
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let tab, let failure = tab.failure {
            FailurePage(failure: failure, retryLabel: tab.retryLabel) {
                Feel.tick.play()
                tab.retry()
            }
        } else if let tab, tab.url != nil {
            PageView(tab: tab)
                // Up under the status bar, the page told how much of it lies
                // there (pageTop); but not out of the iPad's card.
                .ignoresSafeArea(edges: type == nil ? .top : [])
                .overlay(alignment: .top) { ClockBand(tab: tab) }
                .overlay {
                    if let url = tab.url, FieldGuide(url: url) != nil {
                        GuideCover(tab: tab).id(tab.id)
                    }
                }
        } else {
            StartPage(browser: browser, tab: tab, searching: searching, openDeck: openDeck, type: type)
                .environment(\.colorScheme, tab?.isPrivate == true ? .dark : colorScheme)
        }
    }
}

/// Only for the first paint of an offline guide. Switching back to an
/// already drawn tab must never put a spinner over it.
private struct GuideCover: View {
    let tab: Tab
    @Environment(\.colorScheme) private var scheme
    @State private var visible: Bool

    init(tab: Tab) {
        self.tab = tab
        _visible = State(initialValue: tab.committedHost == nil || tab.isLoading)
    }

    var body: some View {
        if visible {
            let ready = tab.committedHost != nil && !tab.isLoading
            ProgressView("Opening Eden Field Guide")
                .font(.subheadline).multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(scheme == .dark ? FirstPages.ink : FirstPages.paper, ignoresSafeAreaEdges: .all)
                .allowsHitTesting(false)
                .task(id: ready) {
                    guard ready else { return }
                    await tab.waitForPaint()
                    if !Task.isCancelled { visible = false }
                }
                .task {
                    // A cancelled load or a stalled WebKit process may never paint.
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { visible = false }
                }
        }
    }
}

/// Leave full-screen pictures clear. Keep text legible as it scrolls
/// behind the clock. Other pages extend their top colour to the edge.
struct ClockBand: View {
    let tab: Tab
    @Environment(\.pageTop) private var top

    var body: some View {
        if top > 0, tab.drawsUnderClock, !tab.pictureUnderClock {
            let light = tab.clockIsLight ?? true
            Rectangle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, light ? .light : .dark)
                .overlay((light ? Color.white : Color.black).opacity(0.25))
                .mask(LinearGradient(colors: [.black.opacity(0.8), .black, .black, .clear],
                                     startPoint: .top, endPoint: .bottom))
                .frame(height: top)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else if top > 0, let colour = tab.behindClock {
            Color(uiColor: colour)
                .frame(height: top)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea(edges: .top)
                .animation(Motion.recolour, value: colour)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
