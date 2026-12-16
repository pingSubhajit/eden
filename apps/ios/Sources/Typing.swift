import EdenCore
import Observation
import SwiftUI

/// What is being typed in the address field, and where it goes: shared by
/// the iPhone's bar and the iPad's, which differ only in where they sit.
@Observable
final class Typing {
    var text = ""
    var editing = false
    /// What is selected in the field: all of the address it starts with, so
    /// typing replaces it, as in Safari; a tap puts the cursor where it lands.
    var selection: TextSelection?

    /// Starts typing over the tab's address, or an empty field.
    func start(over tab: Tab?) {
        text = tab?.url.flatMap { Continuity.page($0) }.map(Address.editable) ?? ""
        selection = nil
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

    /// Return: what was typed opened in the tab in front, or a new tab.
    func submit(in browser: Browser) {
        if browser.go(text, in: browser.active) { editing = false }
    }

    /// A suggestion picked: its tab if it is open, else its page here.
    func pick(_ offer: Suggestion, in browser: Browser) {
        defer { editing = false }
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

    func offers(in browser: Browser) -> [Suggestion] {
        Suggestions.offers(for: text, in: browser)
    }
}

/// The page, its start page, or why it didn't arrive.
struct TabContent: View {
    let browser: Browser
    let tab: Tab?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let tab, tab.url != nil, !Clearing.shared.done {
            // A test's fresh start still clearing its website store: the page
            // is made, and loads, once it has (EdenApp.startFreshIfAsked).
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let tab, tab.url != nil {
            PageView(tab: tab)
                // Up under the status bar, the page told how much of it lies
                // there (pageTop).
                .ignoresSafeArea(edges: .top)
                // Behind the clock, the colour at the page's top, so its own
                // bar or header reads as running up to the screen's edge.
                .overlay(alignment: .top) { ClockBand(tab: tab) }
                .overlay {
                    if let failure = tab.failure {
                        ContentUnavailableView {
                            Label("Can't Open the Page", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(failure)
                        } actions: {
                            Button("Try Again") { tab.reload() }
                        }
                        .background(Color(.systemBackground))
                        .accessibilityIdentifier("failure")
                    }
                }
        } else {
            StartPage(browser: browser, tab: tab)
                .environment(\.colorScheme, tab?.isPrivate == true ? .dark : colorScheme)
        }
    }
}

/// Behind the status bar: the colour at the top of the page (Tab.behindClock),
/// solid, as tall as the status bar, easing from one colour to the next as
/// the page scrolls or changes. Nothing over a page that never arrived, nor
/// where nothing lies over the page's top (the iPad).
struct ClockBand: View {
    let tab: Tab
    @Environment(\.pageTop) private var top

    var body: some View {
        if top > 0, let colour = tab.behindClock {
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
