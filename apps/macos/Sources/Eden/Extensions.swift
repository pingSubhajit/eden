import EdenCore
import AppKit
import SwiftUI
import WebKit
import Combine

// Chrome extensions, on WebKit.
//
// The engine is Apple's: WKWebExtension, the same one Safari runs its
// extensions on, reading the same manifest.json a Chrome extension ships.
// What is here is the browser's half of the contract — which tabs exist and
// which one is in front, what a new tab or a popup means in this window, who
// is asked for a permission and how — plus the Chrome Web Store install
// (Crx.swift) and the APIs WebKit doesn't have, filled in natively
// (ExtensionShims.swift, ExtensionNative.swift, ExtensionSocket.swift).
//
// Tab is a Swift class and the protocols are Objective-C ones, so each tab
// is represented to WebKit by a small adapter kept here. A tab can be in the
// row with no web view at all — asleep, or put down — and is reported with
// none; `built` is read, never `web`, which would make one.

/// One installed extension, as the list in Settings shows it.
struct Installed: Codable, Identifiable, Equatable {
    /// The Chrome Web Store id, or for one loaded from a folder the id
    /// Chrome would give it ("local-…" in lists written before that).
    let id: String
    var name: String
    var version: String
    var enabled: Bool
    var fromStore: Bool
    /// The permissions it was installed with, so an update that asks for more
    /// is asked about rather than slipped through.
    var permissions: [String]
    /// Kept in the row beside the menu rather than only in it. Optional, so
    /// a list written before there was pinning still reads.
    var pinned: Bool? = nil
    /// For one loaded from a folder: where that folder is, so Reload can
    /// bring the author's latest edits in. Kept with its links resolved:
    /// the path its id was worked out from.
    var source: String? = nil
    /// A store update waiting for an OK to more access: its version. Shown
    /// in Settings › Extensions until it is taken in, so one held can't go
    /// unseen.
    var heldUpdate: String? = nil

    /// Whether Reload may copy from `source` under this id: a link put on
    /// the way since would bring in another folder, which has another id.
    /// "local-…" ids came from no path, and reload as they always did.
    var sourceKeepsID: Bool {
        guard let source, !fromStore, !id.hasPrefix("local-") else { return true }
        return Crx.unpackedID(for: URL(fileURLWithPath: source, isDirectory: true)) == id
    }
}

/// installed.json, the list of installed extensions, read at launch and
/// written on every change. Read as empty when it didn't decode and saved
/// over at the next change, it took every extension with it and left
/// nothing on the disk to say which they had been. So one that is there but
/// doesn't read is set aside first (Store.quarantine, as bookmarks are),
/// and if it can't be moved it isn't written over for the rest of the run.
enum InstalledList {
    /// The extensions the file lists, and whether it may be written over.
    /// No file at all, as on the first launch: none, and it may.
    static func read(_ file: URL) -> (items: [Installed], writable: Bool) {
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else { return ([], true) }
        if let data = try? Data(contentsOf: file), let items = try? JSONDecoder().decode([Installed].self, from: data) {
            return (items, true)
        }
        NSLog("Extensions: installed.json didn't read; set aside")
        Store.quarantine(file)
        return ([], !files.fileExists(atPath: file.path))
    }

