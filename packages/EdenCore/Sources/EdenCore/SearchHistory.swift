import Foundation

public enum SearchHistory {
    // MARK: - what was searched there before

    /// The words a search page of this site was asked, read back out of its
    /// address, or nil when the address isn't one of the site's searches.
    public static func words(in url: URL, searchedOn site: SearchSite) -> String? {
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
    public static func pastSearches(on site: SearchSite, in traces: [History.Trace], most: Int = 50) -> [String] {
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

}

/// An OpenSearch description: its short name, and the address its HTML
/// results come from, with the words as %s. Anything it asks for besides
/// the words — a page number, a language — is left out if optional, and the
/// description refused if not.
public enum OpenSearch {
    public static func parse(_ data: Data) -> (name: String, template: String)? {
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
