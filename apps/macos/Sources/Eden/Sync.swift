import EdenCore
import AppKit
import WebKit
import Combine
import IOKit
import SwiftUI
import SystemConfiguration
import os

// Sync with your other devices through iCloud: Eden on your Macs, iPhone
// and iPad, in your own private CloudKit database. The engine is EdenCore's
// (CloudSync over Apple's CKSyncEngine, shared with the iOS app); this file
// is the Mac's side of it: its kinds of data as scopes, when they changed,
// and the switch.
//
// On unless turned off (Settings › General › Sync with iCloud), on a build
// signed with iCloud: build.sh embeds the provisioning profile that grants
// it. A build without one says so in Settings and never touches CloudKit,
// which would end the app. Never in a test world (EDEN_PROBE), which isn't
// your Mac's Eden: its iCloud is not its to change.
//
// The scopes, each merged on its own (SyncMerge for the rules):
//   "app" (AppScope): the settings listed in SyncSettings, and each
//     device's open tabs, one item per device (DeviceTabs), written by that
//     device alone — here the ordinary tabs of the Personal profile's
//     windows, never a shy (private) tab, a pop-up's, one the bench drives,
//     or a page that isn't on the web.
//   "profile-<id>" (ProfileScope): a profile's spaces (name, appearance,
//     order, whether it has sign-ins of its own — never the sign-ins
//     themselves, its cookies, tabs or downloads folder), pins and their
//     folders (the kept groups), bookmarks and history. Personal is the same
//     profile on every device; the iPhone and iPad have only it.
// What never syncs: passwords, cookies and site data, open tab groups, private
// windows, extensions, live folders and their posts, the downloads folder, window sizes.
//
// When: CKSyncEngine sends what changed here and fetches what changed
// elsewhere on its own schedule (with a push from iCloud when another
// device saves). Eden adds a capture a moment after anything synced
// changes here — spaces, pins, bookmarks, settings, history, a window's
// tabs — and a fetch when it comes forward and every five minutes while it
// is in front. A short check after leaving covers missed pushes.

enum SyncSettings {
    struct Setting {
        let key: String
        let read: @MainActor (Preferences) -> String?
        let write: @MainActor (Preferences, String) -> Void
    }

    /// The settings that follow you: how Eden looks and behaves, not what
    /// belongs to this Mac (folders, window sizes, passwords, extensions).
    @MainActor static let all: [Setting] = [
        raw("look", \.look),
        raw("glyph", \.glyph),
        raw("search.engine", \.engine),
        coded("search.custom", \.customEngine),
        coded(EngineSuggest.preferenceKey, \.engineSuggests),
        coded("search.keywords", \.keywords),
        coded("spaces", \.usesSpaces),
        raw("tabs.close.after", \.tabLife),
        raw("tabs.newPlace", \.newTabPlace),
        coded("tabs.shortcuts", \.showsTabShortcuts),
        coded("shield", \.shielded),
        coded("privacy.clickIDs", \.removesClickIDs),
        coded("privacy.gpc", \.sendsPrivacySignal),
        coded("quit.confirm", \.confirmsQuit),
    ]

    /// Their keys, readable anywhere (SyncItems.understood).
    static let known = SyncItems.knownSettings

    /// Settings the Mac no longer has, pinned rows and pins going home being
    /// always on here (#6), that the iPhone still switches: carried for it
    /// as they are, never written or deleted by the Mac.
    static let carried: Set<String> = ["pins.list", "pins.home"]

    private static func coded<T: Codable & Equatable>(_ key: String, _ path: ReferenceWritableKeyPath<Preferences, T>) -> Setting {
        Setting(key: key, read: { SyncMerge.text($0[keyPath: path]) }, write: { prefs, text in
            guard let value = SyncMerge.value(T.self, text), prefs[keyPath: path] != value else { return }
            prefs[keyPath: path] = value
        })
    }

    private static func raw<T: RawRepresentable & Equatable>(_ key: String, _ path: ReferenceWritableKeyPath<Preferences, T>) -> Setting
        where T.RawValue: Codable {
        Setting(key: key, read: { SyncMerge.text($0[keyPath: path].rawValue) }, write: { prefs, text in
            guard let raw = SyncMerge.value(T.RawValue.self, text), let value = T(rawValue: raw),
                  prefs[keyPath: path] != value else { return }
            prefs[keyPath: path] = value
        })
    }

    @MainActor static func items(_ prefs: Preferences) -> [String: String] {
        var out: [String: String] = [:]
        for setting in all { out["set:" + setting.key] = setting.read(prefs) }
        return out
    }

    @MainActor static func apply(_ live: [String: String], to prefs: Preferences) {
        for setting in all {
            if let text = live["set:" + setting.key] { setting.write(prefs, text) }
        }
    }
}

@MainActor
final class Sync: ObservableObject {
    static let shared = Sync()

    /// The last app scope included the completed welcome.
    @Published private(set) var setupKnown = false
    /// Whether sync is on: the switch, on unless turned off.
    @Published private(set) var on: Bool { didSet { tellPresence() } }
    /// Where sync is, for Settings.
    @Published private(set) var status: CloudSync.Status = .idle
    @Published private(set) var historyDevices: [HistoryDevice] = []
    /// Your other devices' open tabs, newest first, for the History menu.
    @Published private(set) var otherTabs: [DeviceTabs] = [] { didSet { tellPresence() } }
    /// Whether another device has a tab open, for the column (Elsewhere.swift).
    let presence = ElsewherePresence()

    private func tellPresence() { presence.set(on ? otherTabs.filter(\.hasTabs) : []) }

    /// Your other devices' open tabs, as offered here (Elsewhere): none while
    /// sync is off.
    var elsewhere: [DeviceTabs] { on ? otherTabs : [] }

    /// When Eden was last in use on this Mac, to the minute: what the other
    /// devices read to offer carrying on from it (DeviceTabs.seen).
    static var seen: Double?

    static func minute(_ time: Double) -> Double { (time / 60).rounded(.down) * 60 }