    static func write(_ items: [Installed], to file: URL, writable: Bool) {
        guard writable else {
            NSLog("Extensions: installed.json didn't read and couldn't be set aside; not written over")
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}

@available(macOS 15.4, *)
@MainActor
final class Extensions: NSObject, ObservableObject {
    static let shared = Extensions()

    /// Every page view built for a tab is handed the controller at birth —
    /// it can't be given one later.
    static func attach(_ configuration: WKWebViewConfiguration) {
        configuration.webExtensionController = shared.controller
        ExtensionWorkerRecovery.shared.attach(configuration.userContentController)
    }

    let controller: WKWebExtensionController
    /// When `controller` was made: WebKit counts its first five seconds as
    /// the browser starting (see `installReason`).
    private let controllerMade: Date
    @Published private(set) var installed: [Installed] = []
    /// The loaded ones, by id.
    @Published private(set) var contexts: [String: WKWebExtensionContext] = [:]
    /// Bumped when any extension's button changes — icon, badge, enabled.
    @Published private(set) var actionsChanged = 0
    /// Store ids being fetched and installed right now.
    @Published private(set) var busy: Set<String> = []
    /// Errors an extension's pages and worker ran into, newest last, a few
    /// dozen at most per extension.
    @Published private(set) var errors: [String: [String]] = [:]
    /// Why each extension that is switched on isn't running: WebKit's own
    /// words from the last time it was taken up, until it next starts or
    /// is switched off. Settings › Extensions shows it in place of a row
    /// that looked like any other.
    @Published private(set) var notStarted: [String: String] = [:]

    func noteError(_ text: String, for id: String) {
        var list = errors[id] ?? []
        list.append(text)
        errors[id] = Array(list.suffix(40))
    }

    /// The browser to act in when an extension opens something or is told
    /// something: the window in front's (see Windows.swift).
    var browser: Browser? { Browsers.front ?? Browsers.primary }
    private var adapters: [Tab.ID: ExtensionTab] = [:]
    /// Each window's row as WebKit last heard it, by browser.
    private var orders: [ObjectIdentifier: [Tab.ID]] = [:]
    private var watching: [Tab.ID: [AnyCancellable]] = [:]
    /// Pages you see that are in no window's row (see openedAside).
    private var aside: Set<Tab.ID> = []
    private var bag = Set<AnyCancellable>()
    /// Each window's adapter, by browser.
    private var windows: [ObjectIdentifier: ExtensionWindow] = [:]
    /// Each window's subscriptions to its row and its tab in front.
    private var following: [ObjectIdentifier: Followed] = [:]

    /// A window followed, by its browser's identifier, which is the
    /// browser's only while it lives: a browser freed without being let go
    /// (detach) leaves this behind, and the next one made at its address
    /// has the same identifier. So the browser itself, held weakly, says
    /// whose it is.
    private struct Followed {
        weak var browser: Browser?
        let subscriptions: [AnyCancellable]
    }
    /// A tab gone from one window's row into another's, and where it was.
    private var inTransit: [Tab.ID: (window: ObjectIdentifier, orders: [String: [Tab.ID]])] = [:]
    /// Every extension switched on has loaded, at launch.
    private(set) var started = false
    /// Waiting for that (see whenStarted).
    private var onStarted: [() -> Void] = []
    private var onLoaded: [UUID: (ids: Set<String>, then: () -> Void)] = [:]
    /// The window in front's adapter.
    var window: ExtensionWindow? { browser.map(window(of:)) }

    func window(of browser: Browser) -> ExtensionWindow {
        let key = ObjectIdentifier(browser)
        if let known = windows[key] {
            if known.browser === browser { return known }
            // Another's, freed, made where this one is (see Followed).
            forget(key)
        }
        let made = ExtensionWindow(owner: self, browser: browser)
        windows[key] = made
        return made
    }
    /// Where each extension's button is on screen, for its popup to hang from,
    /// by window.
    var anchors: [ObjectIdentifier: [String: WeakView]] = [:]

    func registerAnchor(_ view: NSView, for id: String, in browser: Browser) {
        let key = ObjectIdentifier(browser)
        anchors[key, default: [:]][id] = WeakView(view)
    }

    func isOwnButton(_ view: NSView?, for id: String) -> Bool {
        guard let view else { return false }
        return anchors.values.contains { $0[id]?.view === view }
    }

    static var folder: URL { Store.folder.appendingPathComponent("Extensions", isDirectory: true) }

    /// An extension's pages are served from chrome-extension://<id>/, the
    /// address they have in Chrome — Eden uses the same ids. Servers allow
    /// their own extension in by that origin (Raindrop's refuses any other),
    /// and sites look for an extension at it. WebKit's own
    /// webkit-extension:// is what Eden used before; addresses kept from
    /// then are read as the new ones.
    static let scheme = "chrome-extension"
    static let formerScheme = "webkit-extension"

    static func current(_ url: URL) -> URL {
        guard url.scheme == formerScheme, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = scheme
        return parts.url ?? url
    }
    private static var list: URL { folder.appendingPathComponent("installed.json") }
    static func folder(for id: String) -> URL { folder.appendingPathComponent(id, isDirectory: true) }
    private static func stagingFolder(for id: String) -> URL {
        folder.appendingPathComponent(".staging-\(id)-\(UUID().uuidString)", isDirectory: true)
    }

    /// One loaded from a folder is copied in links and all, and both WebKit,
    /// serving its files, and the shim, rewriting its pages, go where a link
    /// points. So a link stays only if what it names is there and inside the
    /// package; one leading anywhere else, or nowhere, is taken out. (A
    /// package from the store with any link in it is refused whole: see
    /// Crx.) Throws if one couldn't be taken out.
    nonisolated static func unlinkOutside(_ root: URL) throws {
        guard let base = realpath(root.path, nil) else { return }
        let inside = String(cString: base) + "/"
        free(base)
        let files = FileManager.default
        let found = files.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey])
        while let item = found?.nextObject() as? URL {
            guard (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true else { continue }
            var kept = false
            if let real = realpath(item.path, nil) {
                kept = String(cString: real).hasPrefix(inside)
                free(real)
            }
            if !kept { try files.removeItem(at: item) }
        }
    }

    private override init() {
        WKWebExtension.MatchPattern.registerCustomURLScheme(Extensions.scheme)
        // A test run keeps its extensions' storage apart, as it does its
        // cookies and passwords.
        let configuration: WKWebExtensionController.Configuration = Store.testing && !Store.ownContainer
            ? .init(identifier: Store.probeStore(2))
            : .default()
        configuration.defaultWebsiteDataStore = Store.websites
        // Taken straight from Store, not through Profiles.store, so the proxy
        // is put on it here: an extension's pages would otherwise fetch
        // directly until the first ordinary tab was made (Proxy.swift).
        BrowserProxy.shared.attach(Store.websites)
        let views = configuration.webViewConfiguration ?? WKWebViewConfiguration()
        // Its own configuration starts with WebKit's default store; an
        // extension's pages keep what they store where the browser does —
        // and a test run's apart from the real one's.
        views.websiteDataStore = Store.websites
        // The tabs' pool (see Web.pool). Without it each background page
        // WebKit makes for a worker got a pool of its own, started cold on
        // the main thread as the worker woke, the window stuck meanwhile.
        views.processPool = Web.pool
        // The same user agent as the web tabs, to the letter. WebKit gives
        // workers the user agent of the last page that loaded and, when it
        // differs, stops the running workers to apply it — and extension
        // workers it then never starts again: every page that opened killed
        // the extensions. Extensions are told they run in Chrome by the shim
        // instead (navigator.userAgent in their pages and workers).
        views.applicationNameForUserAgent = Web.userAgentName
        // A test run sits behind other windows, where WebKit slows its views
        // to a crawl and messages between an extension's popup and its
        // worker stop arriving. Not what anyone is testing.
        if Store.testing, !Store.measuring { views.preferences.inactiveSchedulingPolicy = .none }
        // Screen recording: an extension's pages ask Eden through this,
        // which knows which page is asking (see ExtensionCapture).
        views.userContentController.addScriptMessageHandler(ExtensionCapture.shared, contentWorld: .page, name: ExtensionCapture.channel)
        Extensions.pages = views.userContentController
        ExtensionWorkerRecovery.shared.attach(views.userContentController)
        ExtensionCapture.mockDevices(views.preferences)
        Web.backspaceStays(views.preferences)
        configuration.webViewConfiguration = views
        controller = WKWebExtensionController(configuration: configuration)
        controllerMade = Date()
        super.init()
        controller.delegate = self
        let read = InstalledList.read(Extensions.list)
        installed = read.items
        listWritable = read.writable
    }

    /// False when installed.json was there but didn't read and couldn't be
    /// set aside: nothing is written over it then (see InstalledList).
    private var listWritable = true

    // MARK: - starting

    func start(for browser: Browser) {
        attach(browser)
        let begin: @MainActor () -> Void = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await forgetWorkersIfChanged()
                await forgetLeftOver()
                // One after another, a moment apart: started all at once, WebKit
                // fails some of their workers and never tries them again.
                let enabled = installed.filter(\.enabled)
                for (n, item) in enabled.enumerated() {
                    await load(item)
                    if n < enabled.count - 1, contexts[item.id]?.webExtension.hasBackgroundContent == true {
                        try? await Task.sleep(for: .milliseconds(400))
                    }
                }
                markStarted()
                // Their rules, built as they loaded (Trim.swift).
                Trim.rulesBuilt()
                checkForUpdates()
            }
        }
        // Once the window is up: loading one takes the main thread for tens
        // of milliseconds (uBlock Origin Lite, 45), and the first frame
        // waited behind it. A launch started hidden has no frame to wait
        // for, and waited a second or so for a window that doesn't show
        // while the page it restored loaded without its extensions (#199).
        if NSApp.isHidden { begin() } else { Links.onceShown(begin) }
    }

    /// Whether a page loaded now would miss extensions still to load.
    var starting: Bool { !started && installed.contains(where: \.enabled) }

    static let externalStartupLimit: TimeInterval = 3

    /// Read the installed copies of manifests WebKit hasn't loaded yet.
    func pendingExternalIDs(for url: URL) -> Set<String> {
        guard starting, let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return [] }
        var listings: [String: [String]] = [:]
        for item in installed where item.enabled && contexts[item.id] == nil {
            let manifest = Self.folder(for: item.id).appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifest),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { continue }
            listings[item.id] = ExtensionExternal.patterns(in: object)
        }
        return ExtensionExternal.pendingIDs(for: url, in: listings)
    }

    /// Let a page go as soon as its own extensions are ready.
    func whenLoaded(ids: Set<String>, within limit: TimeInterval, _ then: @escaping () -> Void) {
        guard !started, !ids.allSatisfy({ contexts[$0] != nil }) else { return then() }
        let ticket = UUID()
        onLoaded[ticket] = (ids, then)
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self] in
            self?.onLoaded.removeValue(forKey: ticket)?.then()
        }
    }

    private func releaseLoaded() {
        for (ticket, wait) in onLoaded where started || wait.ids.allSatisfy({ contexts[$0] != nil }) {
            onLoaded.removeValue(forKey: ticket)?.then()
        }
    }

    /// Runs once every extension switched on has loaded, or after `limit`
    /// seconds, whichever comes first — for a page that should have its
    /// extensions' early scripts, and shouldn't wait forever for them.
    func whenStarted(within limit: TimeInterval, _ then: @escaping () -> Void) {
        guard starting else { return then() }
        var done = false
        let once: @MainActor () -> Void = {
            guard !done else { return }
            done = true
            then()
        }
        onStarted.append(once)
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { MainActor.assumeIsolated { once() } }
    }

    private func markStarted() {
        started = true
        releaseLoaded()
        let waiting = onStarted
        onStarted = []
        waiting.forEach { $0() }
    }

    // MARK: - workers WebKit remembers

    /// WebKit keeps each extension's service worker registered from one
    /// launch to the next, with the scripts it fetched then, and may start
    /// that copy rather than what is on disk now. A copy from another build
    /// of the shim or another version of the extension can leave the worker
    /// dead for good — reinstalling, reloading and restarting all bring the
    /// same stale copy back (Vimium's keys stopped working, for one). WebKit
    /// lists no records for extension origins, so there is no clearing one
    /// extension's alone; clearing them all stops the workers that run. So
    /// it is done at launch, before any extension loads, and only when what
    /// they would run has changed since. Websites' workers go with them and
    /// are registered again on the next visit.
    private static let workersKey = "extensions.workers"

    private var workers: String {
        ([ExtensionShims.version] + installed.map { "\($0.id) \($0.version)" }.sorted()).joined(separator: "\n")
    }

    private func forgetWorkersIfChanged() async {
        guard Store.settings.string(forKey: Extensions.workersKey) != workers else { return }
        // With no extension there is no stale copy to clear, only the sites'
        // own workers to lose. The list holds the shim's version, which
        // changes with nearly every update, so every update cost everyone
        // the workers of Google Docs, Gmail, X, YouTube…: each site started
        // from the network again and registered and filled its worker anew,
        // and the first days after an update felt slower (idea 446).
        if !installed.isEmpty {
            await Store.websites.removeData(ofTypes: [WKWebsiteDataTypeServiceWorkerRegistrations], modifiedSince: .distantPast)
        }
        Store.settings.set(workers, forKey: Extensions.workersKey)
    }

    /// An extension put in again, reloaded or found with its worker dead:
    /// the version alone doesn't tell, so the next launch clears regardless.
    private func workersChanged() {
        Store.settings.removeObject(forKey: Extensions.workersKey)
    }

    // MARK: - the row, as WebKit sees it

    func adapter(for tab: Tab) -> ExtensionTab {
        if let known = adapters[tab.id] {
            // A pinned row's tab made again under the id it had (see
            // HeldPins.swift): the same tab to an extension, now live, and
            // watched anew (follow).
            if known.tab !== tab {
                known.live(tab)
                watching[tab.id] = nil
            }
            return known
        }
        let made = ExtensionTab(tab: tab, owner: self)
        adapters[tab.id] = made
        return made
    }

    /// The adapters of `browser`'s rows put right as soon as its pins have
    /// been read again (Browser.pinsChanged), whatever made a row a tab or
    /// let it go to data: an adapter left as it was until the row was next
    /// followed answered a call made meanwhile as the row had been, a row
    /// opened and unpinned by one call not found by the next.
    ///
    /// A row made a tab is watched at once, so what the call that made it
    /// does next, unpinning it say, is told; a held row whose page its pin
    /// now names otherwise (chrome.bookmarks.update, another device) is
    /// told of its new address, as a tab's is.
    func rowsSettled(in browser: Browser) {
        guard !adapters.isEmpty else { return }
        for tab in browser.tabs where tab.pinID != nil {
            if let known = adapters[tab.id], known.tab !== tab {
                known.live(tab)
                heldShown[tab.id] = nil
                watch(tab)
            }
        }
        for pin in browser.heldPinIDs(in: browser.spaceID) {
            guard let id = browser.pinTabIDs[pin], let known = adapters[id] else { continue }
            if known.tab != nil || known.heldPin != pin {
                known.held(pin, in: browser)
                watching[id] = nil
                heldShown[id] = known.shown
            }
            let now = known.shown
            if let was = heldShown[id] {
                var changed: WKWebExtension.TabChangedProperties = []
                if was.address != now.address { changed.insert(.URL) }
                if was.title != now.title { changed.insert(.title) }
                if !changed.isEmpty { for context in contexts.values { context.didChangeTabProperties(changed, for: known) } }
            }
            heldShown[id] = now
        }
    }

    /// What each held row's adapter last showed of what can change while
    /// it is held, its page and its title, from the moment it is made or
    /// let go to data (rowsSettled): the first change after that is told
    /// too. Pinned, its group and its place can't change while it is held.
    private(set) var heldShown: [Tab.ID: ExtensionTab.Shown] = [:]

    /// A pinned row of `browser` held as data in a folded folder (see
    /// HeldPins.swift), as an extension sees it: a tab at rest at its page,
    /// by the id its tab has when it is made, so folding and unfolding the
    /// folder is nothing to an extension, and what it does to the row makes
    /// its tab under the id it knew.
    private func adapter(held pin: UUID, id: Tab.ID, in browser: Browser) -> ExtensionTab {
        if let known = adapters[id] {
            if known.heldPin != pin || known.tab != nil {
                known.held(pin, in: browser)
                watching[id] = nil
                heldShown[id] = known.shown
            }
            return known
        }
        let made = ExtensionTab(held: pin, id: id, in: browser, owner: self)
        adapters[id] = made
        heldShown[id] = made.shown
        return made
    }

    /// A window's row as extensions see it: its tabs, and its pinned rows
    /// held as data in their places among them (Browser.placesInRow), as
    /// adapters. WebKit's indices and the shim's places count in this list.
    func visibleRows(of browser: Browser, for context: WKWebExtensionContext? = nil) -> [ExtensionTab] {
        rows(of: browser, for: context).list
    }

    /// Where `adapter` stands in its window's row as `context` sees it.
    func index(of adapter: ExtensionTab, in browser: Browser, for context: WKWebExtensionContext) -> Int? {
        rows(of: browser, for: context).places[ObjectIdentifier(adapter)]
    }

    /// A window's row as extensions see it, and where each stands, by who
    /// sees what: private tabs to an extension let into them or not, or to
    /// every extension (no context).
    private struct RowsKey: Hashable {
        let browser: ObjectIdentifier
        let privately: Bool?
    }

    private struct Rows {
        /// Whose they are: the key's identifier is the browser's only
        /// while it lives (see Followed).
        weak var browser: Browser?
        let stamp: Int
        let list: [ExtensionTab]
        let places: [ObjectIdentifier: Int]
    }

    /// Each window's rows, worked out once while the row stays as it is
    /// (Browser.rowStamp) and for a turn of the main queue at most: WebKit
    /// asks each tab of an answer for its place, and the shim each place
    /// for its tab, and worked out every time, fifteen hundred pinned rows
    /// held as data made one chrome.tabs.query a walk of the row a tab.
    private var rowsKept: [RowsKey: Rows] = [:]

    private func rows(of browser: Browser, for context: WKWebExtensionContext?) -> Rows {
        let key = RowsKey(browser: ObjectIdentifier(browser), privately: context.map(\.hasAccessToPrivateData))
        if let kept = rowsKept[key], kept.browser === browser, kept.stamp == browser.rowStamp { return kept }
        let list = browser.placesInRow.compactMap { place -> ExtensionTab? in
            switch place {
            case .tab(let tab):
                guard context.map({ seen(tab, for: $0) }) ?? seen(tab) else { return nil }
                return adapter(for: tab)
            case .held(let pin, let id):
                return adapter(held: pin, id: id, in: browser)
            }
        }
        let made = Rows(browser: browser, stamp: browser.rowStamp, list: list,
                        places: Dictionary(list.enumerated().map { (ObjectIdentifier($1), $0) }, uniquingKeysWith: { first, _ in first }))
        keep(made, under: key)
        return made
    }

    /// Rows kept until the main queue's turn is over.
    private func keep(_ rows: Rows, under key: RowsKey) {
        if rowsKept.isEmpty { DispatchQueue.main.async { [weak self] in self?.rowsKept = [:] } }
        rowsKept[key] = rows
    }

    /// Private tabs keep nothing and show nothing to an extension you haven't
    /// let in (Settings › Extensions). Even to one you have, only the ones
    /// made since some extension was let in carry the controller; one made
    /// before has no page an extension could reach.
    private func seen(_ tab: Tab) -> Bool { !tab.shy || tab.carriesExtensions }
    func seen(_ tab: Tab, for context: WKWebExtensionContext) -> Bool {
        seen(tab) && (!tab.shy || context.hasAccessToPrivateData)
    }

    /// A window's tabs as this extension sees it, those it can act on:
    /// not its pinned rows held as data (visibleRows), which have none.
    func visibleTabs(of browser: Browser, for context: WKWebExtensionContext) -> [Tab] {
        browser.tabs.filter { seen($0, for: context) }
    }

    /// The first window's row: what a bare tab index means.
    func visibleRows(for context: WKWebExtensionContext) -> [ExtensionTab] {
        Browsers.primary.map { visibleRows(of: $0, for: context) } ?? []
    }

    /// Each extension's view of a row, from what WebKit has told it: a move's
    /// old index counts only the tabs that extension knew of.
    private func visibleOrders(_ order: [Tab.ID]) -> [String: [Tab.ID]] {
        contexts.mapValues { context in
            let open = context.openTabs
            return order.filter { id in adapters[id].map { open.contains($0) } ?? false }
        }
    }

    /// The tab at `index` of the window an extension sees with this frame —
    /// `left, top, width, height` from windows.getAll(), whose order is
    /// WebKit's (the window in front first), not Browsers.all's. WebKit
    /// turns the window's frame over by the height of the screen it gives
    /// for the window (screenFrame(for:): the window's own screen), not the
    /// first one: with the window on another display the two differ, and
    /// no tab was found. It is turned back here, give or take two points.
    /// Two windows with one frame (one made over another, or profiles in
    /// one window) are told apart by the tab's address at that place, when
    /// the extension gave it (#872); still two, it is neither.
    func tab(windowFrame frame: CGRect, index: Int, address: String? = nil, for context: WKWebExtensionContext) -> ExtensionTab? {
        let found = browsers(windowFrame: frame).compactMap { browser -> ExtensionTab? in
            let rows = visibleRows(of: browser, for: context)
            return rows.indices.contains(index) ? rows[index] : nil
        }
        if found.count == 1 { return found[0] }
        guard found.count > 1, let address else { return nil }
        let blank = address.isEmpty || address == "about:blank"
        let same = found.filter { blank ? $0.tab?.isBlank == true : $0.address?.absoluteString == address }
        return same.count == 1 ? same[0] : nil
    }

    /// The ones of `before` that moved to make `after`, the same ids in
    /// another order: those of `movers` (the tabs a move was asked of) that
    /// changed place, and of the rest all but the most that kept their
    /// order among themselves (a longest run in order), in `after`'s order.
    /// One tab moved past five is one move, not six; one moved past one is
    /// itself, not the one it passed.
    nonisolated static func moved(from before: [Tab.ID], to after: [Tab.ID], movers: Set<Tab.ID> = []) -> [Tab.ID] {
        let was = Dictionary(before.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Dictionary(after.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let asked = after.filter { movers.contains($0) && was[$0] != now[$0] }
        let rest = after.filter { !movers.contains($0) }
        let others = inferred(from: before.filter { !movers.contains($0) }, to: rest)
        let moved = Set(asked).union(others)
        return after.filter(moved.contains)
    }

    /// moved(from:to:) with no tab said to have moved: the fewest.
    private nonisolated static func inferred(from before: [Tab.ID], to after: [Tab.ID]) -> [Tab.ID] {
        let rank = Dictionary(before.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let ranks = after.map { rank[$0] ?? 0 }
        // Patience sorting: the smallest end of a run of each length, and
        // where each place's run came from.
        var ends: [Int] = []
        var endAt: [Int] = []
        var from = [Int](repeating: -1, count: ranks.count)
        for (at, value) in ranks.enumerated() {
            var low = 0, high = ends.count
            while low < high {
                let middle = (low + high) / 2
                if ends[middle] < value { low = middle + 1 } else { high = middle }
            }
            if low > 0 { from[at] = endAt[low - 1] }
            if low == ends.count { ends.append(value); endAt.append(at) } else { ends[low] = value; endAt[low] = at }
        }
        var stayed = Set<Int>()
        var at = endAt.last ?? -1
        while at >= 0 { stayed.insert(at); at = from[at] }
        return after.indices.filter { !stayed.contains($0) }.map { after[$0] }
    }

    /// The window of `frame` an extension names, told apart from another of
    /// the same frame by the pages it has, in their order, as that extension
    /// sees them (`pages`): nil when there is none, or still more than one.
    func browser(windowFrame frame: CGRect, pages: [String]?, for context: WKWebExtensionContext) -> Browser? {
        let matching = browsers(windowFrame: frame)
        guard matching.count > 1 else { return matching.first }
        guard let pages else { return nil }
        let same = matching.filter { browser in
            visibleRows(of: browser, for: context).map { $0.url(for: context)?.absoluteString ?? "" } == pages
        }
        return same.count == 1 ? same[0] : nil
    }

    /// The windows of this frame, as an extension has it (see
    /// tab(windowFrame:index:)): one, or two that share it.
    func browsers(windowFrame frame: CGRect) -> [Browser] {
        Browsers.all.filter { browser in
            guard let nsWindow = browser.window else { return false }
            let window = nsWindow.frame
            let height = (nsWindow.screen ?? NSScreen.main)?.frame.height ?? 0
            return abs(window.minX - frame.minX) <= 2 && abs((height - window.maxY) - frame.minY) <= 2
                && abs(window.width - frame.width) <= 2 && abs(window.height - frame.height) <= 2
        }
    }

    /// The window a tab is in, when it is in one's row: looked up in every
    /// window's row, read once while none of them changes, for a turn of
    /// the main queue at most (see rowsKept), as WebKit asks it of each tab
    /// of an answer.
    func browser(of tab: Tab) -> Browser? {
        let stamps = Browsers.all.map { (ObjectIdentifier($0), $0.rowStamp) }
        if windowsKept?.stamps.elementsEqual(stamps, by: { $0 == $1 }) != true {
            var by: [Tab.ID: Browser] = [:]
            for browser in Browsers.all.reversed() { for tab in browser.tabs { by[tab.id] = browser } }
            if windowsKept == nil { DispatchQueue.main.async { [weak self] in self?.windowsKept = nil } }
            windowsKept = (stamps, by)
        }
        return windowsKept?.by[tab.id]
    }

    /// Every window's tabs, by id, and the rows they were read from.
    private var windowsKept: (stamps: [(ObjectIdentifier, Int)], by: [Tab.ID: Browser])?

    func activeAdapter(for context: WKWebExtensionContext) -> ExtensionTab? {
        browser.flatMap { activeAdapter(of: $0, for: context) }
    }

    /// The tab in front of a window, as an extension may see it. A private
    /// one it may not see: the window's last one it may, as Chrome answers,
    /// rather than none — with none, WebKit dropped the whole window, and
    /// tabs.query({}) came back empty (found by Security).
    func activeAdapter(of browser: Browser, for context: WKWebExtensionContext) -> ExtensionTab? {
        if let tab = browser.active, seen(tab, for: context) { return adapter(for: tab) }
        let last = visibleTabs(of: browser, for: context).max { $0.touched < $1.touched }
        return last.map(adapter(for:))
    }

    // MARK: - every window, followed

    /// A window's browser, told to WebKit and followed: its row and its
    /// tab in front.
    func attach(_ browser: Browser) {
        let key = ObjectIdentifier(browser)
        if let followed = following[key] {
            if followed.browser === browser { return }
            // Another browser's, freed without being let go, at whose address
            // this one was made: the first browser of a test run is followed
            // from its start (start(for:)) but is no window's, so nothing lets
            // it go. Nothing kept under the identifier is this one's; left as
            // it was, this browser was never followed, and the tabs it moved
            // never noted (#54).
            forget(key)
        }
        browser.rowFollowed = true
        controller.didOpenWindow(window(of: browser))
        following[key] = Followed(browser: browser, subscriptions: [
            browser.$tabs
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak browser] _ in
                    guard let self, let browser else { return }
                    follow(browser)
                },
            // A pinned row held as data put in a folded folder, or taken
            // out of one, is a tab come or gone to an extension, as it was
            // while every row was a tab (see HeldPins.swift).
            browser.$heldPins
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak browser] _ in
                    guard let self, let browser else { return }
                    follow(browser)
                },
            browser.$activeID
                .removeDuplicates()
                .scan((nil, nil)) { ($0.1, $1) }
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak browser] pair in
                    guard let self, let browser else { return }
                    activated(from: pair.0, to: pair.1, in: browser)
                },
            // A group made, renamed, folded, moved or removed: the extensions
            // listening for tab groups are told, where they used to ask.
            browser.$tabGroups
                .dropFirst()
                .sink { _ in ExtensionWatch.groups.changed() },
        ])
    }

    /// Its window closed for good: its tabs, then the window, gone for WebKit.
    func detach(_ browser: Browser) {
        browser.rowFollowed = false
        browser.movers = []
        forget(ObjectIdentifier(browser))
    }

    /// What is kept of a window by its browser's identifier gone, and, if
    /// it was followed, its tabs, then the window, gone for WebKit.
    private func forget(_ key: ObjectIdentifier) {
        anchors.removeValue(forKey: key)
        rowsKept = rowsKept.filter { $0.key.browser != key }
        inTransit = inTransit.filter { $0.value.window != key }
        guard following.removeValue(forKey: key) != nil else { return }
        for id in orders.removeValue(forKey: key) ?? [] {
            if let adapter = adapters[id] {
                for context in contexts.values where context.openTabs.contains(adapter) {
                    context.didCloseTab(adapter, windowIsClosing: true)
                }
            }
            adapters[id] = nil
            watching[id] = nil
            heldShown[id] = nil
        }
        if let window = windows.removeValue(forKey: key) { controller.didCloseWindow(window) }
        ExtensionWatch.groups.changed()
    }

    /// For tests: what a browser freed without being let go leaves behind,
    /// its window followed, its adapter and its rows worked out, put under
    /// `browser`'s identifier, as if `browser` had been made at the
    /// address `gone` had, which a test can't arrange.
    func leaveBehind(_ gone: Browser, at browser: Browser) {
        let key = ObjectIdentifier(browser)
        following[key] = Followed(browser: gone, subscriptions: [])
        windows[key] = ExtensionWindow(owner: self, browser: gone)
        keep(Rows(browser: gone, stamp: browser.rowStamp, list: [], places: [:]), under: RowsKey(browser: key, privately: nil))
    }

    /// A window came to the front (windows.onFocusChanged).
    func focused(_ browser: Browser) {
        guard following[ObjectIdentifier(browser)]?.browser === browser else { return }
        controller.didFocusWindow(window(of: browser))
    }

    private func follow(_ browser: Browser) {
        let key = ObjectIdentifier(browser)
        let order = orders[key] ?? []
        let oldOrders = visibleOrders(order)
        let rows = visibleRows(of: browser)
        let ids = rows.map(\.id)
        let present = Set(ids)
        let known = Set(order)
        // Read once for the whole row, not once a tab: what each extension
        // was told is open, the tabs of every other window, and which
        // window's row WebKit last had each tab in.
        let open = contexts.mapValues { $0.openTabs }
        let elsewhere = Set(Browsers.all.filter { $0 !== browser }.flatMap { $0.tabs.map(\.id) })
        var lastIn: [Tab.ID: ObjectIdentifier] = [:]
        for (other, list) in orders where other != key { for id in list { lastIn[id] = other } }
        var otherOrders: [ObjectIdentifier: [String: [Tab.ID: Int]]] = [:]
        func places(in other: ObjectIdentifier) -> [String: [Tab.ID: Int]] {
            if let known = otherOrders[other] { return known }
            let made = visibleOrders(orders[other] ?? []).mapValues { list in
                Dictionary(list.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            }
            otherOrders[other] = made
            return made
        }
        let gone = order.filter { !present.contains($0) }
        for id in gone {
            // Moved to another window rather than closed: that window says
            // so when it takes it (see below).
            if elsewhere.contains(id) {
                inTransit[id] = (key, oldOrders)
                continue
            }
            if let adapter = adapters[id] {
                for context in contexts.values where open[context.uniqueIdentifier]?.contains(adapter) == true {
                    context.didCloseTab(adapter, windowIsClosing: false)
                }
            }
            adapters[id] = nil
            watching[id] = nil
            heldShown[id] = nil
        }
        var arrived = Set<Tab.ID>()
        for row in rows {
            // Still there, its tab made again or let go to data under the
            // same id: watched as it is now, and nothing said.
            if known.contains(row.id) {
                if watching[row.id] == nil, let tab = row.tab { watch(tab) }
                continue
            }
            guard let tab = row.tab else {
                for context in contexts.values { context.didOpenTab(row) }
                continue
            }
            // Kept from a peek or a small window: extensions hear of it as a
            // new tab in this window, as of any link opened into the row. The
            // windowless one they had goes without a word, as an offscreen
            // document does (the shim drops a window -1 onRemoved).
            if aside.remove(tab.id) != nil, let was = adapters.removeValue(forKey: tab.id) {
                for context in contexts.values where open[context.uniqueIdentifier]?.contains(was) == true {
                    context.didCloseTab(was, windowIsClosing: false)
                }
                watching[tab.id] = nil
            }
            let from: (ObjectIdentifier, [String: [Tab.ID: Int]])?
            if let transit = inTransit.removeValue(forKey: tab.id) {
                from = (transit.0, transit.1.mapValues { list in
                    Dictionary(list.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                })
            } else {
                from = lastIn[tab.id].map { ($0, places(in: $0)) }
            }
            if let from, let other = windows[from.0] {
                // From another window: a move between windows, as WebKit has it.
                for context in contexts.values where seen(tab, for: context) {
                    if let index = from.1[context.uniqueIdentifier]?[tab.id] {
                        context.didMoveTab(adapter(for: tab), from: index, in: other)
                    }
                }
                orders[from.0]?.removeAll { $0 == tab.id }
                arrived.insert(tab.id)
                continue
            }
            for context in contexts.values where seen(tab, for: context) {
                context.didOpenTab(adapter(for: tab))
            }
            watch(tab)
        }
        // Moves: of the ones that stayed, in each extension's own count,
        // those that moved, as the API tells them, each once: those the
        // window says it moved (Browser.movers) — a drag's, an extension's —
        // and of the rest, the fewest whose moving makes the new order
        // (Extensions.moved), never every tab one moved past.
        let movers = browser.movers
        browser.movers = []
        for context in contexts.values {
            let oldOrder = oldOrders[context.uniqueIdentifier] ?? []
            let stayed = oldOrder.filter(present.contains)
            let current = visibleRows(of: browser, for: context).map(\.id)
            let kept = Set(stayed)
            let was = Dictionary(oldOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            for id in Extensions.moved(from: stayed, to: current.filter(kept.contains), movers: movers) {
                if let adapter = adapters[id], let oldIndex = was[id] {
                    context.didMoveTab(adapter, from: oldIndex, in: window(of: browser))
                }
            }
        }
        orders[key] = ids
        // A tab opened or closed can make a group or end one.
        ExtensionWatch.groups.changed()
    }

    /// A page you see that is in no window's row: a peek (Peek.swift), or
    /// the small window for a link from another app (Little.swift). An
    /// extension is told of it as a tab with no window, as an offscreen
    /// document is: WebKit refuses a content script there anything from
    /// its extension ("Tab not found") on a page it was never told of, so
    /// Stylus styled nothing in a peek, and nothing that asks its worker
    /// first worked there. chrome.tabs.query still lists only the row.
    func openedAside(_ tab: Tab) {
        guard seen(tab), aside.insert(tab.id).inserted else { return }
        let adapter = adapter(for: tab)
        adapter.aside = true
        for context in contexts.values where seen(tab, for: context) {
            context.didOpenTab(adapter)
        }
        watch(tab)
    }

    /// Closed without being kept (Tab.close); nothing for a tab in a row,
    /// which follow() takes care of.
    func closedAside(_ tab: Tab) {
        guard aside.remove(tab.id) != nil else { return }
        if let adapter = adapters[tab.id] {
            for context in contexts.values where context.openTabs.contains(adapter) {
                context.didCloseTab(adapter, windowIsClosing: false)
            }
        }
        adapters[tab.id] = nil
        watching[tab.id] = nil
    }

    /// An extension loaded while a peek was open learns of it as it does of
    /// the row, which WebKit reads from the windows.
    private func openAside(in context: WKWebExtensionContext) {
        for id in aside {
            guard let adapter = adapters[id], let tab = adapter.tab, seen(tab, for: context),
                  !context.openTabs.contains(adapter) else { continue }
            context.didOpenTab(adapter)
        }
    }

    private func watch(_ tab: Tab) {
        let id = tab.id
        func changed(_ properties: WKWebExtension.TabChangedProperties) {
            guard let adapter = adapters[id] else { return }
            for context in contexts.values where seen(tab, for: context) {
                context.didChangeTabProperties(properties, for: adapter)
            }
        }
        watching[id] = [
            tab.$title.dropFirst().removeDuplicates().sink { _ in changed(.title) },
            tab.$address.dropFirst().removeDuplicates().sink { _ in changed(.URL) },
            tab.$loading.dropFirst().removeDuplicates().sink { _ in changed(.loading) },
            // Pinned either way, yours or an extension's (Tab.extensionPinned).
            tab.$pin.map { $0 != nil }.combineLatest(tab.$extensionPinned).map { $0 || $1 }
                .removeDuplicates().dropFirst().sink { _ in changed(.pinned) },
            // Into a group or out of one: a group shows to an extension
            // only while it has a tab.
            tab.$groupID.dropFirst().removeDuplicates().sink { _ in ExtensionWatch.groups.changed() },
        ]
    }

    private func activated(from old: Tab.ID?, to new: Tab.ID?, in browser: Browser) {
        guard let new, let tab = browser.tabs.first(where: { $0.id == new }), seen(tab) else { return }
        let previous = old.flatMap { id in browser.tabs.first(where: { $0.id == id }) }
        for context in contexts.values where seen(tab, for: context) {
            let visiblePrevious = previous.flatMap { seen($0, for: context) ? adapter(for: $0) : nil }
            context.didActivateTab(adapter(for: tab), previousActiveTab: visiblePrevious)
        }
        actionsChanged += 1
    }

    // MARK: - loading

    @discardableResult
    private func load(_ item: Installed) async -> Bool {
        let ticket = loadTickets[item.id, default: 0] + 1
        loadTickets[item.id] = ticket
        forgetRestarts(item.id)
        if let forgetting = forgetting[item.id] { await forgetting.value }
        // The shim this build of Eden carries, in place of whatever the
        // build that installed it carried — away from the main thread: the
        // first launch after an update reads and rewrites every script and
        // page each extension ships (Grammarly: 450 ms).
        let folder = Extensions.folder(for: item.id)
        // One installed from a folder before links were looked at.
        if item.source != nil {
            do { try await Task.detached(priority: .userInitiated) { try Extensions.unlinkOutside(folder) }.value }
            catch {
                failed(item.id, ticket: ticket, because: error)
                return false
            }
        }
        let generation = ExtensionWorkerRecovery.shared.generation(for: item.id)
        try? await Task.detached(priority: .userInitiated) { try ExtensionShims.prepare(folder, workerGeneration: generation) }.value
        do {
            let found = try await WKWebExtension(resourceBaseURL: Extensions.folder(for: item.id))
            // Switched off, removed, or loaded again while this one waited
            // (or before its task began): unload had nothing to take away
            // yet, so this one stands down.
            guard loadTickets[item.id] == ticket,
                  installed.contains(where: { $0.id == item.id && $0.enabled }) else { return false }
            let context = WKWebExtensionContext(for: found)
            context.uniqueIdentifier = item.id
            // The same origin every launch. WebKit picks a fresh one
            // otherwise, and everything an extension keeps in its own pages
            // — localStorage, IndexedDB — is filed under its origin.
            if let stable = URL(string: "\(Extensions.scheme)://\(item.id)/") { context.baseURL = stable }
            context.isInspectable = true
            // Installing was the consent: everything it asked for then is
            // granted each time it loads. Optional ones are asked for when
            // the extension asks.
            for permission in found.requestedPermissions {
                context.setPermissionStatus(.grantedExplicitly, for: permission)
            }
            context.setPermissionStatus(.grantedExplicitly, for: .nativeMessaging)
            // Chrome lets "declarativeNetRequest" redirect or change headers
            // on the sites the extension has access to. WebKit does that only
            // with "declarativeNetRequestWithHostAccess", and otherwise drops
            // those rules without a word: Norma's redirect of a blocked site
            // to its own page never happened, and the site loaded (or failed)
            // instead. WebKit still holds the rules to the sites granted.
            if found.requestedPermissions.contains(.declarativeNetRequest) {
                context.setPermissionStatus(.grantedExplicitly, for: .declarativeNetRequestWithHostAccess)
            }
            Extensions.grantSites(context)
            // And what it was given since through permissions.request, as
            // Chrome keeps it (see ExtensionOptionalGrants).
            ExtensionOptionalGrants.restore(context)
            // Its own sign-in address, https://<id>.chromiumapp.org, which
            // is never loaded (see ExtensionAuth.handOver). WebKit shows an
            // extension a tab's address only where it has access, where
            // Chrome's "tabs" is enough, and one watching its sign-in tab
            // for that address has to be able to see it.
            if ExtensionShims.allowed(item.id, context: context).contains("identity"),
               let own = try? WKWebExtension.MatchPattern(string: "https://\(item.id).chromiumapp.org/*") {
                context.setPermissionStatus(.grantedExplicitly, for: own)
            }
            Extensions.fence(context)
            Extensions.watchTouches()
            context.hasAccessToPrivateData = Extensions.mayGoPrivate(context)
            let undoRecovery = ExtensionWorkerRecovery.shared.register(context)
            do { try controller.load(context) }
            catch { undoRecovery(); throw error }
            watch(context)
            if contexts[item.id] == nil, loadsThisRun.contains(item.id) { loadedBefore.insert(item.id); installing.remove(item.id) }
            loadsThisRun.insert(item.id)
            notStarted[item.id] = nil
            sessionRulesGiven.remove(item.id)
            sessionRulesSpilled.remove(item.id)
            loadedAt[item.id] = Date()
            sweepKeptSessionRules(item.id)
            contexts[item.id] = context
            openAside(in: context)
            // Keys you gave its commands in Settings › Shortcuts (#189).
            ShortcutStore.shared.adopt(context, id: item.id)
            actionsChanged += 1
            releaseLoaded()
            return true
        } catch {
            NSLog("Extensions: couldn't load %@: %@", item.id, error.localizedDescription)
            failed(item.id, ticket: ticket, because: error)
            return false
        }
    }

    /// Kept for Settings, unless another load or a switch-off came since.
    private func failed(_ id: String, ticket: Int, because error: Error) {
        guard loadTickets[id] == ticket, installed.contains(where: { $0.id == id && $0.enabled }) else { return }
        notStarted[id] = Extensions.reason(error)
    }

    /// What an extension that runs can't do here, though it asked to: an
    /// extension that blocks requests with "webRequestBlocking" (a Manifest
    /// V2 ad blocker) starts, and its filters inside pages work, but WebKit
    /// gives extensions no way to stop or change a request that way, so not
    /// one request is blocked. Said in Settings and at install rather than
    /// leaving a row that looked like any other.
    static func cantDo(_ manifest: [String: Any]) -> String? {
        let asked = (manifest["permissions"] as? [Any] ?? []).compactMap { $0 as? String }
        // One that also has request rules blocks with those.
        guard asked.contains("webRequestBlocking"), !asked.contains(where: { $0.hasPrefix("declarativeNetRequest") }) else { return nil }
        return "Can’t block requests: WebKit doesn’t let extensions block them with webRequestBlocking. What it does inside pages still works."
    }

    /// WebKit's error in a line: the manifest problem it names, where it
    /// names one, rather than its general "couldn't be loaded".
    static func reason(_ error: Error) -> String {
        let error = error as NSError
        let under = (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.localizedDescription
        let text = [error.localizedDescription, under].compactMap { $0 }.filter { !$0.isEmpty }
        return text.isEmpty ? "unknown error" : text.joined(separator: " ")
    }

    @discardableResult
    private func unload(_ id: String, replacingContext: Bool = true) -> Bool {
        loadTickets[id, default: 0] += 1
        forgetRestarts(id)
        notStarted[id] = nil
        guard let context = contexts[id] else { return false }
        var unloaded = false
        do { try controller.unload(context); unloaded = true } catch {}
        // All paths retire the same endpoint: recovery, reload, disable and
        // remove. Complete observers before their views are closed, too.
        if unloaded { ExtensionWorkerRecovery.shared.restarted(id, replacingContext: replacingContext) }
        if replacingContext || !unloaded { ExtensionWorkerRecovery.shared.unregister(id) }
        // A reused context keeps native ports' weak context reference alive.
        // Retire only this extension's host/socket resources explicitly, rather
        // than waiting for isDisconnected to notice a deallocated context.
        for port in nativePorts.removeValue(forKey: id)?.allObjects ?? [] {
            let cleanup = port.disconnectHandler
            port.disconnectHandler = nil
            cleanup?(nil)
            if !port.isDisconnected { port.disconnect() }
        }
        Browsers.closePopups(of: id)
        // What it kept going outside WebKit goes with it: its offscreen
        // page, and a Mac kept awake on its behalf.
        ExtensionOffscreen.close(for: id)
        ExtensionCapture.shared.purge(id)
        // Its side panel, and what it said about it.
        SidePanelPages.shared.forget(id)
        ExtensionShims.panelTabs[id] = nil
        ExtensionShims.panelTabIDs[id] = nil
        ExtensionShims.panelOff.remove(id)
        if let held = ExtensionShims.awake.removeValue(forKey: id) { IOPMAssertionRelease(held) }
        sessionRulesGiven.remove(id)
        sessionRulesSpilled.remove(id)
        sessionRulesHeld[id] = nil
        loadedAt[id] = nil
        // Its ports read as gone only once WebKit has had a turn.
        DispatchQueue.main.async { ExtensionNative.stopOrphans() }
        contexts[id] = nil
        // Its keys free again: one another extension's command fell back
        // from may be that one's now (ShortcutStore.extensionKey).
        ShortcutStore.shared.applyExtensions()
        actionsChanged += 1
        // Disable/remove must release resources even when WebKit refuses the
        // unload. Only revive uses this result to decide whether to reload.
        return unloaded
    }

    private func save() {
        InstalledList.write(installed, to: Extensions.list, writable: listWritable)
    }

    // MARK: - installing

    /// A store link or an id, from the field in Settings or the bar that
    /// shows on a store page.
    /// `confirm: false` is for the bench in a test run only — there is no
    /// way to reach it from the real browser.
    func install(from text: String, confirm: Bool = true) {
        guard let id = Crx.id(in: text) else {
            browser?.announce(Crx.Refused.notAnID.localizedDescription, look: .problem)
            return
        }
        if installed.contains(where: { $0.id == id }) {
            browser?.announce("Already installed")
            return
        }
        Task { await install(id: id, confirm: confirm) }
    }

    /// Test runs only: a store package already on disk (Tests/panel_lax.py),
    /// checked against its id exactly as one fetched from the store is.
    func installForTests(crx: Data, id: String) async {
        guard Store.testing, id.count == 32, id.allSatisfy({ ("a"..."p").contains($0) }),
              !installed.contains(where: { $0.id == id }) else { return }
        let staged = Extensions.stagingFolder(for: id)
        defer { try? FileManager.default.removeItem(at: staged) }
        do {
            let zip = try Crx.verifiedZip(crx, id: id)
            try Crx.unpack(zip, into: staged)
            try ExtensionShims.prepare(staged, fresh: true)
            try await admit(staged, as: id, fromStore: true, finalFolder: Extensions.folder(for: id), confirm: false)
        } catch {
            browser?.announce(error.localizedDescription, look: .problem)
        }
    }

    /// One from the store by its id, done — asked about, and installed or
    /// not — before it returns, so several brought over from another
    /// browser go one after another.
    func install(id: String, confirm: Bool = true) async {
        // A store id, and nothing else, goes into the request and the folder
        // names below, whoever called.
        guard id.count == 32, id.allSatisfy({ ("a"..."p").contains($0) }) else { return }
        guard busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        guard !installed.contains(where: { $0.id == id }) else { return }
        let staged = Extensions.stagingFolder(for: id)
        defer { try? FileManager.default.removeItem(at: staged) }
        do {
            let crx = try await Crx.fetch(id)
            let zip = try Crx.verifiedZip(crx, id: id)
            let target = Extensions.folder(for: id)
            try Crx.unpack(zip, into: staged)
            try ExtensionShims.prepare(staged, fresh: true)
            try await admit(staged, as: id, fromStore: true, finalFolder: target, confirm: confirm || !Store.testing)
        } catch {
            browser?.announce(error.localizedDescription, look: .problem)
        }
    }

    /// An unpacked extension from disk — a developer's own, or one exported
    /// from another browser. Copied in, so moving the original breaks nothing.
    func installFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Load Extension"
        panel.message = "Choose the folder that holds the extension's manifest.json."
        guard panel.runModal() == .OK, let source = panel.url else { return }
        installFolder(at: source)
    }

    func installFolder(at source: URL, confirm: Bool = true) {
        guard FileManager.default.fileExists(atPath: source.appendingPathComponent("manifest.json").path) else {
            browser?.announce("That folder has no manifest.json", look: .problem)
            return
        }
        let source = URL(fileURLWithPath: Crx.realPath(of: source), isDirectory: true)
        let id = Crx.unpackedID(for: source)
        if installed.contains(where: { $0.id == id }) {
            browser?.announce("Already installed. Press Reload to take its changes")
            return
        }
        let staged = Extensions.stagingFolder(for: id)
        Task {
            defer { try? FileManager.default.removeItem(at: staged) }
            do {
                try FileManager.default.createDirectory(at: Extensions.folder, withIntermediateDirectories: true)
                // The folder itself, wherever a link to it leads.
                try FileManager.default.copyItem(at: source.resolvingSymlinksInPath(), to: staged)
                try Extensions.unlinkOutside(staged)
                try ExtensionShims.prepare(staged, fresh: true)
                try await admit(staged, as: id, fromStore: false, finalFolder: Extensions.folder(for: id), confirm: confirm || !Store.testing, source: source)
            } catch {
                browser?.announce("Couldn't install the extension: \(error.localizedDescription)", look: .problem)
            }
        }
    }

    /// Takes the extension up again — the way Chrome's reload button does
    /// in developer mode. One loaded from a folder is copied in afresh from
    /// that folder first, so what its author just saved is what runs.
    func reload(_ id: String) {
        guard let index = installed.firstIndex(where: { $0.id == id }), reloading.insert(id).inserted else { return }
        let original = installed[index]
        let target = Extensions.folder(for: id)
        let staged = original.source.map { _ in Extensions.stagingFolder(for: id) }
        Task {
            defer {
                if let staged { try? FileManager.default.removeItem(at: staged) }
                reloading.remove(id)
            }
            guard installed.contains(where: { $0.id == id }) else { return }
            if let path = original.source, let staged {
                let source = URL(fileURLWithPath: path, isDirectory: true)
                guard FileManager.default.fileExists(atPath: source.appendingPathComponent("manifest.json").path) else {
                    browser?.announce("The folder \(original.name) was loaded from is gone", look: .problem)
                    return
                }
                guard original.sourceKeepsID else {
                    browser?.announce("\(original.name) wasn't reloaded — its folder now leads somewhere else", look: .problem)
                    return
                }
                do {
                    try FileManager.default.copyItem(at: source.resolvingSymlinksInPath(), to: staged)
                    try Extensions.unlinkOutside(staged)
                    try ExtensionShims.prepare(staged, fresh: true)
                } catch {
                    browser?.announce("Couldn't copy \(original.name) again: \(error.localizedDescription)", look: .problem)
                    return
                }
            }
            let resource = staged ?? target
            let found = try? await WKWebExtension(resourceBaseURL: resource)
            if found == nil, staged != nil {
                browser?.announce("\(original.name) wasn't reloaded — its manifest couldn't be read", look: .problem)
                return
            }
            var wants: [String]?
            if let found {
                let permissions = Extensions.grants(found, in: resource)
                wants = permissions
                if !Set(permissions).isSubset(of: Set(original.permissions)) {
                    let name = [found.displayName ?? original.name, found.version].compactMap { $0 }.joined(separator: " ")
                    guard await ask(install: name, wants: Extensions.describe(found, in: resource), icon: found.icon(for: CGSize(width: 64, height: 64))) else {
                        browser?.announce("\(original.name) wasn't reloaded — it asks for more than before", look: .problem)
                        return
                    }
                }
            }
            // Loading and asking can both suspend. A removed extension must
            // not be put back by the work that was already in flight.
            guard installed.contains(where: { $0.id == id }) else { return }
            if let staged {
                do {
                    try ExtensionFiles.replace(staged, at: target)
                } catch {
                    browser?.announce("Couldn't replace \(original.name): \(error.localizedDescription)", look: .problem)
                    return
                }
            }
            unload(id)
            errors[id] = nil
            workersChanged()
            if let found, let index = installed.firstIndex(where: { $0.id == id }), let wants {
                installed[index].name = found.displayName ?? installed[index].name
                installed[index].version = found.version ?? installed[index].version
                installed[index].permissions = wants
                save()
            }
            guard let item = installed.first(where: { $0.id == id }), item.enabled else { return }
            let loaded = await load(item)
            browser?.announce(loaded ? "\(item.name) reloaded" : "\(item.name) couldn't start" + (notStarted[id].map { ": \($0)" } ?? " — see Settings › Extensions"),
                              look: loaded ? .done : .problem)
        }
    }

    private var restarts: [String: ExtensionWorkerRestarts] = [:]
    private var reloading: Set<String> = []
    /// Recent failed native messages, per extension and host.
    private var failures: [String: [Date]] = [:]
    private var nativePorts: [String: NSHashTable<WKWebExtension.MessagePort>] = [:]

    /// Loaded at least once since the browser started, and loaded again.
    private var loadsThisRun: Set<String> = []
    /// Bumped by every load and unload of an id: a load lands only if its
    /// ticket is still the latest once it is done waiting.
    private var loadTickets: [String: Int] = [:]
    private var loadedBefore: Set<String> = []
    /// Installed in this run, its worker not yet told so.
    private var installing: Set<String> = []

    /// What runtime.onInstalled says, for an "install" WebKit reports. WebKit
    /// doesn't go by whether it has seen the extension before: a load in the
    /// controller's first five seconds is the browser starting (onStartup,
    /// nothing installed), and any later load of the same version is an
    /// "install". An extension that loaded later than that at launch, with
    /// many installed, a slow Mac, or one switched on in Settings, was told
    /// it had just been installed on every launch, and opened its welcome or
    /// setup tab again. Eden knows which it is: "install" once, for one it
    /// just installed; "update" for one taken up again in this run (a Reload,
    /// a worker brought back), as Chrome says on a Reload; nothing at all
    /// otherwise, as Chrome fires no onInstalled when the browser starts. A
    /// new version WebKit reports as "update" itself.
    func installReason(_ id: String) -> String? {
        if installing.remove(id) != nil { return "install" }
        return loadedBefore.contains(id) ? "update" : nil
    }

    /// Session rules the shim keeps as dynamic ones (see "Session rules,
    /// kept" in the shim): the extensions that have given this load's set,
    /// those whose kept rules went back to being session rules to make room
    /// for dynamic ones, and when each loaded. None outlives the load, as
    /// session rules don't. When it loaded also tells which load a worker
    /// that just started again belongs to (see "scripting.repeat" in
    /// ExtensionShims).
    var sessionRulesGiven: Set<String> = []
    var sessionRulesSpilled: Set<String> = []
    private(set) var loadedAt: [String: Date] = [:]
    /// Which of an extension's contexts is changing its session rules, and
    /// until when at most: one at a time (see the shim's `held`).
    private var sessionRulesHeld: [String: (holder: String, until: Date)] = [:]

    /// The turn to change its session rules, for `holder` if no other
    /// context has it, or had it longer than a minute ago.
    func lockSessionRules(_ id: String, for holder: String) -> Bool {
        if let held = sessionRulesHeld[id], held.holder != holder, held.until > Date() { return false }
        sessionRulesHeld[id] = (holder, Date().addingTimeInterval(60))
        return true
    }

    @discardableResult
    func unlockSessionRules(_ id: String, for holder: String) -> Bool {
        guard sessionRulesHeld[id]?.holder == holder else { return false }
        sessionRulesHeld[id] = nil
        return true
    }

    /// Whether any of its session rules are kept, from one launch to the next.
    func keepsSessionRules(_ id: String) -> Bool { Store.settings.bool(forKey: "extensions.kept.\(id)") }

    func keepsSessionRules(_ id: String, _ any: Bool) {
        if any { Store.settings.set(true, forKey: "extensions.kept.\(id)") }
        else { Store.settings.removeObject(forKey: "extensions.kept.\(id)") }
    }

    /// The shim's background takes away kept session rules not given again
    /// 30 s after loading, on a timer that never runs if the background
    /// isn't running then: WebKit hadn't started it, or put it to sleep
    /// first. A few seconds after that, it is started, and takes them away
    /// as it starts. Without this, rules from the last launch could hold
    /// until the extension next sets any.
    private func sweepKeptSessionRules(_ id: String) {
        guard Store.settings.bool(forKey: "extensions.kept.\(id)") else { return }
        let loaded = loadedAt[id]
        DispatchQueue.main.asyncAfter(deadline: .now() + 35) { [weak self] in
            guard let self, self.loadedAt[id] == loaded, !self.sessionRulesGiven.contains(id),
                  Store.settings.bool(forKey: "extensions.kept.\(id)"),
                  let context = self.contexts[id], context.webExtension.hasBackgroundContent else { return }
            let worker = self.workerRestarts(for: context)
            context.loadBackgroundContent { [weak worker] error in
                if error == nil { MainActor.assumeIsolated { worker?.started() } }
            }
        }
    }

    func workerRestarts(for context: WKWebExtensionContext) -> ExtensionWorkerRestarts? {
        let id = context.uniqueIdentifier
        guard contexts[id] === context, context.isLoaded,
              installed.contains(where: { $0.id == id && $0.enabled }) else { return nil }
        return restarts[id]
    }

    private func forgetRestarts(_ id: String) {
        restarts.removeValue(forKey: id)?.cancel()
        if let old = errorWatchers.removeValue(forKey: id) { NotificationCenter.default.removeObserver(old) }
        sessionKept[id] = nil
    }

    private func revive(_ context: WKWebExtensionContext, because reason: String, ticket: UUID) {
        let id = context.uniqueIdentifier
        // chrome.storage.session lives for the browser's session, and Chrome
        // never empties it when it restarts a worker. WebKit empties it with
        // the unload below, so a restart Eden made itself signed out an
        // extension that keeps its unlocked session there, in the middle of
        // a day. What it held is read first, kept in memory only, and given
        // back by the new worker's shim as it starts (sessionKeeper in
        // ExtensionShims): there its writes are in order with the worker's
        // own, so nothing the worker sets is written over.
        Task { [weak self, weak context] in
            guard let context, let worker = self?.workerRestarts(for: context) else { return }
            let kept = await Extensions.sessionStorage(of: context)
            guard let self, self.workerRestarts(for: context) === worker,
                  let history = worker.takeRestart(ticket) else { return }
            self.reload(id, context, because: reason, keeping: kept, history: history)
        }
    }

    private func reload(_ id: String, _ context: WKWebExtensionContext, because reason: String,
                        keeping kept: [String: Any]?, history: ExtensionWorkerRestarts.History) {
        let popup = ExtensionPopup.shared.browser(for: id)
        let view = popup == nil ? nil : ExtensionPopup.shared.view
        guard unload(id, replacingContext: false) else { return }
        workersChanged()
        noteError("restarted the extension: \(reason)", for: id)
        // WebKit API objects held by existing pages address this context's
        // internal identifier. A different context with the same extension id
        // strands fresh connects in those pages. Match WebKit's own reload:
        // unload and load the same instance, keeping its prepared resources.
        do {
            loadedBefore.insert(id)
            installing.remove(id)
            if let kept, !kept.isEmpty {
                let at = Date()
                sessionKept[id] = (kept, at)
                // Let go after a minute, asked for or not.
                DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                    MainActor.assumeIsolated {
                        if self?.sessionKept[id]?.at == at { self?.sessionKept[id] = nil }
                    }
                }
            }
            try controller.load(context)
            contexts[id] = context
            openAside(in: context)
            watch(context, history: history)
            ShortcutStore.shared.adopt(context, id: id)
            actionsChanged += 1
            if let popup, let view, let url = view.url, let worker = restarts[id] {
                Task { [weak self, weak popup, weak view, weak worker] in
                    guard let self, let popup, let view, let worker,
                          self.workerRestarts(for: context) === worker,
                          ExtensionPopup.shared.view === view, view.url == url else { return }
                    ExtensionPopup.shared.show(url, for: context, from: self.anchor(for: id, in: popup), in: popup)
                }
            }
        } catch {
            sessionKept[id] = nil
            if contexts[id] == nil, !context.isLoaded {
                ExtensionWorkerRecovery.shared.unregister(id)
            }
            noteError("couldn't reload the extension: \(error.localizedDescription)", for: id)
        }
    }

    /// What an extension holds in chrome.storage.session, read from a blank
    /// page of its own (its pages and worker share that area), or nil when
    /// it can't be read within a few seconds. Never written anywhere.
    static func sessionStorage(of context: WKWebExtensionContext) async -> [String: Any]? {
        guard context.isLoaded, let configuration = context.webViewConfiguration else { return nil }
        let page = HiddenPage(configuration)
        guard await page.loadBlank(at: context.baseURL, within: 3) else { return nil }
        let value = try? await page.web.callAsyncJavaScript(
            "return typeof chrome !== 'undefined' && chrome.storage && chrome.storage.session ? await chrome.storage.session.get(null) : null",
            contentWorld: .page)
        return value as? [String: Any]
    }

    /// What storage.session held before a restart Eden made, for the new
    /// worker to take, once, as it starts. Never written anywhere, and
    /// let go after a minute: a worker that didn't ask by then isn't the one
    /// the restart started.
    private var sessionKept: [String: (values: [String: Any], at: Date)] = [:]

    func takeSessionKept(for context: WKWebExtensionContext) -> [String: Any]? {
        guard workerRestarts(for: context) != nil else { return nil }
        let id = context.uniqueIdentifier
        guard let kept = sessionKept.removeValue(forKey: id), Date().timeIntervalSince(kept.at) < 60 else { return nil }
        return kept.values
    }

    struct RecordedError {
        let domain: String
        let code: Int
        let text: String
        let userInfo: [String: Any]
    }

    /// A context's errors, read as plain Objective-C objects. WebKit hands
    /// them out as WKNSError, an NSProxy that forwards to an NSError it makes
    /// on demand, not an NSError subclass. Bridging one through Swift's
    /// `Error` (`context.errors`, then `as NSError`) went through
    /// `_convertErrorToNSError`, which on macOS 15 returned a bad pointer
    /// (0x8): 1.0.7 quit when 1Password's button recorded an error. Messages
    /// sent through the proxy reach the real error, so nothing here casts.
    nonisolated static func errors(of context: WKWebExtensionContext) -> [RecordedError] {
        errors(in: context.value(forKey: "errors"))
    }

    nonisolated static func errors(in value: Any?) -> [RecordedError] {
        guard let array = value as? NSArray else { return [] }
        return (0..<array.count).compactMap { index in
            let item = array.object(at: index) as AnyObject
            guard item.responds(to: NSSelectorFromString("domain")),
                  let domain = item.value(forKey: "domain") as? String else { return nil }
            return RecordedError(
                domain: domain,
                code: (item.value(forKey: "code") as? NSNumber)?.intValue ?? 0,
                text: (item.value(forKey: "localizedDescription") as? String) ?? "",
                userInfo: (item.value(forKey: "userInfo") as? [String: Any]) ?? [:]
            )
        }
    }

    /// WebKit records a worker that failed to start as an error on its
    /// context, and then doesn't try again: the extension would be dead
    /// until someone noticed. It is taken up afresh as soon as that shows.
    private var errorWatchers: [String: NSObjectProtocol] = [:]
    /// What it is given or gives back from now on, written down (see
    /// ExtensionOptionalGrants).
    private var grantWatchers: [String: [NSObjectProtocol]] = [:]
    private func watch(_ context: WKWebExtensionContext, history: ExtensionWorkerRestarts.History = .init()) {
        let id = context.uniqueIdentifier
        grantWatchers[id]?.forEach { NotificationCenter.default.removeObserver($0) }
        grantWatchers[id] = ExtensionOptionalGrants.observe(context)
        guard context.webExtension.hasBackgroundContent else { return }
        let worker = ExtensionWorkerRestarts(history: history, start: { [weak self, weak context] finish in
            guard let context, self?.workerRestarts(for: context) != nil else { return }
            context.loadBackgroundContent { error in MainActor.assumeIsolated { finish(error == nil) } }
        }, restart: { [weak self, weak context] reason, ticket in
            guard let context else { return }
            self?.revive(context, because: reason.rawValue, ticket: ticket)
        }, stopped: { [weak self] in
            self?.noteError("Stopped after \(ExtensionWorkerRestarts.limit) restarts. Reload the extension to try again.", for: id)
        })
        restarts[id] = worker
        errorWatchers[id] = NotificationCenter.default.addObserver(forName: WKWebExtensionContext.errorsDidUpdateNotification, object: context, queue: .main) { [weak self, weak context, weak worker] _ in
            MainActor.assumeIsolated {
                guard let context, let worker, self?.workerRestarts(for: context) === worker else { return }
                let failed = Extensions.errors(of: context).contains {
                    $0.domain == WKWebExtensionContext.errorDomain && $0.code == WKWebExtensionContext.Error.backgroundContentFailedToLoad.rawValue
                }
                if failed { worker.reportedFailure() }
            }
        }
    }

    func setPinned(_ id: String, _ on: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == id }), (installed[index].pinned ?? false) != on else { return }
        let order = Extensions.pinning(id, on, pinned: pinnedIDs)
        installed[index].pinned = on
        save()
        pinnedOrder = order
    }

    // MARK: - the order of the pinned ones

    /// The pinned extensions in the order they were put in on the address
    /// bar, kept apart from `installed`, whose order is the order they load
    /// in and which one's new tab page wins. This Mac's alone, as the
    /// extensions are. One pinned before there was an order goes last.
    private static let pinnedOrderKey = "extensions.pinnedOrder"

    private var pinnedOrder: [String] {
        get { Store.settings.stringArray(forKey: Extensions.pinnedOrderKey) ?? [] }
        set {
            Store.settings.set(newValue, forKey: Extensions.pinnedOrderKey)
            actionsChanged += 1
        }
    }

    /// Every pinned one, in order, whether or not it has a button now.
    var pinnedIDs: [String] {
        Extensions.ordered(installed.filter { $0.pinned == true }.map(\.id), by: pinnedOrder)
    }

    /// The pinned buttons, in their order on the address bar.
    var pinnedButtons: [Button] {
        let pressable = Dictionary(buttons.filter(\.pinned).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return pinnedIDs.compactMap { pressable[$0] }
    }

    /// `id` carried to `index` among the pinned buttons on the bar.
    func movePinned(_ id: String, to index: Int) {
        let order = Extensions.moving(id, to: index, shown: pinnedButtons.map(\.id), all: pinnedIDs)
        if order != pinnedOrder { pinnedOrder = order }
    }

    /// The order as it stood when a carry began, put back as it is called
    /// off with Escape.
    func putPinnedBack(_ order: [String]) {
        if order != pinnedOrder { pinnedOrder = order }
    }

    /// `ids` in the order `order` gives them, those it doesn't name after,
    /// as they came.
    nonisolated static func ordered(_ ids: [String], by order: [String]) -> [String] {
        let pinned = Set(ids)
        var seen = Set<String>()
        let listed = order.filter { pinned.contains($0) && seen.insert($0).inserted }
        return listed + ids.filter { !seen.contains($0) }
    }

    /// `all` with `id` moved to `index` of the ones `shown`: a pinned one
    /// with nothing to press now, or past the bar's room, keeps its place.
    nonisolated static func moving(_ id: String, to index: Int, shown: [String], all: [String]) -> [String] {
        guard let from = shown.firstIndex(of: id), shown.indices.contains(index), from != index else { return all }
        var now = shown
        now.remove(at: from)
        now.insert(id, at: index)
        let moved = Set(shown)
        var next = now.makeIterator()
        return all.map { moved.contains($0) ? next.next() ?? $0 : $0 }
    }

    /// The order once `id` is pinned, at the end, or unpinned.
    nonisolated static func pinning(_ id: String, _ on: Bool, pinned: [String]) -> [String] {
        let others = pinned.filter { $0 != id }
        return on ? others + [id] : others
    }

    /// Reads what was unpacked, asks, and — on yes — moves it into place and
    /// loads it. On no, nothing is left behind.
    private func admit(_ staged: URL, as id: String, fromStore: Bool, finalFolder: URL, confirm: Bool = true, source: URL? = nil) async throws {
        let found = try await WKWebExtension(resourceBaseURL: staged)
        let name = found.displayName ?? id
        let wants = Extensions.describe(found, in: staged)
        let accepted = confirm ? await ask(install: name, wants: wants, icon: found.icon(for: CGSize(width: 64, height: 64))) : true
        guard accepted, !installed.contains(where: { $0.id == id }) else { return }
        let permissions = Extensions.grants(found, in: staged)
        try ExtensionFiles.replace(staged, at: finalFolder)
        unload(id)
        errors[id] = nil
        workersChanged()
        let item = Installed(
            id: id, name: name, version: found.version ?? "?", enabled: true, fromStore: fromStore,
            permissions: permissions,
            source: source?.path
        )
        installed.removeAll { $0.id == id }
        installed.append(item)
        save()
        // Loaded in WebKit's first five seconds, a new extension would be
        // told the browser started, and never that it was installed.
        let early = 5.5 - Date().timeIntervalSince(controllerMade)
        if early > 0 { try? await Task.sleep(for: .seconds(early)) }
        guard installed.contains(where: { $0.id == id }) else { return }
        installing.insert(id)
        if await load(item) {
            let limit = contexts[id].flatMap { Extensions.cantDo($0.webExtension.manifest) }
            browser?.announce("\(name) is installed" + (limit.map { ", but \($0.prefix(1).lowercased() + $0.dropFirst())" } ?? ""), look: .done)
        } else {
            browser?.announce("\(name) is installed, but couldn't start" + (notStarted[id].map { ": \($0)" } ?? ""), look: .problem)
        }
    }

    func remove(_ id: String) {
        unload(id)
        ExtensionCapture.forget(id)
        errors[id] = nil
        Extensions.setSettings([:], for: id)
        Store.settings.removeObject(forKey: "extensions.granted.\(id)")
        ExtensionOptionalGrants.forget(id)
        grantWatchers[id]?.forEach { NotificationCenter.default.removeObserver($0) }
        grantWatchers[id] = nil
        loadsThisRun.remove(id)
        loadedBefore.remove(id)
        installing.remove(id)
        Store.settings.removeObject(forKey: "extensions.newtab.\(id)")
        Store.settings.removeObject(forKey: "extensions.private.\(id)")
        Store.settings.removeObject(forKey: "extensions.kept.\(id)")
        ExtensionPopup.forget(id)
        if pinnedOrder.contains(id) { pinnedOrder.removeAll { $0 == id } }
        installed.removeAll { $0.id == id }
        save()
        try? FileManager.default.removeItem(at: Extensions.folder(for: id))
        var left = Store.settings.stringArray(forKey: Extensions.forgettingKey) ?? []
        if !left.contains(id) { left.append(id) }
        Store.settings.set(left, forKey: Extensions.forgettingKey)
        forgetting[id] = Task { if await forgetData(of: id) { forgotten(id) } }
    }

    /// Ids whose data is still to clear, kept until it is: a quit or a crash
    /// in the middle of clearing would otherwise leave it for the next
    /// extension loaded at the same path, which gets the same id.
    private static let forgettingKey = "extensions.forgetting"

    private func forgotten(_ id: String) {
        let left = (Store.settings.stringArray(forKey: Extensions.forgettingKey) ?? []).filter { $0 != id }
        if left.isEmpty { Store.settings.removeObject(forKey: Extensions.forgettingKey) }
        else { Store.settings.set(left, forKey: Extensions.forgettingKey) }
    }

    /// At launch, before anything loads: what a removal didn't finish clearing.
    private func forgetLeftOver() async {
        for id in Store.settings.stringArray(forKey: Extensions.forgettingKey) ?? [] where forgetting[id] == nil {
            if await forgetData(of: id) { forgotten(id) }
        }
    }

    /// What removed extensions kept, still being cleared. The same folder
    /// loaded again, or another put at its path, gets the same id, and
    /// starts with nothing of the one before, as in Chrome: loading waits.
    private var forgetting: [String: Task<Void, Never>] = [:]

    /// Its chrome.storage, which WebKit keeps by id, and what its pages
    /// kept at chrome-extension://<id>. WebKit lists no website records
    /// for that origin (see `workersKey`), so the second is cleared from a
    /// blank page at that origin, which only an extension context can
    /// host: a stand-in with no worker, scripts or pages of its own, so
    /// nothing of the removed extension runs again.
    /// Whether all of it was cleared.
    private func forgetData(of id: String) async -> Bool {
        defer { forgetting[id] = nil }
        let types = WKWebExtensionController.allExtensionDataTypes
        let records = await controller.dataRecords(ofTypes: types).filter { $0.uniqueIdentifier == id }
        if !records.isEmpty { await controller.removeData(ofTypes: types, from: records) }
        guard let base = URL(string: "\(Extensions.scheme)://\(id)/") else { return false }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("eden-forget-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"manifest_version": 3, "name": "Eden", "version": "1"}"#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
            let standIn = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
            standIn.uniqueIdentifier = id
            standIn.baseURL = base
            try controller.load(standIn)
            defer { try? controller.unload(standIn) }
            guard let configuration = standIn.webViewConfiguration else { return false }
            let page = HiddenPage(configuration)
            guard await page.loadBlank(at: base) else {
                NSLog("Extensions: couldn't open %@ to clear what it kept", id)
                return false
            }
            _ = try await page.web.callAsyncJavaScript(Extensions.forgetScript, contentWorld: .defaultClient)
            return true
        } catch {
            NSLog("Extensions: couldn't clear what %@ kept: %@", id, error.localizedDescription)
            return false
        }
    }

    private static let forgetScript = """
        localStorage.clear();
        for (const db of await indexedDB.databases()) {
            await new Promise(done => { const q = indexedDB.deleteDatabase(db.name); q.onsuccess = q.onerror = q.onblocked = done; });
        }
        for (const key of await caches.keys()) await caches.delete(key);
        """

    // MARK: - new tab pages

    /// The page an extension asks to show in new tabs — once you've said
    /// yes to it. Nil while nobody asks, or you said no.
    var newTabPage: URL? {
        newTabPageID.flatMap { contexts[$0]?.overrideNewTabPageURL }
    }

    /// The extension new tabs show, the one added last of those you said
    /// yes to.
    var newTabPageID: String? {
        newTabAskers.last { Store.settings.object(forKey: "extensions.newtab.\($0.id)") as? Bool == true }?.id
    }

    /// The extensions, on and running, that ask to replace the new tab page,
    /// in the order they were added.
    var newTabAskers: [Installed] {
        installed.filter { $0.enabled && contexts[$0.id]?.overrideNewTabPageURL != nil }
    }

    /// The one to ask next, the one added last of those never answered.
    var newTabUnaskedAsker: Installed? {
        newTabAskers.last { Store.settings.object(forKey: "extensions.newtab.\($0.id)") == nil }
    }

    /// Settings › General › Home page: one extension's page in new tabs, or
    /// nil for Eden's own. Every other one that asks is answered no, so
    /// none of them puts its page back in by asking again.
    func setNewTabPage(_ id: String?) {
        for item in newTabAskers {
            Store.settings.set(item.id == id, forKey: "extensions.newtab.\(item.id)")
        }
        objectWillChange.send()
    }

    /// Chrome asks the first time an extension's page takes the place of
    /// the new tab — an extension that did it quietly could be anything.
    /// So does Eden, and then shows the page in the tab just opened. It
    /// asks even while another extension's page has new tabs, naming that
    /// one, so the first to ask doesn't keep them for good.
    func offerNewTabPage(into tab: Tab) {
        guard let item = newTabUnaskedAsker,
              let url = contexts[item.id]?.overrideNewTabPageURL else { return }
        let holder = newTabPageID.flatMap { id in installed.first { $0.id == id } }
        let shown = newTabPage.flatMap(Browser.extensionHost(of:))
        let replacing = holder.map { "It asked to replace the new tab page, which “\($0.name)” shows now." } ?? "It asked to replace the new tab page."
        Task {
            let yes = await ask("Show “\(item.name)” in new tabs?", detail: "\(replacing) You can change this later in Settings › Browsing › Home page.",
                                icon: contexts[item.id]?.webExtension.icon(for: CGSize(width: 64, height: 64)), yes: "Keep It", no: "Don't Allow")
            if yes { setNewTabPage(item.id) } else { Store.settings.set(false, forKey: "extensions.newtab.\(item.id)") }
            // The tab just opened, if it is still the page it opened on.
            let untouched = tab.isBlank || (shown != nil && tab.address.flatMap(Browser.extensionHost(of:)) == shown)
            if yes, untouched, let browser { browser.replaceNewTab(tab, with: url) }
        }
    }

    /// What an extension set through chrome.privacy and chrome.proxy.
    static func settings(for id: String) -> [String: Any] {
        Store.settings.dictionary(forKey: "extensions.settings.\(id)") ?? [:]
    }

    static func setSettings(_ values: [String: Any], for id: String) {
        if values.isEmpty { Store.settings.removeObject(forKey: "extensions.settings.\(id)") }
        else { Store.settings.set(values, forKey: "extensions.settings.\(id)") }
    }

    /// The extension, on and running, that asked the browser not to offer to
    /// save passwords — a password manager doing the saving itself.
    var passwordSavingTakenBy: String? {
        installed.first { $0.enabled && Extensions.settings(for: $0.id)["privacy.services.passwordSavingEnabled"] as? Bool == false }?.name
    }

    func setEnabled(_ id: String, _ on: Bool) {
        guard let index = installed.firstIndex(where: { $0.id == id }) else { return }
        installed[index].enabled = on
        save()
        if on {
            Task { await load(installed[index]) }
        } else {
            unload(id)
            ExtensionCapture.forget(id)
        }
    }

    func openOptions(_ id: String) {
        guard let url = contexts[id]?.optionsPageURL else { return }
        browser?.open(url, foreground: true)
    }

    // MARK: - updates

    private(set) var updateClock: Timer?
    private var updating: Set<String> = []
    /// The round of checks under way, so another waits for it to end.
    private var updateRound: Task<Void, Never>?

    static let checkedKey = "extensions.checked"
    static let retryKey = "extensions.retry"
    static let failuresKey = "extensions.failures"
    nonisolated static let checkEvery: TimeInterval = 60 * 60 * 20

    /// After a failed check, the next one: an hour, then two, four… never
    /// more than the usual day. The clock ticks hourly, a few minutes late at
    /// most, so a retry an hour on waits for the tick an hour on, not two.
    nonisolated static func retryDelay(failures: Int) -> TimeInterval {
        min(60 * 60 * pow(2, Double(min(max(failures, 1), 32) - 1)), checkEvery)
    }

    nonisolated static func updateDue(checked: Date?, retry: Date?, now: Date) -> Bool {
        if let retry { return now >= retry.addingTimeInterval(-60 * 5) }
        return now.timeIntervalSince(checked ?? .distantPast) > checkEvery
    }

    /// Once a day, the store is asked whether anything installed from it has
    /// a newer version; if so it is fetched, checked and swapped in. One that
    /// asks for more than it was installed with is asked about first. The day
    /// counts from a check that worked: one that failed (no network yet after
    /// a wake, the store down) is tried again an hour later, then less often.
    func checkForUpdates() {
        // A browser left open for days must keep checking, even if today's check is not due.
        if updateClock == nil {
            updateClock = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkForUpdates() }
            }
            updateClock?.tolerance = 60 * 5
        }
        let settings = Store.settings
        guard updateRound == nil,
              Extensions.updateDue(checked: settings.object(forKey: Extensions.checkedKey) as? Date,
                                   retry: settings.object(forKey: Extensions.retryKey) as? Date, now: Date())
        else { return }
        let items = installed.filter(\.fromStore)
        guard !items.isEmpty else { return updatesChecked(failed: false) }
        updateRound = Task { [weak self] in
            guard let self else { return }
            let checks = items.map { item in Task { await self.update(item) } }
            var failed = false
            for check in checks where !(await check.value) { failed = true }
            updatesChecked(failed: failed)
            updateRound = nil
        }
    }

    private func updatesChecked(failed: Bool) {
        let settings = Store.settings
        if failed {
            let failures = settings.integer(forKey: Extensions.failuresKey) + 1
            settings.set(failures, forKey: Extensions.failuresKey)
            settings.set(Date().addingTimeInterval(Extensions.retryDelay(failures: failures)), forKey: Extensions.retryKey)
        } else {
            settings.set(Date(), forKey: Extensions.checkedKey)
            settings.removeObject(forKey: Extensions.retryKey)
            settings.removeObject(forKey: Extensions.failuresKey)
        }
    }

    /// Asks the store about one extension and takes in a newer version.
    /// False when that failed (no answer, a package that didn't download or
    /// check out), so the round is tried again soon; true once the store has
    /// answered and whatever followed is done or, waiting on a question
    /// about more access, handed on.
    @discardableResult
    func update(_ item: Installed) async -> Bool {
        // Permission approval can wait past the next check; its staging folder must stay its own.
        guard updating.insert(item.id).inserted else { return true }
        var handedOn = false
        defer { if !handedOn { updating.remove(item.id) } }
        guard let request = Crx.updateCheckRequest(id: item.id, version: item.version),
              let (data, response) = try? await ProxyNetwork.session.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let xml = String(data: data, encoding: .utf8),
              // The answer is the <updatecheck> element alone: status="ok"
              // with a version when there is a newer one, "noupdate" when
              // not. Read across the whole reply, the first version="" is
              // the XML declaration's "1.0", and status="ok" is on <app>
              // either way — which took every reply for an update.
              let check = xml.range(of: #"<updatecheck\b[^>]*>"#, options: .regularExpression)
                .map({ String(xml[$0]) })
        else { return false }
        // noupdate, or an error about this one (gone from the store): an answer.
        guard check.contains("status=\"ok\""),
              let version = check.range(of: #"\bversion="([^"]+)""#, options: .regularExpression)
                .map({ String(check[$0].dropFirst(9).dropLast()) }),
              version != item.version
        else {
            setHeld(item.id, nil)
            return true
        }
        let staged = Extensions.stagingFolder(for: item.id)
        var keepStaged = false
        defer { if !keepStaged { try? FileManager.default.removeItem(at: staged) } }
        do {
            let zip = try Crx.verifiedZip(try await Crx.fetch(item.id), id: item.id)
            try Crx.unpack(zip, into: staged)
            try ExtensionShims.prepare(staged, fresh: true)
            let found = try await WKWebExtension(resourceBaseURL: staged)
            guard let current = installed.first(where: { $0.id == item.id }), current.fromStore,
                  current.version == item.version else { return true }
            // Everything it could do, sites included, against what it was
            // allowed when it was added or last asked about.
            let wants = Set(Extensions.grants(found, in: staged))
            guard wants.isSubset(of: Set(current.permissions)) else {
                // Shown until it is answered yes: with no window to ask on,
                // or a no, it would otherwise wait a day unseen, every day.
                setHeld(item.id, version)
                // The answer can take days; the round doesn't wait for it.
                handedOn = true
                keepStaged = true
                Task { [weak self] in
                    defer {
                        try? FileManager.default.removeItem(at: staged)
                        self?.updating.remove(item.id)
                    }
                    guard let self, await ask(install: "An update to \(item.name)", wants: Extensions.describe(found, in: staged), icon: found.icon(for: CGSize(width: 64, height: 64)), updating: true) else {
                        return
                    }
                    do { try await swapIn(item, staged: staged, found: found, version: version, wants: wants, permissions: current.permissions) }
                    catch { NSLog("Extensions: update of %@ failed: %@", item.id, error.localizedDescription) }
                }
                return true
            }
            try await swapIn(item, staged: staged, found: found, version: version, wants: wants, permissions: current.permissions)
            return true
        } catch {
            NSLog("Extensions: update of %@ failed: %@", item.id, error.localizedDescription)
            return false
        }
    }

    private func setHeld(_ id: String, _ version: String?) {
        guard let index = installed.firstIndex(where: { $0.id == id }), installed[index].heldUpdate != version else { return }
        installed[index].heldUpdate = version
        save()
    }

    /// Settings › Extensions' Review Update…: asks again now, with a window there to ask on.
    func reviewUpdate(_ id: String) {
        guard let item = installed.first(where: { $0.id == id }), item.fromStore else { return }
        Task { await update(item) }
    }

    private func swapIn(_ item: Installed, staged: URL, found: WKWebExtension, version: String, wants: Set<String>, permissions: [String]) async throws {
        guard let index = installed.firstIndex(where: { $0.id == item.id }), installed[index].fromStore,
              installed[index].version == item.version,
              installed[index].permissions == permissions else { return }
        let target = Extensions.folder(for: item.id)
        try ExtensionFiles.replace(staged, at: target)
        unload(item.id)
        errors[item.id] = nil
        workersChanged()
        installed[index].version = found.version ?? version
        installed[index].permissions = wants.sorted()
        installed[index].heldUpdate = nil
        save()
        if installed[index].enabled { await load(installed[index]) }
    }

    /// The page the manifest names for the button, when WebKit hasn't said.
    static func popupURL(for context: WKWebExtensionContext) -> URL? {
        let manifest = context.webExtension.manifest
        let action = (manifest["action"] ?? manifest["browser_action"]) as? [String: Any]
        guard let path = action?["default_popup"] as? String, !path.isEmpty else { return nil }
        // Relative to the extension, and keeping a query it may carry.
        return URL(string: path, relativeTo: context.baseURL)?.absoluteURL
    }

    // MARK: - asking

    /// What an extension was allowed, as it is written down and compared on
    /// every update: WebKit's permissions, the sites it reaches, and the
    /// APIs Eden answers for it (history, bookmarks…) — an update that
    /// adds any of them is asked about again.
    static func grants(_ found: WKWebExtension, in folder: URL) -> [String] {
        let added = Set((try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(".eden-added")))) as? [String] ?? [])
        let declared = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("manifest.json")))) as? [String: Any])?["permissions"] as? [String] ?? []
        let ours = Set(Extensions.edenAnswered.map(\.0))
        var out = Set(found.requestedPermissions.map(\.rawValue).filter { !added.contains($0) })
        out.formUnion(found.allRequestedMatchPatterns.map { "site:" + $0.string })
        out.formUnion(declared.filter { ours.contains($0) && !added.contains($0) }.map { "search:" + $0 })
        return out.sorted()
    }

    /// Extension pages, as a pattern names them: another extension's
    /// (chrome-extension://<its id>/*) or every one's. No extension is ever
    /// given them — not from its manifest, not asked for later — whatever
    /// the question said; its own pages are its own without asking.
    nonisolated static func reachesExtensions(_ pattern: WKWebExtension.MatchPattern) -> Bool {
        guard let scheme = pattern.scheme?.lowercased() else { return false }
        return [Extensions.scheme, Extensions.formerScheme, "webkit-extension"].contains(scheme)
    }

    /// Files on this Mac aren't an extension's to reach either, whatever its
    /// manifest names: Chrome keeps them from every extension until "Allow
    /// access to file URLs" is turned on for it, and Eden has no such
    /// switch. WebKit's <all_urls> leaves file: out; a pattern naming it
    /// (file:///*) would be granted with the rest.
    nonisolated static func reachesFiles(_ pattern: WKWebExtension.MatchPattern) -> Bool {
        pattern.scheme?.lowercased() == "file"
    }

    /// What no extension is given or asked about: extension pages and files.
    nonisolated static func withheld(_ pattern: WKWebExtension.MatchPattern) -> Bool {
        reachesExtensions(pattern) || reachesFiles(pattern)
    }

    /// The sites its manifest names, granted as it loads: never one for
    /// extension pages, another's or all of them, nor for files on this Mac
    /// (see `fence`, which is set after).
    static func grantSites(_ context: WKWebExtensionContext) {
        for pattern in fewest(context.webExtension.allRequestedMatchPatterns.filter { !withheld($0) }) {
            context.setPermissionStatus(.grantedExplicitly, for: pattern)
        }
    }

    /// The same sites in as few patterns as it takes. WebKit builds a copy
    /// of an extension's content scripts for every granted pattern (every
    /// one whose host meets a script's, paths aside), and hands each copy to
    /// every page: a wildcard already covers its named hosts, a site's /*
    /// its narrower paths, *:// its http:// and https:// counterparts, and
    /// <all_urls> every web pattern. A shopping extension's overlapping
    /// patterns cost about 1.3 GB more on one shop, and a game store's
    /// hundreds of paths gigabytes. Only a pattern already fully covered by
    /// surviving ones is left out, so nothing is reached that wasn't.
    static func fewest(_ patterns: [WKWebExtension.MatchPattern]) -> [WKWebExtension.MatchPattern] {
        var seen = Set<String>()
        let unique = patterns.filter { seen.insert($0.string).inserted }
        let kept = unique.filter { pattern in
            !unique.contains { other in
                other.string != pattern.string && covers(other, pattern)
                    && (!covers(pattern, other) || other.string < pattern.string)
            }
        }
        // A *:// pattern is also redundant when both its http:// and https://
        // halves are already covered by surviving http/https patterns (e.g.,
        // http://*/* and https://*/* beside *://shop.example/*).
        return kept.filter { pattern in
            guard !pattern.matchesAllURLs, pattern.scheme?.lowercased() == "*",
                  let host = pattern.host, let path = pattern.path,
                  let http = try? WKWebExtension.MatchPattern(scheme: "http", host: host, path: path),
                  let https = try? WKWebExtension.MatchPattern(scheme: "https", host: host, path: path)
            else { return true }
            let httpCovered = kept.contains { $0.scheme?.lowercased() == "http" && covers($0, http) }
            let httpsCovered = kept.contains { $0.scheme?.lowercased() == "https" && covers($0, https) }
            return !(httpCovered && httpsCovered)
        }
    }

    /// Whether every address `inner` reaches, `outer` reaches too.
    /// `<all_urls>` covers any web pattern (`http`, `https`, `*` — never
    /// `file:`, `ftp:` or extension schemes), and `*://` covers `http://`
    /// and `https://`. WebKit's own `matches` is used for the path (a glob
    /// where only * is a wildcard) but not the host: it compares hosts
    /// without their "*.", so to it https://example.com/* covers
    /// https://*.example.com/news/*, which reaches news.example.com.
    static func covers(_ outer: WKWebExtension.MatchPattern, _ inner: WKWebExtension.MatchPattern) -> Bool {
        if outer.string == inner.string { return true }
        guard !inner.matchesAllURLs, let innerScheme = inner.scheme?.lowercased() else { return false }
        if outer.matchesAllURLs {
            return innerScheme == "http" || innerScheme == "https" || innerScheme == "*"
        }
        guard let scheme = outer.scheme?.lowercased(),
              scheme == innerScheme || (scheme == "*" && (innerScheme == "http" || innerScheme == "https")),
              let host = outer.host?.lowercased(), let other = inner.host?.lowercased()
        else { return false }
        let hostCovered: Bool
        if host == "*" {
            hostCovered = true
        } else if host.hasPrefix("*.") {
            let base = host.dropFirst(2)
            let under = other.hasPrefix("*.") ? other.dropFirst(2) : Substring(other)
            hostCovered = other != "*" && (under == base || under.hasSuffix("." + base))
        } else {
            hostCovered = other == host
        }
        return hostCovered && outer.matches(inner)
    }

    /// Other extensions' pages are never among "all sites" either: with
    /// chrome-extension registered as a scheme, WebKit counts them in
    /// <all_urls>, which Chrome doesn't, so they are refused outright. A
    /// refusal for all hosts doesn't outweigh a grant naming one — WebKit
    /// looks at those first — which is why none is ever made (see
    /// `reachesExtensions`). Set again after anything is granted.
    ///
    /// Only what is missing is made (see `grant` and `refuse`): set again
    /// as it was, every refusal had WebKit run all the extension's content
    /// scripts once more in every open page they may run in.
    static func fence(_ context: WKWebExtensionContext) {
        // WebKit takes back any grant that covers what is refused here, so a
        // refusal of extension pages wipes a grant of <all_urls> the moment
        // it is made — permissions.request said yes, contains() says no, and
        // the extension waits forever. What <all_urls> means for websites is
        // kept as *://*/*, which the refusals don't touch. Only when it was
        // wiped: <all_urls> still held already grants *://*/* (contains()
        // for either is asked as *://*/*, see the shim), and a second
        // every-website grant runs the scripts in every page again.
        let everything = context.grantedPermissionMatchPatterns.keys.contains { $0.matchesAllURLs }
        defer {
            if everything, !context.grantedPermissionMatchPatterns.keys.contains(where: reachesEveryWebsite),
               let web = try? WKWebExtension.MatchPattern(string: "*://*/*") {
                grant(web, in: context)
            }
        }
        for scheme in Set([Extensions.scheme, Extensions.formerScheme, "webkit-extension"]) {
            if let pages = try? WKWebExtension.MatchPattern(string: "\(scheme)://*/*") {
                refuse(pages, in: context)
            }
        }
        // Nor files (see `reachesFiles`).
        for string in ["file:///*", "file://*/*"] {
            if let files = try? WKWebExtension.MatchPattern(string: string) {
                refuse(files, in: context)
            }
        }
    }

    /// Whether `pattern` is in `patterns` as it is written: one that only
    /// covers it is another grant to WebKit.
    private static func holds(_ patterns: [WKWebExtension.MatchPattern: Date], _ pattern: WKWebExtension.MatchPattern) -> Bool {
        patterns.keys.contains { $0.string == pattern.string }
    }

    /// Grants a site, unless it is held already. WebKit doesn't check: a
    /// pattern granted again gets a second copy of the extension's content
    /// scripts, which then run twice in every page it matches, and one for
    /// every website has them all run once more in every open page.
    static func grant(_ pattern: WKWebExtension.MatchPattern, in context: WKWebExtensionContext) {
        guard !holds(context.grantedPermissionMatchPatterns, pattern) else { return }
        context.setPermissionStatus(.grantedExplicitly, for: pattern)
    }

    /// Refuses a site, unless it is refused already. Any refusal, even one
    /// WebKit holds, has it build the extension's content scripts again and
    /// put them into every open page they may run in, where they run again.
    static func refuse(_ pattern: WKWebExtension.MatchPattern, in context: WKWebExtensionContext) {
        guard !holds(context.deniedPermissionMatchPatterns, pattern) else { return }
        context.setPermissionStatus(.deniedExplicitly, for: pattern)
    }

    /// Has WebKit build the extension's content scripts again from what it
    /// is granted now. Needed once a grant for every website is taken out of
    /// the granted list: WebKit keeps those scripts apart from the ones
    /// for named sites and leaves them in place, so the extension went on
    /// running on every site (and twice on the ones still named). Only a
    /// refusal rebuilds them, so one it holds already (files, see `fence`)
    /// is made again. Pages it may still run in get its scripts once more:
    /// WebKit's cost, and why this is only for that case.
    static func rebuildScripts(_ context: WKWebExtensionContext) {
        if let files = try? WKWebExtension.MatchPattern(string: "file:///*") {
            context.setPermissionStatus(.deniedExplicitly, for: files)
        }
    }

    /// Whether a pattern is one of WebKit's every-website grants (see
    /// `rebuildScripts`).
    static func reachesEveryWebsite(_ pattern: WKWebExtension.MatchPattern) -> Bool {
        pattern.matchesAllURLs || pattern.matchesAllHosts
    }

    /// You let it into private tabs, by its id and off until you do, and its
    /// manifest doesn't refuse them ("incognito": "not_allowed"), which
    /// Chrome honours whatever was allowed. WebKit doesn't read that key.
    static func mayGoPrivate(_ context: WKWebExtensionContext) -> Bool {
        Store.settings.bool(forKey: "extensions.private.\(context.uniqueIdentifier)")
            && (context.webExtension.manifest["incognito"] as? String) != "not_allowed"
    }

    func setPrivate(_ id: String, _ on: Bool) {
        guard let context = contexts[id] else { return }
        Store.settings.set(on, forKey: "extensions.private.\(id)")
        let allowed = Extensions.mayGoPrivate(context)
        guard context.hasAccessToPrivateData != allowed else { return }
        context.hasAccessToPrivateData = allowed
        // WebKit takes a tab's privacy from its window, and a window here
        // holds both kinds, so the extension is told of private tabs here:
        // opened when it is let in, closed when it is shut out, which also
        // ends the IDs it kept of them.
        if allowed {
            for browser in Browsers.all {
                for tab in visibleTabs(of: browser, for: context) where tab.shy {
                    context.didOpenTab(adapter(for: tab))
                }
            }
        } else {
            for case let adapter as ExtensionTab in context.openTabs where adapter.tab?.shy == true {
                context.didCloseTab(adapter, windowIsClosing: false)
            }
        }
        // Its side panel goes the same way where a private tab is in front:
        // through once it is let in, held back when it is shut out.
        for browser in Browsers.all { browser.sidePanelPrivacyChanged() }
        actionsChanged += 1
    }

    /// Its manifest asks to talk to apps on this Mac ("nativeMessaging"),
    /// required or optional, which WebKit's own grant — given to all, see
    /// `load` — doesn't say. Nor does the manifest WebKit reads: Eden
    /// writes nativeMessaging into every one for its own line
    /// (ExtensionShims.prepare), and notes it in .eden-added, so what it
    /// added there doesn't count as asked.
    ///
    /// Read once for each loaded package: it was read off the disk and parsed
    /// for every message and port to an app. A package loaded again (an
    /// update, a reload) is a new WKWebExtension, and is read again.
    static func asksForNative(_ context: WKWebExtensionContext) -> Bool {
        let package = context.webExtension
        if let known = nativeAsked[context.uniqueIdentifier], known.package === package { return known.asks }
        let folder = Extensions.folder(for: context.uniqueIdentifier)
        let added = Set((try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(".eden-added")))) as? [String] ?? [])
        let required = context.webExtension.requestedPermissions.contains(.nativeMessaging) && !added.contains("nativeMessaging")
        // An optional one is read from the manifest, not from WebKit's
        // optionalPermissions: a permission named in both lists is only
        // required to WebKit, which leaves it out of the optional ones, and
        // prepare writes nativeMessaging into permissions. So an extension
        // that asked for it optionally looked, from there, like one that
        // never asked at all, and was refused for good.
        // optional_permissions is the extension's own, left as it ships, as
        // permissions.request already reads it.
        let optional = Set(((context.webExtension.manifest["optional_permissions"] as? [Any]) ?? []).compactMap { $0 as? String })
        let asks = required || optional.contains("nativeMessaging")
        nativeAsked[context.uniqueIdentifier] = NativeAsked(package: package, asks: asks)
        return asks
    }
    private final class NativeAsked {
        weak var package: WKWebExtension?
        let asks: Bool
        init(package: WKWebExtension, asks: Bool) { self.package = package; self.asks = asks }
    }
    private static var nativeAsked: [String: NativeAsked] = [:]

    /// Whether this address is a page of an extension other than the one
    /// asking — which it never gets to see into.
    static func othersPage(_ url: URL?, for context: WKWebExtensionContext) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(),
              [Extensions.scheme, Extensions.formerScheme, "webkit-extension"].contains(scheme)
        else { return false }
        return url.host()?.lowercased() != context.uniqueIdentifier.lowercased()
    }

    /// Chrome's own APIs, which Eden answers itself, and what each lets an
    /// extension do.
    static let edenAnswered: [(String, String)] = [
        ("userScripts", "Run scripts you add to it on websites"), ("history", "Read and change your history"),
        ("bookmarks", "Read and change your pinned rows"), ("downloads", "Manage your downloads"),
        ("privacy", "Change your privacy settings"), ("browsingData", "Clear your browsing data"),
        ("management", "See your other extensions"), ("notifications", "Show notifications"),
        ("sessions", "See your recently closed tabs"), ("topSites", "See your most visited sites"),
        ("readingList", "Read and change your reading list"), ("downloads.open", "Open files it downloads"),
        ("desktopCapture", "Record your screen or a window, when you choose what to share"),
        ("tabCapture", "Record a tab, when you ask it to"),
    ]

    /// What an extension wants, in words.
    static func describe(_ found: WKWebExtension, in folder: URL) -> [String] {
        var out: [String] = []
        // Leaving out what Eden itself added to the manifest.
        let added = Set((try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(".eden-added")))) as? [String] ?? [])
        let declared = Set(((try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("manifest.json")))) as? [String: Any])?["permissions"] as? [String] ?? [])
        let patterns = found.allRequestedMatchPatterns
        if patterns.contains(where: { $0.matchesAllHosts || $0.matchesAllURLs }) {
            out.append("Read and change everything on every website")
        } else if !patterns.isEmpty {
            let hosts = patterns.compactMap(\.host).filter { !$0.isEmpty }
            out.append("Read and change what's on " + (hosts.prefix(4).joined(separator: ", ")) + (hosts.count > 4 ? " and \(hosts.count - 4) more" : ""))
        }
        let words: [WKWebExtension.Permission: String] = [
            .tabs: "See your open tabs and their addresses",
            .cookies: "Read and change cookies",
            .webNavigation: "See where you go",
            .webRequest: "See the requests pages make",
            .declarativeNetRequest: "Block or change requests pages make",
            .clipboardWrite: "Write to the clipboard",
            .nativeMessaging: "Talk to apps on this Mac",
            .scripting: "Run scripts in pages",
        ]
        for (permission, sentence) in words where found.requestedPermissions.contains(permission) && !added.contains(permission.rawValue) {
            out.append(sentence)
        }
        // Chrome's own, which Eden answers itself.
        for (name, sentence) in Extensions.edenAnswered where declared.contains(name) { out.append(sentence) }
        return out
    }

    func ask(install name: String, wants: [String], icon: NSImage?, updating: Bool = false) async -> Bool {
        await ask(
            "Add “\(name)” to Eden?",
            detail: wants.isEmpty ? "It doesn't ask for anything special." : "It will be able to:\n• " + wants.joined(separator: "\n• "),
            icon: icon, yes: "Add Extension", no: "Cancel", updating: updating
        )
    }

    /// An extension asking, through permissions.request, for one of the
    /// permissions Eden answers itself.
    func ask(more names: String, context: WKWebExtensionContext) async -> Bool {
        await ask("asks for more access", detail: names, context: context)
    }

    /// Recording the screen: asked once, naming the extension; the Mac's own
    /// picker still asks what to share, every time.
    func ask(capture context: WKWebExtensionContext) async -> Bool {
        let name = context.webExtension.displayName ?? "An extension"
        return await ask(
            "“\(name)” wants to record your screen or a window.",
            detail: "macOS will ask what to share. Eden remembers your answer for \(name); Settings › Extensions takes it back.",
            icon: context.webExtension.icon(for: CGSize(width: 64, height: 64)), yes: "Continue", no: "Don't Allow")
    }

    func ask(_ question: String, detail: String, context: WKWebExtensionContext) async -> Bool {
        await ask(
            "\(context.webExtension.displayName ?? "An extension") \(question)",
            detail: detail, icon: context.webExtension.icon(for: CGSize(width: 64, height: 64)),
            yes: "Allow", no: "Don't Allow"
        )
    }

    /// The last question asked, so the next waits for its answer.
    private var question: Task<Bool, Never>?
    /// For the bench, in a test run only: answer every question this way
    /// instead of asking. Nil asks.
    var answerForTests: Bool?
    /// What was asked, for the bench: kept in a test run only, since nothing
    /// else reads it and it would grow for the whole session.
    private(set) var asked: [String] = []

    /// One question at a time, as a sheet on the browser's window. An alert
    /// run modally would stop the whole browser — pages, downloads, every
    /// other extension — for as long as it waits, and an extension can ask
    /// when nobody is looking.
    private func ask(_ title: String, detail: String, icon: NSImage?, yes: String, no: String, updating: Bool = false) async -> Bool {
        let before = question
        let task = Task { @MainActor [weak self] () -> Bool in
            _ = await before?.value
            // Only the bench reads it.
            if Store.testing { self?.asked.append(title) }
            if Store.testing, let answer = self?.answerForTests { return answer }
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = detail
            if let icon { alert.icon = icon }
            let confirm = alert.addButton(withTitle: yes)
            let cancel = alert.addButton(withTitle: no)
            var escape: Any?
            if updating {
                confirm.keyEquivalent = ""
                cancel.keyEquivalent = "\r"
                // Cancel keeps Escape too, as in Ask.sure(returnCancels:).
                escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.window === alert.window, event.keyCode == 53 else { return event }
                    cancel.performClick(nil)
                    return nil
                }
            }
            defer { if let escape { NSEvent.removeMonitor(escape) } }
            guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
                guard !updating else { return false }
                return alert.runModal() == .alertFirstButtonReturn
            }
            return await withCheckedContinuation { done in
                alert.beginSheetModal(for: window) { done.resume(returning: $0 == .alertFirstButtonReturn) }
            }
        }
        question = task
        return await task.value
    }

    // MARK: - the buttons

    struct Button: Identifiable {
        let id: String
        let name: String
        let label: String
        let icon: NSImage?
        let badge: String
        let enabled: Bool
        let pinned: Bool
    }

    /// Where a popup hangs when its extension isn't pinned: the button the
    /// site's controls open from, on the address bar.
    static let menuAnchor = ExtensionAnchor.controls

    /// One per loaded extension that has something to press, in install order.
    var buttons: [Button] {
        buttons(in: browser, icons: true)
    }

    /// The address field needs this window's actions on each keystroke,
    /// without asking WebKit to draw their icons.
    func buttons(in target: Browser?, icons: Bool) -> [Button] {
        _ = actionsChanged
        return installed.compactMap { item in
            guard let context = contexts[item.id] else { return nil }
            let tab = target.flatMap { activeAdapter(of: $0, for: context) }
            guard let action = context.action(for: tab) else { return nil }
            return Button(
                id: item.id,
                name: item.name,
                label: action.label.isEmpty ? item.name : action.label,
                icon: icons ? action.icon(for: CGSize(width: 16, height: 16)) : nil,
                badge: action.badgeText,
                enabled: action.isEnabled,
                pinned: item.pinned ?? false
            )
        }
    }

    /// When you last clicked each extension's button or its line in the
    /// menu: a permissions.request made from that click is one you asked
    /// for, even once WebKit no longer sees the click (see
    /// ExtensionShims, "permissions.afterClick").
    static var clicked: [String: Date] = [:]
    /// The same, kept: permissions.request uses up `clicked`, and a
    /// recording started from the button counts it for a minute (see
    /// ExtensionCapture).
    static var pressed: [String: Date] = [:]

    /// When you last clicked or typed in one of each extension's own pages —
    /// its popup, or a page of its in a tab. Real events only: a page's
    /// script can dispatch one, but it never reaches here.
    static var touched: [String: Date] = [:]
    /// When you last clicked or typed in any web page: an extension frame
    /// embedded in a website has no page of the extension's own to touch
    /// (see ExtensionShims, "permissions.confirmAllHosts").
    static var pageTouched: Date?
    /// What every extension page's view shares, by which a tab knows it
    /// shows one (see ExtensionPageDelegate).
    static weak var pages: WKUserContentController?

    private static var touching: Any?

    static func watchTouches() {
        guard touching == nil else { return }
        touching = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { event in
            var view: NSView? = event.type == .keyDown
                ? event.window?.firstResponder as? NSView
                : event.window?.contentView?.superview?.hitTest(event.locationInWindow)
            while let found = view, !(found is WKWebView) { view = found.superview }
            if view != nil { Extensions.pageTouched = Date() }
            if let url = (view as? WKWebView)?.url, url.scheme?.lowercased() == Extensions.scheme, let id = url.host() {
                Extensions.touched[id] = Date()
            }
            return event
        }
    }

    /// You just did something in this extension — its button, its menu
    /// line, a click or a key in one of its pages — as Chrome's "user
    /// gesture" means: within the last few seconds.
    static func justUsed(_ id: String) -> Bool {
        let latest = [clicked[id], touched[id]].compactMap { $0 }.max()
        return latest.map { Date().timeIntervalSince($0) < 5 } ?? false
    }

    func press(_ id: String, in targetBrowser: Browser? = nil) {
        guard let context = contexts[id], !ExtensionPopup.shared.closes(id) else { return }
        Extensions.clicked[id] = Date()
        Extensions.pressed[id] = Date()
        let activeBrowser = targetBrowser ?? browser
        let tab = activeBrowser.flatMap { activeAdapter(of: $0, for: context) }
        if let tab { context.userGesturePerformed(in: tab) }
        // An extension that asked for its button to open its side panel,
        // with one turned on over this tab.
        if ExtensionShims.panelOnClick.contains(id), context.action(for: tab)?.presentsPopup != true,
           ExtensionShims.openPanel(context, owner: self) {
            return
        }
        // A popup is opened here, straight away. Left to WebKit, it builds
        // a popup of its own first, and closing that one in favour of
        // Eden's lost the new popup's first messages to its worker.
        if context.action(for: tab)?.presentsPopup == true, let url = popupURL(for: context, in: activeBrowser) {
            ExtensionPopup.shared.show(url, for: context, from: anchor(for: id, in: activeBrowser), in: activeBrowser)
            return
        }
        context.performAction(for: tab)
    }

    /// What an extension's popup hangs from: its own button on the address
    /// bar, else the bar's controls button — whichever is in the window now.
    func anchor(for id: String, in targetBrowser: Browser? = nil) -> NSView? {
        let target = targetBrowser ?? browser
        if let key = target.map(ObjectIdentifier.init), let windowAnchors = anchors[key] {
            let own = windowAnchors[id]?.view
            if own?.window != nil { return own }
            if let controls = windowAnchors[Extensions.menuAnchor]?.view, controls.window != nil {
                return controls
            }
        }
        for (_, map) in anchors {
            if let own = map[id]?.view, own.window != nil { return own }
        }
        for (_, map) in anchors {
            if let controls = map[Extensions.menuAnchor]?.view, controls.window != nil { return controls }
        }
        return nil
    }

    /// action.openPopup: the button's popup as it is now, in the window in
    /// front. False when the button has none.
    func openPopup(for context: WKWebExtensionContext) -> Bool {
        let target = browser
        guard let url = popupURL(for: context, in: target) else { return false }
        ExtensionPopup.shared.show(url, for: context, from: anchor(for: context.uniqueIdentifier, in: target), in: target)
        return true
    }

    /// The page the button's popup is now: one the extension set for this
    /// tab or for all of them, else its manifest's.
    private func popupURL(for context: WKWebExtensionContext, in targetBrowser: Browser? = nil) -> URL? {
        let set = ExtensionShims.popups[context.uniqueIdentifier] ?? [:]
        let active = targetBrowser.flatMap { activeAdapter(of: $0, for: context) } ?? activeAdapter(for: context)
        let path = active?.tab.flatMap { set[$0.id.uuidString] } ?? set["*"]
        guard let path else { return Extensions.popupURL(for: context) }
        guard !path.isEmpty else { return nil }
        return URL(string: path, relativeTo: context.baseURL)?.absoluteURL
    }

    /// A keystroke an extension registered for.
    func take(_ event: NSEvent) -> Bool {
        for context in contexts.values where context.command(for: event) != nil {
            return context.performCommand(for: event)
        }
        return false
    }
}

