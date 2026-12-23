import EdenCore
import Observation
import SwiftUI

/// What is being typed in the address field, and where it goes: shared by
/// the iPhone's bar and the iPad's, which differ only in where they sit.
@Observable
final class Typing {
    var text = "" {
        didSet { if text != oldValue { chosen = nil } }
    }
    var editing = false
    /// The last of it went somewhere, and wasn't given up.
    private(set) var went = false
    /// The suggestion the arrow keys have come to, none until they move and
    /// again with each letter. Which one rather than how far down: the
    /// engine's come in above others already there.
    private var chosen: Suggestion.ID?
    private(set) var site: SearchSite?

    var suggestedSite: SearchSite? {
        guard site == nil, !text.contains("."), !text.contains(":") else { return nil }
        return SearchSite.match(text)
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
        text = tab?.url.flatMap { Continuity.page($0) }.map(Address.editable) ?? ""
        chosen = nil
        selection = nil
        went = false
        editing = true
    }

    /// The field has the keyboard: all of the address in it selected. Only
    /// once it has it — selected before, the field putting its cursor at the
    /// end as it takes the keyboard undid it.
    func focused() {
        let typed = text
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, self.editing, self.text == typed, !typed.isEmpty else { return }
            self.selection = TextSelection(range: typed.startIndex..<typed.endIndex)
        }
    }

    func cancel() {
        editing = false
        site = nil
    }

    /// What putting `offer` in the field would leave there to go on typing
    /// from: a search's words with a space, a page's address. Nil where it
    /// would change nothing, and for a tab or another device's page, which
    /// are gone to rather than typed from.
    func filling(_ offer: Suggestion) -> String? {
        let filled: String
        switch offer.kind {
        case .open, .elsewhere, .command: return nil
        case .search, .suggested, .searched: filled = offer.key + " "
        case .visited, .bookmark, .known: filled = offer.key
        }
        let typed = text.trimmingCharacters(in: .whitespaces)
        return filled.trimmingCharacters(in: .whitespaces) == typed ? nil : filled
    }

    /// A suggestion put in the field, the caret after it.
    func fill(_ offer: Suggestion) {
        guard let filled = filling(offer) else { return }
        text = filled
        selection = TextSelection(insertionPoint: text.endIndex)
    }

    /// Where Return goes, in `offers`: what the arrow keys chose while it is
    /// there, else the first.
    func marked(in offers: [Suggestion]) -> Int {
        chosen.flatMap { id in offers.firstIndex { $0.id == id } } ?? 0
    }

    /// The arrow keys: one suggestion on or back, stopping at either end.
    func mark(by step: Int, in offers: [Suggestion]) {
        let next = min(max(0, marked(in: offers) + step), offers.count - 1)
        chosen = next > 0 ? offers[next].id : nil
    }

    /// Return: the suggestion the arrow keys chose, else what was typed
    /// opened in the tab in front, or a new tab.
    func submit(in browser: Browser) {
        let offers = chosen == nil ? [] : offers(in: browser)
        let marked = marked(in: offers)
        if marked > 0 {
            pick(offers[marked], in: browser)
        } else if let site {
            guard let offer = siteOffer(site) else { return }
            pick(offer, in: browser)
        } else if browser.go(text, in: browser.active) {
            went = true
            cancel()
        }
    }

    /// A suggestion picked: its tab if it is open, else its page here.
    func pick(_ offer: Suggestion, in browser: Browser) {
        went = true
        defer { cancel() }
        if offer.kind == .open, let id = offer.tab, let tab = browser.tabs.first(where: { $0.id == id }) {
            browser.select(tab)
            return
        }
        if let elsewhere = offer.elsewhere {
            browser.open(elsewhere, in: browser.active?.url == nil ? browser.active : nil)
            return
        }
        if let tab = browser.active {
            tab.load(offer.url)
            browser.select(tab)
        } else {
            browser.newTab(url: offer.url)
        }
    }

    struct Query: Equatable {
        let words: String
        let engine: Engine
        let tab: UUID?
    }

    private static let session = EngineSuggest.session()
    private var result: (Query, [String])?

    func query(in browser: Browser) -> Query? {
        guard editing, site == nil, browser.settings.suggestions, !browser.privateLocked,
              browser.active?.isPrivate != true, browser.settings.engine != .custom,
              EngineSuggest.sendable(text) else { return nil }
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
        if let site { return siteOffer(site).map { [$0] } ?? [] }
        var rows = Suggestions.offers(for: text, in: browser)
        guard let result, result.0 == query(in: browser) else { return rows }
        var seen = Set(rows.map { $0.key.lowercased() })
        let more = result.1.compactMap { words -> Suggestion? in
            guard seen.insert(words.lowercased()).inserted,
                  let url = Engine.url(for: words, template: browser.settings.searchTemplate) else { return nil }
            return Suggestion(key: words, title: words, url: url, kind: .suggested)
        }
        rows.insert(contentsOf: more.prefix(3), at: min(2, rows.count))
        return Array(rows.prefix(8))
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