    nonisolated static let onKey = "sync.icloud"
    /// What sync does, for Console (subsystem com.subhajit.eden.beta,
    /// category Sync): never an item's contents.
    nonisolated static let log = Logger(subsystem: "com.subhajit.eden.beta", category: "Sync")
    /// Posted when a window's tabs were written down (Browser.writeRow):
    /// this Mac's open tabs, to capture.
    nonisolated static let tabsChanged = Notification.Name("EdenSyncTabsChanged")

    /// This Mac's id in iCloud: made once, kept with the settings, and made
    /// again on a Mac set up from another (DeviceID).
    let device: String = DeviceID.current(in: Store.settings, hardware: Sync.hardware)

    /// This Mac's hardware UUID, which Migration Assistant doesn't carry to
    /// another Mac: nil where the system says nothing.
    nonisolated static var hardware: String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let property = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)
        guard let uuid = property?.takeRetainedValue() as? String, !uuid.isEmpty else { return nil }
        return uuid
    }

    private var cloud: CloudSync?
    func picture(for key: ContinuePicture) async -> Data? {
        guard on else { return nil }
        return await cloud?.picture(for: key)
    }

    private var refreshPicture = false

    private var frontPicture: (tab: UUID, space: UUID?, url: String, ticket: PagePictures.Ticket, image: CGImage)?

    func keepClosed(_ page: DeviceTabs.Closed, tab: Tab) {
        var image: CGImage?
        if let front = frontPicture, front.tab == tab.id, front.space == page.space,
           front.url == page.url, front.ticket == PagePictures.shared.ticket() {
            image = front.image
            frontPicture = nil
        }
        // Background tabs also have a hover picture in their own store.
        cloud?.keepClosed(page, store: tab.store.identifier, image: image)
    }

    fileprivate func shareFront(_ page: DeviceTabs.Page?, closed: [DeviceTabs.Closed]?) {
        cloud?.shareClosed(closed)
        let force = refreshPicture
        refreshPicture = false
        cloud?.shareFront(page, force: force) { [weak self] in
            let ticket = PagePictures.shared.ticket()
            guard let page, let browser = Browsers.front, browser.profileID == Profile.personalID,
                  !browser.isPopup, let tab = browser.active, tab.id == page.tabID,
                  !tab.shy, !tab.bench, !tab.loading, browser.spaceID == page.space,
                  let view = tab.built, view.window != nil, view.url?.absoluteString == page.url,
                  tab.restAddress?.absoluteString == page.url else { return nil }
            let config = WKSnapshotConfiguration()
            config.snapshotWidth = 400
            config.afterScreenUpdates = false
            guard let image = try? await view.takeSnapshot(configuration: config),
                  browser.active === tab, view === tab.built, !tab.loading,
                  view.url?.absoluteString == page.url, browser.spaceID == page.space,
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  ticket == PagePictures.shared.ticket() else { return nil }
            self?.frontPicture = (tab.id, page.space, page.url, ticket, cg)
            return cg
        }
    }
    private lazy var appScope = AppScope(sync: self)
    private var profileScopes: [UUID: ProfileScope] = [:]
    private var bag: Set<AnyCancellable> = []
    private var historyBag: [UUID: AnyCancellable] = [:]
    private var timer: Timer?
    private var handoffChecks: Task<Void, Never>?

    private init() {
        on = Store.settings.object(forKey: Sync.onKey) as? Bool ?? true
    }

    /// Whether this Eden may sync at all: signed with iCloud, and not a test
    /// world's.
    static var possible: Bool { !Store.testing && CloudKitTransport.entitled }

    nonisolated static func scope(_ profile: UUID) -> String { "profile-" + profile.uuidString }

    // MARK: - on and off

    /// At launch: carries on if it is on.
    func start() {
        LayoutBackups.shared.start()
        guard on, cloud == nil else { return }
        begin()
    }

    func turnOn() {
        Store.settings.set(true, forKey: Sync.onKey)
        on = true
        begin()
    }

    /// Off: what this Mac kept about syncing is forgotten, so turning it on
    /// again joins afresh, the other devices' items winning where both have
    /// one. What is in the browser stays as it is; what is in iCloud stays
    /// for your other devices.
    func turnOff() {
        end()
        // What it kept couldn't be deleted: said, rather than a clean stop.
        let forgotten = cloud?.stop(forgetting: true) ?? true
        cloud = nil
        Store.settings.set(false, forKey: Sync.onKey)
        on = false
        status = forgotten ? .idle : .problem(.unwritable)
        historyDevices = []
        otherTabs = []
        heardTabs = []
        pendingOpens = [:]
        asks = [:]
        asked = []
        heardAsks = []
        heardAskItems = [:]
    }

    private func begin() {
        guard cloud == nil else { return }
        guard Sync.possible else {
            status = Store.testing ? .idle : .problem(.notEntitled)
            return
        }
        let made = CloudSync(transport: CloudKitTransport(), device: device,
                             store: SQLiteReplicaStore(url: Store.file("cloud.sqlite"),
                                                       formerReplica: Store.file("cloud-replica.json"),
                                                       formerBases: Store.file("cloud-sync.json")))
        made.changed = { [weak self] status in
            self?.status = status
            switch status {
            case .synced: Sync.log.info("synced")
            case .problem(let problem): Sync.log.error("sync failed: \(problem.sentence, privacy: .public)")
            default: break
            }
        }
        made.stoppedItself = { [weak self] problem in self?.stopped(by: problem) }
        cloud = made
        scopesChanged()

        let changed: (Notification) -> Void = { [weak self] _ in self?.cloud?.localChange() }
        for name in [Spaces.changed, Pins.changed, Bookmarks.saved, Sync.tabsChanged] {
            NotificationCenter.default.publisher(for: name).sink(receiveValue: changed).store(in: &bag)
        }
        // Said before the change: CloudSync captures a moment later.
        Shared.prefs.objectWillChange.sink { [weak self] in self?.cloud?.localChange() }.store(in: &bag)
        Profiles.shared.$list.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.scopesChanged() } }
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                self?.handoffChecks?.cancel()
                self?.refresh()
            }.store(in: &bag)
        // Put down: when, said now, so another device can offer to carry on.
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in
                Sync.seen = Sync.minute(Date().timeIntervalSince1970)
                self?.refreshPicture = true
                self?.checkAfterLeaving()
                self?.cloud?.localChange()
            }.store(in: &bag)
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if NSApp.isActive { self?.refresh() } }
        }
        // Lets macOS batch this wakeup with others: a refresh half a minute
        // late changes nothing (CloudSync's own timing is its own).
        timer?.tolerance = 30
        // iCloud's push when another device changes something (Links, and
        // CKSyncEngine itself).
        NSApp.registerForRemoteNotifications()
        Task { await made.start() }
    }

    /// A silent push can be missed while another app is in front. Check
    /// briefly during the switch between devices, without polling all day.
    private func checkAfterLeaving() {
        handoffChecks?.cancel()
        guard !otherTabs.isEmpty, let cloud else { return }
        handoffChecks = Task { [weak self] in
            await Self.checkForMissedPushes { [weak self] in
                guard self?.cloud === cloud, !NSApp.isActive else { return false }
                if case .problem = cloud.status { return false }
                Sync.log.info("checking for missed pushes after leaving")
                await cloud.checkForTabRequests()
                return true
            }
        }
    }

    /// Stop on cancellation or after the last check. If the Mac sleeps
    /// through a check, don't replay a burst of missed requests on wake.
    static func checkForMissedPushes(
        wait: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        check: () async -> Bool
    ) async {
        let deadline = ContinuousClock.now + .seconds(135)
        for delay in [10, 20, 30, 30, 30] {
            do { try await wait(.seconds(delay)) } catch { return }
            guard !Task.isCancelled, ContinuousClock.now < deadline, await check() else { return }
        }
    }

    private func end() {
        setupKnown = false
        frontPicture = nil
        handoffChecks?.cancel()
        handoffChecks = nil
        bag.removeAll()
        historyBag.removeAll()
        timer?.invalidate()
        timer = nil
    }

    /// Eden's data deleted from iCloud: the switch turns off, and Settings says why.
    private func stopped(by problem: CloudProblem) {
        end()
        cloud = nil
        Store.settings.set(false, forKey: Sync.onKey)
        on = false
        historyDevices = []
        otherTabs = []
        status = .problem(problem)
    }

    /// What changed elsewhere, fetched now.
    func refresh() {
        guard let cloud else { return }
        Task { await cloud.refresh() }
    }

    /// iCloud's push said another device changed something.
    func pushArrived() {
        Sync.log.info("push arrived")
        refresh()
    }

    /// The scopes, again: a profile made or deleted.
    private func scopesChanged() {
        let profiles = Profiles.shared.list
        var scopes: [SyncScope] = [appScope]
        for profile in profiles {
            let scope = profileScopes[profile.id] ?? ProfileScope(profile: profile)
            profileScopes[profile.id] = scope
            scopes.append(scope)
            if historyBag[profile.id] == nil {
                historyBag[profile.id] = scope.history.visitChanges.sink { [weak self] in self?.cloud?.localChange() }
            }
        }
        for gone in Set(profileScopes.keys).subtracting(profiles.map(\.id)) {
            profileScopes[gone] = nil
            historyBag[gone] = nil
        }
        cloud?.scopes = scopes
    }

    /// The other devices' tabs as last heard, before any page asked closed
    /// there is taken out.
    private var heardTabs: [DeviceTabs] = []
    private(set) var pendingOpens: [String: Set<String>] = [:]
    /// Every device's asks among the items as last heard, by key: an ask
    /// still there still stands.
    private var heardAsks: Set<String> = []
    /// The asks among the items, with what they ask: an ask written here
    /// is timed after the newest about its page (SyncItems.askTime).
    private var heardAskItems: [String: String] = [:]
    /// Asks of other devices, to be written at the next pass: written once,
    /// then only carried (SyncItems.ask).
    fileprivate private(set) var asks: [String: String] = [:]
    /// Local requests still awaiting an answer.
    private var asked: [Elsewhere.Asked] = []
    /// Asks of this Mac done, by key: its snapshot leaves them out, and
    /// they go everywhere (SyncItems.standingAsks).
    fileprivate private(set) var answered: Set<String> = []
    /// Asks of this Mac being done now, not taken up twice meanwhile.
    private var answering: Set<String> = []
    /// Asks of this Mac whose tabs didn't reach disk, waiting to be tried
    /// again.
    private var retries = AskRetries()
    /// When this Mac last did an ask about each of its pages: a late ask
    /// made before that is answered without being done, and this Mac's tabs
    /// are stamped afresh after each (#13).
    private(set) var answeredPages = AnsweredPages.read()

    /// One of another device's pages, closed there: asked of it through
    /// iCloud, and gone from its list here at once. Done there when it
    /// next syncs, if it is an Eden that knows how.
    func askToClose(_ page: DeviceTabs.Page, on device: String) {
        guard on, let url = URL(string: page.url) else { return }
        let identity = History.identity(for: url)
        let at = askTime(for: identity, on: device)
        guard page.tabID != nil else {
            Browsers.front?.announce("Update Eden on the other device to close this tab")
            return
        }
        ask(SyncItems.ask(close: page, on: device, now: at, seen: seen(device)), at: at,
            device: device, page: identity, opening: nil, closing: page)
    }

    /// Asks about `pages` done now, written down: kept here only once on
    /// disk (AnsweredPages.written).
    private func keepDoings(_ pages: Set<String>) -> Bool {
        guard !pages.isEmpty else { return true }
        let now = Date().timeIntervalSince1970
        var kept = answeredPages
        kept.done(pages, at: now)
        kept.prune(now: now)
        guard kept.written() else { return false }
        answeredPages = kept
        return true
    }

    /// This Mac's tabs' stamp (AnsweredPages.stamp).
    fileprivate func stampTabs(kept: Double?, published: Double?, now: Double) -> Double {
        answeredPages.stamp(kept: kept, published: published, now: now)
    }

    /// The stamp of `device`'s tabs as last heard, which an ask of it is
    /// made from (CloseAsk.seen).
    private func seen(_ device: String) -> Double? {
        heardTabs.first { $0.device == device }?.at
    }

    /// When an ask about `page` of `device` written now is timed: after
    /// every ask about that page heard of or written here.
    private func askTime(for page: String, on device: String) -> Double {
        SyncItems.askTime(for: page, of: device, among: heardAskItems.merging(asks) { _, mine in mine },
                          now: Date().timeIntervalSince1970)
    }

    /// Remember the request until the other device answers.
    private func ask(_ item: [String: String], at: Double, device: String, page: String, opening: DeviceTabs.Page?,
                     closing: DeviceTabs.Page? = nil) {
        guard let key = item.keys.first else { return }
        Sync.log.notice("ask written: \(SyncItems.askLabel(key), privacy: .public)")
        asks.merge(item) { _, new in new }
        asked.append(Elsewhere.Asked(device: device, page: page, at: at, key: key, opening: opening, closing: closing))
        showOtherTabs(heardTabs)
        cloud?.sendTabChanges()
    }

    /// One of this Mac's tabs, opened on another device too: carried onto
    /// that device's group in the column. Asked of it through iCloud, as a
    /// close is. It appears in the list once opened there, behind the page
    /// in front, when it next syncs. False for a tab the other devices
    /// aren't shown (Sync.page(of:in:)).
    @discardableResult
    func askToOpen(_ tab: Tab, in space: UUID, on device: String) -> Bool {
        guard on, let page = Sync.page(of: tab, in: space), let url = URL(string: page.url) else { return false }
        let identity = History.identity(for: url)
        if pendingOpens[device]?.contains(identity) == true { return false }
        let at = askTime(for: identity, on: device)
        ask(SyncItems.ask(open: page, on: device, now: at, seen: seen(device)), at: at,
            device: device, page: identity, opening: page)
        return true
    }

    /// After each pass: the asks written are only carried from now on; the
    /// asks of this Mac done; and the other devices' tabs shown.
    fileprivate func settled(_ live: [String: String]) {
        let known = FirstRun.known(live)
        if setupKnown != known { setupKnown = known }
        asks = asks.filter { live[$0.key] == nil }
        heardAskItems = live.filter { SyncItems.isAsk($0.key) }
        heardAsks = Set(heardAskItems.keys)
        // Done and gone everywhere: nothing more to leave out.
        answered.formIntersection(heardAsks)
        retries.keep(heardAsks)
        answerAsks(in: live)
        let devices = HistoryDevice.registered(in: live, except: device)
        if devices != historyDevices { historyDevices = devices }
        showOtherTabs(SyncItems.otherTabs(live, except: device, now: Date().timeIntervalSince1970))
    }

    /// What other devices asked of this Mac, done after the pass: pages
    /// closed, as ⌘W closes them, and pages opened behind the one in front;
    /// for each page only its newest ask, the older ones answered with it
    /// (SyncItems.dueAsks). Each ask counts as done — and goes everywhere
    /// at the next pass — only once its tabs have changed and are on disk
    /// (SyncItems.answer): until then it stands, and a quit or a crash in
    /// between leaves it to be done at the next launch. One that can't be
    /// done yet, a page sent with no window to open it in, waits for a pass
    /// with one.
    private func answerAsks(in live: [String: String]) {
        let now = Date().timeIntervalSince1970
        let due = SyncItems.dueAsks(live, on: device, now: now, answered: answered, answering: answering,
                                    pages: answeredPages, ready: { self.retries.ready($0, now: now) })
        guard !due.isEmpty else { return }
        Sync.log.notice("asks due: \(due.closing.count, privacy: .public) to close, \(due.opening.count, privacy: .public) to open, \(due.overtaken.count, privacy: .public) overtaken, \(due.outdated.count, privacy: .public) out of date")
        let keys = due.keys
        answering.formUnion(keys)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let windows = Browsers.all.filter { $0.profileID == Profile.personalID && !$0.isPopup }
            let target = windows.first(where: { $0 === Browsers.front }) ?? windows.first
            let pages = due.tabsToClose(in: due.closing.isEmpty ? [] : windows.flatMap(\.closeCandidates))
            let done = due.done(opened: target != nil)
            let doneAbout = due.pagesDone(done)
            let landed = SyncItems.answer({
                for browser in windows { browser.closeAsked(pages) }
                if let target {
                    for page in due.pagesToOpen { target.openSent(page) }
                }
            }, rewrite: {
                // Every row these windows hold, the spaces off screen too,
                // written now rather than at the session's own moment later.
                for browser in windows {
                    browser.writeSession(now: true)
                    for (space, row) in browser.parked { browser.writeSession(now: true, space: space, row: row) }
                }
            })
            self.answering.subtract(keys)
            guard landed else {
                let wait = self.retries.failed(done, now: Date().timeIntervalSince1970)
                Sync.log.notice("asks' tabs didn't reach disk, tried again in \(Int(wait), privacy: .public)s: \(SyncItems.askLabels(done), privacy: .public)")
                return
            }
            if target == nil, !due.opening.isEmpty {
                Sync.log.notice("asks to open wait for a window: \(SyncItems.askLabels(due.opening.keys), privacy: .public)")
            }
            guard !done.isEmpty else { return }
            // What was done, on disk before the asks go, or a late one could
            // undo it after a relaunch (AnsweredPages).
            guard self.keepDoings(doneAbout) else {
                let wait = self.retries.failed(done, now: Date().timeIntervalSince1970)
                Sync.log.notice("asks' doings didn't reach disk, tried again in \(Int(wait), privacy: .public)s: \(SyncItems.askLabels(done), privacy: .public)")
                return
            }
            Sync.log.notice("asks answered, tabs on disk: \(SyncItems.askLabels(done), privacy: .public)")
            self.retries.forget(done)
            self.answered.formUnion(done)
            self.cloud?.sendTabChanges()
        }
    }

    /// Your other devices' tabs as a test world has them, sync on or off
    /// with no iCloud behind it: what the column draws for them, and carries
    /// a tab onto. Test runs only.
    func pretend(_ tabs: [DeviceTabs], on: Bool) {
        guard Store.testing else { return }
        self.on = on
        asks = [:]
        asked = []
        heardAsks = []
        heardAskItems = [:]
        showOtherTabs(tabs)
    }

    private func showOtherTabs(_ tabs: [DeviceTabs]) {
        heardTabs = tabs
        let requests = heardAskItems.merging(asks) { _, mine in mine }
        let pending = Elsewhere.pendingOpens(requests, on: tabs, now: Date().timeIntervalSince1970)
        if pendingOpens != pending { pendingOpens = pending }
        let (shown, waiting) = Elsewhere.asAsked(tabs, asked: asked, standing: heardAsks.union(asks.keys),
                                                 now: Date().timeIntervalSince1970)
        asked = waiting
        if shown != otherTabs { otherTabs = shown }
    }

    /// The tabs last offered, and when they were first: asked twice in a
    /// pass (CloudSync reads the items again before applying), the answer is
    /// the same.
    private static var offered: DeviceTabs?

    /// This Mac's open tabs as its other devices see them: each page with
    /// its space, how far down it is read, whether as an article and the tab
    /// group it is in; the one in front; when Eden was last in use here; and
    /// what was closed a moment ago. Stamped afresh only when that changed,
    /// or once a day so they aren't taken for a Mac gone quiet: otherwise
    /// every pass would save them.
    static func openTabs(device: String, agreed: String?) -> DeviceTabs {
        var listed: [String: Int] = [:]
        var pages: [DeviceTabs.Page] = []
        var groups: [DeviceTabs.Group] = []
        var front: Int?
        let windows = Browsers.all.filter { $0.profileID == Profile.personalID && !$0.isPopup }
        for browser in windows {
            let rows = [(browser.spaceID, browser.tabs, browser.tabGroups as [TabGroup]?)]
                + browser.parked.map { ($0.key, $0.value.tabs, $0.value.groups) }
            for (space, row, kept) in rows {
                // Groups only while they are on: turned off, they sleep, and
                // the tabs are shown loose here too.
                let known = browser.prefs.usesTabGroups ? tabGroups(of: row, kept: kept, in: browser, space: space) : []
                groups += known
                let ids = Set(known.map(\.id))
                for tab in row {
                    guard var page = page(of: tab, in: space) else { continue }
                    // A pin's folder is kept with the pins, not a group of tabs.
                    if tab.pin == nil, let id = tab.groupID, ids.contains(id) { page.group = id }
                    let inFront = browser === Browsers.front && space == browser.spaceID && tab.id == browser.activeID
                    // Each page once: the tab in front, when it is one of two.
                    if let at = listed[page.url] {
                        if inFront {
                            pages[at] = page
                            front = at
                        }
                        continue
                    }
                    guard pages.count < 200 else { continue }
                    listed[page.url] = pages.count
                    if inFront { front = pages.count }
                    pages.append(page)
                }
            }
        }
        let now = Date().timeIntervalSince1970
        if NSApp.isActive { seen = minute(now) }
        let ghosts = windows.flatMap(\.ghosts).map { ghost in
            DeviceTabs.Closed(url: ghost.url.absoluteString, title: ghost.title, space: ghost.space, at: ghost.at.timeIntervalSince1970)
        }
        let closed = DeviceTabs.recent(ghosts.filter { Continuity.page(URL(string: $0.url)) != nil }.sorted { $0.at < $1.at }, now: now)
        let grouped = DeviceTabs.grouping(pages, in: groups)
        var mine = DeviceTabs(device: device, name: macName, kind: .mac, tabs: grouped.tabs, at: now,
                              front: front, seen: seen, closed: closed.isEmpty ? nil : closed, groups: grouped.groups)
        let published = agreed.flatMap { SyncMerge.value(DeviceTabs.self, $0) }
        let kept = [published, offered].compactMap { $0 }
            .first { $0.says(mine) && now - $0.at < 24 * 60 * 60 }?.at
        // Afresh after an ask done since, even one that changed nothing, and
        // always later than any before: whoever sees them has seen it done
        // (AnsweredPages).
        mine.at = Sync.shared.stampTabs(kept: kept, published: published?.at, now: now)
        offered = mine
        return mine
    }

    /// The groups of one of a window's rows, as the other devices are told
    /// them: `kept`, the row's own, or as its file has them when a parked
    /// row doesn't know — read only if one of its tabs is in a group.
    private static func tabGroups(of row: [Tab], kept: [TabGroup]?, in browser: Browser, space: UUID) -> [DeviceTabs.Group] {
        guard row.contains(where: { $0.pin == nil && $0.groupID != nil }) else { return [] }
        return (kept ?? browser.readRow(space).groups ?? []).map(\.synced)
    }

    /// A tab as the other devices are shown it: its page, title, space,
    /// how far down it is read and whether as an article. Nil for one they
    /// aren't shown: private, a bench tab, a page that can't be carried, or
    /// a pin at its home — the pin, which every device has already; gone on
    /// to another page, it is that page, by the page's own title: a pin's
    /// name is its home's.
    static func page(of tab: Tab, in space: UUID) -> DeviceTabs.Page? {
        guard !tab.omitsHistory, !tab.bench, let url = Continuity.page(tab.restAddress) else { return nil }
        if tab.isHome(url) { return nil }
        let named = tab.pin == nil ? tab.name : nil
        let title = named.flatMap { $0.isEmpty ? nil : $0 } ?? tab.title
        return DeviceTabs.Page(url: url.absoluteString, title: title, space: space,
                               scroll: DeviceTabs.Page.scroll(tab.reading), reading: tab.reader ? true : nil, tabID: tab.id)
    }

    nonisolated static var macName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
    }

    // MARK: - a profile's things

    /// A profile's spaces, pins and bookmarks as items.
    static func items(of profile: UUID, spaces: [Space], base: [String: String]) -> [String: String] {
        var bySpace: [UUID: [PinDef]] = [:]
        for space in spaces {
            let defs = Pins.defs(space.id)
            if !defs.isEmpty { bySpace[space.id] = defs }
        }
        var out = SyncItems.spaces(spaces, base: base)
        out.merge(SyncItems.pins(bySpace: bySpace, shared: Pins.shared(profile), base: base)) { a, _ in a }
        let folders = Dictionary(spaces.map { space in
            (space.id, Pins.syncedFolders(space.id, base: base))
        }, uniquingKeysWith: { first, _ in first })
        out.merge(SyncItems.pinFolders(folders)) { a, _ in a }
        out.merge(SyncItems.bookmarks(Profiles.bookmarks(profile).roots)) { a, _ in a }
        let brought = Store.settings.stringArray(forKey: PinShelf.broughtIDsKey(profile)) ?? []
        BookmarkPins.record(Set(brought.compactMap(UUID.init(uuidString:))), in: &out)
        return out
    }

    /// The kept groups the merged items say a profile's spaces have, taken
    /// in, and the rows in them, and nothing else (SyncItems.takeInFolders).
    static func takeInFolders(_ live: [String: String], to profile: Profile) {
        let ids = Spaces.read(profile: profile.id).map(\.id)
        var local: [UUID: [PinFolder]] = [:], localPins: [UUID: [PinDef]] = [:]
        for space in ids {
            local[space] = Pins.syncedFolders(space)
            localPins[space] = Pins.defs(space)
        }
        let taken = SyncItems.takeInFolders(live, spaces: ids, local: local, localPins: localPins)
        Pins.adopt(taken.pins, in: ids, shared: Pins.shared(profile.id), profile: profile.id,
                   groups: taken.folders.mapValues { $0.map(TabGroup.init) })
    }

    /// Where the fingerprint of a profile's folders, as last taken in, is
    /// kept (PinFolderSync).
    static func foldersKey(_ profile: UUID) -> String { "sync.folders." + profile.uuidString }

    /// The kept groups' file was lost or wouldn't read: no profile's folders
    /// are known to be in step, so none speaks for them until each has taken
    /// them in again. One file holds every profile's.
    static func foldersLost() {
        for key in Store.settings.dictionaryRepresentation().keys where key.hasPrefix("sync.folders.") {
            Store.settings.removeObject(forKey: key)
        }
    }

    /// The merged items made so: spaces first, so pins have their space.
    /// `foldersOwned`: this Mac speaks for the kept groups; until it does,
    /// its own stay beside what it is given (SyncItems.keepingOwnFolders).
    static func apply(_ live: [String: String], to profile: Profile, foldersOwned: Bool) {
        let id = profile.id
        let home = id == Profile.personalID ? Space.firstID : profile.home
        let local = Spaces.read(profile: id)
        let spaces = SyncItems.applySpaces(live, to: local, profile: id, home: home)
        for gone in local where !spaces.contains(where: { $0.id == gone.id }) {
            removeSpace(gone, profile: id)
        }
        if spaces != Spaces.read(profile: id) {
            // The order is the one merged, wherever the home is in it.
            Store.settings.set(true, forKey: "spaces.orderKept")
            Spaces.write(spaces, profile: id)
        }

        var localPins: [UUID: [PinDef]] = [:]
        for space in spaces { localPins[space.id] = Pins.defs(space.id) }
        let pins = SyncItems.applyPins(live, spaces: spaces.map(\.id), local: localPins, localShared: Pins.shared(id),
                                       keepsOwnTitles: true)
        // The kept groups with them: the folders of pinned rows every
        // device has, each folded or not as it was here.
        let here = Dictionary(spaces.map { ($0.id, Pins.syncedFolders($0.id)) }, uniquingKeysWith: { first, _ in first })
        var folders = SyncItems.applyPinFolders(live, spaces: spaces.map(\.id), local: here)
        var bySpace = pins.bySpace
        if !foldersOwned {
            (folders, bySpace) = SyncItems.keepingOwnFolders(given: folders, pins: bySpace, local: here, localPins: localPins)
        }
        // A colour or an icon this Mac can't show is none here, and goes
        // back as it came (TabGroup.pinFolder(agreed:)).
        Pins.adopt(bySpace, in: spaces.map(\.id), shared: pins.shared, profile: id,
                   groups: folders.mapValues { $0.map(TabGroup.init) })

        // The bookmark notification can start migration on the next turn.
        // Remember pages already handled elsewhere before posting it.
        let key = PinShelf.broughtIDsKey(id)
        let brought = Set(Store.settings.stringArray(forKey: key) ?? [])
        let recorded = BookmarkPins.recorded(in: live).map(\.uuidString)
        if !brought.isSuperset(of: recorded) {
            Store.settings.set(brought.union(recorded).sorted(), forKey: key)
        }
        Profiles.bookmarks(id).adopt(SyncItems.applyBookmarks(live))
    }

    /// A space deleted on another device: as Delete Space does here — its tabs,
    /// its pins, and, for one with sign-ins of its own, those too.
    static func removeSpace(_ space: Space, profile: UUID) {
        if let window = Browsers.all.first(where: { $0.profileID == profile && !$0.isPopup && $0.spaces.contains { $0.id == space.id } }) {
            window.deleteSpace(space.id, .bySync)
            return
        }
        Spaces.write(Spaces.read(profile: profile).filter { $0.id != space.id }, profile: profile)
        Session.erase(space: space.id, .bySync)
        Pins.forget(space.id)
        if space.sharesSignIns != true { Spaces.erase(space.id) }
    }

    // MARK: - for Settings

    /// Whether sync stopped, or can't run, with something to say.
    var hasProblem: Bool {
        if case .problem = status { return true }
        return false
    }

    /// Where sync is, in a line.
    var summary: String {
        switch status {
        case .idle: return Sync.possible ? "Starting\u{2026}" : CloudProblem.notEntitled.sentence
        case .syncing: return "Syncing\u{2026}"
        case .synced(let when):
            let ago = RelativeDateTimeFormatter().localizedString(for: when, relativeTo: Date())
            return "Synced \(ago)"
        case .problem(let problem): return problem.sentence
        }
    }
}

