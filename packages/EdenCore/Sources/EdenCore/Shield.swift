import CryptoKit
import WebKit

// The ad blocker. The built-in list is prepared at launch. Tabs can also
// have a second list with the rules their user added in Settings.
//
// A content rule list is enforced inside WebKit's networking, before a request
// is made and before a stylesheet is applied, so this costs nothing at run time
// in the way a JavaScript blocker does. Local responses for custom rules
// are installed only on matching sites (FilterResponses).

@MainActor
public final class Shield: ObservableObject {
    public static let shared = Shield()

    private let store: WKContentRuleListStore?
    private let settings: UserDefaults

    public convenience init() {
        self.init(store: WKContentRuleListStore.default())
    }

    public init(store: WKContentRuleListStore?, settings: UserDefaults = Store.settings) {
        self.store = store
        self.settings = settings
        paused = Set(settings.stringArray(forKey: "shield.paused") ?? [])
    }

    public private(set) var list: WKContentRuleList?
    private var customLists: [WKContentRuleList] = []
    private var responses = FilterResponses()
    private let responding = NSHashTable<WKWebView>.weakObjects()
    private var preparing = false
    private var restoringCustomFilters = false

    // The list is prepared in the background at launch, and a page that
    // starts loading before it is ready makes its first requests without
    // it: the controller gets the list a moment later, after the ad and
    // tracker requests have gone. The tab restored in front started loading
    // 50–150 ms before the list was ready. So the first loads wait for it,
    // at most a second, once per launch: after that nothing waits, even on
    // Try again in Settings.
    private var held: [@MainActor () -> Void] = []
    private var settled = false

