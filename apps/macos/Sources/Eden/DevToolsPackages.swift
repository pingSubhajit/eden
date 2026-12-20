import EdenCore
import EdenPluginAPI
import SwiftUI
import WebKit

@MainActor
final class DevToolsPackages: ObservableObject {
    static let shared = DevToolsPackages()

    @Published private(set) var choice = DevToolsChoice(
        settings: Store.settings, available: Set(DevToolsPackage.allCases.filter(\.bundled))
    ) {
        didSet { choice.save(to: Store.settings) }
    }
    @Published private(set) var failures: [DevToolsPackage: String] = [:]
    @Published private(set) var removed: Set<DevToolsPackage> = []
    private var loaded: [DevToolsPackage: EdenDevToolsPlugin] = [:]
    private var bridges: [DevToolsPackage: DevToolsHostBridge] = [:]
    private let tabs = NSMapTable<WKWebView, Tab>.weakToWeakObjects()
    private let handoff = DevToolsHandoff()

    var loadedPrimary: EdenDevToolsPlugin? { choice.primary.flatMap { loaded[$0] } }

    func install(_ package: DevToolsPackage) {
        guard !removed.contains(package) else { return }
        do {
            _ = try package.verifiedBundle()
            failures[package] = nil
            if choice.primary != package { closeTools() }
            choice.install(package)
        } catch {
            failures[package] = error.localizedDescription
        }
    }

    func select(_ package: DevToolsPackage) {
        guard choice.installed.contains(package), choice.primary != package else { return }
        closeTools()
        choice.select(package)
    }

    func remove(_ package: DevToolsPackage) {
        if let plugin = loaded.removeValue(forKey: package) {
            // Objective-C classes remain registered for the process. A fresh
            // install must not inherit the old package's in-memory settings.
            plugin.shutdown()
            if package == .full {
                // Shutdown starts a disconnect. Remember its completion
                // without keeping the removed package loaded.
                for case let web as WKWebView in tabs.keyEnumerator().allObjects {
                    handoff.wait(for: web) { plugin.whenReleased(webView: web, then: $0) }
                }
            }
            bridges[package] = nil
            removed.insert(package)
        }
        let suite = DevToolsHostBridge.suite(package)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        failures[package] = nil
        choice.remove(package)
    }

    func shutdown() {
        for plugin in loaded.values { plugin.shutdown() }
        loaded.removeAll()
        bridges.removeAll()
    }

    private func plugin() throws -> EdenDevToolsPlugin {
        guard let package = choice.primary else { throw DevToolsPackage.Refused.unavailable }
        if let plugin = loaded[package] { return plugin }
        do {
            let plugin = try package.load()
            let bridge = try DevToolsHostBridge(package)
            loaded[package] = plugin
            bridges[package] = bridge
            plugin.start(host: bridge)
            return plugin
        } catch {
            failures[package] = error.localizedDescription
            choice.remove(package)
            throw error
        }
    }

    private func closeTools() {
        guard let plugin = loadedPrimary else { return }
        for case let web as WKWebView in tabs.keyEnumerator().allObjects where plugin.isOpen(webView: web) {
            plugin.close(webView: web)
        }
    }

    func setInspector(full: Bool, in browser: Browser) {
        guard choice.primary == .full, full != choice.useFull else { return }
        let web = Self.eligiblePage(browser.active)
        let nativeOpen = web.map { Browser.webInspectorOpen(on: $0) } ?? false
        let fullOpen = web.map { loadedPrimary?.inspecting(webView: $0) == true } ?? false
        choice.inspectWithFull(full)
        if full {
            Browser.closeWebInspectors()
            if nativeOpen, !fullOpen, let web, !open("devtools", in: browser) {
                browser.showWebInspector(on: web)
            }
        } else if fullOpen, let web {
            browser.showWebInspector(on: web)
        }
    }

    /// Packages share rules and workspace folders across sessions. Private
    /// tabs always use Web Inspector. An extension's shared controller also
    /// cannot safely take per-tab scripts.
    static func eligiblePage(_ tab: Tab?) -> WKWebView? {
        guard let tab, !tab.shy, tab.isWeb, tab.page == nil, let web = tab.built,
              web.configuration.websiteDataStore.isPersistent else { return nil }
        if #available(macOS 15.4, *), web.configuration.userContentController === Extensions.pages { return nil }
        return web
    }

    @discardableResult
    func open(_ item: String, in browser: Browser) -> Bool {
        guard let tab = browser.active, let web = Self.eligiblePage(tab) else { return false }
        do {
            let plugin = try plugin()
            tabs.setObject(tab, forKey: web)
            plugin.open(item, webView: web)
            return true
        } catch {
            browser.announce(error.localizedDescription)
            return false
        }
    }

    func take(_ item: String, in browser: Browser) -> Bool {
        choice.useFull && open(item, in: browser)
    }

    static func inspect(at point: NSPoint, in web: WKWebView, browser: Browser) -> Bool {
        guard shared.choice.useFull, let tab = browser.anyTab(for: web), eligiblePage(tab) === web,
              let plugin = try? shared.plugin() else { return false }
        shared.tabs.setObject(tab, forKey: web)
        return plugin.inspect(at: point, webView: web)
    }

