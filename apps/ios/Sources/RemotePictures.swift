import EdenCore
import Network
import UIKit
import WebKit

/// The store is taken from the synced page's own space. A missing space
/// must never fall back to a picture from Personal.
struct RemotePicture: Hashable {
    let url: URL
    let space: UUID?
    let store: UUID?
    let canRecall: Bool

    @MainActor init?(_ page: DeviceTabs.Page, browser: Browser) {
        guard let url = Continuity.page(page.address) else { return nil }
        self.url = url
        space = page.space
        if let space, let known = browser.library.space(space) {
            canRecall = true
            switch known.storeKey(profileHome: Space.firstID) {
            case .profile: store = Tab.ordinaryStore.identifier
            case .space(let id): store = browser.stores.identifier(for: id)
            }
        } else {
            canRecall = false
            store = nil
        }
    }

    /// A local address on the Mac might mean a different machine here.
    /// Only the UI tests' own fixture server needs plain HTTP.
    static func canLoad(_ url: URL) -> Bool {
        #if DEBUG
        if Store.testing { return Continuity.page(url)?.host() == "localhost" && url.scheme == "http" }
        #endif
        return publicPage(url)
    }

    static func publicPage(_ url: URL) -> Bool {
        guard Continuity.page(url) != nil, let host = url.host()?.lowercased(), !host.hasSuffix(".") else { return false }
        return url.scheme?.lowercased() == "https" && host.contains(".") && host != "home.arpa" &&
            !host.contains(":") && host.last?.isNumber == false &&
            !["local", "lan", "home", "home.arpa", "localdomain", "internal", "localhost"]
                .contains { host.hasSuffix("." + $0) }
    }

