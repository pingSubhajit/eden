import AppKit
import EdenCore
import Observation

/// Posts belong to the feed. They never become tabs until opened.
struct FeedItem: Codable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var link: URL
}

@MainActor
enum LiveFolders {
    nonisolated static let most = 12
    static let every: TimeInterval = 30 * 60
    private static var timer: Timer?
    private static var fetching: [UUID: Task<Void, Never>] = [:]

    /// A failed refresh changes only the heading's tooltip. Don't rewrite
    /// the file or rebuild every window's pins to show it.
    @Observable fileprivate final class Status {
        var failed: Set<UUID> = []
    }
    private static let status = Status()
    static var failed: Set<UUID> { status.failed }

    static func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: every, repeats: true) { _ in
            MainActor.assumeIsolated { refreshAll() }
        }
        timer?.tolerance = 5 * 60
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { refreshAll() }
    }

    static func refreshAll() {
        Pins.load()
        guard Pins.groupsBySpace.values.contains(where: { $0.contains(where: \.isLive) }) else { return }
        for space in Spaces.read() {
            for group in Pins.groups(space.id) where group.isLive { refresh(group.id, in: space.id) }
        }
    }

    /// A second Refresh joins the first. Look up the folder again when the
    /// reply arrives. It may have moved, changed its name or gone away.
    @discardableResult
    static func refresh(_ id: UUID, in space: UUID,
                        load: @escaping (URL) async -> Result<Feed.Read, Feed.Problem> = Feed.load) -> Task<Void, Never>? {
        guard let feed = Pins.groups(space).first(where: { $0.id == id })?.feed else { return nil }
        if let task = fetching[id] { return task }
        let task = Task {
            let result = await load(feed)
            fetching[id] = nil
            guard let current = Pins.keptGroup(id), current.group.feed == feed else { return }
            switch result {
            case .success(let read):
                status.failed.remove(id)
                var groups = Pins.groups(current.space)
                guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
                groups[index].items = Feed.keepingIDs(read.items, from: current.group.items ?? [])
                Pins.setGroups(current.space, groups, from: nil)
            case .failure:
                status.failed.insert(id)
            }
        }
        fetching[id] = task
        return task
    }

    static func forget(_ id: UUID) {
        status.failed.remove(id)
    }

    static func ask(for browser: Browser) {
        guard browser.canAddLiveFolder else { return }
        let space = browser.spaceID
        Ask.name("New Live Folder",
                 detail: "Enter a feed or site address. Eden checks for new posts every half hour on this Mac.",
                 placeholder: "https://example.com/feed.xml", confirm: "Add") { [weak browser] text in
            guard browser?.spaceID == space, browser?.canAddLiveFolder == true else { return }
            guard let url = Feed.address(text) else {
                Ask.tell("That isn’t a web address", detail: "A feed’s address starts with https:// or http://.")
                return
            }
            Task { [weak browser] in
                let result = await Feed.load(url)
                guard let browser, browser.spaceID == space, browser.canAddLiveFolder else { return }
                switch result {
                case .success(let read): browser.newLiveFolder(read)
                case .failure(let problem): Ask.tell("No feed found", detail: problem.said(url))
                }
            }
        }
    }
}

extension Browser {
    var canAddLiveFolder: Bool { !isPopup && !retired && !shut && active?.shy != true }

    @discardableResult
    func newLiveFolder(_ read: Feed.Read) -> UUID? {
        guard canAddLiveFolder, Feed.isWeb(read.feed) else { return nil }
        let made = TabGroup(id: UUID(), name: PinFolder.name(read.title), collapsed: false,
                            feed: read.feed, items: read.items)
        saveKeptGroups(keptGroups + [made])
        return made.id
    }

    /// The post came from no tab, so it never joins the front tab's group.
    func openFeedItem(_ item: FeedItem) {
        guard Feed.isWeb(item.link) else { return }
        open(item.link, foreground: true, from: active, loose: true)
    }
}

/// A feed fetched and read. Pure but for `load`, so the tests can hold it.
enum Feed {
    /// What a feed said: its name, its address (the one found, when a page's
    /// was given), and its latest posts, at most LiveFolders.most.
    struct Read: Equatable {
        var title: String
        var feed: URL
        var items: [FeedItem]
    }

    enum Problem: Error, Equatable {
        case network, tooBig, notAFeed

        func said(_ url: URL) -> String {
            switch self {
            case .network: "\(url.host() ?? url.absoluteString) couldn’t be reached."
            case .tooBig: "What \(url.host() ?? url.absoluteString) sent is too large to be a feed."
            case .notAFeed: "There’s no RSS or Atom feed at \(url.absoluteString), nor one that page points to."
            }
        }
    }

