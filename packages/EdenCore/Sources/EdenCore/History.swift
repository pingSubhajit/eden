import Combine
import Foundation

// Where you have been, so the field can finish the address for you. Kept in one
// small file next to the app's own settings, written a moment after a visit
// rather than on every keystroke.

/// What a site's other pages add to its home in suggestions, on this device
/// alone. Kept apart from the visits made to the home itself, which are what
/// is shown and synced: added in with them, nothing could tell which were
/// left once a page was cleared.
private struct Credits: Codable, Equatable, Sendable {
    var count = 0
    var last = Date.distantPast

    static func + (a: Self, b: Self) -> Self {
        Credits(count: min(History.mostVisits, a.count + b.count), last: max(a.last, b.last))
    }

    /// No more than `left`, the visits still on the pages that earned them,
    /// could have earned, and as of no later. What was cleared needs no
    /// record of what it gave: nothing stays that the rest can't explain.
    func within(_ left: Self) -> Self {
        Credits(count: min(count, left.count), last: min(last, left.last))
    }
}

private struct Visit: Codable, Equatable, Sendable {
    public var url: String
    public var key: String
    public var title: String
    public var count: Int
    public var last: Date
    // A single spelling keeps its dates here. With several spellings,
    // each sync item holds the dates for its own address.
    var times: [Date]?
    var origins: [History.Origin?]?
    /// An untitled homepage can be a real visit. Older files didn't say
    /// which entries were made only to suggest a site's front page.
    var homeCredit: Bool? = false
    /// Only a home you went to yourself has these. A home there only for its
    /// pages (homeCredit) is all credit, and its count and date are theirs.
    /// Older files have none: their homes' counts hold both (History.read).
    var credits: Credits?

    // Older devices sync each spelling separately. Keep its share of the
    // total so reading an old file never looks like an edit or a deletion.
    // A page visited at just one address needs no extra data on disk.
    var spellings: [String: SyncedVisit]?

    // The most recent address's sync key, rebuilt from its URL on load.
    // Keeping it here saves parsing every URL on the main thread each sync.
    var address: String?
    private enum CodingKeys: CodingKey { case url, key, title, count, last, times, origins, homeCredit, credits, spellings }

    var earned: Credits? { homeCredit == true ? Credits(count: count, last: last) : credits }

    /// How much it counts for in suggestions, and as of when.
    var rank: Credits {
        homeCredit == true ? Credits(count: count, last: last) : Credits(count: count, last: last) + (credits ?? Credits())
    }

    var items: [String: SyncedVisit] {
        if let spellings { return spellings }
        return [address ?? key: SyncedVisit(url: url, title: title, count: count, last: last.timeIntervalSince1970, times: times, origins: origins)]
    }

    /// `was` is the page so far, for the credits its items don't hold.
    static func grouped(_ items: [String: SyncedVisit], key: String, was: Visit? = nil) -> Visit? {
        let newest = items.sorted { a, b in
            a.value.last == b.value.last ? a.key > b.key : a.value.last > b.value.last
        }
        guard let (address, page) = newest.first else { return nil }
        let total = newest.reduce(0) { min(History.mostVisits, $0 + $1.value.count) }
        let title = newest.first { !$0.value.title.isEmpty }?.value.title ?? ""
        return Visit(url: page.url, key: key, title: title, count: total, last: Date(timeIntervalSince1970: page.last),
                     times: items.count == 1 ? page.times : nil, origins: items.count == 1 ? page.origins : nil,
                     credits: History.isHome(key) ? was?.earned ?? Credits() : nil,
                     spellings: items.count > 1 ? items : nil, address: address == key ? nil : address)
    }
}

private struct PageText: Sendable {
    public let address: String
    public let searchable: String
    public let host: String
    public let homepage: Bool
    public let findable: String
    public let initials: Fuzzy.Initials
    /// Prefixes its visits count for: host, host/team, host/team/api.
    public let trail: [String]
    public var weight = 0.0
}

private struct LoadedHistory: Sendable {
    public var visits: [String: Visit] = [:]
    public var pageText: [String: PageText] = [:]
    public var weights: [String: Double] = [:]
    public var visitedHosts: Set<String> = []
    public var cleaned = false
    public var corrupt = false
}

// Quitting may need the result before the main queue gets its turn. The work
// still runs off that queue; only the final write waits for it.
private final class HistoryLoad: @unchecked Sendable {
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var loaded = LoadedHistory()

    public init() { group.enter() }

    public func finish(_ result: LoadedHistory) {
        lock.lock()
        loaded = result
        lock.unlock()
        group.leave()
    }

    public func result() -> LoadedHistory {
        group.wait()
        lock.lock()
        defer { lock.unlock() }
        return loaded
    }
}

