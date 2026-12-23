import EdenCore
import SwiftUI
import WebKit

// Eden for iPhone and iPad: tabs and one field for addresses and searches,
// private tabs, the Mac's blocker, pins and history, Handoff with your
// other devices, and sync with them through iCloud (Syncing). Built on EdenCore, which it shares
// with the Mac app (packages/).

@main
struct EdenApp: App {
    @State private var profiles: Profiles
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    init() {
        EdenApp.startFreshIfAsked()
        // The native thumb stays white even when the track turns light
        // in Dark Mode. Draw it in the same contrast as the Mac switch.
        UISwitch.appearance().thumbTintColor = UIColor(Tokens.Palette.ground)
        let settings = Settings()
        Shield.shared.enabled = settings.blocks
        Shield.shared.compile()
        CustomFilters.shared.start()
        let made = Browser(history: History(), bookmarks: BookmarkStore(), settings: settings)
        made.sync = Syncing(browser: made)
        #if DEBUG
        if Store.testing, let count = Int(ProcessInfo.processInfo.environment["EDEN_HISTORY_DAYS"] ?? ""), count > 0 {
            let today = Calendar.current.startOfDay(for: Date())
            for day in 1...count {
                guard let date = Calendar.current.date(byAdding: .day, value: -day, to: today) else { continue }
                for (index, title) in ["Field Notes", "Reading List", "Weekly Review"].enumerated() {
                    guard let url = URL(string: "https://example.org/\(day)/\(index)") else { continue }
                    made.history.take(url, title: title, count: 1, last: date.addingTimeInterval(Double(index + 9) * 3600))
                }
            }
        }
        // UI tests use snapshots in their own store, without contacting iCloud.
        if Store.testing, let json = ProcessInfo.processInfo.environment["EDEN_REMOTE_TABS"],
           var devices = try? JSONDecoder().decode([DeviceTabs].self, from: Data(json.utf8)) {
            settings.usesSpaces = true
            let personal = made.spaceID
            let work = made.library.add(named: "Work", icon: "briefcase", colour: 0, sharesSignIns: true)
            for i in devices.indices {
                for j in devices[i].tabs.indices {
                    devices[i].tabs[j].tabID = UUID()
                    devices[i].tabs[j].space = j < 3 ? personal : work.id
                }
            }
            made.sync?.showOtherTabs(devices)
            if let base = ProcessInfo.processInfo.environment["EDEN_DECK_PINS"], let root = URL(string: base) {
                let names = ["Field Notes", "Drive", "Mail", "Calendar", "Videos", "Code", "Notes", "Shop"]
                for (i, name) in names.enumerated() {
                    let page = i == 0 ? "garden.html" : i == 1 ? "coast.html" : "page-one.html"
                    let url = root.appendingPathComponent(page).appending(queryItems: [URLQueryItem(name: "pin", value: String(i))])
                    let tab = made.backgroundTab(url: url, title: name, in: personal)
                    made.pin(tab, listed: i < 2)
                    made.editPin(tab) { $0.name = name; $0.letter = String(name.prefix(1)) }
                    if i == 0 { made.newFolder(holding: tab, named: "Personal Projects") }
                }
            }
        }
        #endif
        let profiles = Profiles(personal: made)
        AppDelegate.browser = profiles.current
        AppDelegate.syncing = made.sync
        // With sync, wait for the pins and deletions from other devices.
        if !(settings.syncs && Syncing.possible) { made.bringBookmarks() }
        _profiles = State(initialValue: profiles)
        // Pictures of pages not seen for a month (PagePictures).
        PagePictures.shared.prune()
        RemotePictures.saved.prune()
        RemotePictures.saved.trim()
        // What a write cut short by the last run left (Disk.sweep).
        Disk.sweep()
    }

    var body: some Scene {
        WindowGroup {
            RootView(browser: profiles.current).id(profiles.current.library.profile.id)
        }
        .commands {
            if UIDevice.current.userInterfaceIdiom == .pad { BrowserCommands() }
        }
        .onChange(of: phase) { _, now in
            // Going to the background, the app may not come back: what was
            // asked to be written is written, and synced.
            if now == .background {
                DefaultBrowserOffer.shared.leave()
                for browser in profiles.browsers { browser.protectPrivateTabs() }
                SessionWrite().start(.shared)
                for browser in profiles.browsers { browser.flush() }
            }
            profiles.personal.sync?.active(now == .active)
            // In front, the phone is unlocked: whatever waited on it is read.
            if now == .active {
                DefaultBrowserOffer.shared.active(isDefault: try? UIApplication.shared.isDefault(.webBrowser))
                SessionCookies.shared.protectedData(open: UIApplication.shared.isProtectedDataAvailable)
                for browser in profiles.browsers { browser.expireInactiveTabs() }
                profiles.current.active?.resumeSessionChecks()
            }
        }
    }