    static let maxBytes = 2_000_000

    /// What was typed, as an address: a bare `example.com/feed` is https.
    static func address(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        let full = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: full), isWeb(url) else { return nil }
        return url
    }

    static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.host()?.isEmpty == false && url.user() == nil && url.password() == nil
    }

    /// A session of its own that keeps nothing and sends no sign-in.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpAdditionalHeaders = [
            "Accept": "application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.9, text/html;q=0.5, */*;q=0.1",
        ]
        return URLSession(configuration: config, delegate: Redirects(), delegateQueue: nil)
    }()

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(request.url.map(Feed.isWeb) == true ? request : nil)
        }
    }

    /// The feed at `url`, or, for a page, the feed the page points to.
    static func load(_ url: URL) async -> Result<Read, Problem> {
        switch await fetch(url) {
        case .failure(let problem): return .failure(problem)
        case .success(let page):
            if let read = parse(page.data, url: url, base: page.address) { return .success(read) }
            guard let found = discover(page.data, page: page.address), found != url, found != page.address
            else { return .failure(.notAFeed) }
            switch await fetch(found) {
            case .failure(let problem): return .failure(problem)
            case .success(let feed):
                guard let read = parse(feed.data, url: found, base: feed.address) else { return .failure(.notAFeed) }
                return .success(read)
            }
        }
    }

    /// Resolve relative links at the final address, but keep the address
    /// that was requested. A redirect may be good for just one fetch.
    private static func fetch(_ url: URL) async -> Result<(data: Data, address: URL), Problem> {
        guard isWeb(url) else { return .failure(.notAFeed) }
        do {
            let (bytes, response) = try await session.bytes(from: url)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let address = http.url, isWeb(address) else { return .failure(.network) }
            if response.expectedContentLength > maxBytes { return .failure(.tooBig) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes { return .failure(.tooBig) }
            }
            return .success((data, address))
        } catch {
            return .failure(.network)
        }
    }

    /// A refetch's posts wearing the ids they already had, by link, so the
    /// column doesn't draw the same post anew and an unchanged feed changes
    /// nothing on disk.
    static func keepingIDs(_ fresh: [FeedItem], from old: [FeedItem]) -> [FeedItem] {
        let ids = Dictionary(old.map { ($0.link, $0.id) }, uniquingKeysWith: { a, _ in a })
        return fresh.map { item in
            var item = item
            if let id = ids[item.link] { item.id = id }
            return item
        }
    }

    // MARK: - reading

    /// RSS 2.0 (and 1.0) or Atom; nil for anything else, a web page among
    /// them. A feed that breaks off part way keeps the posts read before.
    static func parse(_ data: Data, url: URL, base: URL? = nil) -> Read? {
        guard data.count <= maxBytes else { return nil }
        let reader = FeedReader(base: base ?? url)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let complete = parser.parse()
        guard reader.isFeed, complete || !reader.items.isEmpty else { return nil }
        let title = clean(reader.title ?? "", html: false)
        return Read(title: title.isEmpty ? (url.host() ?? "Live Folder") : title, feed: url, items: reader.items)
    }

    /// A page's own feed: the first `<link rel="alternate">` of an RSS or
    /// Atom type in it, against the page's address.
    static func discover(_ data: Data, page: URL) -> URL? {
        guard let html = String(data: data.prefix(maxBytes), encoding: .utf8)
                ?? String(data: data.prefix(maxBytes), encoding: .isoLatin1) else { return nil }
        let tags = html.matches(of: #/<link\b[^>]*>/#.ignoresCase())
        for tag in tags {
            let attributes = Self.attributes(String(tag.output))
            let rel = (attributes["rel"] ?? "").lowercased().split(separator: " ")
            let type = (attributes["type"] ?? "").lowercased()
            guard rel.contains("alternate"), type == "application/rss+xml" || type == "application/atom+xml",
                  let href = attributes["href"].map({ decode($0) }),
                  let url = URL(string: href.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: page)?.absoluteURL,
                  isWeb(url)
            else { continue }
            return url
        }
        return nil
    }

    /// A tag's attributes, names lowercased, quoted either way or not.
    private static func attributes(_ tag: String) -> [String: String] {
        var out: [String: String] = [:]
        for match in tag.matches(of: #/([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/#) {
            let value = match.output.2 ?? match.output.3 ?? match.output.4 ?? ""
            out[String(match.output.1).lowercased()] = String(value)
        }
        return out
    }

    /// A title as a line: tags taken out of one sent as HTML, entities a
    /// feed escaped twice read, and the spaces made one.
    static func clean(_ text: String, html: Bool) -> String {
        var text = text
        if html { text = text.replacing(#/<[^>]*>/#, with: "") }
        text = decode(text)
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The entities a title carries most: &amp; and friends, and numbers.
    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
                     "#39": "'", "hellip": "…", "mdash": "—", "ndash": "–", "rsquo": "’", "lsquo": "‘",
                     "rdquo": "”", "ldquo": "“"]
        return text.replacing(#/&(#[xX][0-9A-Fa-f]{1,6}|#[0-9]{1,7}|[A-Za-z]{2,8});/#) { match in
            let name = String(match.output.1)
            if let known = named[name] ?? named[name.lowercased()] { return known }
            let number: UInt32?
            if name.hasPrefix("#x") || name.hasPrefix("#X") { number = UInt32(name.dropFirst(2), radix: 16) }
            else if name.hasPrefix("#") { number = UInt32(name.dropFirst()) }
            else { number = nil }
            return number.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.output.0)
        }
    }
}