@MainActor
public final class History: ObservableObject {
    private var visits: [String: Visit] = [:] {
        didSet {
            recentCache = nil
            topCache = nil
            guard !publishingLoad else { return }
            objectWillChange.send()
            noteRecent()
        }
    }
    /// Sent when the last few places have changed, for the History menu,
    /// once a turn at most. The menu bar is drawn from the window's changes,
    /// and passing on every change to the history — a background tab's
    /// title counting its unread mail, say — drew every window and the menu
    /// bar again for a list that was the same.
    public let recentChanges = PassthroughSubject<Void, Never>()
    /// The timeline and sync need one notice even when a visit changed
    /// outside the handful of pages shown by the menu.
    public let visitChanges = PassthroughSubject<Void, Never>()
    /// What the menu was last drawn from: which places, in order, and whether
    /// each had a title yet (an untitled one shows its address). Not the
    /// title itself: one that keeps ticking is the same list for the menu.
    private struct Shown: Equatable {
        let url: URL
        let titled: Bool
    }
    private var recentShown: [Shown]?
    private var recentQueued = false
    private func noteRecent() {
        guard !recentQueued else { return }
        recentQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            recentQueued = false
            visitChanges.send()
            let now = recent().map { Shown(url: $0.url, titled: !$0.title.isEmpty) }
            guard now != recentShown else { return }
            recentShown = now
            recentChanges.send()
        }
    }
    /// The last few places, as the History menu lists them. The menu bar is
    /// drawn again whenever anything in the window changes — every key typed
    /// into the address field included — and sorting the whole history for
    /// it each time cost more than everything else a key press does.
    private var recentCache: [Trace]?
    /// The sites gone to most, as an empty address field lists them; worked
    /// out again only once the history has changed.
    private var topCache: [Trace]?
    /// Something in memory the file doesn't have yet.
    private var owed = false
    /// A write waiting out `save`'s pause.
    private var pausing = false
    /// Visits counted at most: far more than anyone makes, and room to add.
    /// Told the address of a page forgotten, so what the app keeps for it
    /// beside the history — the Mac's icons — goes too.
    public static var forgotten: ((URL) -> Void)?

    public nonisolated static let mostVisits = 1_000_000_000
    /// Places kept: in the file, and in memory once a session has run long
    /// enough to be cut (see `prune`).
    public nonisolated static let cap = 2_000
    /// How far memory may run past `cap` before it is cut back to it, so a
    /// busy day's browsing sorts the history once every few hundred pages
    /// and not once for each. Also how many of the newest places the cut
    /// keeps whatever they score.
    public static let slack = 250
    /// These are derived once when a visit enters memory. Suggestions run on
    /// every keystroke, so neither URL parsing nor address formatting belongs
    /// in that loop.
    private var pageText: [String: PageText] = [:]
    /// Frecency under each address prefix, as of `epoch`, faded on reading.
    private var weights: [String: Double] = [:]
    private let epoch = Date()
    /// Frecency's month, in seconds.
    nonisolated private static let fading = 30.0 * 86_400
    /// A name the app merely knows: under one fresh visit.
    private static let knownWeight = log(1.5)
    private var visitedHosts: Set<String> = []

    /// Its file: history.json for Personal, one of its own for each other
    /// profile (see Profiles.swift).
    private let fileName: String
    /// Its profile deleted: nothing more is written.
    private var retired = false
    private var loading: HistoryLoad?
    private var duringLoad: [(History) -> Void] = []
    private var publishingLoad = false
    /// The places you deleted here, by sync key, and when: only these are
    /// deleted on your other devices too (see `understands`). A place that
    /// leaves because the history is full is not one of them. Kept beside
    /// the history, for a month.
    private var erased: [String: Double] = [:]
    nonisolated static let erasedLife = 30.0 * 86_400

    public init(file: String = "history.json", read: @escaping @Sendable (URL) -> Data? = { try? Data(contentsOf: $0) }) {
        fileName = file
        // Small, and read here rather than through `read`, which may wait.
        if let data = try? Data(contentsOf: Store.file(History.erasedName(file))),
           let kept = try? JSONDecoder().decode([String: Double].self, from: data) {
            let now = Date().timeIntervalSince1970
            erased = kept.filter { now - $0.value < History.erasedLife }
        }
        load(read: read)
    }

    /// Its profile deleted: emptied, its file removed, and nothing written again.
    public func retire() {
        retired = true
        visits = [:]
        pageText = [:]
        weights = [:]
        visitedHosts = []
        Disk.remove(file)
    }

    /// URL identity ignores fragments, normalizes only the scheme and host,
    /// and keeps the spelling and encoding of the path and query intact.
    public nonisolated static func identity(for url: URL) -> String {
        keys(for: url).address
    }

    /// Only history groups paths with and without trailing slashes. Open
    /// tabs and the addresses used for sync still need the exact path.
    nonisolated private static func keys(for url: URL) -> (address: String, page: String) {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return (url.absoluteString, url.absoluteString)
        }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        parts.user = nil
        parts.password = nil
        parts.fragment = nil
        // An absent path and a lone slash have always meant the same home page.
        if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
        let address = parts.string ?? url.absoluteString
        var path = parts.percentEncodedPath
        guard path != "/", path.hasSuffix("/") else { return (address, address) }
        while path.last == "/" { path.removeLast() }
        parts.percentEncodedPath = path.isEmpty ? "/" : path
        return (address, parts.string ?? address)
    }

    /// A page as it is kept: without a name and password written into its
    /// address. They were never part of which page it is, and the history
    /// file is no place for a password. Nil if they can't be taken off.
    public nonisolated static func kept(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        guard parts.user != nil || parts.password != nil else { return url }
        parts.user = nil
        parts.password = nil
        return parts.url
    }

    private static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    nonisolated private static func isHomepage(_ url: URL) -> Bool {
        url.path(percentEncoded: true).allSatisfy { $0 == "/" }
    }

    nonisolated private static func pageText(for url: URL, title: String = "") -> PageText {
        var shownURL = url
        if var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.fragment = nil
            shownURL = parts.url ?? url
        }
        let address = Address.editable(shownURL)
        let searchable = stripped(address)
        let host = (shownURL.host()?.lowercased() ?? "")
        let bareHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let findable = title.lowercased() + " " + searchable
        return PageText(
            address: address,
            searchable: searchable,
            host: bareHost,
            homepage: isHomepage(shownURL),
            findable: findable,
            initials: Fuzzy.Initials(findable),
            trail: trail(of: searchable)
        )
    }

    nonisolated private static func trail(of searchable: String) -> [String] {
        let own = searchable.hasSuffix("/") ? String(searchable.dropLast()) : searchable
        let path = own.prefix { $0 != "?" && $0 != "#" }
        var trail = path.indices.filter { path[$0] == "/" }.map { String(path[..<$0]) }
        if path.endIndex < own.endIndex { trail.append(String(path)) }
        return trail + [own]
    }

    public nonisolated static func stripped(_ address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespaces).lowercased()
        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
        }
        if text.hasPrefix("www.") { text = String(text.dropFirst(4)) }
        return text
    }

    private func remember(_ visit: Visit) {
        guard let page = URL(string: visit.url) else { return }
        var text = History.pageText(for: page, title: visit.title)
        text.weight = weight(of: visit)
        if let old = pageText[visit.key] { credit(old, by: -old.weight) }
        credit(text, by: text.weight)
        pageText[visit.key] = text
        if !text.host.isEmpty { visitedHosts.insert(text.host) }
    }

    private func weight(of visit: Visit) -> Double {
        History.weight(of: visit, epoch: epoch)
    }

    nonisolated private static func weight(of visit: Visit, epoch: Date) -> Double {
        let rank = visit.rank
        return Double(rank.count) * exp(rank.last.timeIntervalSince(epoch) / fading)
    }

    private func credit(_ text: PageText, by weight: Double) {
        for prefix in text.trail {
            let had = weights[prefix] ?? 0
            let now = had + weight
            // Taking the last page's share back out leaves nothing, or a
            // crumb of rounding, and either way the prefix is no longer
            // anyone's: left in, every address ever visited keeps a key here.
            weights[prefix] = now > had * 1e-9 ? now : nil
        }
    }

    /// The key of the home a page's visits are credited to. The host shown in
    /// the field folds www, schemes and ports together, so homes are told
    /// apart by their full keys. A search at the front door ("/?q=") is a
    /// page of its own, and credits none.
    nonisolated private static func home(of key: String) -> String? {
        if isHome(key) { return key }
        guard let url = URL(string: key), !isHomepage(url) else { return nil }
        return homepage(of: url).map(identity(for:))
    }

    /// Asked of every page at each sync, so read off the key: its first
    /// slash after the host is its last character.
    nonisolated fileprivate static func isHome(_ key: String) -> Bool {
        guard let scheme = key.range(of: "://") else { return false }
        return key[scheme.upperBound...].firstIndex(of: "/") == key.index(before: key.endIndex)
    }

    nonisolated private static func homepage(of url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.user = nil
        parts.password = nil
        parts.percentEncodedPath = "/"
        parts.percentEncodedQuery = nil
        parts.fragment = nil
        return parts.url
    }

    // MARK: - writing

    public func record(_ url: URL, title: String, origin: Origin? = nil) {
        record(url, title: title, at: Date(), origin: origin)
    }

    func record(_ url: URL, title: String, at date: Date, origin: Origin? = nil) {
        if loading != nil { duringLoad.append { $0.record(url, title: title, at: date, origin: origin) } }
        guard History.isWeb(url), let url = History.kept(url) else { return }

        // Reading a deep page is also, in the way that matters here, another
        // visit to the site. Without this, typing three letters offers the
        // article you happened to open last week rather than the front page —
        // and nobody types a domain meaning to land halfway down it.
        if !History.isHomepage(url), let homeURL = History.homepage(of: url) {
            let root = History.identity(for: homeURL)
            var home = visits[root] ?? Visit(
                url: homeURL.absoluteString, key: root, title: "", count: 0, last: date, homeCredit: true
            )
            // A credit can move the home up in suggestions, but it is
            // not a new visit to the home itself.
            if home.homeCredit == true {
                home.count = min(History.mostVisits, home.count + 1)
                home.last = date
            } else {
                home.credits = (home.credits ?? Credits()) + Credits(count: 1, last: date)
            }
            visits[root] = home
            remember(home)
        }

        add(url, title: title, last: date, imported: nil, origin: origin)
        save()
    }

    /// Memory is cut back to `cap` places once it is `slack` past it: otherwise
    /// a session that never restarts holds, and the field scans on every key,
    /// every page it has ever seen. The newest `slack` places stay whatever
    /// they score — a page opened a minute ago scores about 1, under any older
    /// page visited twice, and it must not leave the History window and the
    /// field while it is still the page you are on. The rest of the cap goes
    /// to the highest `score`, the order the file keeps (see `write`, which
    /// holds the file to the top `cap` alone). What goes takes its text and
    /// its share of every prefix with it.
    private func prune() {
        guard visits.count > History.cap + History.slack else { return }
        let now = Date()
        let newest = visits.values.sorted { $0.rank.last > $1.rank.last }.prefix(History.slack)
        var kept = Set(newest.map(\.key))
        let best = visits.values
            .filter { !kept.contains($0.key) }
            .sorted { History.score($0, now: now) > History.score($1, now: now) }
            .prefix(History.cap - History.slack)
        kept.formUnion(best.map(\.key))
        let dropped = Set(visits.keys).subtracting(kept)
        visits = visits.filter { kept.contains($0.key) }
        for key in dropped {
            if let old = pageText.removeValue(forKey: key) { credit(old, by: -old.weight) }
        }
        // Once, not as each page goes: asking whether another page still has
        // the host, for each of a few hundred, would scan the rest each time.
        visitedHosts = Set(pageText.values.lazy.map(\.host).filter { !$0.isEmpty })
    }

    /// Somewhere another browser has been. Counted as it was counted there,
    /// so a site visited daily for a year outranks one seen once — the day
    /// you switch, the field already knows you.
    public func take(_ url: URL, title: String, count: Int, last: Date) {
        if loading != nil { duringLoad.append { $0.take(url, title: title, count: count, last: last) } }
        guard History.isWeb(url), let url = History.kept(url) else { return }
        add(url, title: title, last: last, imported: count)
    }

    private func add(_ url: URL, title: String, last: Date, imported: Int?, origin: Origin? = nil) {
        let (address, key) = History.keys(for: url)
        guard !key.isEmpty else { return }
        // The first real visit to a home there only for its pages starts from
        // nothing: what they earned stays apart, as its credits.
        let was = visits[key]
        var items = was?.homeCredit == true ? [:] : was?.items ?? [:]
        var page = items[address] ?? SyncedVisit(url: url.absoluteString, title: title, count: 0,
                                                 last: last.timeIntervalSince1970)
        if items[address] == nil {
            page.keep([Stamp(date: last, origin: origin)])
        } else if imported == nil || last.timeIntervalSince1970 > page.last {
            page.add(last, origin: origin)
        }
        if let imported {
            // Bringing in the same history twice must not double its visits.
            page.count = min(History.mostVisits, max(page.count, imported))
            if last.timeIntervalSince1970 > page.last {
                page.last = last.timeIntervalSince1970
                page.url = url.absoluteString
            }
            if page.title.isEmpty { page.title = title }
        } else {
            page.count = min(History.mostVisits, page.count + 1)
            page.url = url.absoluteString
            page.last = last.timeIntervalSince1970
            if !title.isEmpty { page.title = title }
        }
        items[address] = page
        guard let visit = Visit.grouped(items, key: key, was: was) else { return }
        visits[key] = visit
        remember(visit)
        if erased.removeValue(forKey: History.syncKey(address)) != nil { keepErased() }
        prune()
    }

    /// After a batch of `take`s.
    public func settle() { save() }

    /// A page's title usually lands a beat after the page does.
    public func retitle(_ url: URL, _ title: String) {
        if loading != nil { duringLoad.append { $0.retitle(url, title) } }
        let (address, key) = History.keys(for: url)
        guard !title.isEmpty, var seen = visits[key] else { return }
        // A tab still open at the older address can keep changing its title.
        // That title belongs to its own visit, even when the row shows another.
        let first: Bool
        if var items = seen.spellings {
            guard var page = items[address], page.title != title else { return }
            first = page.title.isEmpty
            page.title = title
            items[address] = page
            guard let updated = Visit.grouped(items, key: key, was: seen) else { return }
            seen = updated
        } else {
            guard address == (seen.address ?? key), seen.title != title else { return }
            first = seen.title.isEmpty
            seen.title = title
        }
        let joins = seen.homeCredit == true
        if joins {
            seen.credits = seen.earned
            seen.count = 1
        }
        seen.homeCredit = false
        let cached = joins ? nil : recentCache
        visits[key] = seen
        recentCache = cached?.map { trace in
            trace.key == key
                ? Trace(key: key, address: trace.address, title: seen.title, url: trace.url, last: trace.last, count: trace.count)
                : trace
        }
        remember(seen)
        // Only the title a page lands with is written at once. One that keeps
        // changing after it — an inbox counting its mail — would rewrite the
        // whole file each time, so it waits for the next visit's write, or
        // for quitting.
        if first { save() } else { owed = true }
    }

    /// Include the implicit homepage entries the suggestion engine credits
    /// on each visit. The history list deliberately leaves those out.
    public func forget(since cutoff: Date) {
        if loading != nil { duringLoad.append { $0.forget(since: cutoff) } }
        // Asked of the visits themselves. A page's `last` is only a summary:
        // rounded on its way through seconds since 1970, and earlier than
        // some of its visits if the clock was put back. Credits have no
        // visits of their own, so their `last` is all there is to ask.
        let start = cutoff.timeIntervalSince1970
        let keys = Set(visits.values.lazy.filter { page in
            if let earned = page.earned, earned.last.timeIntervalSince1970 >= start { return true }
            return page.homeCredit != true && page.items.values.contains { $0.reaches(cutoff) }
        }.map(\.key))
        remove(keys, local: true) { _, item in item.stamps(before: cutoff) }
    }

    public func forget() {
        if loading != nil { duringLoad.append { $0.forget() } }
        let now = Date().timeIntervalSince1970
        for visit in syncedVisits() { markErased(visit, at: now) }
        keepErased()
        visits = [:]
        pageText = [:]
        weights = [:]
        visitedHosts = []
        save()
    }

    /// Everywhere you have been, newest first, for the window that shows it.
    public struct Trace: Identifiable, Equatable {
        public let key: String
        /// A reversible address for display; `key` is the stable URL identity.
        public let address: String
        public let title: String
        public let url: URL
        public let last: Date
        public let count: Int

        public init(key: String, address: String, title: String, url: URL, last: Date, count: Int) {
            self.key = key
            self.address = address
            self.title = title
            self.url = url
            self.last = last
            self.count = count
        }

        public var id: String { key }
    }

    public func everything(matching typed: String = "") -> [Trace] {
        let needle = typed.trimmingCharacters(in: .whitespaces).lowercased()
        return visits.values
            // Every visit to a page also credits its domain, so the address
            // field can offer the front door. Leave those credits out here.
            .filter { $0.homeCredit != true }
            .filter {
                needle.isEmpty
                    || pageText[$0.key]?.searchable.contains(needle) == true
                    || $0.title.lowercased().contains(needle)
            }
            .sorted { $0.last > $1.last }
            .compactMap { visit in
                URL(string: visit.url).map {
                    Trace(
                        key: visit.key,
                        address: pageText[visit.key]?.address ?? visit.key,
                        title: visit.title,
                        url: $0,
                        last: visit.last,
                        count: visit.count
                    )
                }
            }
    }

    /// The device that opened the page. Its current name comes from
    /// iCloud, so renaming it never changes the identity of a visit.
    public struct Origin: Codable, Hashable, Sendable {
        public let id: String
        public let kind: DeviceTabs.Kind

        public init(id: String, kind: DeviceTabs.Kind) {
            self.id = id
            self.kind = kind
        }
    }

    /// A row in the timeline. Suggestions, imports and the Mac menu still
    /// ask for one Trace per address, regardless of the number of visits.
    public struct Moment: Identifiable, Equatable, Sendable {
        public struct ID: Hashable, Sendable {
            public let key: String
            public let date: Date
            public let origin: Origin?
        }
        public let id: ID
        public let url: URL
        public let title: String
    }

    public func timeline() -> [Moment] {
        var rows: [Moment] = []
        for visit in visits.values where visit.homeCredit != true {
            for (address, item) in visit.items {
                guard let url = URL(string: item.url) else { continue }
                for stamp in item.stamps {
                    rows.append(Moment(id: .init(key: address, date: stamp.date, origin: stamp.origin), url: url, title: item.title))
                }
            }
        }
        return rows.sorted {
            if $0.id.date == $1.id.date {
                if $0.id.key == $1.id.key { return ($0.id.origin?.id ?? "") < ($1.id.origin?.id ?? "") }
                return $0.id.key < $1.id.key
            }
            return $0.id.date > $1.id.date
        }
    }

    public func forget(visits ids: Set<Moment.ID>) {
        if loading != nil { duringLoad.append { $0.forget(visits: ids) } }
        let pages = Set(ids.compactMap { URL(string: $0.key).map { History.keys(for: $0).page } })
        remove(pages, local: true) { address, item in
            item.stamps.filter { !ids.contains(.init(key: address, date: $0.date, origin: $0.origin)) }
        }
    }

    public func forget(_ key: String) {
        // Replay just the page. The file may hold another page or a real
        // visit to the home that the early visit credited.
        if loading != nil { duringLoad.append { $0.forget(key) } }
        let key = URL(string: key).map { History.keys(for: $0).page } ?? key
        remove([key], local: true)
    }

    private func markErased(_ visit: Visit, at time: Double, keeping live: [String: SyncedVisit] = [:]) {
        for address in visit.items.keys where live[address] == nil { erased[History.syncKey(address)] = time }
    }

    // The icon index uses exact paths, so each spelling can leave a trace.
    private func forgetIcons(_ visit: Visit, keeping live: [String: SyncedVisit] = [:]) {
        guard visit.homeCredit != true, let forgotten = History.forgotten else { return }
        for (address, item) in visit.items where live[address] == nil {
            if let url = URL(string: item.url) { forgotten(url) }
        }
    }

    /// The homes of the pages in `keys`, and those in `credited`, as they are
    /// to be once only `kept` is left of those pages: nil for one there only
    /// for its pages, with none left.
    private func homes(of keys: Set<String>, keeping kept: [String: Visit], credited: Set<String>) -> [String: Visit?] {
        let credited = credited.union(keys.compactMap(History.home)).filter { visits[$0] != nil }
        let hosts = Set(credited.compactMap { pageText[$0]?.host })
        guard !hosts.isEmpty else { return [:] }
        var left: [String: Credits] = [:]
        for (key, text) in pageText where !text.homepage && hosts.contains(text.host) {
            guard let page = keys.contains(key) ? kept[key] : visits[key],
                  let home = History.home(of: key), credited.contains(home) else { continue }
            left[home] = (left[home] ?? Credits()) + Credits(count: page.count, last: page.last)
        }
        var homes: [String: Visit?] = [:]
        for key in credited {
            guard let was = visits[key], let credits = was.earned?.within(left[key] ?? Credits()) else { continue }
            if was.homeCredit == true {
                var home = was
                home.count = max(1, credits.count)
                home.last = credits.last
                homes[key] = .some(left[key] == nil ? nil : home)
            } else if var home = keys.contains(key) ? kept[key] : was {
                home.credits = credits
                homes[key] = home
            }
        }
        return homes
    }

    private func remove(_ keys: Set<String>, local: Bool, credited: Set<String> = [],
                        keeping remains: ((String, SyncedVisit) -> [Stamp])? = nil) {
        guard !keys.isEmpty || !credited.isEmpty else { return }
        let pages = keys.compactMap { visits[$0] }.filter { $0.homeCredit != true }
        let now = Date().timeIntervalSince1970
        var kept: [String: Visit] = [:]
        for page in pages {
            // Only erase an address when its last known visit goes.
            var older: [String: SyncedVisit] = [:]
            if let remains {
                for (address, var item) in page.items {
                    let dates = item.stamps
                    let remaining = remains(address, item)
                    guard let last = remaining.last else { continue }
                    if remaining.count != dates.count {
                        item.count = max(remaining.count, item.count - (dates.count - remaining.count))
                        item.keep(remaining)
                        item.last = last.date.timeIntervalSince1970
                    }
                    older[address] = item
                }
                if let rest = Visit.grouped(older, key: page.key, was: page) { kept[page.key] = rest }
            }
            if local { markErased(page, at: now, keeping: older) }
            // A site's "/" icon can belong to bookmarks, so only forget
            // icons for actual pages that went.
            forgetIcons(page, keeping: older)
        }
        if local && !pages.isEmpty { keepErased() }
        var removed = keys.filter { kept[$0] == nil && visits[$0]?.homeCredit == false }
        for (key, home) in homes(of: keys, keeping: kept, credited: credited) {
            if let home { kept[key] = home } else { removed.insert(key) }
        }
        kept = kept.filter { visits[$0.key] != $0.value }
        guard !removed.isEmpty || !kept.isEmpty else { return }
        for page in kept.values { remember(page) }
        for key in removed {
            if let old = pageText.removeValue(forKey: key) { credit(old, by: -old.weight) }
        }
        visitedHosts = Set(pageText.values.lazy.map(\.host).filter { !$0.isEmpty })
        // Publish once, after the field's indexes agree, without copying
        // the whole history to drop one page and its home.
        func update(_ visits: inout [String: Visit]) {
            for key in removed { visits[key] = nil }
            for (key, page) in kept { visits[key] = page }
        }
        update(&visits)
        save()
    }

    /// The last eight places, newest first; worked out again only once the
    /// history has changed.
    public func recent() -> [Trace] {
        if let recentCache { return recentCache }
        // One pass keeping the newest eight, as `everything()` would list
        // them, rather than sorting the whole history and making a Trace of
        // every visit for the first eight of them.
        var newest: [(visit: Visit, url: URL)] = []
        for visit in visits.values where visit.homeCredit != true {
            if newest.count == 8, let last = newest.last, visit.last <= last.visit.last { continue }
            guard let url = URL(string: visit.url) else { continue }
            let at = newest.firstIndex { visit.last > $0.visit.last } ?? newest.count
            newest.insert((visit, url), at: at)
            if newest.count > 8 { newest.removeLast() }
        }
        let made = newest.map { visit, url in
            Trace(key: visit.key, address: pageText[visit.key]?.address ?? visit.key, title: visit.title,
                  url: url, last: visit.last, count: visit.count)
        }
        recentCache = made
        return made
    }

    /// The sites you go to most, often and lately (`frecency`), best first:
    /// one place a site, the one of its pages you go to most. A site counts
    /// as its best page, not the sum of them: every visit to a deep page is
    /// already a visit to its front page too (see `record`), so the front
    /// page holds the site's whole count, and adding the pages under it
    /// counted each visit twice. What an address field offers before
    /// anything is typed, as Zen's and Safari's do.
    public func topSites(limit: Int = 6) -> [Trace] {
        let all = topCache ?? rankSites()
        topCache = all
        return Array(all.prefix(limit))
    }

    /// Every site, best first, as `topSites` lists them: twenty kept, more
    /// than any list asks for.
    private func rankSites() -> [Trace] {
        let now = Date()
        var best: [String: (visit: Visit, score: Double)] = [:]
        for visit in visits.values {
            guard let host = pageText[visit.key]?.host, !host.isEmpty else { continue }
            let score = frecency(visit, now: now)
            if score > best[host]?.score ?? -1 { best[host] = (visit, score) }
        }
        return best.values
            .sorted { $0.score > $1.score }
            .prefix(20)
            .compactMap { site in
                guard let url = URL(string: site.visit.url) else { return nil }
                return Trace(key: site.visit.key, address: pageText[site.visit.key]?.address ?? site.visit.key,
                             title: site.visit.title, url: url, last: site.visit.last, count: site.visit.count)
            }
    }

    // MARK: - reading

    /// Best matches first: `score = fit × log(2 + popularity)`.
    public func suggestions(for typed: String, limit: Int = 5) -> [Suggestion] {
        let needle = strip(typed)
        // An empty field proposes nothing. A list of guesses in front of
        // someone who has not yet said what they want is noise, and it is in
        // the way of the one thing they came here to do.
        guard !needle.isEmpty else { return [] }

        let bytes = Array(needle.utf8)
        let words = needle.split(whereSeparator: \.isWhitespace).map { Array($0.utf8) }
        let fade = exp(-Date().timeIntervalSince(epoch) / History.fading)
        // Only the best few are kept while scanning, in order, and only those
        // become suggestions. Making one for every match in a big history,
        // only to sort them all and keep five, was work thrown away each key.
        var best: [(Suggestion, Double)] = []
        // Higher first, then the shorter key, then whichever came first: the
        // order a stable sort of every match would have left them in.
        func ahead(_ score: Double, _ key: String, of other: (Suggestion, Double)) -> Bool {
            score == other.1 ? key.utf8.count < other.0.key.utf8.count : score > other.1
        }
        func offer(_ key: String, _ score: Double, _ make: () -> Suggestion?) {
            if best.count == limit, let last = best.last, !ahead(score, key, of: last) { return }
            guard let made = make() else { return }
            best.insert((made, score), at: best.firstIndex { ahead(score, key, of: $0) } ?? best.endIndex)
            if best.count > limit { best.removeLast() }
        }
        func visited(_ visit: Visit, _ text: PageText, _ fit: Double) {
            let popularity = max(0, (text.trail.last.flatMap { weights[$0] } ?? 0) * fade)
            offer(text.address, fit * log(2 + popularity)) {
                URL(string: visit.url).map { Suggestion(key: text.address, title: visit.title, url: $0, kind: .visited) }
            }
        }
        func known(_ site: (host: String, title: String, findable: String), _ fit: Double) {
            offer(site.host, fit * History.knownWeight) {
                URL(string: "https://" + site.host).map { Suggestion(key: site.host, title: site.title, url: $0, kind: .known) }
            }
        }

        for (key, text) in pageText {
            guard History.holds(words, text.findable),
                  let fit = History.fit(bytes, words, address: text.searchable, findable: text.findable),
                  let visit = visits[key]
            else { continue }
            visited(visit, text, fit)
        }
        for site in History.knownText where !visitedHosts.contains(site.host) {
            guard History.holds(words, site.findable),
                  let fit = History.fit(bytes, words, address: site.host, findable: site.findable)
            else { continue }
            known(site, fit)
        }

        // Only a word of four letters or more can need a second pass.
        guard best.count < limit, bytes.count >= 4 else { return best.map(\.0) }
        let fuzzy = words.map(Fuzzy.Word.init)
        guard fuzzy.contains(where: \.allowsTypo) else { return best.map(\.0) }
        for (key, text) in pageText {
            guard Fuzzy.hasTypo(fuzzy, in: text.findable, initials: text.initials),
                  let visit = visits[key] else { continue }
            visited(visit, text, 1)
        }
        for site in History.knownText where !visitedHosts.contains(site.host) {
            guard Fuzzy.match(fuzzy, in: site.findable) == 0 else { continue }
            known(site, 1)
        }

        return best.map(\.0)
    }

    /// Every word somewhere in the page.
    nonisolated private static func holds(_ words: [[UInt8]], _ findable: String) -> Bool {
        var findable = findable
        return findable.withUTF8 { text in words.allSatisfy { Fuzzy.contains(text, $0) } }
    }

    /// 4 address starts with it, 3 a word of the host does, 2 every word
    /// starts a word of title or address, 1 found inside a word. Title and
    /// path from three letters: "ui" is in nearly every page.
    nonisolated private static func fit(_ needle: [UInt8], _ words: [[UInt8]], address: String, findable: String) -> Double? {
        var address = address, findable = findable
        if let named = address.withUTF8({ text -> Double? in
            if text.starts(with: needle) { return 4 }
            let end = text.firstIndex { [UInt8(ascii: "/"), UInt8(ascii: "?"), UInt8(ascii: "#")].contains($0) } ?? text.endIndex
            return Fuzzy.startsWord(needle, in: UnsafeBufferPointer(rebasing: text[..<end])) ? 3 : nil
        }) {
            return named
        }
        guard needle.count >= 3 else { return nil }
        return findable.withUTF8 { text in words.allSatisfy { Fuzzy.startsWord($0, in: text) } ? 2 : 1 }
    }

    /// How often each site has been visited, for site search to weigh one
    /// against another (SiteSearch.match): every page on its host and the
    /// host's subdomains, or under its path for one like google.com/maps —
    /// so a site counts at least as often as any part of it.
    public func visits(to sites: [String]) -> [String: Int] {
        let wanted = sites.map { site -> (site: String, host: String, path: String) in
            let bare = site.lowercased().hasPrefix("www.") ? String(site.lowercased().dropFirst(4)) : site.lowercased()
            let host = bare.split(separator: "/", maxSplits: 1).first.map(String.init) ?? bare
            return (site, host, String(bare.dropFirst(host.count)))
        }
        var counts: [String: Int] = [:]
        for visit in visits.values {
            guard let text = pageText[visit.key] else { continue }
            for one in wanted where text.host == one.host || text.host.hasSuffix("." + one.host) {
                if !one.path.isEmpty {
                    guard text.searchable.hasPrefix(one.host + one.path) else { continue }
                    let rest = text.searchable.dropFirst(one.host.count + one.path.count)
                    guard rest.first.map({ "/?#".contains($0) }) ?? true else { continue }
                }
                counts[one.site, default: 0] = min(History.mostVisits, counts[one.site, default: 0] + visit.count)
            }
        }
        return counts
    }

    /// What the field should draw greyed out after the caret: the rest of the
    /// best match, or nothing if it doesn't carry on from what was typed.
    public func completion(for typed: String, among options: [Suggestion]) -> String? {
        guard !typed.isEmpty else { return nil }
        // One letter finishes only the top row, and only when it is the
        // front door of a site you have been to: "x" becomes x.com, as in
        // Safari and Chrome (#696). A room inside a site, a name the app
        // merely knows, or a lower row waits for a second letter.
        let single = typed.count == 1
        if single, let first = options.first?.kind, first != .visited { return nil }
        for option in single ? Array(options.prefix(1)) : options {
            for (key, target) in History.endings(of: option) {
                guard key.count >= typed.count else { continue }
                if single, key.contains("/") || key.contains("?") || key.contains("#") { continue }
                let prefix = String(key.prefix(typed.count))
                guard prefix.caseInsensitiveCompare(typed) == .orderedSame else { continue }
                let rest = String(key.dropFirst(typed.count))
                guard let completed = Address.url(from: typed + rest),
                      History.identity(for: completed) == target
                else { continue }
                return rest.isEmpty ? nil : rest
            }
        }
        return nil
    }

    /// Where Return goes once the grey ending has finished the field: the
    /// row it was finished from, at that row's own address, as a click on
    /// the row goes. A site visited at its www is finished without it, and
    /// Return went to the bare name, which the site then sent on, and could
    /// draw as signed out where a click on the same row came in signed in.
    /// Rows are looked through in the order the ending was looked for in.
    /// Nil when no place's row reads exactly as the field does, and the
    /// words are taken as an address as before.
    public static func finishedPlace(_ completed: String, among options: [Suggestion]) -> URL? {
        let text = completed.trimmingCharacters(in: .whitespaces)
        // The field as it reads, as completion checked it: a row whose path
        // differs only in case is another page, not this one.
        guard !text.isEmpty, let typed = Address.url(from: text) else { return nil }
        let wanted = identity(for: typed)
        let places = options.filter { option in
            guard option.tab == nil else { return false }
            switch option.kind {
            case .visited, .bookmark, .known: return true
            default: return false
            }
        }
        for option in places {
            for (key, target) in endings(of: option)
            where key.caseInsensitiveCompare(text) == .orderedSame && target == wanted {
                return option.url
            }
        }
        return nil
    }

    /// What a row can be finished as, and the page that has to come of it.
    /// Its address as shown; and for a www site, the name without the www,
    /// as the field always finished it: "app" still becomes apple.com, and
    /// the site sends you on to its www. Only the www is let go of: the
    /// scheme, the port and the path's case still have to come out the same.
    private static func endings(of option: Suggestion) -> [(String, String)] {
        var found = [(option.key, identity(for: option.url))]
        if option.key.lowercased().hasPrefix("www."),
           var parts = URLComponents(url: option.url, resolvingAgainstBaseURL: false),
           let host = parts.host, host.lowercased().hasPrefix("www.") {
            parts.host = String(host.dropFirst(4))
            if let bare = parts.url { found.append((String(option.key.dropFirst(4)), identity(for: bare))) }
        }
        return found
    }

    /// Often, and lately. A month-old visit counts for about a third of a
    /// fresh one, which is roughly how long a habit takes to stop being one.
    private func frecency(_ visit: Visit, now: Date) -> Double {
        History.score(visit, now: now)
    }

    nonisolated private static func score(_ visit: Visit, now: Date) -> Double {
        let rank = visit.rank
        let days = max(0, now.timeIntervalSince(rank.last) / 86_400)
        return Double(rank.count) * exp(-days / 30)
    }

    private func strip(_ typed: String) -> String { History.stripped(typed) }

    // MARK: - the file

    private var file: URL { Store.file(fileName).standardizedFileURL }

    private func load(read: @escaping @Sendable (URL) -> Data?) {
        let job = HistoryLoad()
        loading = job
        let file = file, epoch = epoch
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            job.finish(History.read(file, epoch: epoch, read: read))
            DispatchQueue.main.async { [weak self] in self?.loaded(job) }
        }
    }

    nonisolated private static func read(_ file: URL, epoch: Date, read: (URL) -> Data?) -> LoadedHistory {
        var result = LoadedHistory()
        guard let data = read(file) else { return result }
        guard let list = try? JSONDecoder().decode([Visit].self, from: data) else {
            result.corrupt = true
            return result
        }
        // Keys written by an older Eden can meet under the new rule:
        // they are merged, never trusted to be unique.
        var pages: [String: [String: SyncedVisit]] = [:]
        var credits = Set<String>()
        var earned: [String: Credits] = [:]
        var split = Set<String>()
        for saved in list {
            for var item in saved.items.values {
                guard let url = URL(string: item.url), let clean = History.kept(url) else { continue }
                let (address, key) = History.keys(for: clean)
                if item.url != clean.absoluteString || saved.key != key { result.cleaned = true }
                item.url = clean.absoluteString
                item.count = min(max(item.count, 0), mostVisits)
                // Only a plain, untitled "/" could have been generated
                // by an older Eden. Any real spelling wins when rows meet.
                let credit = saved.homeCredit ?? (item.title.isEmpty && clean.path() == "/"
                    && clean.query() == nil && clean.fragment() == nil)
                if credit {
                    if pages[key] != nil && !credits.contains(key) { continue }
                    credits.insert(key)
                } else if credits.remove(key) != nil {
                    pages[key] = nil
                }
                if !credit, saved.credits == nil, isHome(key), let extra = item.splitCredits() {
                    earned[key, default: Credits()] = earned[key, default: Credits()] + extra
                    split.insert(key)
                    result.cleaned = true
                }
                if let old = pages[key]?[address] {
                    item = merged(old, item)
                    result.cleaned = true
                }
                pages[key, default: [:]][address] = item
            }
            if let had = saved.credits, let url = URL(string: saved.url).flatMap(kept) {
                let key = keys(for: url).page
                earned[key] = earned[key, default: Credits()] + had
            }
        }
        var loaded: [String: Visit] = [:]
        for (key, items) in pages { loaded[key] = Visit.grouped(items, key: key) }
        for key in credits { loaded[key]?.homeCredit = true }
        // What was just split from a home may be from pages cleared since.
        var left: [String: Credits] = [:]
        if !split.isEmpty {
            for page in loaded.values where !isHome(page.key) {
                guard let home = home(of: page.key), split.contains(home) else { continue }
                left[home] = (left[home] ?? Credits()) + Credits(count: page.count, last: page.last)
            }
        }
        for (key, had) in earned where loaded[key]?.homeCredit == false && isHome(key) {
            loaded[key]?.credits = split.contains(key) ? had.within(left[key] ?? Credits()) : had
        }
        History.rehomeCredits(&loaded)
        result.visits = loaded
        for visit in loaded.values {
            guard let url = URL(string: visit.url) else { continue }
            var text = History.pageText(for: url, title: visit.title)
            text.weight = weight(of: visit, epoch: epoch)
            for prefix in text.trail { result.weights[prefix, default: 0] += text.weight }
            result.pageText[visit.key] = text
            if !text.host.isEmpty { result.visitedHosts.insert(text.host) }
        }
        return result
    }

    private func loaded(_ job: HistoryLoad) {
        guard loading === job else { return }
        let result = job.result()
        loading = nil
        guard !retired else { duringLoad = []; return }
        if result.corrupt { Store.quarantine(file) }
        publishingLoad = true
        pageText = result.pageText
        weights = result.weights
        visitedHosts = result.visitedHosts
        visits = result.visits
        // Mutations are also shown as they happen; replaying them over the
        // file keeps their order, including a clear followed by a new visit.
        let pending = duringLoad
        duringLoad = []
        for change in pending { change(self) }
        publishingLoad = false
        objectWillChange.send()
        noteRecent()
        // And written without them now, not at the next visit (Security).
        if result.cleaned || owed { save() }
    }

    /// The same page twice: its visits added up, the latest date, and a
    /// title if either had one.
    nonisolated private static func merged(_ a: SyncedVisit, _ b: SyncedVisit) -> SyncedVisit {
        var kept = a.last >= b.last ? a : b
        kept.keep(Array(Set(a.stamps + b.stamps).sorted().suffix(SyncedVisit.limit)))
        kept.count = min(mostVisits, a.count + b.count)
        if kept.title.isEmpty { kept.title = a.last >= b.last ? b.title : a.title }
        return kept
    }

    /// Before 1.0.4, every deep page also credited https:// and its host
    /// without www, whatever the scheme, port or www the page was on. Such a
    /// credit, with no title and nothing else on its own origin, moves to the
    /// front door its pages actually used: left where it was, it would be
    /// offered next to the one new visits credit, the same site twice.
    nonisolated private static func rehomeCredits(_ visits: inout [String: Visit]) {
        // Visits per front door, by host without www, from the deeper pages.
        var doors: [String: [String: Int]] = [:]
        for visit in visits.values {
            guard let url = URL(string: visit.url), let host = url.host()?.lowercased(),
                  !isHomepage(url),
                  let home = homepage(of: url)
            else { continue }
            let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            doors[bare, default: [:]][identity(for: home), default: 0] += visit.count
        }
        for (key, credit) in visits {
            guard credit.homeCredit == true,
                  let url = URL(string: credit.url),
                  url.scheme == "https", url.port == nil, url.query() == nil,
                  isHomepage(url),
                  let host = url.host()?.lowercased(), !host.hasPrefix("www."),
                  let used = doors[host], used[key] == nil,
                  let door = used.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key,
                  let doorURL = URL(string: door)
            else { continue }
            visits[key] = nil
            let moved = Credits(count: credit.count, last: credit.last)
            var home = visits[door] ?? Visit(url: doorURL.absoluteString, key: door, title: "", count: 0,
                                             last: .distantPast, homeCredit: true)
            let earned = (home.earned ?? Credits()) + moved
            if home.homeCredit == true {
                home.count = earned.count
                home.last = earned.last
            } else {
                home.credits = earned
            }
            visits[door] = home
        }
    }

    /// Coalesced: a busy minute of browsing writes the file once, not thirty
    /// times, and never on the main thread.
    private func save() {
        owed = true
        guard !pausing, !retired else { return }
        pausing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.pausing = false
            self?.write(now: false)
        }
    }

    /// Quitting: whatever the file doesn't have yet — the write still waiting
    /// out `save`'s pause, a title that changed since — made before the
    /// process ends rather than never.
    public func flush() {
        if let loading { loaded(loading) }
        write(now: true)
    }

    private func write(now: Bool) {
        guard loading == nil else { return }
        guard owed else { return }
        owed = false
        guard !retired else { return }
        let date = Date()
        // A cap, so the file can't grow without end. What goes is what has
        // been visited least and longest ago. Memory also keeps its newest
        // places through a session (see `prune`), so the file cuts to the cap
        // by score on its own.
        let snapshot = visits
        Disk.write(file, now: now) {
            let list = Array(snapshot.values.sorted { History.score($0, now: date) > History.score($1, now: date) }.prefix(History.cap))
            return try? JSONEncoder().encode(list)
        }
    }

    /// Somewhere to start on the first day, before there is any history to go
    /// on. Ranked below anything actually visited, and dropped from the list
    /// the moment you have been there yourself.
    private static let known: [(String, String)] = [
        ("google.com", "Google"), ("mail.google.com", "Gmail"),
        ("drive.google.com", "Google Drive"), ("calendar.google.com", "Google Calendar"),
        ("maps.google.com", "Google Maps"), ("youtube.com", "YouTube"),
        ("github.com", "GitHub"), ("figma.com", "Figma"), ("vercel.com", "Vercel"),
        ("notion.so", "Notion"), ("linear.app", "Linear"), ("slack.com", "Slack"),
        ("discord.com", "Discord"), ("x.com", "X"), ("linkedin.com", "LinkedIn"),
        ("instagram.com", "Instagram"), ("reddit.com", "Reddit"),
        ("news.ycombinator.com", "Hacker News"), ("stackoverflow.com", "Stack Overflow"),
        ("claude.ai", "Claude"), ("chatgpt.com", "ChatGPT"),
        ("dribbble.com", "Dribbble"), ("behance.net", "Behance"),
        ("awwwards.com", "Awwwards"), ("mobbin.com", "Mobbin"),
        ("siteinspire.com", "SiteInspire"), ("are.na", "Are.na"),
        ("pinterest.com", "Pinterest"), ("framer.com", "Framer"),
        ("webflow.com", "Webflow"), ("developer.apple.com", "Apple Developer"),
        ("swift.org", "Swift"), ("npmjs.com", "npm"), ("supabase.com", "Supabase"),
        ("stripe.com", "Stripe"), ("shopify.com", "Shopify"),
        ("cloudflare.com", "Cloudflare"), ("netlify.com", "Netlify"),
        ("apple.com", "Apple"), ("spotify.com", "Spotify"), ("netflix.com", "Netflix"),
        ("wikipedia.org", "Wikipedia"), ("deepl.com", "DeepL"), ("loom.com", "Loom"),
        ("amazon.fr", "Amazon"), ("leboncoin.fr", "leboncoin"), ("lemonde.fr", "Le Monde"),
    ]

    /// The same, prepared once for the looser search.
    private static let knownText = known.map { host, title in
        (host: host, title: title, findable: title.lowercased() + " " + host)
    }
}