// MARK: - WebKit asks, the browser answers

@available(macOS 15.4, *)
extension Extensions: WKWebExtensionControllerDelegate {
    /// Every window, oldest first — the order Security's shim counts on.
    func webExtensionController(_ controller: WKWebExtensionController, openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        Browsers.all.map(window(of:))
    }

    func webExtensionController(_ controller: WKWebExtensionController, focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        window
    }

    /// Where an extension may send a tab. Not to javascript:, which would run
    /// its code in whatever page the tab shows — an extension with no access
    /// to that site at all — nor to a file on this Mac. Chrome refuses both.
    static func mayOpen(_ url: URL) throws {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme != "javascript", scheme != "file" else {
            throw NSError(domain: "Eden", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot navigate to a \(scheme): URL."])
        }
    }

    func webExtensionController(_ controller: WKWebExtensionController, openNewTabUsing configuration: WKWebExtension.TabConfiguration, for extensionContext: WKWebExtensionContext) async throws -> (any WKWebExtensionTab)? {
        // In the window asked for, or the one in front.
        guard let browser = (configuration.window as? ExtensionWindow)?.browser ?? browser else { return nil }
        // No address is Chrome's New Tab page, ⌘T's blank tab here: a
        // keyboard extension whose new tab address is about:newtab asks
        // this way, and got a tab of about:blank.
        // Always a tab of its own, never an empty one of yours taken over,
        // and an ordinary one beside a private tab too, as before. Then
        // moved to the place asked: unlike a tab opened below, it isn't at
        // the end to start with, but where ⌘T puts one (moveInRow takes a
        // place past the end as the end).
        if configuration.url == nil, configuration.shouldBeActive, !configuration.shouldBePinned, !browser.websitePopup {
            let tab = browser.freshBlankTab()
            try? ExtensionShims.moveInRow(tab, of: browser, to: configuration.index, context: extensionContext, owner: self)
            return adapter(for: tab)
        }
        let url = configuration.url ?? URL(string: "about:blank")!
        try Extensions.mayOpen(url)
        let tab = browser.open(url, foreground: configuration.shouldBeActive, atEnd: true)
        // Pinned for the extension only, never one of your pins (see
        // Tab.extensionPinned).
        if configuration.shouldBePinned { tab.extensionPinned = true }
        // At the place asked, as chrome.tabs.move puts a tab there, group
        // and all (ExtensionShims.moveInRow); the end, where it opened,
        // when none was asked or the place is past it. Always made at the
        // end, it stood away from the tabs an extension meant it beside.
        if configuration.index < visibleRows(of: browser, for: extensionContext).count - 1 {
            try? ExtensionShims.moveInRow(tab, of: browser, to: configuration.index, context: extensionContext, owner: self)
        }
        return adapter(for: tab)
    }

    /// windows.create: a window of its own, with the pages asked for and
    /// the tabs it was asked to take (`tabId`, macOS 27), in the space of
    /// the window in front, or of the tab it takes (see Windows.swift). A
    /// popup-type window is a window like the others here.
    func webExtensionController(_ controller: WKWebExtensionController, openNewWindowUsing configuration: WKWebExtension.WindowConfiguration, for extensionContext: WKWebExtensionContext) async throws -> (any WKWebExtensionWindow)? {
        // A private window isn't something an extension can have here: made
        // as a normal one, its pages would land in the normal space's store
        // and History while the extension believed them private. Refused,
        // as Chrome refuses when incognito isn't allowed (Security).
        if configuration.shouldBePrivate {
            throw NSError(domain: "Eden", code: 2, userInfo: [NSLocalizedDescriptionKey: "Private windows can't be opened by extensions."])
        }
        for url in configuration.tabURLs { try Extensions.mayOpen(url) }
        // Tabs to move in, each as moveToWindow takes one: in a window's
        // row, not a pin (pins are in every window already), not a script's
        // bench tab, and all of one profile. Refused whole rather than
        // leaving the extension a window without the tab it asked for.
        var moving: [(tab: Tab, from: Browser)] = []
        for asked in configuration.tabs {
            // A pinned row held as data is a pin, refused as its tab is.
            if (asked as? ExtensionTab)?.isHeld == true {
                throw NSError(domain: "Eden", code: 4, userInfo: [NSLocalizedDescriptionKey: "That tab can't be moved to another window."])
            }
            guard let tab = (asked as? ExtensionTab)?.tab, seen(tab, for: extensionContext), let from = browser(of: tab) else {
                throw NSError(domain: "Eden", code: 1, userInfo: [NSLocalizedDescriptionKey: "No tab with that id."])
            }
            guard tab.pin == nil, !tab.bench, moving.first.map({ $0.from.profileID == from.profileID }) ?? true else {
                throw NSError(domain: "Eden", code: 4, userInfo: [NSLocalizedDescriptionKey: "That tab can't be moved to another window."])
            }
            moving.append((tab, from))
        }
        // A tab moved in makes a browser window even when a popup was asked
        // for. A popup is never saved, never brought back, and closes when
        // its extension is turned off: one of your tabs, its history and
        // sign-ins, would go with it, for good. Chrome would make the popup.
        let popup = configuration.windowType == .popup && moving.isEmpty
        // A popup has no address bar, only the site over the page: a website,
        // or this extension's own page. Not a data: or blob: page, which
        // could draw anything and name no site, nor another extension's.
        if popup {
            for url in configuration.tabURLs {
                let scheme = url.scheme?.lowercased() ?? ""
                let own = [Extensions.scheme, Extensions.formerScheme].contains(scheme)
                    && url.host()?.lowercased() == extensionContext.uniqueIdentifier.lowercased()
                guard scheme == "https" || scheme == "http" || own || url.absoluteString == "about:blank" else {
                    throw NSError(domain: "Eden", code: 3, userInfo: [NSLocalizedDescriptionKey: "A popup window shows a website or the extension's own page."])
                }
            }
        }
        // In the moved tab's space, so its profile's sign-ins come with it.
        let fresh = Browser(record: WindowRecord(space: moving.first?.from.spaceID ?? browser?.spaceID ?? Space.firstID))
        // A popup, as a password manager's vault or a sign-in opens: a small
        // window of the page, not another browser window.
        if popup {
            fresh.extensionPopup = contexts.first { $0.value === extensionContext }?.key ?? extensionContext.uniqueIdentifier
        }
        for (tab, from) in moving { from.moveToWindow(tab, fresh) }
        for (index, url) in configuration.tabURLs.enumerated() {
            fresh.open(url, foreground: index == 0 && moving.isEmpty, atEnd: true)
        }
        // The empty tab a new window starts with goes once there are pages,
        // never a moved one that happens to be empty.
        if !configuration.tabURLs.isEmpty || !moving.isEmpty {
            for blank in fresh.tabs where blank.isBlank && !blank.bench && !moving.contains(where: { $0.tab === blank }) { fresh.close(blank) }
        }
        // The frame asked for, when it is one: parts left unset come as
        // numbers that aren't (NaN), and AppKit traps on a frame made of them.
        let asked = configuration.frame
        let usable = !asked.isNull && [asked.minX, asked.minY, asked.width, asked.height].allSatisfy(\.isFinite)
            && asked.width >= 200 && asked.height >= 150
        var frame: NSRect? = usable ? Extensions.onScreen(asked) : nil
        if frame == nil, fresh.extensionPopup != nil, let screen = (browser?.window?.screen ?? NSScreen.main)?.visibleFrame {
            frame = Self.popupFrame(asked: asked, on: screen)
        }
        Browsers.open(fresh, frame: frame)
        if !configuration.shouldBeFocused { Browsers.front?.window?.makeKeyAndOrderFront(nil) }
        return window(of: fresh)
    }

    /// A popup given its size without a place (Affinity's sign-in): that
    /// size, in the middle of the screen. Nil when the size isn't one either.
    /// A frame an extension asked for, kept where you can see it: no larger
    /// than the screen it is mostly on, and with a good part of it on one —
    /// never a window pushed off every screen, or one bigger than all of them.
    @MainActor
    static func onScreen(_ asked: NSRect) -> NSRect {
        let screens = NSScreen.screens.map(\.visibleFrame)
        guard let home = screens.max(by: { $0.intersection(asked).area < $1.intersection(asked).area })
                ?? NSScreen.main?.visibleFrame
        else { return asked }
        var frame = asked
        frame.size.width = min(frame.width, home.width)
        frame.size.height = min(frame.height, home.height)
        let seen = screens.map { $0.intersection(frame) }.max { $0.area < $1.area } ?? .zero
        if seen.width < min(160, frame.width) || seen.height < min(120, frame.height) {
            frame.origin.x = min(max(frame.minX, home.minX), home.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, home.minY), home.maxY - frame.height)
        }
        return frame
    }