/// The settings that sync, and every device's open tabs: only this Mac's
/// own are this Mac's to change or delete.
@MainActor
final class AppScope: SyncScope {
    let name = "app"
    var isReady: Bool { true }
    private unowned let sync: Sync
    private var own: String { SyncItems.tabsKey(sync.device) }

    init(sync: Sync) {
        self.sync = sync
    }

    func snapshot(agreed: [String: String]) -> [String: String] {
        var items = SyncSettings.items(Shared.prefs)
        FirstRun.record(finished: Shared.prefs.welcomed, agreed: agreed, in: &items)
        let tabs = Sync.openTabs(device: sync.device, agreed: agreed[own])
        sync.shareFront(tabs.frontPage, closed: tabs.closed)
        items.merge(SyncItems.tabs(tabs)) { mine, _ in mine }
        items.merge(sync.asks) { mine, _ in mine }
        // What other devices asked of this Mac and it hasn't done yet.
        items.merge(SyncItems.standingAsks(agreed, of: sync.device, answered: sync.answered,
                                           now: Date().timeIntervalSince1970)) { mine, _ in mine }
        let leaving = SyncItems.answeredAsks(agreed, of: sync.device, answered: sync.answered)
        if !leaving.isEmpty {
            Sync.log.notice("asks left out as answered: \(SyncItems.askLabels(leaving), privacy: .public)")
        }
        return items
    }