// MARK: - syncing (CloudSync)

/// A place you have been, as it syncs: its address, title, how often and
/// when last.
private struct Stamp: Hashable, Comparable {
    let date: Date
    let origin: History.Origin?

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.date != rhs.date { return lhs.date < rhs.date }
        return (lhs.origin?.id ?? "") < (rhs.origin?.id ?? "")
    }
}

public struct SyncedVisit: Codable, Equatable, Sendable {
    public var url: String
    public var title: String
    public var count: Int
    public var last: Double
    var times: [Date]?
    var origins: [History.Origin?]?
    static let limit = 128

    // Older devices know one time, even when the count was higher.
    var recorded: [Date] { times ?? [Date(timeIntervalSince1970: last)] }

    // Keep the dates readable by earlier releases. Only pair the two
    // arrays here, before any sorting, removal or limit is applied.
    fileprivate var stamps: [Stamp] {
        let dates = recorded
        let sources = origins?.count == dates.count ? origins : nil
        return dates.enumerated().map { Stamp(date: $1, origin: sources?[$0] ?? nil) }
    }

    /// Whether any visit was made at the cutoff or after it. An entry from an
    /// older device has only `last`, already rounded to seconds since 1970,
    /// so it is held against the cutoff rounded the same way.
    fileprivate func reaches(_ cutoff: Date) -> Bool {
        times?.contains { $0 >= cutoff } ?? (last >= cutoff.timeIntervalSince1970)
    }

