import Foundation

// What you type has to be a place. There is no search here, so this either
// hands back a URL or hands back nothing — and nothing is worth saying out
// loud, because the alternative is a browser that silently does something else
// with your keystrokes.
public enum Address {
    /// Schemes the window can show itself. Anything else typed with a scheme —
    /// mailto:, a custom app link — is somebody else's job and gets refused
    /// here rather than opening a blank tab.
    /// The scheme of Eden's own pages: eden://settings and the rest
    /// (InternalPages.swift on the Mac).
    public static let internalScheme = "eden"

    private static let ours: Set<String> = ["http", "https", "file", "about", "data", internalScheme]

    /// Only committed navigation checks the disk; suggestions and dropped text never do.
    public static func file(from typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (text.hasPrefix("/") && !text.hasPrefix("//")) || text.hasPrefix("~/") else { return nil }
        let path = (text as NSString).expandingTildeInPath
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeRegular else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// Where what was typed in the address field goes: a file on this
    /// device when `files` allows it (the Mac's, never an iPhone's), else an
    /// address, else a site's shortcut and the words after it ("yt cats"),
    /// else a search with the engine's `template`. Nil only when the engine
    /// can't make an address of the words.
    public static func destination(for typed: String, engine template: String, keywords: [Keyword] = [],
                                   files: Bool = false) -> URL? {
        if files, let file = file(from: typed) { return file }
        if let url = url(from: typed) { return url }
        if let (keyword, rest) = Keyword.match(typed, in: keywords),
           let url = Engine.url(for: rest, template: keyword.template) {
            return url
        }
        return Engine.url(for: typed, template: template)
    }

    public static func url(from typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }

        // Written with a scheme, it is taken at its word.
        if let split = text.range(of: "://") {
            let scheme = text[..<split.lowerBound].lowercased()
            guard ours.contains(scheme) else { return nil }
            return URL(string: text)
        }
        if text.lowercased().hasPrefix("about:") || text.lowercased().hasPrefix("data:") {
            return URL(string: text)
        }

        // Everything else has to look like a host before it gets a scheme put
        // in front of it. "hello world" is not a website, and neither is "todo".
        let head = text.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        guard !head.contains("@") else { return nil }   // an email address
        // This Mac by its IPv6 address, [::1]:3000, is a place too.
        if head.hasPrefix("[::1]") { return URL(string: "http://" + text) }
        // Names are the same in any case: LOCALHOST:3000 is this Mac too.
        // Only the test is lowered; what was typed goes as it was.
        let host = (head.split(separator: ":").first ?? head).lowercased()
        guard looksLikeHost(host) else { return nil }

        // A local server almost never has a certificate, so https there is a
        // connection failure rather than a page. The same goes for a device
        // on the network by its name, printer.local or nas.lan.
        let local = host == "localhost"
            || host.hasSuffix(".localhost")
            || homeNetwork(host)
            || host == "127.0.0.1"
            || host == "0.0.0.0"
            || privateRange(host)
        return URL(string: (local ? "http://" : "https://") + text)
    }

    /// The endings only a home or office network gives a name: Bonjour's
    /// .local, and what routers hand out. No certificate authority names
    /// them, so https there is a failure, not a page.
    private static let homeNetworkEndings = ["local", "lan", "home", "home.arpa", "localdomain", "internal"]

    /// A name that only means something on a home or office network, in
    /// lower case: umbrel.local, nas.lan, router.home.arpa.
    static func homeNetwork(_ host: String) -> Bool {
        homeNetworkEndings.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// The private ranges, where Docker and many offices put their machines.
    /// Four numbers and nothing more, as Dialogs.isLoopback has it: 10.io is
    /// a website, not 10.0.0.0/8.
    private static func privateRange(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard parts.count == 4, octets.count == 4 else { return false }
        return octets[0] == 10
            || (octets[0] == 192 && octets[1] == 168)
            || (octets[0] == 172 && (16...31).contains(octets[1]))
    }

    /// Dev servers say they are listening on 0.0.0.0 — every address this
    /// Mac has — and print that as the address to open. WebKit refuses to go
    /// there and shows nothing at all, where Chrome opens this Mac, so it is
    /// opened as localhost, the same server.
    public static func reachable(_ url: URL) -> URL? {
        guard url.host() == "0.0.0.0", ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        parts.host = "localhost"
        return parts.url
    }

    private static func looksLikeHost(_ host: String) -> Bool {
        if host == "localhost" { return true }

        // Four numbers is an address on the local network as often as not.
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false)
        if numbers.count == 4, numbers.allSatisfy({ UInt8($0) != nil }) { return true }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        guard labels.allSatisfy({ label in
            !label.isEmpty
                && !label.hasPrefix("-")
                && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }) else { return false }

        // The last label carries the weight: a dotted thing ending in letters is
        // a domain, a dotted thing ending in digits is a version number.
        let tld = labels[labels.count - 1]
        return tld.count >= 2 && tld.allSatisfy { $0.isLetter }
    }

    /// A page's address as the field shows it for editing: something that,
    /// sent as it is, goes back to the same page. The scheme is left off only
    /// when the field would put that very scheme back, and a bare "/" only
    /// when nothing follows it — a port, a query, a fragment, plain http to
    /// somewhere that isn't this Mac or the local network, all stay.
    public static func editable(_ page: URL) -> String {
        let full = page.absoluteString
        guard let scheme = page.scheme, full.lowercased().hasPrefix(scheme.lowercased() + "://") else { return full }
        let short = String(full.dropFirst(scheme.count + 3))
        var candidates = [short]
        if page.path() == "/", page.query() == nil, page.fragment() == nil, short.hasSuffix("/") {
            candidates.insert(String(short.dropLast()), at: 0)
        }
        for candidate in candidates {
            guard let back = url(from: candidate) else { continue }
            if back.absoluteString == full || back.absoluteString + "/" == full { return candidate }
        }
        return full
    }

    /// An address as a row shows it: without a leading www.
    public static func withoutWWW(_ address: String) -> String {
        address.lowercased().hasPrefix("www.") ? String(address.dropFirst(4)) : address
    }

    /// What the tab says before the page has told us its title: the address,
    /// with the parts nobody reads taken off.
    public static func pretty(_ url: URL) -> String {
        guard let host = url.host() else { return url.absoluteString }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let path = url.path()
        return path.isEmpty || path == "/" ? bare : bare + path
    }
}
