import EdenCore
import Foundation

extension Browser {
    // Device tab snapshots belong to the personal profile. Other profiles
    // share the sync connection but have their own local tabs and history.
    var fieldDevices: [DeviceTabs] {
        profile.isPersonal && !privateLocked && active?.isPrivate != true ? elsewhere : []
    }
}

enum Suggestions {
    static func offers(for typed: String, in browser: Browser, sidebar: Bool = false) -> [Suggestion] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !browser.privateLocked else { return [] }
        let shy = browser.active?.isPrivate == true
        var tabs = tabRows(text, in: browser)
        var rows: [Suggestion] = []
        let commands = FieldCommands.actions(text, in: browser, sidebar: sidebar).map(\.row)
        let exact = commands.first.flatMap { FieldCommands.exact(text, row: $0) ? $0 : nil }
        if let exact { rows.append(exact) }
        let keyword = Keyword.match(text, in: browser.settings.keywords)
        var seen = Set(tabs.map { History.identity(for: $0.url) })
        if let url = Address.url(from: text) {
            let key = History.identity(for: url)
            if let index = tabs.firstIndex(where: { $0.opens(url) }) {
                rows.append(tabs.remove(at: index))
            } else {
                rows.append(Suggestion(key: Address.editable(url), title: "", url: url, kind: .known))
                seen.insert(key)
            }
        } else if let url = browser.destination(for: text) {
            rows.append(Suggestion(key: text, title: keyword?.0.name ?? browser.settings.engine.title, url: url, kind: .search))
        }

        rows += tabs.prefix(6)
        rows += commands.dropFirst(exact == nil ? 0 : 1)
        if !shy {
            if let (key, query) = keyword {
                let site = SearchSite(name: key.name, host: key.name, template: key.template)
                let prefix = String(text.prefix(while: { !$0.isWhitespace })) + " "
                rows += past(query, on: site, in: browser, prefix: prefix)
                    .filter { seen.insert(History.identity(for: $0.url)).inserted }
            }
            let words = text.lowercased().split(whereSeparator: \.isWhitespace)
            for site in browser.pendingBookmarks {
                guard let url = Continuity.page(site.address) else { continue }
                let value = (site.title + " " + url.absoluteString).lowercased()
                guard words.allSatisfy({ value.contains($0) }), seen.insert(History.identity(for: url)).inserted else { continue }
                rows.append(Suggestion(key: Address.editable(url), title: site.title, url: url, kind: .bookmark))
            }
            let sites = browser.searchSites
            seen.formUnion(rows.filter { !$0.kind.isCommand }.map { History.identity(for: $0.url) })
            for row in browser.history.suggestions(for: text, limit: 5) where seen.insert(History.identity(for: row.url)).inserted {
                if row.kind == .visited, let past = sites.lazy.compactMap({ site in
                    SearchHistory.words(in: row.url, searchedOn: site).map { (site, $0) }
                }).first {
                    rows.append(Suggestion(key: past.1, title: past.0.name, url: row.url, kind: .searched))
                } else {
                    rows.append(row)
                }
            }
        }
        rows += tabs.dropFirst(6)
        return rows
    }

    static func past(_ words: String, on site: SearchSite, in browser: Browser, prefix: String = "") -> [Suggestion] {
        guard browser.active?.isPrivate != true, !browser.privateLocked else { return [] }
        let host = site.host.split(separator: "/").first.map(String.init) ?? site.host
        let traces = browser.history.everything(matching: host)
        let needle = words.lowercased()
        return SearchHistory.pastSearches(on: site, in: traces)
            .filter { $0.lowercased().hasPrefix(needle) && $0.lowercased() != needle }
            .prefix(words.isEmpty ? 5 : 3).compactMap { query in
                guard let url = site.url(for: query) else { return nil }
                return Suggestion(key: prefix + query, title: site.name, url: url, kind: .searched)
            }
    }

    static func starting(in browser: Browser) -> [Suggestion] {
        guard !browser.privateLocked, browser.active?.isPrivate != true else { return [] }
        let tabs = tabRows("", in: browser)
        let open = browser.openHere
        let closed = Elsewhere.closed(on: browser.fieldDevices, now: Date().timeIntervalSince1970, openHere: open, limit: 2)
        var rows = closed.map(Suggestion.init) + tabs.prefix(4)
        let seen = open.union(rows.map { History.identity(for: $0.url) })
        rows += browser.history.topSites(limit: 10).filter { !seen.contains($0.key) }.prefix(5).map {
            Suggestion(key: $0.address, title: $0.title, url: $0.url, kind: .visited)
        }
        return rows
    }

    private static func tabRows(_ text: String, in browser: Browser) -> [Suggestion] {
        let shy = browser.active?.isPrivate == true
        let tabs = shy ? browser.privateTabs : (browser.settings.usesSpaces ? browser.ordinaryTabs : browser.spaceTabs)
        let pins = browser.pins.indexByID()
        let local = tabs.filter { !$0.putAway && $0.id != browser.activeID }
            .sorted { left, right in
                let here = TabOwner.space(browser.spaceID)
                if (left.owner == here) != (right.owner == here) { return left.owner == here }
                return left.lastUsed > right.lastUsed
            }.compactMap { tab -> TabSearch.Local? in
                guard let url = Continuity.page(tab.url) else { return nil }
                let pin = tab.pin.flatMap { pins[$0] }
                var row = Suggestion(key: Address.editable(url), title: pin?.name ?? tab.displayTitle,
                                     url: url, kind: .open, tab: tab.id)
                var name: String?
                if case .space(let id) = tab.owner, id != browser.spaceID { name = browser.library.space(id)?.name }
                row.badge = [name, tab.group?.name].compactMap { $0 }.joined(separator: " / ")
                return TabSearch.Local(row, aliases: [tab.title, tab.nickname, pin?.name, pin?.title, pin?.home])
            }
        return TabSearch.results(for: text, local: local, devices: browser.fieldDevices)
    }
}