    /// The sites' sessions kept from the last run, back in the store before
    /// its first page loads (SessionCookies); each space's own store as it is
    /// first made (WebsiteStores). Called as launching begins (AppDelegate),
    /// with UIKit's application in hand to say whether the phone's protected
    /// files and keychain are open: launched in the background before the
    /// first unlock, they wait for it. Watched first, then read, so a change
    /// between the two isn't missed.
    static func keepSessions(_ application: UIApplication) {
        let cookies = SessionCookies.shared
        let center = NotificationCenter.default
        for (name, open) in [(UIApplication.protectedDataDidBecomeAvailableNotification, true),
                             (UIApplication.protectedDataWillBecomeUnavailableNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { cookies.protectedData(open: open) }
            }
        }
        cookies.protectedData(open: application.isProtectedDataAvailable)
        cookies.keep(Tab.ordinaryStore, restoring: true)
    }

    /// A UI test's launch (EDEN_PROBE, a test world of its own, with
    /// EDEN_FRESH=1) starts with nothing: no tabs, bookmarks, history or
    /// settings from an earlier run. Never the world somebody uses.
    private static func startFreshIfAsked() {
        guard Store.testing, ProcessInfo.processInfo.environment["EDEN_FRESH"] == "1" else { return }
        // The stores the last run's spaces had, found before the settings
        // that name them go.
        let spaceStores = WebsiteStores.probeIdentifiers(in: Store.settings)
        try? FileManager.default.removeItem(at: Store.folder)
        if let suite = Store.settingsSuite { UserDefaults.standard.removePersistentDomain(forName: suite) }
        // The test world's own website stores, never WebKit's default one
        // (Tab.ordinaryStore): their cookies and site data gone before any
        // page of this run is made — TabContent shows none until it is done,
        // so a page typed, or handed over, waits for it.
        Clearing.shared.begin()
        let everything = WKWebsiteDataStore.allWebsiteDataTypes()
        Tab.ordinaryStore.removeData(ofTypes: everything, modifiedSince: .distantPast) {
            Clearing.shared.finish()
        }
        for identifier in spaceStores {
            Clearing.shared.begin()
            Task { @MainActor in
                try? await WKWebsiteDataStore.remove(forIdentifier: identifier)
                Clearing.shared.finish()
            }
        }
    }
}

/// WebKit can set a session cookie without notifying an identified store.
/// Read every kept store before suspension, even when no write is pending.
@MainActor
final class SessionWrite {
    private var task = UIBackgroundTaskIdentifier.invalid

    @discardableResult
    func start(_ cookies: SessionCookies) -> Task<Void, Never> {
        task = UIApplication.shared.beginBackgroundTask(withName: "Save site sessions") { self.finish() }
        return Task {
            await cookies.flush()
            finish()
        }
    }

    /// Expiration and the disk write can both finish the same background task.
    private func finish() {
        guard task != .invalid else { return }
        let old = task
        task = .invalid
        UIApplication.shared.endBackgroundTask(old)
    }
}

/// A UI test's fresh start clearing its website store (EdenApp): until it is
/// done, no page is made, so nothing loads with the last run's cookies.
@Observable
final class Clearing {
    static let shared = Clearing()
    private var waiting = 0
    var done: Bool { waiting == 0 }
    func begin() { waiting += 1 }
    func finish() { waiting = max(0, waiting - 1) }
}

/// The two kinds of page another device can hand over: the system's own,
/// from Safari or any browser, and Eden's, from Eden on the Mac. The Mac app
/// (apps/macos/Sources/Eden/Handoff.swift) uses the same two, and the same
/// rule for which pages may go (Continuity, in EdenCore).
enum Activity {
    static let web = NSUserActivityTypeBrowsingWeb
    /// From Info.plist (EDEN_ACTIVITY_BROWSING in Base.xcconfig), so it follows
    /// the bundle id.
    static let browsing = Bundle.main.object(forInfoDictionaryKey: "EdenActivityBrowsing") as? String
        ?? Continuity.browsing

    /// The page, when it may be taken or offered at all: the rule the Mac
    /// app uses too (Continuity, in EdenCore).
    static func web(_ address: URL?) -> URL? { Continuity.page(address) }
}

/// What the app offers your other devices: the page in front, when offering
/// is on and it is a page of the web, and its title, or nothing. A value, so
/// SwiftUI updates the activity whenever either part changes.
struct Offered: Hashable {
    let address: URL
    let title: String?
    /// How it is left here, for the device that takes it (Continuity.info).
    let info: [String: String]