    /// Asks of this Mac, to close a page or open one, are this Mac's too:
    /// never written by it, they are deleted everywhere once acted on.
    func owns(_ key: String, _ text: String) -> Bool {
        if key == FirstRun.completion { return false }
        if key.hasPrefix("set:"), SyncSettings.carried.contains(String(key.dropFirst(4))) { return false }
        return SyncItems.understood(key, text) || key == own || SyncItems.asks(key, of: sync.device)
    }

    func apply(_ live: [String: String]) {
        SyncSettings.apply(live, to: Shared.prefs)
    }

    func settled(_ live: [String: String]) {
        sync.settled(live)
    }

    /// The preferences are written as they are set.
    func persist() {}
}

/// A profile's spaces, pins, bookmarks and history.
@MainActor
final class ProfileScope: SyncScope {
    let profile: Profile
    let history: History
    let name: String

    init(profile: Profile) {
        self.profile = profile
        history = Profiles.history(profile.id)
        name = Sync.scope(profile.id)
    }

    /// A history still reading its file would look empty, and what the
    /// other devices have would then look deleted here.
    var isReady: Bool { history.isLoaded }

    /// Whether this Mac's kept groups are those it last took in, and so
    /// whether it speaks for the folders (PinFolderSync): worked out as each
    /// pass begins, from what was agreed and the fingerprint kept.
    private var folderStep = PinFolderSync(agreed: [:], kept: nil)
    /// Out of step, the folders were taken in this pass with what else it
    /// was given (apply), so the pass's end needn't take them in again.
    private var tookIn = false
    /// A fetch can bring the gradient before its space. Until the space
    /// itself is in the replica, an absent gradient here is no deletion.
    private var agreedLooks = Set<String>()
    var looksKey: String { "sync.spaceLooks." + profile.id.uuidString }