    fileprivate func stamps(before cutoff: Date) -> [Stamp] {
        guard times != nil else { return reaches(cutoff) ? [] : stamps }
        return stamps.filter { $0.date < cutoff }
    }

    /// Takes off what the visits' own dates don't explain, for a home from
    /// before its pages' credits were kept apart. Visits whose dates were
    /// never kept can't be told from credits, and go with them.
    fileprivate mutating func splitCredits() -> Credits? {
        let own = recorded
        guard let newest = own.last?.timeIntervalSince1970, count > own.count || last > newest else { return nil }
        let extra = Credits(count: max(0, count - own.count), last: Date(timeIntervalSince1970: last))
        count = min(count, own.count)
        last = min(last, newest)
        return extra
    }

    /// A device yet to be updated still adds its pages' visits to the home it
    /// sends. A date none of the home's own visits has gives that away.
    @discardableResult
    fileprivate mutating func dropSentCredits() -> Credits? {
        guard let newest = times?.last, last > newest.timeIntervalSince1970, let url = URL(string: url),
              History.isHome(History.identity(for: url)) else { return nil }
        return splitCredits()
    }

    fileprivate mutating func keep(_ stamps: [Stamp]) {
        times = stamps.map(\.date)
        origins = stamps.contains { $0.origin != nil } ? stamps.map(\.origin) : nil
    }