    nonisolated static func popupFrame(asked: CGRect, on screen: CGRect) -> CGRect? {
        guard !asked.isNull, asked.width.isFinite, asked.height.isFinite, asked.width >= 200, asked.height >= 150 else { return nil }
        let width = min(asked.width, screen.width), height = min(asked.height, screen.height)
        return CGRect(x: screen.midX - width / 2, y: screen.midY - height / 2, width: width, height: height)
    }

    func webExtensionController(_ controller: WKWebExtensionController, openOptionsPageFor extensionContext: WKWebExtensionContext) async throws {
        guard let url = extensionContext.optionsPageURL else { return }
        browser?.open(url, foreground: true)
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissions permissions: Set<WKWebExtension.Permission>, in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext) async -> (Set<WKWebExtension.Permission>, Date?) {
        let detail = permissions.map(\.rawValue).sorted().joined(separator: ", ")
        return await ask("asks for more access", detail: detail, context: extensionContext) ? (permissions, nil) : ([], nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionToAccess urls: Set<URL>, in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext) async -> (Set<URL>, Date?) {
        // WebKit asks this the way Safari does: whenever an extension reaches
        // for a page it has no host permission for — listing tabs, running a
        // script in one — often with nobody having touched anything. Chrome
        // never asks there: the extension has the sites its manifest named,
        // the page it was clicked on (activeTab), and the ones it asked for
        // through permissions.request. So neither does Eden.
        // Only the bench reads it, and this is asked on every reach.
        if Store.testing {
            asked.append("(refused) \(extensionContext.webExtension.displayName ?? "?") → \(Set(urls.compactMap { $0.host() }).sorted().joined(separator: ", "))")
        }
        return ([], nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController, promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>, in tab: (any WKWebExtensionTab)?, for extensionContext: WKWebExtensionContext) async -> (Set<WKWebExtension.MatchPattern>, Date?) {
        // Extension pages and files are never given, so never asked about.
        let wanted = matchPatterns.filter { !Extensions.withheld($0) }
        guard !wanted.isEmpty else { return ([], nil) }
        let all = wanted.contains { $0.matchesAllHosts || $0.matchesAllURLs }
        let what = all ? "every website" : wanted.map(\.string).sorted().joined(separator: ", ")
        guard await ask("wants to read and change \(what)", detail: "Until you remove the extension.", context: extensionContext) else { return ([], nil) }
        // Given only once this returns: fenced again right after.
        DispatchQueue.main.async { Extensions.fence(extensionContext) }
        return (wanted, nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController, didUpdate action: WKWebExtension.Action, forExtensionContext context: WKWebExtensionContext) {
        actionsChanged += 1
    }

    /// The popup page, in a popover of the browser's own (ExtensionPopup
    /// says why): WebKit's view is only asked which page it would show.
    func webExtensionController(_ controller: WKWebExtensionController, presentActionPopup action: WKWebExtension.Action, for context: WKWebExtensionContext) async throws {
        let target = self.browser
        let url = action.popupWebView?.url ?? popupURL(for: context, in: target)
        action.closePopup()
        guard let url else { return }
        ExtensionPopup.shared.show(url, for: context, from: anchor(for: context.uniqueIdentifier, in: target), in: target)
    }

    // WebKit supplies this before loading each new background view, including
    // a worker woken inside the same extension context. No timer or JS probe.
    @objc(_webExtensionController:didCreateBackgroundWebView:forExtensionContext:)
    func createdBackground(_ controller: WKWebExtensionController, webView: WKWebView, context: WKWebExtensionContext) {
        ExtensionWorkerRecovery.shared.created(webView, in: context)
    }

    /// `runtime.sendNativeMessage`. To "search" — the APIs WebKit doesn't
    /// have, answered by this app. To anything else — a Chrome native
    /// messaging host installed on this Mac, spoken to the way Chrome would.
    func webExtensionController(_ controller: WKWebExtensionController, sendMessage message: Any, toApplicationWithIdentifier applicationIdentifier: String?, for extensionContext: WKWebExtensionContext) async throws -> Any? {
        if applicationIdentifier == nil || applicationIdentifier == ExtensionShims.application {
            return try await ExtensionShims.answer(message, from: extensionContext, owner: self)
        }
        let id = extensionContext.uniqueIdentifier, host = applicationIdentifier!
        // WebKit's nativeMessaging is granted to every extension, for the
        // line to Eden above; an app on this Mac only to one whose
        // manifest asks for it, as in Chrome.
        guard Extensions.asksForNative(extensionContext) else {
            throw ExtensionNative.Refused(why: "Access to native messaging requires the nativeMessaging permission.")
        }
        do {
            return try await ExtensionNative.send(message, to: host, from: id)
        } catch {
            // An extension asking an app that isn't there, over and over —
            // a retry loop — is answered slowly once it has asked a dozen
            // times in a second, so it can't swamp the browser.
            let key = id + "→" + host, now = Date()
            failures[key] = (failures[key] ?? []).filter { now.timeIntervalSince($0) < 1 } + [now]
            if (failures[key]?.count ?? 0) > 12 { try? await Task.sleep(for: .seconds(1)) }
            throw error
        }
    }

    func webExtensionController(_ controller: WKWebExtensionController, connectUsing port: WKWebExtension.MessagePort, for extensionContext: WKWebExtensionContext) async throws {
        let id = extensionContext.uniqueIdentifier
        let ports = nativePorts[id] ?? NSHashTable<WKWebExtension.MessagePort>.weakObjects()
        ports.add(port)
        nativePorts[id] = ports
        if port.applicationIdentifier == ExtensionFetch.name {
            ExtensionFetch.connect(port, from: extensionContext)
            return
        }
        if port.applicationIdentifier == ExtensionSocket.name {
            ExtensionSocket.connect(port, from: extensionContext.uniqueIdentifier)
            return
        }
        if port.applicationIdentifier == ExtensionWatch.groupsPort || port.applicationIdentifier == ExtensionWatch.idlePort {
            try ExtensionWatch.connect(port, from: extensionContext)
            return
        }
        // The port a worker's shim opens only to find what ports share; it
        // lets go at once.
        if port.applicationIdentifier == ExtensionShims.application { return }
        guard Extensions.asksForNative(extensionContext) else {
            throw ExtensionNative.Refused(why: "Access to native messaging requires the nativeMessaging permission.")
        }
        try ExtensionNative.connect(port, from: extensionContext.uniqueIdentifier)
    }
}

// MARK: - adapters

/// A weak hold on an NSView, for the anchors.
final class WeakView {
    weak var view: NSView?
    init(_ view: NSView) { self.view = view }
}

@available(macOS 15.4, *)
@MainActor
final class ExtensionTab: NSObject, WKWebExtensionTab {
    /// The tab, live; nil for a pinned row held as data (`heldPin`).
    private(set) weak var tab: Tab?
    unowned let owner: Extensions
    private weak var lastWindow: ExtensionWindow?
    /// Made for a page outside the row (Extensions.openedAside).
    var aside = false
    /// The id the extension knows it by: its tab's, or, while it is held,
    /// the one its tab is made again under (Browser.pinTabID).
    let id: Tab.ID
    /// A pinned row held as data in a folded folder (HeldPins.swift), by its
    /// pin, and the window holding it: a tab at rest at its page to an
    /// extension, made one when an extension acts on it (live()).
    private(set) var heldPin: UUID?
    private weak var holder: Browser?

    init(tab: Tab, owner: Extensions) {
        self.tab = tab
        id = tab.id
        self.owner = owner
    }

    init(held pin: UUID, id: Tab.ID, in browser: Browser, owner: Extensions) {
        heldPin = pin
        holder = browser
        self.id = id
        self.owner = owner
    }

    /// Its row's tab made again under its id (Extensions.adapter(for:)).
    func live(_ tab: Tab) {
        self.tab = tab
        heldPin = nil
        holder = nil
    }

    /// Its row let go to data again, held by `browser`.
    func held(_ pin: UUID, in browser: Browser) {
        tab = nil
        heldPin = pin
        holder = browser
    }

    /// The window this tab is in.
    private var browser: Browser? { tab.flatMap(owner.browser(of:)) ?? holder }

    /// A held row's pin, as the pins store has it now.
    private var heldDef: PinDef? { heldPin.flatMap(Pins.def(_:)) }

    /// The tab to act on: its own, or a held row's, made now in its folder,
    /// which stays folded, under the id the extension knows.
    private func liveTab() -> Tab? {
        if let tab { return tab }
        guard let heldPin, let holder, let made = holder.showHeld(heldPin) else { return nil }
        live(made)
        return made
    }

    /// Whether it is a pinned row held as data, with no tab.
    var isHeld: Bool { tab == nil && heldPin != nil }

    /// What a held row shows that can change while it is held.
    struct Shown: Equatable {
        let address: String?
        let title: String?
    }

    var shown: Shown {
        Shown(address: address?.absoluteString, title: heldDef.map { $0.title.isEmpty ? (URL(string: $0.home)?.host ?? "") : $0.title })
    }

    /// Its page: the tab's, or a held row's home.
    var address: URL? { tab?.address ?? heldDef.flatMap { URL(string: $0.home) } }

    /// Whether it is private: a held row never is.
    var shy: Bool { tab?.shy == true }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        // A peek's or a small window's: in no window, even once kept into
        // one, when this adapter is closed and another one opened.
        if aside { return nil }
        // WebKit asks a closed tab for its window after it has left the row,
        // and with none, onRemoved said window -1 and the shim dropped it.
        if let browser { lastWindow = owner.window(of: browser) }
        return lastWindow
    }

    func indexInWindow(for context: WKWebExtensionContext) -> Int {
        guard !aside, let browser else { return NSNotFound }
        return owner.index(of: self, in: browser, for: context) ?? NSNotFound
    }

    /// A tab showing another extension's page gives an extension nothing of
    /// it: no view to run a script in, no address, no picture — whatever it
    /// was granted (see Extensions.reachesExtensions).
    private func sealed(_ context: WKWebExtensionContext) -> Bool {
        hidden(context) || Extensions.othersPage(tab?.built?.url, for: context) || Extensions.othersPage(address, for: context)
    }

    /// A private tab, to an extension not let into private tabs: blank, title
    /// included, and refused anything done to it. WebKit takes a tab's
    /// privacy from its window, and here a window holds both kinds.
    private func hidden(_ context: WKWebExtensionContext) -> Bool {
        tab?.shy == true && !context.hasAccessToPrivateData
    }

    private func checkAccess(_ context: WKWebExtensionContext) throws {
        guard !hidden(context) else {
            throw NSError(domain: "Eden", code: 1, userInfo: [NSLocalizedDescriptionKey: "No tab with that id."])
        }
    }

    func webView(for context: WKWebExtensionContext) -> WKWebView? { sealed(context) ? nil : tab?.built }
    func title(for context: WKWebExtensionContext) -> String? {
        hidden(context) ? nil : tab?.title ?? heldDef.map { $0.title.isEmpty ? (URL(string: $0.home)?.host ?? "") : $0.title }
    }
    func url(for context: WKWebExtensionContext) -> URL? { sealed(context) ? nil : address }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !(tab?.loading ?? false) }
    func isSelected(for context: WKWebExtensionContext) -> Bool { tab != nil && tab?.id == browser?.activeID }
    func isPinned(for context: WKWebExtensionContext) -> Bool { tab.map { $0.pin != nil || $0.extensionPinned } ?? (heldPin != nil) }
    func isPlayingAudio(for context: WKWebExtensionContext) -> Bool { tab?.noisy ?? false }
    func zoomFactor(for context: WKWebExtensionContext) -> Double { Double(tab?.built?.pageZoom ?? 1) }
    func size(for context: WKWebExtensionContext) -> CGSize { tab?.built?.bounds.size ?? .zero }
    func shouldGrantPermissionsOnUserGesture(for context: WKWebExtensionContext) -> Bool { !hidden(context) }

    func setPinned(_ pinned: Bool, for context: WKWebExtensionContext) async throws {
        try checkAccess(context)
        // A held row is pinned already: only unpinning makes its tab.
        if pinned, tab == nil { return }
        try acting { tab, browser in
            // Pinned by an extension, it is pinned for as long as it is
            // open, never one of your pins (see Tab.extensionPinned).
            // Unpinned, that mark goes first; a pin of yours is let go.
            if pinned, tab.pin == nil { tab.extensionPinned = true }
            if !pinned, tab.extensionPinned {
                tab.extensionPinned = false
            } else if !pinned, tab.pin != nil {
                browser.unpin(tab)
            }
        }
    }

    func setZoomFactor(_ zoomFactor: Double, for context: WKWebExtensionContext) async throws {
        try checkAccess(context)
        try acting { tab, _ in tab.magnify(to: CGFloat(zoomFactor)) }
    }

    func loadURL(_ url: URL, for context: WKWebExtensionContext) async throws {
        try checkAccess(context)
        try Extensions.mayOpen(url)
        try acting { tab, browser in
            // A website's tab sent to one of an extension's own pages — a
            // password manager's does, once a sign-in in its tab has added
            // the account. The page can only be served to a view built from
            // that extension's configuration, so the tab is swapped for one
            // that is, as an extension's page sent to a website is (see
            // Browser.replace).
            let url = Extensions.current(url)
            let here = tab.built?.url ?? tab.address
            if url.scheme == Extensions.scheme, here?.scheme != Extensions.scheme || here?.host != url.host {
                browser.replace(tab, going: url)
                return
            }
            tab.go(to: url)
        }
    }
    func reload(fromOrigin: Bool, for context: WKWebExtensionContext) async throws {
        try checkAccess(context)
        try acting { tab, _ in tab.reload(fromOrigin: fromOrigin) }
    }
    func goBack(for context: WKWebExtensionContext) async throws { try checkAccess(context); tab?.back() }
    func goForward(for context: WKWebExtensionContext) async throws { try checkAccess(context); tab?.forward() }

    func activate(for context: WKWebExtensionContext) async throws {
        try checkAccess(context)
        try acting { tab, browser in browser.activateForExtension(tab) }
    }

    /// `body` run on its tab, a held row's made now and kept one while it
    /// runs (Browser.keepingOpen), so nothing that reads the pins meanwhile
    /// lets it go to data under it. A tab gone, or a row no longer there,
    /// is an error, as for any tab an extension names that isn't, rather
    /// than nothing done and said to be.
    private func acting(_ body: (Tab, Browser) throws -> Void) throws {
        guard let tab = liveTab(), let browser else {
            throw NSError(domain: "Eden", code: 1, userInfo: [NSLocalizedDescriptionKey: "No tab with that id."])
        }
        try browser.keepingOpen([tab.pinID].compactMap { $0 }) { try body(tab, browser) }
    }

    /// Closed as ⌘W closes a pin: put down at its page. A held row is at
    /// rest there already, so nothing changes.
    func close(for context: WKWebExtensionContext) async throws {
        try checkAccess(context)
        guard let tab else { return }
        browser?.close(tab)
    }

    func takeSnapshot(using configuration: WKSnapshotConfiguration, for context: WKWebExtensionContext) async throws -> NSImage? {
        guard let web = tab?.built, !sealed(context) else { return nil }
        return try await web.takeSnapshot(configuration: configuration)
    }

    /// The tab to act on for the shim's own calls (ExtensionShims), a held
    /// row's made now.
    func actingTab() -> Tab? { liveTab() }
}

@available(macOS 15.4, *)
@MainActor
final class ExtensionWindow: NSObject, WKWebExtensionWindow {
    unowned let owner: Extensions
    /// The window's browser (see Windows.swift).
    weak var browser: Browser?
    init(owner: Extensions, browser: Browser) {
        self.owner = owner
        self.browser = browser
    }

