import Foundation

public struct SearchSite: Sendable, Codable, Identifiable, Equatable {
    public var id: String { host }
    public let name: String
    /// The site, without its www.
    public let host: String
    /// Where the words go: http or https, %s once (see Keyword.accepts).
    public let template: String
    /// Other beginnings that name it: "yt" for YouTube, "so" for Stack Overflow.
    public let aliases: [String]

    public init(name: String, host: String, template: String, aliases: [String] = []) {
        self.name = name
        self.host = host
        self.template = template
        self.aliases = aliases
    }

    public func url(for words: String) -> URL? { Engine.url(for: words, template: template) }

    /// Checked by hand on 28 Sep 2026, each opened with a word to find: the
    /// search comes back, or the site's sign-in or consent page does and
    /// goes on to it after (X, Claude, Google Maps).
    ///
    /// Made once: the field reads the list for every row on every key, and
    /// each making asked the system for the languages and region again.
    public static let builtIn: [SearchSite] = {
        [
            SearchSite(name: "Google", host: "google.com", template: "https://www.google.com/search?q=%s"),
            SearchSite(name: "Reddit", host: "reddit.com", template: "https://www.reddit.com/search/?q=%s"),
            SearchSite(name: "YouTube", host: "youtube.com", template: "https://www.youtube.com/results?search_query=%s", aliases: ["yt"]),
            SearchSite(name: "X", host: "x.com", template: "https://x.com/search?q=%s", aliases: ["twitter"]),
            SearchSite(name: "ChatGPT", host: "chatgpt.com", template: "https://chatgpt.com/?q=%s", aliases: ["gpt", "openai"]),
            SearchSite(name: "Claude", host: "claude.ai", template: "https://claude.ai/new?q=%s"),
            SearchSite(name: "Perplexity", host: "perplexity.ai", template: "https://www.perplexity.ai/search?q=%s"),
            SearchSite(name: "Wikipedia", host: "wikipedia.org",
                       template: "https://\(language).wikipedia.org/w/index.php?search=%s", aliases: ["wiki"]),
            SearchSite(name: "GitHub", host: "github.com", template: "https://github.com/search?q=%s", aliases: ["gh"]),
            SearchSite(name: "Stack Overflow", host: "stackoverflow.com", template: "https://stackoverflow.com/search?q=%s", aliases: ["so"]),
            SearchSite(name: "MDN", host: "developer.mozilla.org", template: "https://developer.mozilla.org/search?q=%s"),
            SearchSite(name: "Amazon", host: amazon, template: "https://www.\(amazon)/s?k=%s"),
            SearchSite(name: "Google Maps", host: "google.com/maps", template: "https://www.google.com/maps/search/%s", aliases: ["maps"]),
            SearchSite(name: "IMDb", host: "imdb.com", template: "https://www.imdb.com/find/?q=%s"),
            SearchSite(name: "Spotify", host: "open.spotify.com", template: "https://open.spotify.com/search/%s"),
            SearchSite(name: "Figma Community", host: "figma.com/community",
                       template: "https://www.figma.com/community/search?resource_type=mixed&sort_by=relevancy&query=%s"),
        ]
    }()

    /// Wikipedia in the device's first language.
    private static var language: String {
        let code = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "en" } ?? "en"
        return code.allSatisfy(\.isLetter) && code.count <= 3 ? code : "en"
    }

    /// Amazon's own shop for the device's region.
    private static var amazon: String {
        switch Locale.current.region?.identifier {
        case "FR": "amazon.fr"
        case "DE", "AT": "amazon.de"
        case "GB", "IE": "amazon.co.uk"
        case "IT": "amazon.it"
        case "ES": "amazon.es"
        case "NL": "amazon.nl"
        case "BE": "amazon.com.be"
        case "JP": "amazon.co.jp"
        case "CA": "amazon.ca"
        case "AU": "amazon.com.au"
        case "IN": "amazon.in"
        case "BR": "amazon.com.br"
        case "MX": "amazon.com.mx"
        default: "amazon.com"
        }
    }

    /// The site the words typed so far begin the name of, if any, two
    /// letters at least. A built-in one by the start of its name, its
    /// address or one of its other names; a site shortcut from Settings by
    /// its keyword; a learned one by the start of its address only — never
    /// by the name it gives itself, which could be anyone's ("Google", a
    /// bank's). Words with a space in them name only a site whose name has
    /// one: "google m" is Google Maps, "red panda" nothing.
    ///
    /// Which, when several begin that way: one the words name whole ("google",
    /// "yt"); else the one with the shortest name they begin — "goo" is Google,
    /// not Google Maps, which only "google m" or "maps" names — a built-in
    /// one before a learned one, and at a tie the one you go to most. A site
    /// you go to far more often still wins over a shorter name (`visits`:
    /// how often each has been visited, from the window's own history).
    public static func match(_ typed: String, learned: @autoclosure () -> [SearchSite] = [],
                             keywords: [Keyword] = [],
                             visits: ([SearchSite]) -> [String: Int] = { _ in [:] }) -> SearchSite? {
        let word = typed.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard word.count >= 2, !word.contains("/") else { return nil }
        let spaced = word.contains(" ")
        func names(_ site: SearchSite) -> [String] {
            if spaced { return site.name.contains(" ") ? [site.name.lowercased()] : [] }
            let host = site.host.hasPrefix("www.") ? String(site.host.dropFirst(4)) : site.host
            return [site.name.lowercased().replacingOccurrences(of: " ", with: ""), host] + site.aliases
        }
        struct Found { let site: SearchSite; let length: Int; let whole: Bool; let builtIn: Bool }
        var found: [Found] = []
        for site in builtIn {
            let fits = names(site).filter { $0.hasPrefix(word) }
            guard let length = fits.map(\.count).min() else { continue }
            found.append(Found(site: site, length: length, whole: fits.contains(word), builtIn: true))
        }
        for keyword in keywords where Keyword.accepts(keyword.template) {
            let key = keyword.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let host = keyword.name
            let name = host.split(separator: ".").first.map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() } ?? key
            let site = SearchSite(
                name: name,
                host: host,
                template: keyword.template,
                aliases: [key]
            )
            let fits = names(site).filter { $0.hasPrefix(word) }
            guard let length = fits.map(\.count).min() else { continue }
            found.append(Found(site: site, length: length, whole: fits.contains(word), builtIn: true))
        }
        if !spaced {
            for site in learned() where site.host.hasPrefix(word) {
                let label = site.host.split(separator: ".").first.map(String.init) ?? site.host
                // Measured by its whole address, so a built-in name as short
                // stays first; named whole by it or by its first part.
                found.append(Found(site: site, length: site.host.count,
                                   whole: word == site.host || word == label, builtIn: false))
            }
        }
        guard found.count > 1 else { return found.first?.site }
        let whole = found.filter(\.whole)
        let pool = whole.isEmpty ? found : whole
        // History is read only when it has something to decide.
        let seen = visits(pool.map(\.site))
        func count(_ one: Found) -> Int { seen[one.site.host] ?? 0 }
        let ranked = pool.sorted { a, b in
            if a.builtIn != b.builtIn { return a.builtIn }
            if a.length != b.length { return a.length < b.length }
            return count(a) > count(b)
        }
        guard let first = ranked.first else { return nil }
        // Ten visits at least, and three times the other's: a habit, not a
        // page seen once. Never over a site the words name whole.
        if whole.isEmpty, let busiest = ranked.max(by: { count($0) < count($1) }),
           count(busiest) >= 10, count(busiest) >= 3 * count(first) {
            return busiest.site
        }
        return first.site
    }
}
