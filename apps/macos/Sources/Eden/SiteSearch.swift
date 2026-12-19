import EdenCore
import Foundation

// Search a site from the address field, as in Arc (Settings › General):
// type the start of a site's name — "red", "yout", "chat" — and the list
// offers "Search Reddit"; Tab puts the site in the field as a small chip,
// and what is typed after it goes to that site's search. A short list of
// popular sites comes built in; a site you have been to that says where its
// search is (OpenSearch, as Chrome reads it) joins it by itself. Your own
// words ("yt cats", Settings › General › Site shortcuts) go on working
// as before, whether this is on or off.

@MainActor
enum SiteSearch {
    static var builtIn: [SearchSite] { SearchSite.builtIn }

    /// Only Personal can offer sites learned from its visits.
    static func match(_ typed: String, learnedToo: Bool = true, keywords: [Keyword] = [],
                      visits: ([SearchSite]) -> [String: Int] = { _ in [:] }) -> SearchSite? {
        SearchSite.match(typed, learned: learnedToo ? learned : [], keywords: keywords, visits: visits)
    }

    // MARK: - what was searched there before

    /// The words a search page of this site was asked, read back out of its
    /// address, or nil when the address isn't one of the site's searches.
    static func words(in url: URL, searchedOn site: SearchSite) -> String? {
        guard let words = Shape(site.template)?.words(in: url)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !words.isEmpty, words.count <= 200, !words.contains(where: \.isNewline) else { return nil }
        return words
    }

    /// The words this site was searched for before, newest first and each
    /// once, read back out of the search pages in the history: where the
    /// site's template puts them, a query's value ("?q=%s") or the end of
    /// the path ("/search/%s"). Nothing is asked of anyone: a site with no
    /// suggestions of its own (Reddit, GitHub) still has what you searched
    /// it for.
    static func pastSearches(on site: SearchSite, in traces: [History.Trace], most: Int = 50) -> [String] {
        guard let shape = Shape(site.template) else { return [] }
        var seen: Set<String> = []
        var out: [String] = []
        for trace in traces {
            guard let words = shape.words(in: trace.url) else { continue }
            let clean = words.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 200, !clean.contains(where: \.isNewline),
                  seen.insert(clean.lowercased()).inserted else { continue }
            out.append(clean)
            if out.count == most { break }
        }
        return out
    }

    /// Where a template puts the words, to find them again in an address.
    private struct Shape {
        let host: String
        /// A port other than the scheme's own: two projects on one host,
        /// each with its own search, are kept apart.
        let port: Int?
        /// Percent-encoded, as the address has it: a search with a slash
        /// in it is one step of the path, not two.
        let path: String
        /// The query item that holds them, or nil when the path ends with them.
        let item: String?

        init?(_ template: String) {
            guard let parts = URLComponents(string: template.replacingOccurrences(of: "%s", with: "SEARCHWORDS")),
                  let host = parts.host?.lowercased() else { return nil }
            self.host = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            self.port = Self.nonstandardPort(in: parts)
            if let item = parts.queryItems?.first(where: { $0.value == "SEARCHWORDS" }) {
                path = parts.path
                self.item = item.name
            } else if parts.percentEncodedPath.hasSuffix("SEARCHWORDS") {
                path = String(parts.percentEncodedPath.dropLast("SEARCHWORDS".count))
                item = nil
            } else {
                return nil
            }
        }

        func words(in url: URL) -> String? {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  var host = parts.host?.lowercased() else { return nil }
            if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
            guard host == self.host, Self.nonstandardPort(in: parts) == port else { return nil }
            if let item {
                guard parts.path == path || parts.path == path + "/" || path == parts.path + "/" else { return nil }
                // A form's own submit writes spaces as +.
                return parts.percentEncodedQueryItems?.first(where: { $0.name == item })?.value?
                    .replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            }
            guard parts.percentEncodedPath.hasPrefix(path) else { return nil }
            let rest = String(parts.percentEncodedPath.dropFirst(path.count))
            guard !rest.isEmpty, !rest.contains("/") else { return nil }
            return rest.removingPercentEncoding
        }

        /// An explicit default port is the same as leaving it off.
        private static func nonstandardPort(in parts: URLComponents) -> Int? {
            let scheme = parts.scheme?.lowercased()
            guard let port = parts.port, !(scheme == "http" && port == 80), !(scheme == "https" && port == 443) else { return nil }
            return port
        }
    }

    // MARK: - learned from sites you visit (OpenSearch)

    private static var file: URL { Store.file("search-sites.json") }
    /// A lookup can still be waiting for the page or the site's response
    /// when Clear History runs. Neither may reintroduce a forgotten visit.
    struct Visit: Sendable {
        fileprivate let date: Date
        fileprivate let generation: Int
    }

    private static var generation = 0

    static func visit(at date: Date = Date()) -> Visit {
        Visit(date: date, generation: generation)
    }

    /// Store the date with the template. Older files have the same host and
    /// template fields but no dates. Their last write bounds every entry.
    private struct Entry: Codable, Sendable {
        let host: String
        let template: String
        let learnedAt: Date?
    }

    private static var loaded: [Entry]?
    /// Never more than this many: the oldest go first.
    static let most = 40

    private static var entries: [Entry] {
        if let loaded { return loaded }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        let written = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let kept = read.filter { Keyword.accepts($0.template) && sameSite($0.template, $0.host) }
            .map { Entry(host: $0.host, template: $0.template, learnedAt: $0.learnedAt ?? written) }
        loaded = kept
        return kept
    }