    func snapshot(agreed: [String: String]) -> [String: String] {
        snapshot(agreed: agreed, entries: [:])
    }

    func snapshot(agreed: [String: String], entries: [String: SyncEntry]) -> [String: String] {
        // The kept groups read first: a file found lost or damaged as they
        // are read takes the fingerprint away (Sync.foldersLost).
        Pins.load()
        var spaces = recoverCopies(agreed, entries: entries, local: Spaces.read(profile: profile.id))
        agreedLooks = Set(agreed.keys.filter { key in
            guard let id = SyncItems.appearanceSpace(key), let text = agreed[SyncItems.spaceKey(id)] else { return false }
            return SyncMerge.value(SyncedSpace.self, text) != nil
        })
        if !Store.settings.bool(forKey: looksKey) {
            let adopted = SyncItems.adoptingSpaceLooks(agreed, in: spaces)
            let mark = Disk.mark()
            if adopted != spaces { Spaces.write(adopted, profile: profile.id) }
            if Disk.drain(since: mark) { Store.settings.set(true, forKey: looksKey) }
            spaces = adopted
        }
        Pins.recover(agreed, in: spaces.map(\.id), profile: profile.id)
        folderStep = PinFolderSync(agreed: agreed, kept: Store.settings.string(forKey: Sync.foldersKey(profile.id)),
                                   localSpaces: spaces.map(\.id))
        tookIn = false
        var items = folderStep.snapshot(Sync.items(of: profile.id, spaces: spaces, base: agreed), agreed: agreed)
        items.merge(history.syncItems()) { mine, _ in mine }
        return items
    }

