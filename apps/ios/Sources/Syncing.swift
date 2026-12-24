import Combine
import EdenCore
import Observation
import UIKit
import os

// Sync with your other devices through iCloud: Eden on your Macs, iPhone and
// iPad, in your own private CloudKit database. The engine is EdenCore's
// (CloudSync over Apple's CKSyncEngine, shared with the Mac app; see its
// Sync.swift); this is the iPhone and iPad's side of it. On unless turned
// off in Settings. Never in a test run (EDEN_PROBE): its iCloud is not its
// to change.
//
// What this device syncs, in the scopes the Mac uses:
//   "app" (AppScope): the search engine, custom search address, search
//     suggestions switch, blocker and spaces switch, as
//     the Mac's own settings items; and this device's open tabs, one item
//     written by it alone (DeviceTabs) — never a private tab.
//   "profile-<id>" (ProfileScope): the bookmarks, as the same tree
//     the Mac keeps, history, and the profile's spaces, pins and the folders
//     of pinned rows.
// What it doesn't keep — the Mac's other settings, unknown profiles — it
// carries along untouched: only what this device owns can be found missing
// here and deleted everywhere.
//
// An Eden from before spaces carried the Mac's spaces, pins and their
// settings without keeping them. The first time this one syncs, each scope
// takes them over (SyncOwnership): this device's lists are first made what
// every device last agreed — what was made here since kept with them, a
// setting never chosen here taken as agreed — and only then does it speak
// for them. Otherwise its empty lists, and its defaults, would read as
// everything deleted and every choice undone, on every device.
//
// When: CKSyncEngine sends and fetches on its own schedule (with a push
// from iCloud when another device saves). Eden adds a capture a moment
// after a tab, a bookmark, a visit or a setting that syncs changes, and a
// fetch when it comes forward and every five minutes while it is in front.

@Observable
final class Syncing {
    private(set) var setupKnown = false

    /// Where sync is, for Settings.
    private(set) var status: CloudSync.Status = .idle
    private(set) var historyDevices: [HistoryDevice] = []
    /// Your other devices' open tabs, newest first.
    private(set) var otherTabs: [DeviceTabs] = []

    @ObservationIgnored private unowned let browser: Browser
    @ObservationIgnored private var cloud: CloudSync?
    @ObservationIgnored private var refreshPicture = false

    func picturePreferenceChanged() {
        refreshPicture = true
        if !browser.settings.phone.sharePictures { shareFront(nil, closed: nil) }
        cloud?.tabSelectionChanged()
    }

    func picture(for key: ContinuePicture) async -> Data? {
        guard browser.settings.phone.sharePictures else { return nil }
        return await cloud?.picture(for: key)
    }

    func keepClosed(_ page: DeviceTabs.Closed, store: UUID?, image: CGImage?) {
        guard browser.settings.phone.sharePictures else { return }
        cloud?.keepClosed(page, store: store, image: image)
    }

    fileprivate func shareFront(_ page: DeviceTabs.Page?, closed: [DeviceTabs.Closed]?) {
        guard browser.settings.phone.sharePictures else {
            cloud?.shareClosed([])
            cloud?.shareFront(nil) { nil }
            return
        }
        cloud?.shareClosed(closed)
        let force = refreshPicture
        refreshPicture = false
        cloud?.shareFront(page, force: force) { [weak browser] in
            guard let page, let tab = browser?.active, tab.id == page.tabID,
                  case .space(let space) = tab.owner, space == page.space else { return nil }
            return await tab.continuePicture(for: page.url)
        }
    }
    /// When Eden was last in use here, to the minute: what the other devices
    /// read to offer carrying on from this one (DeviceTabs.seen).
    @ObservationIgnored fileprivate var seen: Double?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var bag: Set<AnyCancellable> = []

    /// What sync does, for Console (subsystem com.subhajit.eden.beta,
    /// category Sync): never an item's contents.
    static let log = Logger(subsystem: "com.subhajit.eden.beta", category: "Sync")
    static let personal = "profile-" + Space.personalProfileID.uuidString

    /// This device's id in iCloud: made once, kept with the settings, and
    /// made again on an iPhone restored from another's backup (DeviceID).
    /// The id iOS gives Eden on this device isn't carried by a backup; it is
    /// nil only before the device is first unlocked, when the id kept stands.
    @ObservationIgnored let device: String = DeviceID.current(in: Store.settings,
                                                              hardware: UIDevice.current.identifierForVendor?.uuidString)

    init(browser: Browser) {
        self.browser = browser
    }