/// XMLParser's delegate for RSS and Atom: the feed's title, and each post's
/// title and link. Text is taken from the title, link and guid directly in a
/// channel, feed, item or entry, so a post's source or media title is not.
private final class FeedReader: NSObject, XMLParserDelegate {
    let base: URL
    var isFeed = false
    var title: String?
    var items: [FeedItem] = []

    private var seen: Set<URL> = []
    private var path: [(name: String, base: URL)] = []
    private var inPost = false
    private var postTitle: String?
    private var postHTML = false
    private var postLink: URL?
    private var postGuid: URL?
    private var guidIsLink = true
    /// The element whose text is being gathered, and how deep it started.
    private var gathering: (name: String, depth: Int)?
    private var text = ""
    private var titleHTML = false

    init(base: URL) { self.base = base }

    private func address(_ text: String) -> URL? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        return URL(string: value, relativeTo: path.last?.base ?? base)?.absoluteURL
    }

    private static func local(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        let name = Self.local(elementName)
        let parent = path.last?.name
        // A feed, an entry and even a single link can each set a base.
        // Resolve it against the parent and pop it with this element.
        let localBase = attributes["xml:base"].flatMap(address) ?? path.last?.base ?? base
        path.append((name, localBase))
        if path.count == 1 { isFeed = ["rss", "feed", "rdf"].contains(name) }
        guard isFeed, gathering == nil else { return }
        switch name {
        case "item", "entry":
            inPost = true
            postTitle = nil; postLink = nil; postGuid = nil; postHTML = false; guidIsLink = true
        case "title" where parent == "item" || parent == "entry" || parent == "channel" || parent == "feed":
            gathering = (name, path.count)
            text = ""
            titleHTML = ["html", "xhtml"].contains(attributes["type"]?.lowercased() ?? "")
        case "link" where inPost && (parent == "item" || parent == "entry"):
            if let href = attributes["href"] {
                // Atom: the page is the alternate link, or one with no rel.
                let rel = attributes["rel"]?.lowercased() ?? "alternate"
                if rel == "alternate", postLink == nil { postLink = address(href) }
            } else {
                gathering = (name, path.count)
                text = ""
            }
        case "guid" where inPost && parent == "item":
            guidIsLink = attributes["isPermaLink"]?.lowercased() != "false"
            gathering = (name, path.count)
            text = ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if gathering != nil { text += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if gathering != nil, let string = String(data: CDATABlock, encoding: .utf8) { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let name = Self.local(elementName)
        defer { path.removeLast() }
        if let gathering, gathering.depth == path.count, gathering.name == name {
            self.gathering = nil
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "title":
                if inPost { postTitle = value; postHTML = titleHTML } else if title == nil { title = value }
            case "link": if postLink == nil { postLink = address(value) }
            case "guid": postGuid = address(value)
            default: break
            }
            return
        }
        guard (name == "item" || name == "entry"), inPost else { return }
        inPost = false
        guard let link = postLink ?? (guidIsLink ? postGuid : nil),
              Feed.isWeb(link), seen.insert(link).inserted
        else { return }
        var said = Feed.clean(postTitle ?? "", html: postHTML)
        // No title: where it goes, as a bookmark with none reads.
        if said.isEmpty { said = (link.host() ?? "") + (link.path() == "/" ? "" : link.path()) }
        items.append(FeedItem(id: UUID(), title: String(said.prefix(300)), link: link))
        if items.count >= LiveFolders.most { parser.abortParsing() }
    }
}