    /// Runs `load` now, or, while the list is being prepared, once it is
    /// ready, compiling it failed, or a second has passed.
    public func whenReady(_ load: @escaping @MainActor () -> Void) {
        guard !settled, enabled, preparing || restoringCustomFilters else { return load() }
        if held.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                MainActor.assumeIsolated { self?.release() }
            }
        }
        held.append(load)
    }

    func setRestoringCustomFilters(_ restoring: Bool) {
        guard restoring != restoringCustomFilters else { return }
        restoringCustomFilters = restoring
        releaseIfReady()
    }

    private func releaseIfReady() {
        if !preparing && !restoringCustomFilters { release() }
    }

    private func release() {
        settled = true
        let loads = held
        held = []
        loads.forEach { $0() }
    }

    /// Set the one time compiling the list didn't work. The toggle in
    /// Settings can say "on" all it wants; nothing is actually blocked until
    /// this is nil, so it is the one thing worth telling a person about
    /// rather than failing the quiet way a missing ad is quiet.
    @Published public private(set) var trouble: String?

    /// On unless somebody said otherwise. Every tab's controller is told when
    /// this changes, so it takes effect on the next request rather than the
    /// next launch.
    public var enabled = true

    /// Sites it is off for — the ones it broke. A checkout that never
    /// finishes, a video that never starts: switching off here, for this site,
    /// beats switching off everywhere and forgetting to switch back.
    @Published public private(set) var paused: Set<String>

    public static func normalizedHost(_ text: String) -> String? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme, ["https", "http"].contains(scheme),
              parts.user == nil, parts.password == nil, var host = parts.url?.host(), !host.isEmpty else { return nil }
        if host.hasPrefix("*.") { host.removeFirst(2) }
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www."), host.dropFirst(4).contains(".") { host.removeFirst(4) }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.-_")
        guard !host.isEmpty, host.allSatisfy(allowed.contains), !host.hasPrefix("."), !host.contains("..") else { return nil }
        return host
    }

    public func isPaused(on host: String?) -> Bool {
        guard let host else { return false }
        return paused.contains { Self.matches($0, host: host) }
    }

    private static func matches(_ site: String, host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if host == site { return true }
        // Single-label hosts can be paused exactly, never as a suffix.
        return site.contains(".") && host.hasSuffix("." + site)
    }

    public func pause(_ host: String, _ off: Bool) {
        var sites = paused
        if off { sites.insert(host) } else { sites.remove(host) }
        savePaused(sites)
    }

    public func resumeBlocking(on host: String) {
        savePaused(paused.filter { !Self.matches($0, host: host) })
    }

    private func savePaused(_ sites: Set<String>) {
        guard sites != paused else { return }
        paused = sites
        settings.set(sites.sorted(), forKey: "shield.paused")
        apply()
    }

    private final class Page {
        var host: String?
        var builtIn: WKContentRuleList?
        var custom: [WKContentRuleList] = []
        var response: WKUserScript?
        var responseMarker: ResponseMarker?
    }

    // A cached document misses the disable event sent to the foreground
    // page. WebKit keeps its controller's named handlers up to date, so a
    // restored document can check the current policy synchronously, before
    // the site's first XHR. Nothing is sent from the page to Eden.
    private final class ResponseMarker: NSObject, WKScriptMessageHandler {
        private let salt = UUID().uuidString
        private var registered: String?

        // Never give two sites a shared identifier, even in the same tab.
        func name(for host: String) -> String {
            let digest = SHA256.hash(data: Data((salt + host).utf8))
            return "edenFilter_" + digest.map { String(format: "%02x", $0) }.joined()
        }

        func set(_ controller: WKUserContentController, name: String?) {
            guard name != registered else { return }
            if let registered { controller.removeScriptMessageHandler(forName: registered) }
            if let name { controller.add(self, name: name) }
            registered = name
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {}
    }

    private let pages = NSMapTable<WKUserContentController, Page>.weakToStrongObjects()

    /// The tab keeps the host of the last main-frame navigation decision, even
    /// when a rule list is still compiling or its current URL hasn't changed.
    public func tune(_ controller: WKUserContentController, for host: String?) {
        let page = pages.object(forKey: controller) ?? Page()
        page.host = host
        pages.setObject(page, forKey: controller)
        set(controller, page: page, on: enabled && !isPaused(on: host))
    }

    private func set(_ controller: WKUserContentController, page: Page, on: Bool) {
        if !on { page.responseMarker?.set(controller, name: nil) }
        let builtIn = on ? list : nil
        let custom = on ? customLists : []
        if page.builtIn !== builtIn {
            if let old = page.builtIn { controller.remove(old) }
            if let builtIn { controller.add(builtIn) }
            page.builtIn = builtIn
        }
        if !page.custom.elementsEqual(custom, by: { $0 === $1 }) {
            page.custom.forEach { controller.remove($0) }
            custom.forEach { controller.add($0) }
            page.custom = custom
        }
    }

    public func responseScript(for url: URL?, in web: WKWebView) -> WKUserScript? {
        let controller = web.configuration.userContentController
        let page = pages.object(forKey: controller)
        guard enabled, let url, url.scheme == "https" || url.scheme == "http",
              let host = url.host()?.lowercased(), !isPaused(on: host), !responses.isEmpty else {
            page?.responseMarker?.set(controller, name: nil)
            return nil
        }
        let marker = page?.responseMarker ?? ResponseMarker()
        let name = marker.name(for: host)
        guard let source = responses.script(for: host, marker: name) else {
            marker.set(controller, name: nil)
            return nil
        }
        let owner = page ?? Page()
        owner.responseMarker = marker
        if page == nil { pages.setObject(owner, forKey: controller) }
        marker.set(controller, name: name)
        responding.add(web)
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)
    }

    /// The Mac assembles its scripts together on each navigation. On iPhone
    /// the other scripts stay put, so replace only the one for this site.
    /// A popup can share the controller. Keep the previous script with it.
    public func prepareResponse(for url: URL, in web: WKWebView) {
        let controller = web.configuration.userContentController
        guard let page = pages.object(forKey: controller) else { return }
        let script = responseScript(for: url, in: web)
        if let old = page.response {
            let scripts = controller.userScripts
            // The bridged array can change when WebKit removes the scripts.
            // Take the ones to keep before removing anything.
            let kept = scripts.filter { $0.source != old.source }
            if kept.count != scripts.count {
                if old.source == script?.source { return }
                controller.removeAllUserScripts()
                kept.forEach(controller.addUserScript)
            }
        }
        if let script { controller.addUserScript(script) }
        page.response = script
    }

    private func disableResponses(in web: WKWebView) {
        // A page may have saved the wrapper. Retire it without replacing
        // whatever the site has since assigned to window.fetch.
        web.evaluateJavaScript("window.dispatchEvent(new Event('eden-disable-filter-responses'))", completionHandler: nil)
        responding.remove(web)
    }

    func setCustomList(_ lists: [WKContentRuleList], responses: FilterResponses = FilterResponses()) {
        if self.responses != responses {
            for web in responding.allObjects { disableResponses(in: web) }
            for controller in pages.keyEnumerator().allObjects.compactMap({ $0 as? WKUserContentController }) {
                guard let page = pages.object(forKey: controller) else { continue }
                page.responseMarker?.set(controller, name: nil)
                page.responseMarker = nil
            }
            self.responses = responses
        }
        guard !customLists.elementsEqual(lists, by: { $0 === $1 }) else { return }
        customLists = lists
        apply()
    }

    /// Third parties whose only job is to watch or to sell. First-party
    /// requests are untouched: a site's own scripts are the site.
    private static let unwanted = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "googletagservices.com", "google-analytics.com", "googletagmanager.com",
        "adservice.google.com", "amazon-adsystem.com", "adnxs.com", "adsrvr.org",
        "criteo.com", "criteo.net", "taboola.com", "outbrain.com",
        "rubiconproject.com", "pubmatic.com", "openx.net", "casalemedia.com",
        "smartadserver.com", "sharethrough.com", "indexww.com", "bidswitch.net",
        "33across.com", "teads.tv", "moatads.com", "adroll.com",
        "scorecardresearch.com", "quantserve.com", "chartbeat.com",
        "hotjar.com", "mouseflow.com", "fullstory.com", "clarity.ms",
        "mixpanel.com", "amplitude.com", "segment.com", "segment.io",
        "branch.io", "appsflyer.com", "adjust.com", "analytics.tiktok.com",
        "connect.facebook.net", "ads-twitter.com", "analytics.twitter.com",
        // An ad server behind a broadcaster's banners, floor ad and video
        // ads, and an audience measurer: whole-domain blocks in the common
        // ad and tracker lists.
        "smartclip.net", "imrworldwide.com",
    ]

    /// The few slots that are reliably an advertisement and nothing else. Kept
    /// deliberately short — a generous cosmetic list is how a blocker starts
    /// eating the page it was meant to clean.
    ///
    /// The second half are the boxes a site keeps open for the ad while it
    /// loads: with the ad blocked they stay, empty, a banner's height of
    /// nothing (#159). Each is a whole class name from EasyList's generic
    /// hiding list, matched as a whole word: an element whose class is
    /// `ad-slot` goes, one whose class merely contains "ad" stays.
    private static let slots = [
        ".adsbygoogle", "ins.adsbygoogle", "[id^=\"google_ads_\"]",
        "[id^=\"div-gpt-ad\"]", "[id^=\"taboola-\"]", "#taboola-below-article",
        "iframe[src*=\"doubleclick.net\"]", "iframe[src*=\"googlesyndication\"]",
        "iframe[src*=\"amazon-adsystem\"]",
        ".ad-slot", ".ad-slot-container", ".top-banner-ad-container",
        ".ad-leaderboard", ".ad-billboard", ".ad-giga", ".ad-mpu", ".ad-mrec",
        ".ad-unit", ".adunit", ".adslot", ".dfp-ad", ".gpt-ad", ".w_ad",
    ]

    /// Slots with names too plain, or too much a site's own, to hide
    /// everywhere — AS and El País call theirs just `.ad` — hidden only on
    /// the sites EasyList's own site rules hide them on.
    private static let slotsBySite: [(sites: [String], selector: String)] = [
        (["*as.com", "*elpais.com"], ".ad"),
        (["*theguardian.com"], ".top-fronts-banner-ad-container"),
        (["*independent.co.uk", "*the-independent.com"], "#billboard-wrapper"),
        (["*cnn.com"], ".ad-slot-header__wrapper"),
    ]

    public static func networkFilter(for domain: String) -> String {
        let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
        // WebKit's canonical HTTP URLs end the host with a port or a slash.
        return "^https?://([^/]+\\.)?\(escaped)[:/]"
    }

    public func compile() {
        guard list == nil, !preparing else { return }
        trouble = nil
        var rules: [[String: Any]] = Shield.unwanted.map { domain in
            return [
                "trigger": [
                    "url-filter": Shield.networkFilter(for: domain),
                    "load-type": ["third-party"],
                ],
                "action": ["type": "block"],
            ]
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": ["type": "css-display-none", "selector": Shield.slots.joined(separator: ", ")],
        ])
        // YouTube's ad reports and ad paths (see YouTubeRules.swift).
        rules += YouTubeRules.rules
        // SoundCloud's audio ads and banner boxes (see SoundCloudRules.swift).
        rules += SoundCloudRules.rules
        rules += Shield.slotsBySite.map { entry in
            [
                "trigger": ["url-filter": ".*", "if-domain": entry.sites],
                "action": ["type": "css-display-none", "selector": entry.selector],
            ]
        }

        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else {
            trouble = "Couldn't build the block list"
            return
        }

        guard let store else {
            trouble = "WebKit has nowhere to compile it"
            return
        }
        // Dictionary order isn't stable between launches; the sorted JSON is
        // both the rules WebKit sees and the identity of their compiled form.
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let identifier = "office-shield-" + hash
        preparing = true
        store.lookUpContentRuleList(forIdentifier: identifier) { [weak self] found, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let found {
                    self.ready(found, store: store, identifier: identifier)
                } else {
                    store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { [weak self] compiled, error in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            guard let compiled else {
                                self.preparing = false
                                self.trouble = error?.localizedDescription ?? "Compiling the block list failed"
                                self.releaseIfReady()
                                return
                            }
                            self.ready(compiled, store: store, identifier: identifier)
                        }
                    }
                }
            }
        }
    }

    private func ready(_ compiled: WKContentRuleList, store: WKContentRuleListStore, identifier: String) {
        preparing = false
        list = compiled
        // Tabs that opened while this was still preparing get it now.
        apply()
        releaseIfReady()
        // Leave other users of WebKit's store alone, including extensions.
        store.getAvailableContentRuleListIdentifiers { identifiers in
            for old in identifiers ?? [] where old != identifier
                && !old.hasPrefix(CustomFilters.identifierPrefix)
                && (old == "office-shield" || old.hasPrefix("office-shield-")) {
                store.removeContentRuleList(forIdentifier: old) { _ in }
            }
        }
    }

    /// Register new tabs even if neither list is ready yet.
    public func protect(_ controller: WKUserContentController) {
        tune(controller, for: pages.object(forKey: controller)?.host)
    }

    /// Reuse each controller's main-frame host across all windows and spaces.
    public func apply() {
        for web in responding.allObjects where !enabled || isPaused(on: web.url?.host()) {
            disableResponses(in: web)
        }
        for controller in pages.keyEnumerator().allObjects.compactMap({ $0 as? WKUserContentController }) {
            guard let page = pages.object(forKey: controller) else { continue }
            set(controller, page: page, on: enabled && !isPaused(on: page.host))
        }
    }
}
