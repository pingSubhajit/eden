import EdenCore
import Foundation
import WebKit

extension Browser {
    var searchSites: [SearchSite] {
        let engine = settings.searchTemplate
        return [SearchSite(name: settings.engine.name(custom: settings.customEngine),
                           host: Engine.bareHost(of: engine) ?? "", template: engine)]
            + settings.keywords.map { SearchSite(name: $0.name, host: $0.name, template: $0.template) }
            + SearchSite.builtIn + learnedSearches.sites
    }
}

/// Each profile learns only from its own foreground pages. A description
/// cannot redirect the request or send search terms to a different origin.
@MainActor
final class LearnedSearches {
    private struct Entry: Codable, Sendable {
        let date: Date
        let site: SearchSite
    }

    private let file: URL?
    private var entries: [Entry]

    init(folder: URL?, profile: UUID) {
        let file = folder?.appendingPathComponent("search-sites-\(profile).json")
        self.file = file
        let saved = file.flatMap { try? Data(contentsOf: $0) }
        entries = saved.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    private func save() {
        guard let file else { return }
        if entries.isEmpty { Disk.remove(file) }
        else { Disk.write(file, now: true) { [entries] in try? JSONEncoder().encode(entries) } }
    }

    private var generation = 0
    var sites: [SearchSite] { entries.map(\.site) }

    func forget(since cutoff: Date?) {
        generation += 1
        entries.removeAll { $0.date >= (cutoff ?? .distantPast) }
        save()
    }

    func inspect(_ view: WKWebView, at page: URL) {
        guard page.scheme == "https", let host = page.host?.lowercased(),
              !SearchSite.builtIn.contains(where: { $0.host == Address.withoutWWW(host) }),
              !sites.contains(where: { $0.host == Address.withoutWWW(host) }) else { return }
        let script = #"document.querySelector('link[rel~="search"][type="application/opensearchdescription+xml"]')?.href"#
        let start = generation
        view.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self, weak view] result in
            guard case .success(let value) = result, let link = value as? String,
                  view?.url == page, view?.window != nil, self?.generation == start,
                  let url = URL(string: link), Self.sameOrigin(url, page) else { return }
            Task { [weak self] in await self?.read(url, for: page, host: host, start: start) }
        }
    }

    private func read(_ url: URL, for page: URL, host: String, start: Int) async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 10
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        var data = Data()
        do {
            for try await byte in bytes {
                guard data.count < 65536 else { return }
                data.append(byte)
            }
        } catch { return }
        guard generation == start, let result = OpenSearch.parse(data),
              Keyword.accepts(result.template), let target = Engine.url(for: "x", template: result.template),
              Self.sameOrigin(target, page), !sites.contains(where: { $0.host == Address.withoutWWW(host) }) else { return }
        entries.append(Entry(date: Date(), site: SearchSite(name: host, host: Address.withoutWWW(host), template: result.template)))
        if entries.count > 40 { entries.removeFirst() }
        save()
    }

    private nonisolated static func sameOrigin(_ url: URL, _ page: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil &&
            url.host?.lowercased() == page.host?.lowercased() && url.port == page.port
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
