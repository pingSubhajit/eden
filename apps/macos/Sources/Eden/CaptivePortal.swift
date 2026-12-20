import Combine
import Foundation
import Network
import WebKit

/// Off until asked. Only a change of Wi-Fi, a failure that looks like a
/// gateway, or a page arriving while sign-in is offered prompts a check.
/// No polling, no page addresses in requests, no sign-in history on disk.
@MainActor
final class CaptivePortal: ObservableObject {
    static let shared = CaptivePortal(makeMonitor: { NWPathMonitor() }, probe: { await PortalProbe.check() })
    nonisolated static let message = "This Wi-Fi needs you to sign in first."

    @Published private(set) var portalURL: URL?
    private(set) var isOn = false
    private var onWiFi = false
    private let makeMonitor: () -> NWPathMonitor?
    private let probe: @MainActor () async -> PortalProbe.Outcome
    private var monitor: NWPathMonitor?
    private var scheduled: Task<Void, Never>?
    private var running: Task<Void, Never>?
    private let now: () -> Date
    private var lastCheck = Date.distantPast
    /// Dismissing hides the bar until the network changes or gets through.
    private var login: URL?
    private weak var loginTab: Tab?
    private var loginLoad: UInt64?

    init(makeMonitor: @escaping () -> NWPathMonitor?, now: @escaping () -> Date = Date.init,
         probe: @escaping @MainActor () async -> PortalProbe.Outcome) {
        self.now = now
        self.makeMonitor = makeMonitor
        self.probe = probe
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isOn else { return }
        isOn = enabled
        if !enabled {
            monitor?.cancel()
            monitor = nil
            pathChanged(wifi: false)
            return
        }
        guard let monitor = makeMonitor() else { return }
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self, weak monitor] path in
            let wifi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            MainActor.assumeIsolated {
                guard let self, let monitor, self.monitor === monitor else { return }
                self.pathChanged(wifi: wifi)
            }
        }
        monitor.start(queue: .main)
    }

    /// A slow reply from a previous network must never offer its login
    /// page on this one, even when both paths were up.
    func pathChanged(wifi: Bool) {
        running?.cancel()
        running = nil
        lastCheck = .distantPast
        clear()
        onWiFi = isOn && wifi
        if onWiFi { schedule(after: .milliseconds(1500)) }
    }

    func dismiss() {
        scheduled?.cancel()
        scheduled = nil
        portalURL = nil
    }

    private func clear() {
        scheduled?.cancel()
        scheduled = nil
        login = nil
        loginTab = nil
        loginLoad = nil
        if portalURL != nil { portalURL = nil }
    }

    func openPortal(in browser: Browser) {
        guard let portalURL, !browser.isPopup, browser.active?.shy != true else { return }
        // A redirect can contain a one-time token. Give it a fresh cookie
        // store, no History and no place in session restore.
        loginTab = browser.openLogin(portalURL)
        loginLoad = loginTab?.loadGeneration
    }

    func pageArrived(in tab: Tab) {
        // Only the sign-in tab the user opened here may prompt a follow-up
        // from its temporary store. Never learn where that tab browses.
        guard portalURL != nil, scheduled == nil else { return }
        let signingIn = tab === loginTab && tab.loadGeneration == loginLoad
        if signingIn || Self.regular(tab) { schedule(after: .seconds(2)) }
    }

    private func schedule(after delay: Duration) {
        scheduled?.cancel()
        scheduled = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.scheduled = nil
            _ = self.check()
        }
    }

    private static func regular(_ tab: Tab) -> Bool {
        !tab.shy && !tab.bench && tab.store.isPersistent
    }

    func pageFailed(in tab: Tab, at address: URL?, code: Int) {
        guard isOn, onWiFi, Self.regular(tab), Self.looksLikeGateway(code),
              let address, ["http", "https"].contains(address.scheme?.lowercased() ?? ""),
              let host = address.host(), mayBeIntercepted(host) else { return }
        _ = check()
    }

    nonisolated static func looksLikeGateway(_ code: Int) -> Bool {
        PortalProbe.tlsCodes.contains(code) || [
            NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost,
            NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
        ].contains(code)
    }

    func isPortalHost(_ host: String) -> Bool {
        let name = Hosts.ascii(host)
        return name == PortalProbe.plain?.host() || name == (login?.host()).map(Hosts.ascii)
    }

    func mayBeIntercepted(_ host: String) -> Bool {
        let name = Hosts.ascii(host)
        return !Hosts.isAddress(name) && !name.allSatisfy { $0.isNumber || $0 == "." }
            && !FailureSite.localHost(name) && !isPortalHost(name)
    }

    func shouldConfirm(_ host: String, in tab: Tab) -> Bool {
        isOn && onWiFi && Self.regular(tab) && mayBeIntercepted(host)
    }

    /// A certificate question waits for the same answer as any other tab
    /// caught by this gateway. A dismissed bar must not strand that question.
    func confirm() async -> Bool {
        if let running = check() {
            await running.value
            if running.isCancelled { return false }
        }
        return portalURL != nil
    }

    /// Join an outstanding check. Keep a burst of failures from starting
    /// another pair of requests just as the first pair finishes.
    private func check() -> Task<Void, Never>? {
        guard isOn, onWiFi else { return nil }
        if let running { return running }
        guard now().timeIntervalSince(lastCheck) >= 2 else { return nil }
        scheduled?.cancel()
        scheduled = nil
        let task = Task { [weak self, probe] in
            guard !Task.isCancelled else { return }
            let outcome = await probe()
            guard let self, !Task.isCancelled else { return }
            self.running = nil
            self.lastCheck = self.now()
            switch outcome {
            case .online:
                self.clear()
            case .unreachable:
                break
            case .portal(let url):
                let dismissed = self.login != nil && self.portalURL == nil
                self.login = url
                if !dismissed { self.portalURL = url }
            }
        }
        running = task
        return task
    }
}