    /// Split DNS can point an ordinary name at a home or office machine.
    /// Decline the whole name if any answer is local.
    static func destination(_ url: URL) async -> String? {
        guard canLoad(url), let host = url.host() else { return nil }
        return await Task.detached(priority: .utility) { () -> String? in
            var selected: String?
            var first: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, nil, &first) == 0, let first else { return nil }
            defer { freeaddrinfo(first) }
            var next: UnsafeMutablePointer<addrinfo>? = first
            while let entry = next?.pointee {
                guard let address = entry.ai_addr else { return nil }
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(address, entry.ai_addrlen, &buffer, socklen_t(buffer.count),
                                  nil, 0, NI_NUMERICHOST) == 0 else { return nil }
                let ip = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                guard routable(ip) else { return nil }
                if selected == nil || IPv4Address(ip) != nil { selected = ip }
                next = entry.ai_next
            }
            return selected
        }.value
    }

    nonisolated static func routable(_ ip: String) -> Bool {
        if let address = IPv4Address(ip) {
            let bytes = address.rawValue
            switch (bytes[0], bytes[1]) {
            case (0, _), (10, _), (100, 64...127), (127, _), (169, 254),
                 (172, 16...31), (192, 0), (192, 168), (198, 18...19), (224..., _):
                return false
            default: return true
            }
        }
        guard let address = IPv6Address(ip) else { return false }
        return address.rawValue[0] & 0xe0 == 0x20
    }

    /// Navigation delegates do not see stylesheets and images. Limit all
    /// requests, including redirects, to the origin checked above. Remove
    /// the compiled list from the store as soon as WebKit hands it over.
    static func originRules(_ url: URL) async -> WKContentRuleList? {
        guard let store = WKContentRuleListStore.default(), let host = url.host(), let scheme = url.scheme else { return nil }
        let port = url.port.map { ":\($0)" } ?? ""
        let origin = NSRegularExpression.escapedPattern(for: "\(scheme)://\(host)\(port)/")
        let rules = [
            ["trigger": ["url-filter": ".*"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^" + origin], "action": ["type": "ignore-previous-rules"]],
            ["trigger": ["url-filter": "^data:"], "action": ["type": "ignore-previous-rules"]]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: rules) else { return nil }
        let id = "eden-preview-" + UUID().uuidString
        let json = String(decoding: data, as: UTF8.self)
        let list = try? await store.compileContentRuleList(forIdentifier: id, encodedContentRuleList: json)
        try? await store.removeContentRuleList(forIdentifier: id)
        return list
    }
}

/// One queue for the device deck, independent of its views and gestures.
/// Restore every saved page before starting WebKit. Only one temporary
/// page is alive at a time. A different space never supplies its picture.
@MainActor @Observable
final class RemotePictures {
    static let saved = PagePictures(folder: Store.folder.appendingPathComponent("device-pictures"), most: 200)
    private var pictures: [RemotePicture: UIImage] = [:]

    /// Only the page facing out of each device stack survives the deck.
    /// Warm it from disk when sync supplies the tabs, without visiting a site.
    @MainActor @Observable
    final class Fronts {
        private var wanted = Set<RemotePicture>()
        private(set) var images: [RemotePicture: UIImage] = [:]

        func prepare(_ requests: [RemotePicture]) async {
            wanted = Set(requests)
            images = images.filter { wanted.contains($0.key) }
            await RemotePictures(fronts: self).fill(requests.filter { images[$0] == nil }, visit: false)
        }

        func remember(_ image: UIImage, for request: RemotePicture) {
            if wanted.contains(request) { images[request] = image }
        }

        func clear() { images.removeAll() }
    }

    private let fronts: Fronts

    init(fronts: Fronts = CardPictures.shared.fronts) {
        self.fronts = fronts
    }

    func image(for request: RemotePicture) -> UIImage? { pictures[request] ?? fronts.images[request] }

    private func remember(_ image: UIImage, for request: RemotePicture) {
        pictures[request] = image
        fronts.remember(image, for: request)
    }

    func fill(_ requests: [RemotePicture], visit: Bool = true) async {
        guard !requests.isEmpty else { return }
        let ticket = Self.saved.ticket()
        var missing: [RemotePicture] = []
        var seen = Set<RemotePicture>()
        for request in requests where seen.insert(request).inserted && pictures[request] == nil {
            guard !Task.isCancelled, ticket == Self.saved.ticket() else { return }
            if let image = await recalled(request) {
                guard !Task.isCancelled, ticket == Self.saved.ticket() else { return }
                remember(image, for: request)
            } else if visit && RemotePicture.canLoad(request.url) {
                missing.append(request)
            }
        }
        for request in missing {
            guard !Task.isCancelled, ticket == Self.saved.ticket(), UIApplication.shared.applicationState == .active else { return }
            guard let image = await preview(request.url), !Task.isCancelled, ticket == Self.saved.ticket(),
                  let data = image.jpegData(compressionQuality: 0.78) else { continue }
            Self.saved.keep(data, for: request.url, store: request.space, ticket: ticket)
            if let picture = UIImage(data: data) { remember(picture, for: request) }
        }
    }

    func recalled(_ request: RemotePicture) async -> UIImage? {
        if request.canRecall, let data = await PagePictures.shared.kept(for: request.url, store: request.store),
           let image = UIImage(data: data), Self.hasContent(image) { return image }
        guard let data = await Self.saved.kept(for: request.url, store: request.space),
              let image = UIImage(data: data), Self.hasContent(image) else { return nil }
        return image
    }

    private func preview(_ url: URL) async -> UIImage? {
        var connection: PreviewConnection?
        var proxies: [ProxyConfiguration] = []
        defer { connection?.stop() }
        // Only the simulator fixture server uses plain HTTP.
        if url.scheme?.lowercased() == "https" {
            guard let ip = await RemotePicture.destination(url), !Task.isCancelled,
                  let route = PreviewConnection(url: url, ip: ip) else { return nil }
            connection = route
            guard let proxy = await route.start() else { return nil }
            proxies = [proxy]
        }
        await withCheckedContinuation { ready in
            Shield.shared.whenReady { ready.resume() }
        }
        guard !Task.isCancelled, let rules = await RemotePicture.originRules(url),
              let stage = CardPictures.shared.stageInWindow(), !Task.isCancelled else { return nil }
        let configuration = Tab.configuration(private: true)
        configuration.websiteDataStore.proxyConfigurations = proxies
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.userContentController.add(rules)
        Shield.shared.protect(configuration.userContentController)
        let page = WKWebView(frame: stage.bounds, configuration: configuration)
        let policy = PreviewPolicy()
        page.navigationDelegate = policy
        page.isUserInteractionEnabled = false
        stage.addSubview(page)
        defer {
            page.stopLoading()
            page.navigationDelegate = nil
            page.removeFromSuperview()
        }
        page.load(URLRequest(url: url, timeoutInterval: CardPictures.patience))
        do {
            let end = Date().addingTimeInterval(CardPictures.patience)
            while !policy.finished && !policy.failed && Date() < end {
                try await Task.sleep(for: .milliseconds(100))
            }
            guard policy.finished, !policy.failed, page.window != nil else { return nil }
            try await Task.sleep(for: .milliseconds(300))
            let options = WKSnapshotConfiguration()
            options.snapshotWidth = 290
            let image = try await page.takeSnapshot(configuration: options)
            return policy.failed || Task.isCancelled || !Self.hasContent(image) ? nil : image
        } catch { return nil }
    }

    /// Empty canvases and broken images are still DOM elements. Check
    /// the actual rendered pixels before replacing the cover.
    static func hasContent(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage,
              let context = CGContext(data: nil, width: 48, height: 80, bitsPerComponent: 8, bytesPerRow: 48,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 48, height: 80))
        guard let data = context.data else { return false }
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        return (1..<(48 * 80)).lazy.filter { abs(Int(pixels[$0]) - Int(pixels[$0 - 1])) > 8 }.prefix(24).count == 24
    }

    private final class PreviewPolicy: NSObject, WKNavigationDelegate {
        var finished = false
        var failed = false

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
            let request = navigationAction.request
            guard navigationAction.targetFrame?.isMainFrame == true, !navigationAction.shouldPerformDownload,
                  request.httpMethod == "GET", let url = request.url, RemotePicture.canLoad(url) else {
                if navigationAction.targetFrame?.isMainFrame == true { failed = true }
                return (.cancel, preferences)
            }
            Shield.shared.tune(webView.configuration.userContentController, for: url.host())
            return (.allow, preferences)
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            let http = response.response as? HTTPURLResponse
            let disposition = http?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
            guard response.canShowMIMEType, !disposition.localizedCaseInsensitiveContains("attachment"),
                  (200..<300).contains(http?.statusCode ?? 0) else {
                failed = true
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge)
            async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
                return (.performDefaultHandling, nil)
            }
            return (.cancelAuthenticationChallenge, nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed = true }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            failed = true
        }
    }
}
