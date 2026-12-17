import EdenCore
import Foundation

/// The rows under the address field for what has been typed: where Return
/// goes first — the address, or a search — then a page already open in a
/// tab or pinned, and where you have been. Each page once.
enum Suggestions {
    /// The most open tabs and pins offered.
    static let mostOpen = 3

    static func offers(for typed: String, in browser: Browser, limit: Int = 8) -> [Suggestion] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        var rows: [Suggestion] = []
        var seen: Set<String> = []
        func add(_ row: Suggestion) {
            guard rows.count < limit, seen.insert(History.identity(for: row.url)).inserted || row.kind == .search else { return }
            rows.append(row)
        }

        // Where Return goes.
        if let url = Address.url(from: text) {
            add(Suggestion(key: Address.editable(url), title: "", url: url, kind: .known))
        } else if let url = browser.destination(for: text) {
            add(Suggestion(key: text, title: browser.settings.engine.title, url: url, kind: .search))
        }

        // A page already open in another tab: switching to it beats opening
        // it twice. Not the tab in front, which is where you already are. A
        // pin is one of them, asleep or not, by the name it was given too:
        // the pages you keep come up as the pins they are. A few at most, so
        // a space of many pins leaves room for where you have been.
        let words = text.lowercased().split(whereSeparator: { $0.isWhitespace })
        func matches(_ fields: [String?]) -> Bool {
            let haystack = fields.compactMap { $0 }.joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
        let pinned = Dictionary(browser.pins.row(in: browser.spaceID, showingShared: browser.settings.usesSpaces)
            .map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var open = 0
        for tab in browser.spaceTabs where tab.id != browser.activeID && open < Self.mostOpen {
            guard let url = tab.url, Continuity.page(url) != nil else { continue }
            let pin = tab.pin.flatMap { pinned[$0] }
            let fields = [tab.title, url.absoluteString, pin?.name, pin?.title, pin?.home]
            if matches(fields) {
                let before = rows.count
                // A pin by the name it was given, so it is plain why it came up.
                add(Suggestion(key: Address.editable(url), title: pin?.name ?? tab.title, url: url, kind: .open, tab: tab.id))
                if rows.count > before { open += 1 }
            }
        }

        // A page open on another of your devices, and not here.
        for offer in Elsewhere.matching(text, in: browser.elsewhere, openHere: browser.openHere) { add(Suggestion(offer)) }

        for site in browser.pendingBookmarks {
            guard rows.count < limit else { break }
            guard let url = site.address, Continuity.page(url) != nil, matches([site.title, site.url]) else { continue }
            add(Suggestion(key: Address.editable(url), title: site.title, url: url, kind: .bookmark))
        }

        for row in browser.history.suggestions(for: text, limit: limit) { add(row) }
        return rows
    }
}