    var on: Bool { browser.settings.syncs }

    /// Whether this Eden may sync at all: never a test run's.
    static var possible: Bool { !Store.testing && CloudKitTransport.entitled }

    // MARK: - on and off

    /// At launch, whether to show the window or woken by a push without one:
    /// carries on if it is on.
    func start() {
        guard on, cloud == nil, Syncing.possible else { return }
        let made = CloudSync(transport: CloudKitTransport(), device: device,
                             store: SQLiteReplicaStore(url: Store.file("cloud.sqlite"),
                                                       formerReplica: Store.file("cloud-replica.json"),
                                                       formerBases: Store.file("cloud-sync.json")))
        made.changed = { [weak self] status in
            self?.status = status
            switch status {
            case .synced: Syncing.log.info("synced")
            case .problem(let problem):
                Syncing.log.error("sync failed: \(problem.sentence, privacy: .public)")
            default: break
            }
        }
        made.stoppedItself = { [weak self] problem in self?.stopped(by: problem) }
        cloud = made
        profilesChanged()
        browser.selectionChanged = { [weak self] in self?.cloud?.tabSelectionChanged() }
        browser.changed = { [weak self] in self?.cloud?.localChange() }
        browser.settings.changed = { [weak self] in self?.cloud?.localChange() }
        UIApplication.shared.registerForRemoteNotifications()
        Task { await made.start() }
        active(UIApplication.shared.applicationState == .active)
    }

    /// Only Personal publishes tabs. Each profile contributes its own
    /// spaces, pins, bookmarks and history under its stable identifier.
    func profilesChanged() {
        guard let cloud else { return }
        bag.removeAll()
        var scopes: [SyncScope] = [AppScope(syncing: self, browser: browser)]
        for owner in browser.siblings {
            scopes.append(ProfileScope(browser: owner))
            owner.library.changed = { [weak self] in self?.cloud?.localChange() }
            owner.pins.changed = { [weak self] in self?.cloud?.localChange() }
            owner.history.visitChanges.sink { [weak self] in self?.cloud?.localChange() }.store(in: &bag)
        }
        cloud.scopes = scopes
    }

    func turnOn() {
        browser.settings.syncs = true
        start()
    }

    /// Off: what this device kept about syncing is forgotten, so turning it
    /// on again joins afresh. What is on the device, and in iCloud for your
    /// other devices, stays.
    func turnOff() {
        browser.settings.syncs = false
        detach()
        // What it kept couldn't be deleted: said, rather than a clean stop.
        let forgotten = cloud?.stop(forgetting: true) ?? true
        cloud = nil
        status = forgotten ? .idle : .problem(.unwritable)
        clearOtherTabs()
        browser.bringBookmarks()
    }

    private func detach() {
        setupKnown = false
        timer?.invalidate()
        timer = nil
        bag.removeAll()
        browser.selectionChanged = nil
        browser.changed = nil
        browser.settings.changed = nil
        for owner in browser.siblings {
            owner.library.changed = nil
            owner.pins.changed = nil
        }
    }

    /// Eden's data deleted from iCloud: the switch turns off, and Settings says why.
    private func stopped(by problem: CloudProblem) {
        browser.settings.syncs = false
        detach()
        cloud = nil
        clearOtherTabs()
        status = .problem(problem)
    }