    private var nsWindow: NSWindow? { browser?.window }

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        guard let browser else { return [] }
        return owner.visibleRows(of: browser, for: context)
    }

    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        browser.flatMap { owner.activeAdapter(of: $0, for: context) }
    }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType {
        browser?.isPopup == true ? .popup : .normal
    }
    /// A window here holds private tabs and others, and WebKit would take
    /// this answer for all of them. The shim marks the private ones instead
    /// (`privacy` in ExtensionShims), until WebKit can be told per tab. A
    /// website's pop-up window holds its one page, so it can say.
    func isPrivate(for context: WKWebExtensionContext) -> Bool {
        browser?.websitePopup == true && browser?.active?.shy == true
    }

    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState {
        guard let window = nsWindow else { return .normal }
        if window.isMiniaturized { return .minimized }
        if window.styleMask.contains(.fullScreen) { return .fullscreen }
        return window.isZoomed ? .maximized : .normal
    }

    func frame(for context: WKWebExtensionContext) -> CGRect { nsWindow?.frame ?? .null }
    func screenFrame(for context: WKWebExtensionContext) -> CGRect { nsWindow?.screen?.frame ?? NSScreen.main?.frame ?? .null }

    func focus(for context: WKWebExtensionContext) async throws {
        guard let browser else { return }
        Browsers.show(browser)
    }

    /// windows.remove.
    func close(for context: WKWebExtensionContext) async throws {
        guard context.hasAccessToPrivateData || browser?.tabs.contains(where: { $0.shy }) != true else {
            throw NSError(domain: "Eden", code: 1, userInfo: [NSLocalizedDescriptionKey: "The window contains private tabs this extension cannot access."])
        }
        browser?.window?.performClose(nil)
    }

    /// windows.update with a position or size; unset parts come as NaN and
    /// stay as they are, and the window never goes below its smallest size.
    func setFrame(_ frame: CGRect, for context: WKWebExtensionContext) async throws {
        guard let window = nsWindow else { return }
        let now = window.frame
        func or(_ value: CGFloat, _ current: CGFloat) -> CGFloat { value.isFinite ? value : current }
        let size = NSSize(width: max(window.minSize.width, or(frame.size.width, now.width)),
                          height: max(window.minSize.height, or(frame.size.height, now.height)))
        let origin = NSPoint(x: or(frame.origin.x, now.origin.x), y: or(frame.origin.y, now.origin.y))
        window.setFrame(Extensions.onScreen(NSRect(origin: origin, size: size)), display: true, animate: false)
    }
}