    /// Wait for the hidden inspector's disconnect, including a close caused
    /// by switching packages, before handing WebKit the same inspector.
    static func yieldInspector(_ web: WKWebView, then: @escaping @MainActor () -> Void) {
        guard shared.tab(for: web) != nil else { return then() }
        guard let full = shared.loaded[.full] else { return shared.handoff.whenReleased(web, then: then) }
        if full.inspecting(webView: web) { full.close(webView: web) }
        full.whenReleased(webView: web, then: then)
    }

    static func scripts(for tab: Tab) -> [WKUserScript] {
        guard let plugin = shared.loadedPrimary, let web = tab.built, shared.tab(for: web) === tab else { return [] }
        return plugin.scripts(webView: web)
    }

    static func heard(_ response: URLResponse, for web: WKWebView) {
        guard shared.tab(for: web) != nil else { return }
        shared.loadedPrimary?.didReceiveResponse(response, webView: web)
    }

    static func unload(_ web: WKWebView) {
        guard shared.tab(for: web) != nil else { return }
        shared.loadedPrimary?.tabWillUnload(webView: web)
        for bridge in shared.bridges.values { bridge.awake.remove(ObjectIdentifier(web)) }
        shared.tabs.removeObject(forKey: web)
    }

    static func busy(_ tab: Tab) -> Bool {
        guard let plugin = shared.loadedPrimary, let web = tab.built, shared.tab(for: web) === tab else { return false }
        return plugin.isOpen(webView: web) || shared.bridges.values.contains { $0.awake.contains(ObjectIdentifier(web)) }
    }

    static func keyDown(_ event: NSEvent, in browser: Browser) -> Bool {
        guard let plugin = shared.loadedPrimary, let tab = browser.active, let web = eligiblePage(tab) else { return false }
        if event.keyCode == 111 {
            guard event.window === browser.window else { return false }
            shared.tabs.setObject(tab, forKey: web)
        }
        return plugin.keyDown(event, webView: web)
    }

    func tab(for web: WKWebView) -> Tab? {
        guard let tab = tabs.object(forKey: web), tab.built === web else { return nil }
        return tab
    }
}

/// Full can be removed only once per launch. A page with no pending
/// disconnect is released synchronously, so other tabs need never wait.
@MainActor
final class DevToolsHandoff {
    private var waiting: [WKWebView: [@MainActor () -> Void]] = [:]

    func wait(for web: WKWebView, until released: (@escaping @MainActor () -> Void) -> Void) {
        waiting[web] = []
        released { [weak self] in
            let actions = self?.waiting.removeValue(forKey: web) ?? []
            for action in actions { action() }
        }
    }

    func whenReleased(_ web: WKWebView, then: @escaping @MainActor () -> Void) {
        guard waiting[web] != nil else { return then() }
        waiting[web]?.append(then)
    }
}

@MainActor
final class DevToolsHostBridge: NSObject, EdenDevToolsHost {
    let id: String
    let isolatedWorld: WKContentWorld
    let defaults: UserDefaults
    var awake = Set<ObjectIdentifier>()

    init(_ package: DevToolsPackage) throws {
        id = package.id
        isolatedWorld = WKContentWorld.world(name: "Eden Developer \(package.id)")
        guard let store = UserDefaults(suiteName: Self.suite(package)) else {
            throw DevToolsPackage.Refused.unavailable
        }
        defaults = store
    }

    static func suite(_ package: DevToolsPackage) -> String {
        "\(Store.settingsSuite ?? "com.subhajit.eden.beta").devtools.\(package.id)"
    }

    func ephemeralSession() -> URLSession {
        ProxyNetwork.kept("devtools-\(id)") {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.urlCache = nil
            configuration.urlCredentialStorage = nil
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 60
            ProxyNetwork.stamp(configuration)
            return URLSession(configuration: configuration, delegate: DevToolsRedirects.shared, delegateQueue: nil)
        }
    }

    func keepAwake(_ on: Bool, webView: WKWebView) {
        if on { awake.insert(ObjectIdentifier(webView)) } else { awake.remove(ObjectIdentifier(webView)) }
    }

    func openURL(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        _ = Browsers.front?.open(url, foreground: true)
    }

    func setting(forKey key: String) -> Any? { defaults.object(forKey: String(key.prefix(80))) }

    func setSetting(_ value: Any?, forKey key: String) {
        let key = String(key.prefix(80))
        guard let value, PropertyListSerialization.propertyList(value, isValidFor: .binary) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(value, forKey: key)
    }

    func isPrivate(_ webView: WKWebView) -> Bool {
        guard let tab = tab(webView) else { return true }
        return tab.shy || !webView.configuration.websiteDataStore.isPersistent
    }

    func rearm(_ webView: WKWebView) { tab(webView)?.rearm() }

    func invalidate() { DevToolsPackages.shared.objectWillChange.send() }

    private func tab(_ web: WKWebView) -> Tab? { DevToolsPackages.shared.tab(for: web) }
}

/// A package's own requests (source maps, robots.txt, a local dev server's
/// devtools.json): a redirect goes on only to http(s), and never carries the
/// Authorization header across.
final class DevToolsRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = DevToolsRedirects()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.follow(request))
    }

    static func follow(_ request: URLRequest) -> URLRequest? {
        guard let url = request.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil else { return nil }
        var request = request
        request.setValue(nil, forHTTPHeaderField: "Authorization")
        request.setValue(nil, forHTTPHeaderField: "Cookie")
        return request
    }
}