    /// A readable backup may be older than our replica. Only repair
    /// the file that fell behind, so edits to the other one still count.
    private func recoverCopies(_ agreed: [String: String], entries: [String: SyncEntry], local: [Space]) -> [Space] {
        let id = profile.id
        let spacesLost = Backups.Recovery.spaces.pending(id)
        let pinsLost = Backups.Recovery.pins.pending(id)
        let foldersLost = Backups.Recovery.folders.pending(id)
        guard spacesLost || pinsLost || foldersLost else { return local }
        let mark = Disk.mark()
        var spaces = local
        if spacesLost {
            let home = id == Profile.personalID ? Space.firstID : profile.home
            spaces = SyncItems.restoringSpaces(agreed, local: local, profile: id, home: home, entries: entries)
            for gone in local where !spaces.contains(where: { $0.id == gone.id }) {
                Sync.removeSpace(gone, profile: id)
            }
            Spaces.write(spaces, profile: id)
        }
        if foldersLost {
            for space in spaces {
                let kept = Pins.groups(space.id).filter {
                    $0.isLive || !SyncItems.deleted(SyncItems.folderKey(space.id.uuidString, $0.id), in: entries)
                }
                Pins.setGroups(space.id, kept, from: nil)
            }
        }
        if pinsLost {
            let ids = spaces.map(\.id)
            var pins: [UUID: [PinDef]] = [:], folders: [UUID: [PinFolder]] = [:]
            for space in ids {
                pins[space] = Pins.defs(space)
                folders[space] = Pins.syncedFolders(space)
            }
            let saved = SyncItems.restoringPins(agreed, spaces: ids, local: pins,
                                                localShared: Pins.shared(id), folders: folders, keepsOwnTitles: true,
                                                entries: entries)
            Pins.adopt(saved.pins, in: ids, shared: saved.shared, profile: id)
            Pins.write()
        }
        if Disk.drain(since: mark) {
            if spacesLost { Backups.Recovery.spaces.finish(id) }
            if pinsLost { Backups.Recovery.pins.finish(id) }
            if foldersLost { Backups.Recovery.folders.finish(id) }
        }
        return spaces
    }