    // An older client can send the dates back without their origins.
    // Recover only exact matches. Never attribute a new date to the writer.
    fileprivate func restoring(_ previous: [Stamp]) -> [Stamp] {
        let current = stamps
        guard !previous.isEmpty, current.contains(where: { $0.origin == nil }) else { return current }
        // After an upgrade, only the older dates may be missing a device.
        // A known anonymous visit can also share its date with an attributed
        // visit. Keeping that row must not restore a deliberate deletion.
        let byDate = Dictionary(grouping: previous, by: \.date)
        return current.flatMap { stamp -> [Stamp] in
            guard stamp.origin == nil, let prior = byDate[stamp.date],
                  !prior.contains(stamp) else { return [stamp] }
            return prior
        }
    }

    mutating func add(_ date: Date, origin: History.Origin? = nil) {
        var visits = stamps
        let next = Stamp(date: date, origin: origin)
        if let last = visits.last, next <= last {
            if visits.contains(next) { return }
            visits.append(next)
            visits.sort()
        } else {
            visits.append(next)
        }
        keep(Array(visits.suffix(Self.limit)))
    }

    /// Both devices changed the same address since their last agreement.
    /// A date missing from either copy is a removal only if it was in that
    /// agreement. New visits on either device survive, even when offline.
    static func reconcile(local: SyncEntry, remote: SyncEntry, base: SyncEntry?) -> SyncEntry? {
        // Credits come off before the merge, which would hide what gives them
        // away. A later visit to the home hides it too, but the device that
        // sent them never takes any off: if the copy last agreed on had some,
        // one with as many visits without a date still has them.
        var before = base?.v.flatMap { SyncMerge.value(Self.self, $0) }
        let credits = before?.dropSentCredits()?.count
        func visit(_ entry: SyncEntry) -> Self? {
            var visit = entry.v.flatMap { SyncMerge.value(Self.self, $0) }
            if visit?.dropSentCredits() == nil, let credits, let copy = visit, copy.count - copy.recorded.count >= credits {
                _ = visit?.splitCredits()
            }
            return visit
        }
        guard local.v != remote.v, remote != base, local != base,
              let a = visit(local), let b = visit(remote),
              a.times != nil, b.times != nil else { return nil }
        let known = before?.stamps ?? []
        let left = a.restoring(known)
        let right = b.restoring(known)
        let removed = Set(known).subtracting(left).union(Set(known).subtracting(right))
        let combined = Set(left).union(right).subtracting(removed)
        let dates = Array(combined.sorted().suffix(limit))
        var result = SyncEntry(v: nil, t: max(local.t, remote.t) + 0.001, d: local.d)
        guard let last = dates.last else { return result }
        var visit = SyncMerge.wins(local, over: remote) ? a : b
        visit.keep(dates)
        visit.last = last.date.timeIntervalSince1970
        // The count includes visits older than the timestamp limit. A
        // missing date still counts if it simply rolled off the front, but
        // not if the other device deliberately removed that same visit.
        let older = max(0, min(before?.count ?? 0, History.mostVisits) - known.count)
        func deletions(_ copy: Self, dates: [Stamp]) -> Set<Stamp> {
            let lost = Set(known).subtracting(dates)
            let rolled = max(0, min(copy.count, History.mostVisits) - dates.count - older)
            return Set(lost.sorted().dropFirst(rolled))
        }
        let deleted = deletions(a, dates: left).union(deletions(b, dates: right))
        // Count the shared past once. Either device may have added more
        // visits since than its entire list can show.
        func overflow(_ copy: Self, dates: [Stamp]) -> Int {
            max(0, min(copy.count, History.mostVisits) - older - Set(dates).union(known).count)
        }
        // Once a device takes its pages' credits off a home, the copy they
        // agreed on before must not count them back in.
        func undated(_ copy: Self, dates: [Stamp]) -> Int { max(0, min(copy.count, History.mostVisits) - dates.count) }
        let shared = min(older, undated(a, dates: left), undated(b, dates: right))
        let unseen = shared + overflow(a, dates: left) + overflow(b, dates: right)
        visit.count = min(History.mostVisits, unseen + combined.count + removed.subtracting(deleted).count)
        guard let text = SyncMerge.text(visit) else { return nil }
        result.v = text
        return result
    }
}