    static var learned: [SearchSite] {
        entries.map { SearchSite(name: $0.host, host: $0.host, template: $0.template) }
    }

    /// What a page's `<link rel="search">` asks, in Eden's own world: the
    /// description's address, only on the page's own site and over https.
    static let lookup = """
    (function () {
      var link = document.querySelector('link[rel~="search"][type="application/opensearchdescription+xml"][href]');
      return link ? link.href : null;
    })();
    """

    /// A site's own home page, open in an ordinary tab, has said where its
    /// search is: the description is read from that site — https only, 64 KB
    /// at most, without the browser's cookies — and the site joins the list.
    /// Nothing is ever fetched for a site not visited, in the background or
    /// from a private tab (see Browser, where this is called).
    static func learn(from page: URL, description: URL, visit: Visit? = nil) {
        let started = visit ?? Self.visit()
        guard started.generation == generation, page.scheme == "https", description.scheme == "https",
              let host = siteHost(page.absoluteString), sameSite(description.absoluteString, host),
              !builtIn.contains(where: { Vault.registrable(bare($0.host)) == Vault.registrable(host) }),
              !entries.contains(where: { $0.host == host }) else { return }
        var request = URLRequest(url: description, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        // Redirected only within the site: nothing is read from one not visited.
        let configuration = URLSessionConfiguration.ephemeral
        ProxyNetwork.stamp(configuration)
        let session = URLSession(configuration: configuration, delegate: SameSiteRedirects(host: host), delegateQueue: .main)
        session.dataTask(with: request) { data, response, _ in
            defer { session.finishTasksAndInvalidate() }
            guard let data, data.count <= 64 * 1024, (response as? HTTPURLResponse)?.statusCode == 200,
                  let found = OpenSearch.parse(data) else { return }
            let template = found.template
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    adopt(host: host, template: template, visit: started)
                }
            }
        }.resume()
    }

    /// A learned site kept: named by its address, the only name it can't
    /// choose for itself, so the row and the chip say where the words go.
    /// (Its description's own name is left unread for that reason.)
    static func adopt(host: String, template: String, visit: Visit? = nil) {
        let started = visit ?? Self.visit()
        guard started.generation == generation, Keyword.accepts(template), sameSite(template, host),
              !entries.contains(where: { $0.host == host }) else { return }
        var list = entries + [Entry(host: host, template: template, learnedAt: started.date)]
        if list.count > most { list.removeFirst(list.count - most) }
        loaded = list
        let snapshot = list
        Disk.write(file) { try? JSONEncoder().encode(snapshot) }
    }

    static func forget(since cutoff: Date? = nil) {
        generation += 1
        let kept = cutoff.map { start in entries.filter { ($0.learnedAt ?? .distantFuture) < start } } ?? []
        loaded = kept
        // Supersede any queued write of the original list, even if now empty.
        if kept.isEmpty { Disk.remove(file) }
        else { Disk.write(file, now: true) { try? JSONEncoder().encode(kept) } }
    }

    private static func bare(_ host: String) -> String {
        let first = host.split(separator: "/").first.map(String.init) ?? host
        return first.hasPrefix("www.") ? String(first.dropFirst(4)) : first
    }

    /// An address's host, without its www — a template's with its %s filled.
    private static func siteHost(_ address: String) -> String? {
        guard let url = URL(string: address.replacingOccurrences(of: "%s", with: "x")),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// `address` is on the same site as `host` — the same registrable
    /// domain, as the public suffix list has it, so foo.github.io can't name
    /// github.io — and so the words go where the page said they would.
    static func sameSite(_ address: String, _ host: String) -> Bool {
        guard let other = siteHost(address) else { return false }
        let mine = bare(host)
        return other == mine || Vault.registrable(other) == Vault.registrable(mine)
    }
}

/// An OpenSearch description: its short name, and the address its HTML
/// results come from, with the words as %s. Anything it asks for besides
/// the words — a page number, a language — is left out if optional, and the
/// description refused if not.
enum OpenSearch {
    static func parse(_ data: Data) -> (name: String, template: String)? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), var template = reader.template else { return nil }
        template = template.replacingOccurrences(of: "{searchTerms}", with: "%s")
        // Optional parameters, {name?}, go; any other left means a value
        // this can't supply.
        template = template.replacingOccurrences(of: #"\{[^{}]*\?\}"#, with: "", options: .regularExpression)
        guard !template.contains("{"), template.components(separatedBy: "%s").count == 2 else { return nil }
        return (reader.name, template)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var name = ""
        var template: String?
        private var inName = false

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            if local == "ShortName" { inName = true }
            if local == "Url", template == nil,
               (attributes["type"] ?? "").lowercased() == "text/html",
               (attributes["method"] ?? "get").lowercased() == "get",
               let found = attributes["template"] {
                template = found
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inName { name += string }
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            let local = element.split(separator: ":").last.map(String.init) ?? element
            if local == "ShortName" { inName = false }
        }
    }
}

/// A description's fetch, redirected only within the site it was asked of.
private final class SameSiteRedirects: NSObject, URLSessionTaskDelegate {
    let host: String
    init(host: String) { self.host = host }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let next = request.url
        let allowed = next?.scheme == "https" && next.map { url in
            MainActor.assumeIsolated { SiteSearch.sameSite(url.absoluteString, host) }
        } == true
        completionHandler(allowed ? request : nil)
    }
}