    func owns(_ key: String, _ text: String) -> Bool {
        if SyncItems.appearanceSpace(key) != nil { return agreedLooks.contains(key) && SyncItems.understood(key, text) }
        if SyncItems.isPinFolderItem(key) { return folderStep.owns(key, text) }
        if key.hasPrefix("pin:") || key.hasPrefix("order:pins:") || key.hasPrefix("title:pin:") {
            return folderStep.ownsPin(key, text)
        }
        return SyncItems.understood(key, text) || history.understands(key)
    }

    func apply(_ live: [String: String]) {
        if !folderStep.inStep { tookIn = true }
        Sync.apply(live, to: profile, foldersOwned: folderStep.inStep)
        history.applySynced(live)
    }

    /// The pass is over and this Mac holds what every device agreed. Its
    /// folders out of step, they are taken in now, its own kept beside them:
    /// the engine gives a scope only what changed, and an Eden from before
    /// carried the folders without that being news. Only the folders, and
    /// which a row is in: anything else made here since the pass began, an
    /// edit not yet sent, stays. Then, on disk, the fingerprint of what was
    /// agreed is kept, and this Mac speaks for them.
    func settled(_ live: [String: String]) {
        if !folderStep.inStep, !tookIn {
            let mark = Disk.mark()
            Sync.takeInFolders(live, to: profile)
            Pins.write()
            guard Disk.drain(since: mark) else { return }
        }
        let fingerprint = PinFolderSync.digest(live), key = Sync.foldersKey(profile.id)
        if Store.settings.string(forKey: key) != fingerprint { Store.settings.set(fingerprint, forKey: key) }
    }