    init?(showing: Bool, address: URL?, title: String, info: (URL) -> [String: String] = { _ in [:] }) {
        guard showing, let address = Activity.web(address) else { return nil }
        self.address = address
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = trimmed.isEmpty ? nil : trimmed
        self.info = info(address)
    }
}

/// The page in front, offered to your other devices as Eden's own activity
/// once Settings › Hand Off Pages is on — never a private tab — with how it
/// is left here: how far down it is read, whether as an article, its space.
/// Drawn nowhere; apart from the browser's views so that reading down a page
/// redraws nothing but this.
private struct HandoffOffer: View {
    let browser: Browser

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .userActivity(Activity.browsing, element: offered) { offered, activity in
                activity.webpageURL = offered.address
                activity.title = offered.title
                activity.userInfo = offered.info
                activity.isEligibleForHandoff = true
                activity.isEligibleForSearch = false
                activity.isEligibleForPublicIndexing = false
            }
    }

    private var offered: Offered? {
        guard let tab = browser.active, case .space(let space) = tab.owner else { return nil }
        let device = UIDevice.current.name
        return Offered(showing: browser.settings.handsOff, address: tab.url, title: tab.title) { _ in
            // A page on its way says only where it is going: how the one
            // before it was left isn't how this one is.
            tab.isLoading ? [:] : Continuity.info(scroll: tab.readStep, reading: tab.isReading, space: space,
                                                  device: device, kind: .here)
        }
    }
}

/// The browser, laid out for the width it has: the iPhone's bar at the
/// bottom, or the iPad's sidebar. Handoff is handled here for both.
struct RootView: View {
    @AppStorage(FirstRun.seen, store: Store.settings) private var welcomed = false
    let browser: Browser
    @Environment(\.horizontalSizeClass) private var width
    @State private var spaceEditor: SidebarEditor?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var needsWelcome: Bool {
        !welcomed && (!Store.testing || ProcessInfo.processInfo.environment["EDEN_WELCOME"] == "1")
    }

    var body: some View {
        Group {
            if browser.privateLocked {
                PrivateLock(browser: browser)
            } else {
                // First launch starts on the landscape. Presenting it as a
                // sheet first flashed the empty address bar underneath.
                ZStack {
                    if needsWelcome {
                        Welcome(browser: browser) { welcomed = true }
                            .transition(.move(edge: .bottom))
                            .zIndex(1)
                    } else {
                        pages.transition(.identity)
                    }
                }
                .animation(reduceMotion ? nil : Motion.flight, value: needsWelcome)
            }
        }
        .tint(Palette.ink)
        .preferredColorScheme(browser.settings.phone.theme.scheme)
        // Locking removes the form and its draft. Drop its route at the same time.
        .onChange(of: browser.privateLocked) { if browser.privateLocked { spaceEditor = nil } }
        // Here and not in the pages, which are made again as the window goes
        // between the two layouts.
        .onChange(of: browser.locksWhenIdle, initial: true) { _, on in browser.idle.watch(on) }
        .onOpenURL { url in
            if let page = Continuity.page(url) { browser.openExternal(page) }
        }
        .onContinueUserActivity(Activity.web, perform: take)
        .onContinueUserActivity(Activity.browsing, perform: take)
    }

    private var pages: some View {
        Group {
            // Finish the draft in the same column even if the window gets narrower.
            if width == .regular || spaceEditor != nil {
                PadBrowser(browser: browser, spaceEditor: $spaceEditor)
            } else {
                PhoneBrowser(browser: browser)
                    .safeAreaPadding(.top, browser.windowButtons)
            }
        }
        .overlay { LinkPreview(browser: browser) }
        .background { HandoffOffer(browser: browser) }
        .background { WindowButtons(browser: browser).ignoresSafeArea() }
        .background { IdleWatch(idle: browser.idle) }
    }

    /// A page handed over, as a page from any of your devices is opened
    /// (Browser.open(_ offer:)): to its tab if it is open here already, else
    /// in its own space — into the tab in front if it has nowhere to be yet —
    /// as far down as it was read, as an article if it was, and said.
    private func take(_ activity: NSUserActivity) {
        guard let url = Activity.web(activity.webpageURL) else { return }
        if activity.activityType == Activity.web, browser.settings.phone.externalSpace != nil {
            browser.openExternal(url)
            return
        }
        let empty = browser.active.flatMap { $0.isPrivate || $0.url != nil ? nil : $0 }
        browser.open(Continuity.offer(url, title: activity.title, info: activity.userInfo), in: empty)
    }
}