extension History {
    /// Whether the history has finished reading its file. Until then what it
    /// holds is not all there is, and nothing in it is synced or forgotten:
    /// a place not read yet is not a place forgotten.
    public var isLoaded: Bool { loading == nil }

    /// The key a place syncs under.
    public nonisolated static func syncKey(_ key: String) -> String { "visit:" + key }

    /// Every place, as `visit:<identity>` items: the ones listed in the
    /// History window, not the credit each site's front door gets from its
    /// pages, which every device works out for itself.
    public func syncItems() -> [String: String] {
        guard isLoaded else { return [:] }
        var out: [String: String] = [:]
        for visit in syncedVisits() {
            for (address, item) in visit.items {
                out[History.syncKey(address)] = SyncMerge.text(item)
            }
        }
        return out
    }

    private func syncedVisits() -> [Visit] {
        visits.values.filter { $0.homeCredit != true }
    }

    /// The places as every device now agrees on them: one new or changed
    /// elsewhere taken in, one deleted elsewhere forgotten here. A place this
    /// history is too full to keep — it would score under every place here —
    /// is left out rather than taken and cut again at once. Written soon.
    public func applySynced(_ live: [String: String]) {
        guard isLoaded else { return }
        var changed = false
        let now = Date()
        let full = visits.count >= History.cap
        let floor = full ? visits.values.map { History.score($0, now: now) }.min() ?? 0 : 0
        var pages: [String: [String: SyncedVisit]] = [:]
        var restored = false
        for (key, text) in live where key.hasPrefix("visit:") {
            guard var item = SyncMerge.value(SyncedVisit.self, text),
                  let url = URL(string: item.url), History.isWeb(url), let clean = History.kept(url) else { continue }
            let (address, page) = History.keys(for: clean)
            guard key == History.syncKey(address) else { continue }
            if erased.removeValue(forKey: key) != nil { restored = true }
            item.url = clean.absoluteString
            item.count = min(max(item.count, 0), History.mostVisits)
            // A reconciled timeline includes removals. Only legacy items
            // need the old count and any more recent local visits.
            if item.times != nil {
                let prior = visits[page]?.items[address]?.stamps ?? []
                let dates = Array(Set(item.restoring(prior)).sorted().suffix(SyncedVisit.limit))
                guard !dates.isEmpty else { continue }
                item.keep(dates)
                item.count = max(item.count, dates.count)
                item.dropSentCredits()
            } else if let held = visits[page]?.items[address], visits[page]?.homeCredit != true {
                if held.times != nil {
                    item.keep(held.stamps)
                    if item.last > held.last { item.add(Date(timeIntervalSince1970: item.last)) }
                }
                item.count = max(held.count, item.count)
                if held.last > item.last {
                    item.last = held.last
                    item.url = held.url
                }
                // A title can change long after the visit that supplied it.
                if item.title.isEmpty { item.title = held.title }
            }
            pages[page, default: [:]][address] = item
        }
        if restored { keepErased() }
        let gone = Set(syncedVisits().lazy.filter { pages[$0.key] == nil }.map(\.key))
        // The homes of pages that stay, but lost visits cleared elsewhere.
        var credited = Set<String>()
        for (key, items) in pages {
            guard let visit = Visit.grouped(items, key: key, was: visits[key]), visits[key] != visit else { continue }
            if let held = visits[key] {
                forgetIcons(held, keeping: items)
                if visit.count < held.count || visit.last < held.last, let home = History.home(of: key) {
                    credited.insert(home)
                }
            } else if full, History.score(visit, now: now) <= floor { continue }
            visits[key] = visit
            remember(visit)
            changed = true
        }
        // An incoming page can keep the same home as one that just went.
        // Remove those pages before the cap can evict them without notice.
        remove(gone, local: false, credited: credited)
        if changed {
            prune()
            save()
        }
    }

    /// Whether a sync key is one this history speaks for, now, once its file
    /// is read: a place it holds, or one you deleted here. Only those can be
    /// found missing and deleted everywhere; a place that left because the
    /// history was full, or that was never taken in, is carried for the
    /// devices that keep it.
    public func understands(_ key: String) -> Bool {
        guard key.hasPrefix("visit:"), isLoaded else { return false }
        if erased[key] != nil { return true }
        let address = String(key.dropFirst("visit:".count))
        guard let url = URL(string: address) else { return false }
        guard let visit = visits[History.keys(for: url).page], visit.homeCredit != true else { return false }
        return visit.items[address] != nil
    }

    nonisolated static func erasedName(_ file: String) -> String {
        (file.hasSuffix(".json") ? String(file.dropLast(5)) : file) + "-erased.json"
    }

    private func keepErased() {
        guard !retired else { return }
        let now = Date().timeIntervalSince1970
        erased = erased.filter { now - $0.value < History.erasedLife }
        let snapshot = erased
        Disk.write(Store.file(History.erasedName(fileName))) { try? JSONEncoder().encode(snapshot) }
    }
}