/// Some gateways let the plain check through but put their certificate
/// on other sites. Check both fixed destinations and leave trust to the
/// system. Neither request follows a redirect or accepts credentials.
enum PortalProbe {
    static let plain = URL(string: "http://captive.apple.com/hotspot-detect.html")
    static let secure = URL(string: "https://8.8.8.8/")
    static let fallback = URL(string: "http://captive.apple.com/")

    enum Outcome: Equatable {
        case online, unreachable, portal(URL)
    }

    enum Leg: Equatable {
        case clear, silent, intercepted, wrongAnswer, redirected(URL)
    }

    static func check() async -> Outcome {
        guard let plain, let secure else { return .unreachable }
        async let http = leg(plain)
        async let https = leg(secure)
        return await outcome(http: http, https: https)
    }

    static func outcome(http: Leg, https: Leg) -> Outcome {
        if case .redirected(let url) = http, let login = signInURL(url) { return .portal(login) }
        if https == .intercepted, let secure { return .portal(secure) }
        if http == .wrongAnswer, let fallback { return .portal(fallback) }
        if http == .clear || https == .clear { return .online }
        return .unreachable
    }

    /// The gateway controls this URL. Only offer a web page, never a file,
    /// a URL with embedded credentials or a command to another app.
    static func signInURL(_ url: URL) -> URL? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host(), !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url.absoluteURL
    }

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        ProxyNetwork.stamp(config)
        return config
    }

    static func plainAnswer(_ response: HTTPURLResponse, body: [UInt8]) -> Leg {
        if (300..<400).contains(response.statusCode),
           let target = response.value(forHTTPHeaderField: "Location"),
           let redirect = URL(string: target, relativeTo: response.url) {
            // A change of scheme at the same site is not evidence of
            // a gateway, and following it would make a third request.
            if redirect.host()?.lowercased() == response.url?.host()?.lowercased(),
               redirect.scheme?.lowercased() == "https" { return .silent }
            return .redirected(redirect.absoluteURL)
        }
        guard response.statusCode == 200 else {
            return [401, 403, 407, 511].contains(response.statusCode) ? .wrongAnswer : .silent
        }
        return String(decoding: body, as: UTF8.self).lowercased().contains("success") ? .clear : .wrongAnswer
    }

    private static func leg(_ url: URL) async -> Leg {
        guard !Task.isCancelled else { return .silent }
        let session = URLSession(configuration: configuration())
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Eden/captive-probe", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: StopRedirects())
            guard let response = response as? HTTPURLResponse else { return .silent }
            // For HTTPS the handshake alone is enough.
            if url == secure { return .clear }
            var body = [UInt8]()
            if response.statusCode == 200 {
                for try await byte in bytes.prefix(2048) { body.append(byte) }
            }
            return plainAnswer(response, body: body)
        } catch {
            let error = error as NSError
            if error.domain == NSURLErrorDomain, tlsCodes.contains(error.code) { return .intercepted }
            return .silent
        }
    }

    static let tlsCodes: Set<Int> = [
        NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
        NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
        NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
        NSURLErrorClientCertificateRequired,
    ]

    private final class StopRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }
}