    func persist() {
        history.flush()
        Disk.drain()
    }
}

/// History › Tabs on Other Devices: each device with tabs open, newest
/// first, a submenu of its tabs — under the spaces they are open in, while
/// spaces are on, and those in a tab group there in a submenu of the
/// group's, which can open them all here as a tab group. Choosing one
/// brings it here: to its tab if it is open here already, else in its own
/// space, as far down as it was read. Nothing while sync is off or no other
/// device has any.
struct OtherTabsMenu: View {
    @ObservedObject private var sync = Sync.shared
    let browser: Browser

    var body: some View {
        if sync.elsewhere.contains(where: \.hasTabs) {
            Section("Tabs on Other Devices") {
                ForEach(sync.elsewhere.filter(\.hasTabs), id: \.device) { device in
                    Menu(device.name) {
                        ForEach(Array(groups(device).enumerated()), id: \.offset) { _, group in
                            if let title = group.title {
                                Section(title) { sections(group.pages, of: device) }
                            } else {
                                sections(group.pages, of: device)
                            }
                        }
                    }
                }
            }
        }
    }

    /// A device's first pages under this window's spaces (Browser.spaceGroups).
    private func groups(_ device: DeviceTabs) -> [(title: String?, pages: [DeviceTabs.Page])] {
        browser.spaceGroups(Array(device.tabs.prefix(60)))
    }

    /// Pages by the tab groups they are in on the device (Elsewhere.byGroup),
    /// each group a submenu in its place among them.
    @ViewBuilder private func sections(_ pages: [DeviceTabs.Page], of device: DeviceTabs) -> some View {
        ForEach(Elsewhere.byGroup(pages, groups: device.groups), id: \.id) { section in
            if let group = section.group {
                Menu(group.title) {
                    self.pages(section.pages, of: device)
                    // Groups off here, it couldn't be one. All of the group's
                    // pages, not only those among the first the menu lists.
                    if browser.prefs.usesTabGroups {
                        Divider()
                        Button("Open All in Tab Group") {
                            browser.openInTabGroup(device.tabs.filter { $0.group == group.id }, as: group, from: device.name)
                        }
                    }
                }
            } else {
                self.pages(section.pages, of: device)
            }
        }
    }

    @ViewBuilder private func pages(_ pages: [DeviceTabs.Page], of device: DeviceTabs) -> some View {
        ForEach(Array(pages.enumerated()), id: \.offset) { _, page in
            if let url = URL(string: page.url) {
                line(page, url: url, of: device)
            }
        }
    }

    /// A page, brought here when chosen; with ⌥ held, the line turns into
    /// closing it on its device instead, as the cross on its row in the
    /// column does (Sync.askToClose), in the way a Mac menu offers the other
    /// half of a pair.
    @ViewBuilder private func line(_ page: DeviceTabs.Page, url: URL, of device: DeviceTabs) -> some View {
        let title = page.title.isEmpty ? Address.pretty(url) : page.title
        let open = Button {
            browser.open(Elsewhere.Offer(device: device, page: page))
        } label: {
            MenuLine(title: title, url: url)
        }
        if #available(macOS 15.0, *) {
            open.modifierKeyAlternate(.option) {
                Button("Close “\(title)” on \(device.name)") { Sync.shared.askToClose(page, on: device.device) }
            }
        } else {
            open
        }
    }
}