    /// The app came forward or went back: a fetch on coming forward, and one
    /// every five minutes while in front.
    func active(_ now: Bool) {
        timer?.invalidate()
        timer = nil
        // Put down: when, said now, so another device can offer to carry on.
        if !now, cloud != nil {
            refreshPicture = true
            seen = Syncing.minute(Date().timeIntervalSince1970)
            cloud?.localChange()
        }
        guard now, cloud != nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// What changed elsewhere, fetched now.
    func refresh() {
        guard let cloud else { return }
        Task { await cloud.refresh() }
    }

    /// iCloud's push said another device changed something.
    func pushArrived() async {
        Syncing.log.info("push arrived")
        await cloud?.refresh()
    }

    fileprivate static func minute(_ time: Double) -> Double { (time / 60).rounded(.down) * 60 }

    /// Keep the last list as it arrived. A pending request changes only the
    /// list on screen, never the timestamp we send back to that device.
    @ObservationIgnored private var heardTabs: [DeviceTabs] = []
    @ObservationIgnored private(set) var pendingOpens: [String: Set<String>] = [:]
    @ObservationIgnored private var heardAsks: [String: String] = [:]
    @ObservationIgnored fileprivate private(set) var outgoing: [String: String] = [:]
    @ObservationIgnored private var waiting: [Elsewhere.Asked] = []

    private func clearOtherTabs() {
        heardTabs = []
        pendingOpens = [:]
        heardAsks = [:]
        outgoing = [:]
        waiting = []
        historyDevices = []
        otherTabs = []
    }

    func showOtherTabs(_ tabs: [DeviceTabs]) {
        heardTabs = tabs
        let requests = heardAsks.merging(outgoing) { _, mine in mine }
        let pending = Elsewhere.pendingOpens(requests, on: tabs, now: Date().timeIntervalSince1970)
        if pendingOpens != pending { pendingOpens = pending }
        let standing = Set(heardAsks.keys).union(outgoing.keys)
        let result = Elsewhere.asAsked(tabs, asked: waiting, standing: standing, now: Date().timeIntervalSince1970)
        waiting = result.waiting
        if otherTabs != result.devices { otherTabs = result.devices }
    }

    fileprivate func received(_ live: [String: String]) {
        setupKnown = FirstRun.known(live)
        outgoing = outgoing.filter { live[$0.key] == nil }
        heardAsks = live.filter { SyncItems.isAsk($0.key) }
        answerAsks(in: live)
        let devices = HistoryDevice.registered(in: live, except: device)
        if devices != historyDevices { historyDevices = devices }
        showOtherTabs(SyncItems.otherTabs(live, except: device, now: Date().timeIntervalSince1970))
    }

    func send(_ tab: Tab, to device: DeviceTabs) {
        guard let owner = tab.browser, browser.siblings.contains(where: { $0 === owner }),
              case .space(let space) = tab.owner, owner.library.space(space) != nil,
              let url = Continuity.page(tab.url) else { return }
        let page = DeviceTabs.Page(url: url.absoluteString, title: tab.title, space: space,
                                   scroll: DeviceTabs.Page.scroll(tab.readFraction), reading: tab.isReading ? true : nil)
        request(page, on: device, opening: true)
    }

    func close(_ page: DeviceTabs.Page, on device: DeviceTabs) {
        request(page, on: device, opening: false)
    }

    private func request(_ page: DeviceTabs.Page, on device: DeviceTabs, opening: Bool) {
        guard let url = page.address else { return }
        let browser = browser.profiles?.current ?? browser
        let identity = History.identity(for: url)
        guard browser.settings.syncs, let target = heardTabs.first(where: { $0.device == device.device }) else {
            browser.announce("Device unavailable", symbol: "exclamationmark.triangle")
            return
        }
        // A menu can stay up through a refresh. Send to the current device,
        // but never close a page that has since disappeared from its list.
        guard opening || otherTabs.first(where: { $0.device == target.device })?.tabs.contains(where: {
            $0.tabID == page.tabID && $0.space == page.space && $0.url == page.url
        }) == true else {
            browser.announce("Tab no longer listed", symbol: "exclamationmark.triangle")
            return
        }
        if !opening && page.tabID == nil {
            browser.announce("Update Eden on the other device to close this tab")
            return
        }
        if opening {
            if pendingOpens[target.device]?.contains(identity) == true { return }
            if otherTabs.first(where: { $0.device == target.device })?.tabs.contains(where: {
                $0.address.map(History.identity(for:)) == identity
            }) == true {
                browser.announce("Already open on \(target.name)", symbol: target.kind.symbol)
                return
            }
        }
        let known = heardAsks.merging(outgoing) { _, mine in mine }
        let at = SyncItems.askTime(for: identity, of: target.device, among: known, now: Date().timeIntervalSince1970)
        let item = opening ? SyncItems.ask(open: page, on: target.device, now: at, seen: target.at)
                           : SyncItems.ask(close: page, on: target.device, now: at, seen: target.at)
        guard let key = item.keys.first else { return }
        outgoing.merge(item) { _, new in new }
        waiting.append(Elsewhere.Asked(device: target.device, page: identity, at: at, key: key,
                                       opening: opening ? page : nil, closing: opening ? nil : page))
        showOtherTabs(heardTabs)
        cloud?.sendTabChanges()
    }

    /// Asks of this device done, by key: its snapshot leaves them out, and
    /// they go everywhere (SyncItems.standingAsks).
    @ObservationIgnored private(set) var answered: Set<String> = []
    /// Asks of this device being done now, not taken up twice meanwhile.
    @ObservationIgnored private var answering: Set<String> = []
    /// Asks of this device whose tabs didn't reach disk, waiting to be tried
    /// again.
    @ObservationIgnored private var retries = AskRetries()
    /// When this device last did an ask about each of its pages: a late ask
    /// made before that is answered without being done, and this device's
    /// tabs are stamped afresh after each (#13).
    @ObservationIgnored private(set) var answeredPages = AnsweredPages.read()

    /// What another device asked of this one, from its list of this
    /// device's tabs: pages closed, as the cross on a card closes them
    /// (the Mac's Sync.askToClose), and pages opened, behind the one in
    /// front (Sync.askToOpen); for each page only its newest ask, the older
    /// ones answered with it (SyncItems.dueAsks). Done after the pass; each
    /// ask counts as done — and goes everywhere at the next pass — only
    /// once its tabs have changed and are on disk (SyncItems.answer), so a
    /// quit or a crash in between leaves it to be done at the next launch.
    func answerAsks(in live: [String: String]) {
        let now = Date().timeIntervalSince1970
        let standing = Set(live.keys.filter(SyncItems.isAsk))
        answered.formIntersection(standing)
        retries.keep(standing)
        let due = SyncItems.dueAsks(live, on: device, now: now, answered: answered, answering: answering,
                                    pages: answeredPages, ready: { self.retries.ready($0, now: now) })
        guard !due.isEmpty else { return }
        Syncing.log.notice("asks due: \(due.closing.count, privacy: .public) to close, \(due.opening.count, privacy: .public) to open, \(due.overtaken.count, privacy: .public) overtaken, \(due.outdated.count, privacy: .public) out of date")
        let keys = due.keys
        answering.formUnion(keys)
        let sent = due.pagesToOpen
        let doneAbout = due.pagesDone(keys)
        DispatchQueue.main.async { [weak self, browser] in
            let candidates = due.closing.isEmpty ? [] : browser.ordinaryTabs.compactMap { tab -> DeviceTabs.Page? in
                guard case .space(let space) = tab.owner, let url = Continuity.page(tab.url),
                      !PinDef.atHome(browser.pinDef(of: tab)?.homeURL, showing: url) else { return nil }
                return DeviceTabs.Page(url: url.absoluteString, title: tab.title, space: space, tabID: tab.id)
            }
            let ids = due.tabsToClose(in: candidates)
            let asked = browser.ordinaryTabs.filter { ids.contains($0.id) }
            let landed = SyncItems.answer({
                browser.closeWithUndo(asked, remotely: true)
                for page in sent { browser.openSent(page) }
            }, rewrite: browser.saveAgain)
            guard let self else { return }
            self.answering.subtract(keys)
            guard landed else {
                let wait = self.retries.failed(keys, now: Date().timeIntervalSince1970)
                Syncing.log.notice("asks' tabs didn't reach disk, tried again in \(Int(wait), privacy: .public)s: \(SyncItems.askLabels(keys), privacy: .public)")
                return
            }
            // What was done, on disk before the asks go, or a late one could
            // undo it after a relaunch (AnsweredPages).
            guard self.keepDoings(doneAbout) else {
                let wait = self.retries.failed(keys, now: Date().timeIntervalSince1970)
                Syncing.log.notice("asks' doings didn't reach disk, tried again in \(Int(wait), privacy: .public)s: \(SyncItems.askLabels(keys), privacy: .public)")
                return
            }
            Syncing.log.notice("asks answered, tabs on disk: \(SyncItems.askLabels(keys), privacy: .public)")
            self.retries.forget(keys)
            self.answered.formUnion(keys)
            self.cloud?.sendTabChanges()
        }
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

    /// This device's tabs' stamp (AnsweredPages.stamp).
    func stampTabs(kept: Double?, published: Double?, now: Double) -> Double {
        answeredPages.stamp(kept: kept, published: published, now: now)
    }

    // MARK: - for Settings

    /// Whether sync stopped, or can't run, with something to say.
    var hasProblem: Bool {
        if case .problem = status { return true }
        return false
    }

    var summary: String {
        switch status {
        case .idle: return on ? "Starting\u{2026}" : "Off"
        case .syncing: return "Syncing\u{2026}"
        case .synced(let when):
            return "Synced " + RelativeDateTimeFormatter().localizedString(for: when, relativeTo: Date())
        case .problem(let problem): return problem.sentence
        }
    }
}

/// When a scope began speaking for what an Eden from before spaces carried:
/// the version it took over, kept per scope (Settings.ownership).
enum SyncOwnership {
    static let version = 1
}

extension DeviceTabs.Kind {
    /// This device. An iPad is one however narrow its window, so this never
    /// goes by the layout.
    static var here: Self { UIDevice.current.userInterfaceIdiom == .pad ? .ipad : .iphone }
}

/// The settings that sync, and every device's open tabs: only this device's
/// own are its to change or delete.
final class AppScope: SyncScope {
    let name = "app"
    var isReady: Bool { true }
    private unowned let syncing: Syncing
    private unowned let browser: Browser
    /// The tabs last offered (see `openTabs`).
    private var offered: DeviceTabs?
    private var own: String { SyncItems.tabsKey(syncing.device) }

    init(syncing: Syncing, browser: Browser) {
        self.syncing = syncing
        self.browser = browser
    }

    /// Whether it speaks for the spaces and pins settings yet.
    private var owned: Bool { browser.settings.ownership(of: name) >= SyncOwnership.version }

    func snapshot(agreed: [String: String]) -> [String: String] {
        if !owned { takeOwnership(of: agreed) }
        browser.settings.adoptSearchSettings(from: agreed)
        var items = browser.settings.syncItems
        // A newer build may use a format this one cannot apply. An old
        // local list would otherwise look like a new edit on every capture.
        if let text = agreed[Settings.keywordItem], Settings.shortcuts(text) == nil {
            items[Settings.keywordItem] = nil
        }
        FirstRun.record(finished: Store.settings.bool(forKey: FirstRun.seen), agreed: agreed, in: &items)
        if !owned { for key in Settings.spaceSettings { items[key] = nil } }
        let tabs = openTabs(agreed: agreed[own])
        syncing.shareFront(tabs.frontPage, closed: tabs.closed)
        items.merge(SyncItems.tabs(tabs)) { mine, _ in mine }
        items.merge(syncing.outgoing) { mine, _ in mine }
        // What other devices asked of this one and it hasn't done yet.
        items.merge(SyncItems.standingAsks(agreed, of: syncing.device, answered: syncing.answered,
                                           now: Date().timeIntervalSince1970)) { mine, _ in mine }
        let leaving = SyncItems.answeredAsks(agreed, of: syncing.device, answered: syncing.answered)
        if !leaving.isEmpty {
            Syncing.log.notice("asks left out as answered: \(SyncItems.askLabels(leaving), privacy: .public)")
        }
        return items
    }

    /// The spaces and pins settings taken over: each never chosen here is
    /// what every device agreed; one chosen here stays this device's choice.
    private func takeOwnership(of agreed: [String: String]) {
        let settings = browser.settings
        let taken = agreed.filter { Settings.spaceSettings.contains($0.key) && settings.untouched($0.key) }
        if !taken.isEmpty { apply(taken) }
        settings.setOwnership(SyncOwnership.version, of: name)
    }

    func owns(_ key: String, _ text: String) -> Bool {
        guard key != own else { return true }
        // Asks of this device, to close a page or open one: never written
        // here, deleted everywhere once acted on.
        if SyncItems.asks(key, of: syncing.device) { return true }
        if key == Settings.keywordItem { return Settings.shortcuts(text) != nil }
        if key == Settings.suggestionItem { return SyncMerge.value(Bool.self, text) != nil }
        guard Settings.synced.contains(key) else { return false }
        return owned || !Settings.spaceSettings.contains(key)
    }

    func apply(_ live: [String: String]) {
        let settings = browser.settings
        let blocked = settings.blocks, spaces = settings.usesSpaces
        settings.applySynced(live)
        if settings.blocks != blocked { browser.applyBlocking() }
        if settings.usesSpaces != spaces {
            browser.spacesPreferenceChanged()
        }
    }

    func settled(_ live: [String: String]) {
        syncing.received(live)
    }

    /// The settings are written as they are set.
    func persist() {}

    /// This device's open tabs as its other devices see them: each page with
    /// its space, how far down it is read and whether as an article; the one
    /// in front; when Eden was last in use here; and what was closed a
    /// moment ago. Stamped afresh only when that changed, or once a day so
    /// they aren't taken for a device gone quiet: otherwise every capture
    /// would make an edit. Asked twice running, the answer is the same.
    private func openTabs(agreed: String?) -> DeviceTabs {
        var listed: [String: Int] = [:]
        var front: Int?
        var pages: [DeviceTabs.Page] = []
        for tab in browser.ordinaryTabs {
            guard let url = Continuity.page(tab.url), case .space(let space) = tab.owner else { continue }
            // A pin at its home is the pin, which every device has already;
            // gone on to another page, it is that page.
            if PinDef.atHome(browser.pinDef(of: tab)?.homeURL, showing: url) { continue }
            let title = tab.pin == nil ? tab.displayTitle : tab.title
            let page = DeviceTabs.Page(url: url.absoluteString, title: title, space: space,
                                       scroll: DeviceTabs.Page.scroll(tab.readFraction), reading: tab.isReading ? true : nil,
                                       group: tab.group?.id, tabID: tab.id)
            let inFront = tab.id == browser.frontForSync && (browser.profiles?.current ?? browser) === browser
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
        let now = Date().timeIntervalSince1970
        if UIApplication.shared.applicationState == .active { syncing.seen = Syncing.minute(now) }
        let closed = DeviceTabs.recent(browser.recentlyClosed, now: now)
        let grouped = DeviceTabs.grouping(pages, in: browser.ordinaryTabs.compactMap(\.group))
        var mine = DeviceTabs(device: syncing.device, name: UIDevice.current.name, kind: .here,
                              tabs: grouped.tabs, at: now, front: front, seen: syncing.seen,
                              closed: closed.isEmpty ? nil : closed, groups: grouped.groups)
        let published = agreed.flatMap { SyncMerge.value(DeviceTabs.self, $0) }
        let kept = [published, offered].compactMap { $0 }
            .first { $0.says(mine) && now - $0.at < 24 * 60 * 60 }?.at
        // Afresh after an ask done since, even one that changed nothing, and
        // always later than any before: whoever sees them has seen it done
        // (AnsweredPages).
        mine.at = syncing.stampTabs(kept: kept, published: published?.at, now: now)
        offered = mine
        return mine
    }
}

/// A profile's bookmarks, as the Mac's tree, history, and its
/// spaces and pins.
final class ProfileScope: SyncScope {
    let name: String
    private unowned let browser: Browser
    /// The spaces whose pins it speaks for: those it has, and those every
    /// device last agreed on — so a space deleted here takes its pins with
    /// it everywhere. Set at each snapshot, which comes before what it owns
    /// is asked.
    private var spokenFor: Set<String> = []
    /// A gradient can arrive before its space. Until both have arrived,
    /// its absence from the local list must not delete it.
    private var agreedLooks = Set<String>()

    init(browser: Browser) {
        name = "profile-" + browser.library.profile.id.uuidString
        self.browser = browser
    }

    /// A history still reading its file would look empty, and what the
    /// other devices have would then look deleted here.
    var isReady: Bool { browser.history.isLoaded }

    /// Whether it speaks for the spaces and pins: taken over, and their
    /// files read. One that wouldn't read is taken over again from what
    /// every device agreed, never taken for nothing.
    private var owned: Bool {
        browser.settings.ownership(of: name) >= SyncOwnership.version
            && !browser.library.damaged && !browser.pins.damaged
    }

    /// Whether this device's folders are those it last took in, and so
    /// whether it speaks for them (PinFolderSync): worked out as each pass
    /// begins, from what was agreed and the fingerprint kept.
    private var folderStep = PinFolderSync(agreed: [:], kept: nil)
    /// Out of step, the folders were taken in this pass, with what else it
    /// was given (apply), so the pass's end needn't take them in again.
    private var tookIn = false

    func snapshot(agreed: [String: String]) -> [String: String] {
        snapshot(agreed: agreed, entries: [:])
    }

    func snapshot(agreed: [String: String], entries: [String: SyncEntry]) -> [String: String] {
        folderStep = PinFolderSync(agreed: agreed, kept: browser.settings.foldersFingerprint(of: name))
        tookIn = false
        if !owned { takeOwnership(of: agreed, entries: entries) }
        let agreedSpaces = agreed.keys.compactMap { key in key.hasPrefix("space:") ? String(key.dropFirst(6)) : nil }
        spokenFor = Set(browser.library.spaces.map(\.id.uuidString)).union(agreedSpaces)
        var items = SyncItems.bookmarks(browser.bookmarks.roots)
        items.merge(browser.history.syncItems()) { mine, _ in mine }
        guard owned else { return items }
        agreedLooks = Set(agreed.keys.filter { key in
            guard let id = SyncItems.appearanceSpace(key), let text = agreed[SyncItems.spaceKey(id)] else { return false }
            return SyncMerge.value(SyncedSpace.self, text) != nil
        })
        browser.library.adoptLooks(agreed)
        let spaces = browser.library.spaces
        items.merge(SyncItems.spaces(spaces, base: agreed)) { mine, _ in mine }
        let bySpace = Dictionary(uniqueKeysWithValues: spaces.map { ($0.id, browser.pins.catalog.pins(of: $0.id)) })
        items.merge(SyncItems.pins(bySpace: bySpace, shared: browser.pins.shared, base: agreed)) { mine, _ in mine }
        let folders = Dictionary(uniqueKeysWithValues: spaces.map { ($0.id, browser.pins.folders(in: $0.id)) })
        items.merge(SyncItems.pinFolders(folders)) { mine, _ in mine }
        BookmarkPins.record(browser.broughtBookmarks, in: &items)
        return folderStep.snapshot(items, agreed: agreed)
    }

    /// The spaces and pins taken over: made what every device agreed, with
    /// whatever was made here since kept after them. Marked done only once
    /// it is all on disk, so a write that fails is tried again.
    private func takeOwnership(of agreed: [String: String], entries: [String: SyncEntry]) {
        let mark = Disk.mark()
        let library = browser.library, pins = browser.pins
        adoptSpaces(SyncItems.restoringSpaces(agreed, local: library.spaces,
                                              profile: library.profile.id, home: library.profile.home,
                                              entries: library.damaged ? entries : [:]))

        let ids = library.spaces.map(\.id)
        let before = (bySpace: pins.catalog.bySpace, shared: pins.shared)
        let taken = SyncItems.restoringPins(agreed, spaces: ids, local: before.bySpace,
                                            localShared: before.shared, folders: pins.folders,
                                            entries: pins.damaged ? entries : [:])
        // Folders first, so rows find theirs.
        pins.adoptFolders(taken.folders, in: ids)
        pins.adopt(taken.pins, in: ids, shared: taken.shared)
        browser.pinsMerged(SyncItems.handedOver(before: before.bySpace, beforeShared: before.shared,
                                                after: taken.pins, afterShared: taken.shared))
        browser.pinsChanged()
        // Both written now, changed or not: a write that failed last time,
        // with nothing changed since, must still be known to have landed.
        library.save()
        pins.save()
        guard Disk.drain(since: mark) else { return }
        library.recovered()
        pins.recovered()
        browser.settings.setOwnership(SyncOwnership.version, of: name)
    }

    func owns(_ key: String, _ text: String) -> Bool {
        if key.hasPrefix("bm:") || key.hasPrefix("kids:") { return SyncItems.understood(key, text) }
        if browser.history.understands(key) { return true }
        if SyncItems.appearanceSpace(key) != nil {
            return owned && agreedLooks.contains(key) && SyncItems.understood(key, text)
        }
        if SyncItems.isPinFolderItem(key), !folderStep.owns(key, text) { return false }
        return owned && ownsSpaceOrPin(key, text)
    }

    /// The pass is over and this device holds what every device agreed. Its
    /// folders out of step, they are taken in now, its own kept beside them:
    /// the engine gives a scope only what changed, and an Eden from before
    /// carried the folders without that being news. Only the folders, and
    /// which a row is in: anything else made here since the pass began, an
    /// edit not yet sent, stays. Then, on disk, the fingerprint of what was
    /// agreed is kept, and this device speaks for them.
    func settled(_ live: [String: String]) {
        guard owned else { return }
        // Given what changed this pass, it took that in with its own kept
        // already (apply); otherwise it takes it in now.
        if !folderStep.inStep, !tookIn {
            let mark = Disk.mark()
            let pins = browser.pins, ids = browser.library.spaces.map(\.id)
            let taken = SyncItems.takeInFolders(live, spaces: ids, local: pins.folders, localPins: pins.catalog.bySpace)
            pins.adoptFolders(taken.folders, in: ids)
            pins.adopt(taken.pins, in: ids, shared: pins.shared)
            pins.save()
            guard Disk.drain(since: mark) else { return }
        }
        let fingerprint = PinFolderSync.digest(live)
        if browser.settings.foldersFingerprint(of: name) != fingerprint {
            browser.settings.setFoldersFingerprint(fingerprint, of: name)
        }
    }

    func settled(_ live: [String: String], entries: [String: SyncEntry]) {
        settled(live)
        guard owned, browser.settings.foldersFingerprint(of: name) == PinFolderSync.digest(live) else { return }
        let recorded = BookmarkPins.recorded(in: live)
        if !recorded.isSubset(of: browser.broughtBookmarks) {
            browser.broughtBookmarks.formUnion(recorded)
        }
        browser.bringBookmarks(entries: entries)
    }

    /// This profile's spaces and pins, as this build reads them: a space, their
    /// order, and a pin, its title and each list's order — of a space it
    /// speaks for, or the shared ones. Anything else is carried.
    private func ownsSpaceOrPin(_ key: String, _ text: String) -> Bool {
        let parts = key.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        func list(_ space: String) -> Bool { space == SyncItems.sharedSpace || spokenFor.contains(space) }
        switch (parts.first, parts.count) {
        case ("space", 2):
            return UUID(uuidString: parts[1]) != nil && SyncMerge.value(SyncedSpace.self, text) != nil
        case ("order", 2) where key == SyncItems.spacesOrder:
            return SyncMerge.value([String].self, text) != nil
        case ("order", 3) where parts[1] == "pins":
            return list(parts[2]) && SyncMerge.value([String].self, text) != nil
        case ("pin", 3):
            return list(parts[1]) && UUID(uuidString: parts[2]) != nil && SyncMerge.value(SyncedPin.self, text) != nil
        case ("title", 3) where parts[1] == "pin":
            return UUID(uuidString: parts[2]) != nil && SyncMerge.value(String.self, text) != nil
        case ("folder", 3), ("folderorder", 2):
            // Folders are a space's own: only a space's it speaks for.
            return spokenFor.contains(parts[1])
        case ("infolder", 2):
            // Spoken for, or not, by PinFolderSync alone.
            return true
        default:
            return false
        }
    }

    /// A recovered file can bring back a space we already know is gone.
    /// Close its pages before dropping it from the list, as for a live edit.
    private func adoptSpaces(_ spaces: [Space]) {
        let library = browser.library
        for gone in library.spaces where !spaces.contains(where: { $0.id == gone.id }) {
            browser.spaceDeletedElsewhere(gone)
        }
        library.adopt(spaces)
    }

    func apply(_ live: [String: String]) {
        browser.bookmarks.adopt(SyncItems.applyBookmarks(live))
        browser.history.applySynced(live)
        guard owned else { return }
        // The spaces first — one deleted elsewhere goes as one deleted here
        // does — then the pins of those left, then the tabs to match.
        let library = browser.library
        let spaces = SyncItems.applySpaces(live, to: library.spaces, profile: library.profile.id, home: library.profile.home)
        adoptSpaces(spaces)
        let ids = library.spaces.map(\.id)
        let before = (bySpace: browser.pins.catalog.bySpace, shared: browser.pins.shared)
        let pins = SyncItems.applyPins(live, spaces: ids, local: before.bySpace, localShared: before.shared)
        var folders = SyncItems.applyPinFolders(live, spaces: ids, local: browser.pins.folders)
        var bySpace = pins.bySpace
        if !folderStep.inStep {
            tookIn = true
            (folders, bySpace) = SyncItems.keepingOwnFolders(given: folders, pins: bySpace, local: browser.pins.folders,
                                                             localPins: before.bySpace)
        }
        // The folders before the pins, so the rows find theirs.
        browser.pins.adoptFolders(folders, in: ids)
        browser.pins.adopt(bySpace, in: ids, shared: pins.shared)
        // Whichever device merged two pins of a page first, this one's tab
        // of the one given up carries on as the one kept.
        browser.pinsMerged(SyncItems.handedOver(before: before.bySpace, beforeShared: before.shared,
                                                after: bySpace, afterShared: pins.shared))
        browser.pinsChanged()
    }

    func persist() {
        browser.history.flush()
        Disk.drain()
    }
}

/// Sync started as the app launches, whether to show its window or, woken
/// by iCloud's silent push in the background, without one; and that push
/// answered with a fetch, the system told once it is done (Syncing).
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Set by the app as it makes its browser, before launching finishes.
    static weak var browser: Browser?
    static var syncing: Syncing?

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let shortcut = options.shortcutItem {
            Self.browser?.homeAction = HomeAction(rawValue: shortcut.type)
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = BrowserScene.self
        return configuration
    }

    func application(_ application: UIApplication,
                     willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        EdenApp.keepSessions(application)
        return true
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.shortcutItems = HomeAction.allCases.map(\.item)
        AppDelegate.syncing?.start()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Syncing.log.info("registered for pushes (\(deviceToken.count, privacy: .public)-byte token)")
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Syncing.log.error("couldn't register for pushes: \(error.localizedDescription, privacy: .public)")
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async
        -> UIBackgroundFetchResult {
        guard let syncing = AppDelegate.syncing, syncing.on else { return .noData }
        syncing.start()
        await syncing.pushArrived()
        return .newData
    }
}