// MARK: - on the address bar, and in the site's controls

/// The pinned extensions, on the column's address bar (AddressBar), as
/// many as `room` leaves; the rest are in the site's controls. Nothing
/// below macOS 15.4 or with nothing pinned. Carried along the bar, one
/// takes a new place among them, the others making way as the column's
/// pinned squares do (PinCarried), and keeps it; Escape puts it back.
/// `carrying` is held while one is in hand, so the bar keeps its buttons
/// showing however far the hand goes.
struct PinnedExtensions: View {
    let browser: Browser
    let room: Int
    @Binding var carrying: Bool

    var body: some View {
        if #available(macOS 15.4, *) {
            PinnedExtensionButtons(browser: browser, extensions: .shared, room: room, carrying: $carrying)
        }
    }

    /// One button is 26 points, with 2 between them.
    static let step: CGFloat = 26 + 2

    /// Where each of `count` buttons sits, in the row's own space.
    static func cells(_ count: Int) -> [CGRect] {
        (0..<count).map { CGRect(x: CGFloat($0) * step, y: 0, width: 26, height: 26) }
    }
}

@available(macOS 15.4, *)
private struct PinnedExtensionButtons: View {
    let browser: Browser
    @ObservedObject var extensions: Extensions
    let room: Int
    @Binding var carrying: Bool

    var body: some View {
        let pinned = Array(extensions.pinnedButtons.prefix(room))
        let cells = PinnedExtensions.cells(pinned.count)
        HStack(spacing: PinnedExtensions.step - 26) {
            ForEach(Array(pinned.enumerated()), id: \.element.id) { index, button in
                ActionButton(button: button) { extensions.press(button.id, in: browser) }
                    .background(ExtensionAnchor(id: button.id, browser: browser))
                    .contextMenu { ExtensionActions(id: button.id, name: button.name, extensions: extensions) }
                    .modifier(PinCarried(index: index, cells: cells,
                                         keep: { let order = extensions.pinnedIDs; return { extensions.putPinnedBack(order) } },
                                         button: true, lifted: { carrying = $0 }) {
                        extensions.movePinned(button.id, to: $0)
                    })
            }
        }
        .coordinateSpace(name: "pins")
    }

    private struct ActionButton: View {
        @Environment(\.greys) private var greys
        let button: Extensions.Button
        let press: () -> Void
        @State private var hovering = false

        var body: some View {
            SwiftUI.Button(action: press) {
                ExtensionIcon(button: button, size: 15)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(hovering ? greys.hover : .clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(button.label)
        }
    }
}

/// A real view under a button, for an extension's popup to hang from:
/// its own button on the address bar, or for any other, the button the
/// site's controls open from (Extensions.menuAnchor).
struct ExtensionAnchor: NSViewRepresentable {
    let id: String
    let browser: Browser

    /// The id the controls' button is kept under (Extensions.menuAnchor).
    static let controls = "__menu"

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        if #available(macOS 15.4, *) { Extensions.shared.registerAnchor(view, for: id, in: browser) }
        return view
    }
    // The outgoing layout can still update during a transition. It must
    // not replace the new layout's anchor with a view about to disappear.
    func updateNSView(_ view: NSView, context: Context) {}
}

/// Every extension with a button, as tiles four to a line in the site's
/// controls (SiteControls), and one more to add another. A tile pressed
/// closes the controls first: the popup, if there is one, then hangs from
/// the extension's button on the bar, or the controls' own.
struct ExtensionTiles: View {
    let browser: Browser
    let close: () -> Void

    var body: some View {
        if #available(macOS 15.4, *) {
            Tiles(browser: browser, extensions: .shared, close: close)
        }
    }

    /// Whether there are tiles to show: macOS 15.4 and something installed.
    static var shown: Bool {
        if #available(macOS 15.4, *) { return !Extensions.shared.installed.isEmpty }
        return false
    }

    /// Whether this Mac runs extensions at all: macOS 15.4 or later.
    static var supported: Bool {
        if #available(macOS 15.4, *) { return true }
        return false
    }

    @available(macOS 15.4, *)
    private struct Tiles: View {
        let browser: Browser
        @ObservedObject var extensions: Extensions
        let close: () -> Void

        /// The most lines of tiles shown at once, and half of the next, so
        /// it can be seen that the rest scroll: a long list kept the
        /// settings and the foot under it from the screen.
        private static let lines: CGFloat = 4.5

        var body: some View {
            let count = extensions.buttons.count + 1
            if CGFloat((count + 3) / 4) > Self.lines {
                ScrollView(.vertical) { grid }
                    .frame(height: Self.lines * SiteControlsMetrics.tileHeight + 4 * SiteControlsMetrics.gap)
            } else {
                grid
            }
        }

        private var grid: some View {
            Grid4 {
                ForEach(extensions.buttons) { button in
                    SiteTile(help: button.label, act: {
                        close()
                        let id = button.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { extensions.press(id, in: browser) }
                    }) {
                        ExtensionIcon(button: button, size: 16)
                            .overlay(alignment: .bottomTrailing) {
                                if button.pinned {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 6.5, weight: .bold))
                                        .foregroundStyle(Palette.ink)
                                        .frame(width: 12, height: 12)
                                        .background(Palette.ground, in: Circle())
                                        .offset(x: 7, y: 5)
                                }
                            }
                    }
                    .contextMenu { ExtensionActions(id: button.id, name: button.name, extensions: extensions) }
                }
                SiteTile(help: "Add an Extension", act: {
                    close()
                    browser.open(Browser.webStore, foreground: true)
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.muted)
                }
            }
        }
    }
}

/// An extension's icon with its badge in the corner.
@available(macOS 15.4, *)
private struct ExtensionIcon: View {
    let button: Extensions.Button
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let icon = button.icon {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
                } else {
                    // Its initial, rather than a puzzle piece that would
                    // pass for the button the list opens from.
                    Text(button.name.first.map { String($0).uppercased() } ?? "?")
                        .font(.system(size: size * 0.62, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: size, height: size)
                        .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Palette.wash))
                }
            }
            .frame(width: size + 4, height: size + 4)
            .opacity(button.enabled ? 1 : 0.4)
            if !button.badge.isEmpty {
                Text(button.badge)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Palette.ground)
                    .padding(.horizontal, 3)
                    .frame(minWidth: 12, minHeight: 11)
                    .background(Palette.ink, in: Capsule())
                    .fixedSize()
                    .offset(x: 5, y: 3)
            }
        }
    }
}

/// What a right-click on an extension offers, on the address bar and among
/// the site's controls' tiles.
@available(macOS 15.4, *)
private struct ExtensionActions: View {
    let id: String
    let name: String
    let extensions: Extensions

    var body: some View {
        let pinned = extensions.installed.first { $0.id == id }?.pinned ?? false
        SwiftUI.Button(pinned ? "Unpin from Address Bar" : "Pin to Address Bar") { extensions.setPinned(id, !pinned) }
        if extensions.contexts[id]?.optionsPageURL != nil {
            SwiftUI.Button("Options…") { extensions.openOptions(id) }
        }
        SwiftUI.Button("Reload") { extensions.reload(id) }
        Divider()
        SwiftUI.Button("Remove “\(name)”…") { ExtensionActions.confirmRemove(id, name: name, extensions) }
    }

    static func confirmRemove(_ id: String, name: String, _ extensions: Extensions) {
        let alert = NSAlert()
        alert.messageText = "Remove “\(name)”?"
        alert.informativeText = "Its settings and data go with it."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { extensions.remove(id) }
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

/// A page nobody sees, loaded for one job.
@MainActor
private final class HiddenPage: NSObject, WKNavigationDelegate {
    let web: WKWebView
    private var loaded: CheckedContinuation<Bool, Never>?

    init(_ configuration: WKWebViewConfiguration) {
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
    }

    /// Whether an empty page at `base` loaded within `limit` seconds.
    func loadBlank(at base: URL, within limit: TimeInterval = 10) async -> Bool {
        await withCheckedContinuation { done in
            loaded = done
            web.loadHTMLString("<!doctype html>", baseURL: base)
            DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self] in
                MainActor.assumeIsolated { self?.finish(false) }
            }
        }
    }

    private func finish(_ ok: Bool) {
        loaded?.resume(returning: ok)
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }
}
